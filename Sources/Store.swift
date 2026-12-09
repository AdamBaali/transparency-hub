// Observable store driving the native SwiftUI interface.
// Loads all non-root macOS evidence immediately on launch without prompting for a password.
import AppKit
import Foundation
import SwiftUI
import UniformTypeIdentifiers

enum CollectorStatus: String {
    case idle, prompting, running, cancelled, error
}

enum AIExplanationState: Equatable {
    case idle
    case loading
    case loaded(String)
    case failed(String)
}

@MainActor
final class HubStore: ObservableObject {
    @Published var data: HubData?
    @Published var isLoading = true
    @Published var isRefreshing = false
    @Published var tab: HubTab = .overview
    @Published var mode: ViewMode {
        didSet { UserDefaults.standard.set(mode.rawValue, forKey: "mode") }
    }
    @Published var expandedSimpleReportID: String?
    @Published var showOtherSoftware = false
    @Published var selectedReportID: String?
    @Published var searchText = ""
    @Published var collectorStatus: CollectorStatus = .idle
    @Published var collectorMessage = ""
    @Published var bannerDismissed = false
    @Published var changesExpanded = false
    @Published var aiStates: [String: AIExplanationState] = [:]
    @Published var hidePersonalDetails = false {
        didSet { Redactor.enabled = hidePersonalDetails }
    }

    private let knowledge = Knowledge.load()
    private var timer: Timer?

    var needsAdminForOsquery: Bool {
        guard let data, collectorStatus != .running else { return false }
        return data.instances.contains { $0.needsAdmin }
    }

    init() {
        let saved = UserDefaults.standard.string(forKey: "mode") ?? "simple"
        self.mode = ViewMode(rawValue: saved) ?? .simple
        refresh(userInitiated: false)
    }

    func startTimer() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refresh(userInitiated: false)
            }
        }
    }

    func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    func refresh(userInitiated: Bool = true) {
        if userInitiated {
            isRefreshing = true
            if collectorStatus == .running {
                let dir = copyDir()
                try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                try? Data().write(to: dir.appendingPathComponent("refresh-request"), options: .atomic)
                Task { @MainActor [weak self] in
                    try? await Task.sleep(nanoseconds: 1_500_000_000)
                    self?.loadPayload(clearRefreshing: false)
                    try? await Task.sleep(nanoseconds: 2_000_000_000)
                    self?.loadPayload(clearRefreshing: true)
                }
                return
            }
        }
        loadPayload(clearRefreshing: userInitiated)
    }

    private func loadPayload(clearRefreshing: Bool) {
        let knowledge = self.knowledge
        let modeRaw = self.mode.rawValue
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let payload = uiPayload(knowledge: knowledge, mode: modeRaw)
            let parsed = HubData(payload: payload)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                if self.data?.fingerprint != parsed.fingerprint {
                    self.data = parsed
                    if self.tab == .reports && self.data?.reports.isEmpty == true && self.data?.instances.isEmpty == true {
                        self.tab = .overview
                    }
                }
                self.isLoading = false
                if clearRefreshing { self.isRefreshing = false }
            }
        }
    }

    /// Optional elevation, triggered only when the user explicitly requests root-protected osquery details.
    func unlockOsqueryAsAdmin() {
        guard collectorStatus != .prompting && collectorStatus != .running else { return }
        collectorStatus = .prompting
        collectorMessage = ""
        bannerDismissed = false

        let me = Bundle.main.executablePath!
        let user = NSUserName()
        let cmd = [me, "collect", "--out", copyDir().path, "--owner", user, "--loop", String(getpid())]
            .map { "'" + $0.replacingOccurrences(of: "'", with: "'\\''") + "'" }.joined(separator: " ")
        let shell = (cmd + " >/dev/null 2>&1 &").replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let script = "do shell script \"\(shell)\" with administrator privileges with prompt \"Transparency Hub needs an administrator password to read root-protected osquery schedules and logs. It only reads.\""

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var err: NSDictionary?
            NSAppleScript(source: script)?.executeAndReturnError(&err)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                if let err {
                    let code = err[NSAppleScript.errorNumber] as? Int ?? 0
                    let msg = (err[NSAppleScript.errorMessage] as? String) ?? "Administrator access was not granted."
                    self.collectorStatus = code == -128 ? .cancelled : .error
                    self.collectorMessage = msg
                    self.refresh(userInitiated: false)
                } else {
                    self.collectorStatus = .running
                    self.collectorMessage = ""
                    Task { @MainActor [weak self] in
                        try? await Task.sleep(nanoseconds: 1_500_000_000)
                        self?.loadPayload(clearRefreshing: false)
                        try? await Task.sleep(nanoseconds: 2_500_000_000)
                        self?.loadPayload(clearRefreshing: true)
                    }
                }
            }
        }
    }

    func explainWithAppleAI(report: ReportItem) {
        if case .loading = aiStates[report.id] { return }
        aiStates[report.id] = .loading
        let knowledge = self.knowledge
        let reportName = report.name
        let reportID = report.id
        Task.detached {
            let snap = loadSnapshot(knowledge: knowledge)
            let result: AIExplanationState
            if let r = snap.reports.first(where: { $0["name"] as? String == reportName }) {
                let rows = Array(((r["latest_rows"] as? [[String: Any]]) ?? []).prefix(25))
                let sample = (try? JSONSerialization.data(withJSONObject: rows)).map { String(decoding: $0, as: UTF8.self).prefix(4000) } ?? ""
                let prompt = "Cover what this report looks at, what it found on this Mac, why an organisation runs it, and what it cannot see.\n\nReport: \(str(r["title"])) (\(str(r["interval"])))\nSQL:\n\(str(r["query"]))\nLatest result sample: \(sample)"
                let a = await askAppleAI(prompt)
                if let t = a.text { result = .loaded(t) }
                else { result = .failed(a.error ?? "No answer.") }
            } else {
                result = .failed("Report not found.")
            }
            await MainActor.run { [weak self] in
                self?.aiStates[reportID] = result
            }
        }
    }

    /// Makes the current scan the baseline, so the "What changed" note clears until something new appears.
    func markChangesSeen() {
        guard let data else { return }
        saveSeenState(data.scanState)
        changesExpanded = false
        loadPayload(clearRefreshing: false)
    }

    // MARK: - Export & System Settings

    func copyMarkdownSummary() {
        guard let data else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(data.markdownReport(), forType: .string)
    }

    func exportMarkdown() {
        guard let data else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Transparency-Hub-Report.md"
        panel.allowedContentTypes = [.plainText]
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try data.markdownReport().write(to: url, atomically: true, encoding: .utf8) } catch { showSaveError(error) }
    }

    func exportJSON() {
        guard let data, let jsonData = data.jsonReportData() else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Transparency-Hub-Report.json"
        panel.allowedContentTypes = [.json]
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try jsonData.write(to: url, options: .atomic) } catch { showSaveError(error) }
    }

    private func showSaveError(_ error: Error) {
        let alert = NSAlert()
        alert.messageText = "The report could not be saved."
        alert.informativeText = error.localizedDescription
        alert.alertStyle = .warning
        alert.runModal()
    }
}
