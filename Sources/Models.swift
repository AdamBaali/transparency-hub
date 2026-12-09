// Typed, Sendable-friendly view models mapped from the shared Core/Agents payload.
import Foundation
import SwiftUI

enum SensitivityLevel: String, Comparable, Hashable, CaseIterable {
    case low, medium, high

    var rank: Int {
        switch self {
        case .low: return 0
        case .medium: return 1
        case .high: return 2
        }
    }

    var label: String {
        switch self {
        case .low: return "Low"
        case .medium: return "Medium"
        case .high: return "High"
        }
    }

    var color: Color {
        switch self {
        case .low: return Fleet.levelLow
        case .medium: return Fleet.levelMedium
        case .high: return Fleet.levelHigh
        }
    }

    static func < (lhs: SensitivityLevel, rhs: SensitivityLevel) -> Bool { lhs.rank < rhs.rank }
    init(_ raw: String) { self = SensitivityLevel(rawValue: raw.lowercased()) ?? .low }
}

enum HubTab: String, CaseIterable, Identifiable {
    case overview
    case reports
    var id: String { rawValue }
    var label: String { self == .overview ? "Tools on this Mac" : "osquery reports" }
}

enum ViewMode: String, CaseIterable, Identifiable {
    case simple
    case detailed
    var id: String { rawValue }
    var label: String { self == .simple ? "Simple" : "Detailed" }
}

struct CapabilityDef: Identifiable, Hashable {
    let id: String
    let label: String
    let plain: String
    let level: SensitivityLevel
}

struct CapabilityEvidence: Identifiable, Hashable {
    let id: String
    let label: String
    let plain: String
    let level: SensitivityLevel
    let evidence: [String]
}

struct ActivityEntry: Hashable {
    let name: String
    let count: Int
    let lastRun: Int?
}

struct AgentTool: Identifiable, Hashable {
    let id: String
    let name: String
    let vendor: String
    let teamID: String
    let category: String
    let categoryLabel: String
    let known: Bool
    let capabilities: [CapabilityEvidence]
    let documented: [String]
    let sources: [String]
    let osqueryNote: String
    let useCases: [String]
    let evidence: [String]
    let components: [String]
    /// nil when the catalogue names no activity log for this tool, or none exists on this Mac.
    let recentActivity: [ActivityEntry]?
    let activityUnreadable: [String]
    /// Why the organisation says it runs this tool; empty when it has not said.
    let organisationNote: String

    var symbolName: String {
        switch category {
        case "edr": return "shield.lefthalf.filled"
        case "osquery": return "magnifyingglass.circle"
        case "mdm": return "macbook.and.iphone"
        case "identity": return "person.badge.key"
        case "network_security": return "network"
        case "dlp": return "lock.doc"
        case "app_control": return "checkmark.seal"
        case "experience": return "waveform.path.ecg"
        case "activity_monitoring": return "eye.trianglebadge.exclamationmark"
        case "asset_tracking": return "location.viewfinder"
        case "other_monitoring": return "gearshape.2"
        default: return "cube"
        }
    }

    func matches(_ query: String) -> Bool {
        guard !query.isEmpty else { return true }
        let q = query.lowercased()
        let haystack = ([name, vendor, teamID, categoryLabel, osqueryNote]
            + documented + evidence
            + capabilities.flatMap { [$0.label, $0.plain] + $0.evidence })
            .joined(separator: " ")
            .lowercased()
        return haystack.contains(q)
    }
}

struct OverlapFinding: Identifiable, Hashable {
    var id: String { capability }
    let capability: String
    let label: String
    let plain: String
    let level: SensitivityLevel
    let tools: [String]
}

struct SameCategoryFinding: Identifiable, Hashable {
    var id: String { category }
    let category: String
    let label: String
    let tools: [String]
}

struct AgentsSection {
    let collectedAt: Int?
    let asRoot: Bool
    let agents: [AgentTool]
    let monitoringCount: Int
    let overlap: [OverlapFinding]
    let sameCategory: [SameCategoryFinding]
    let capabilityOrder: [String]
    let capabilities: [String: CapabilityDef]
    /// What the organisation says about itself, from a configuration profile or organisation.json.
    let organisationName: String
    let organisationContact: String
    let privacyNoticeURL: String
}

struct OnDemandItem: Identifiable, Hashable {
    var id: String { name }
    let name: String
    let kind: String
    let label: String
    let seen: Int
    let errors: Int
    let firstSeen: Int
    let lastSeen: Int
    let lastError: String
    let sql: String
}

struct OsqueryInstanceInfo: Identifiable, Hashable {
    let id: String
    let name: String
    let binary: String
    let socket: String
    let loggerPath: String
    let loggerPlugin: String
    let configPlugin: String
    let config: String
    let server: String
    let scheduleReadable: Bool
    let resultsReadable: Bool
    let resultsOnDisk: Bool
    let needsAdmin: Bool
    let note: String
    let onDemandEnabled: Bool
    let onDemandLogging: Bool
    let onDemandInterval: Int
    let onDemand: [OnDemandItem]
}

struct HistoryPoint: Identifiable, Hashable {
    let id: Int
    let time: Int
    let count: Int
}

struct ReportExplanation: Hashable {
    let theme: String
    let themeLabel: String
    let level: SensitivityLevel
    let levelMeaning: String
    let sentence: String
    let schedule: String
    let found: String
    let reads: [String]
    let purpose: [String]
    let cannotSee: [String]
    let dataNotes: [String]
    let tables: [String]
    let tablesNotInGuide: [String]
    let source: String
}

struct TableRow: Identifiable, Hashable {
    let id: Int
    let values: [String: String]
}

struct ReportItem: Identifiable, Hashable {
    let id: String
    let name: String
    let title: String
    let scope: String
    let instance: String
    let instanceID: String
    let scheduled: Bool
    let scheduleKnown: Bool
    let query: String
    let intervalSeconds: Int?
    let interval: String
    let executions: Int?
    let wallTimeMs: Int?
    let denylisted: Bool
    let loggedRuns: Int
    let lastResultAt: Int?
    let rowCount: Int
    let columns: [String]
    let latestRows: [TableRow]
    let addedColumns: [String]
    let addedRows: [TableRow]
    let removedColumns: [String]
    let removedRows: [TableRow]
    let history: [HistoryPoint]
    let payload: String
    let explanation: ReportExplanation

    func matches(_ query: String) -> Bool {
        guard !query.isEmpty else { return true }
        let q = query.lowercased()
        let haystack = ([title, name, scope, instance, explanation.themeLabel, explanation.sentence, self.query]
            + explanation.tables)
            .joined(separator: " ")
            .lowercased()
        return haystack.contains(q)
    }
}

struct ThemeSummary: Identifiable, Hashable {
    var id: String { theme }
    let theme: String
    let label: String
    let blurb: String
    let reports: Int
    let runsPerDay: Int
    let level: SensitivityLevel
}

struct ReportsSummary {
    let collectedAt: Int?
    let source: String
    let reportsScheduled: Int
    let reportsNotScheduled: Int
    let runsPerDay: Int
    let rowsInLatestResults: Int
    let lowCount: Int
    let mediumCount: Int
    let highCount: Int
    let themes: [ThemeSummary]
    let knowledge: String
}

struct ChangeItem: Identifiable {
    let id: Int
    let added: Bool
    let text: String
    let level: SensitivityLevel
}

struct HubData {
    let agents: AgentsSection
    let changes: [ChangeItem]
    let changesSince: Int?
    let scanState: [String: Any]
    let instances: [OsqueryInstanceInfo]
    let summary: ReportsSummary
    let reports: [ReportItem]
    let aiAvailable: Bool
    let fingerprint: String
    let rawJSON: Data

    init(payload: [String: Any]) {
        let fpData = (try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])) ?? Data()
        self.fingerprint = String(decoding: fpData, as: UTF8.self)
        self.rawJSON = (try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])) ?? fpData
        self.aiAvailable = payload["ai_available"] as? Bool ?? false
        self.scanState = payload["scan_state"] as? [String: Any] ?? [:]
        let ch = payload["changes"] as? [String: Any] ?? [:]
        self.changesSince = ch["since"] as? Int
        self.changes = ((ch["items"] as? [[String: Any]]) ?? []).enumerated().map { i, c in
            ChangeItem(id: i, added: str(c["change"]) == "added", text: str(c["text"]), level: SensitivityLevel(str(c["level"])))
        }

        // Agents
        let aRaw = payload["agents"] as? [String: Any] ?? [:]
        let rawCaps = aRaw["capabilities"] as? [String: [String: String]] ?? [:]
        var capsMap: [String: CapabilityDef] = [:]
        for (k, v) in rawCaps {
            capsMap[k] = CapabilityDef(id: k, label: v["label"] ?? k, plain: v["plain"] ?? "", level: SensitivityLevel(v["level"] ?? "low"))
        }
        let parsedAgents: [AgentTool] = ((aRaw["agents"] as? [[String: Any]]) ?? []).map { t in
            let capItems = ((t["capabilities"] as? [[String: Any]]) ?? []).map { c in
                CapabilityEvidence(
                    id: str(c["id"]),
                    label: str(c["label"]),
                    plain: str(c["plain"]),
                    level: SensitivityLevel(str(c["level"])),
                    evidence: (c["evidence"] as? [String]) ?? []
                )
            }
            return AgentTool(
                id: str(t["id"]),
                name: str(t["name"]),
                vendor: str(t["vendor"]),
                teamID: str(t["team_id"]),
                category: str(t["category"]),
                categoryLabel: str(t["category_label"]),
                known: t["known"] as? Bool ?? false,
                capabilities: capItems,
                documented: (t["documented"] as? [String]) ?? [],
                sources: (t["sources"] as? [String]) ?? [],
                osqueryNote: str(t["osquery_note"]),
                useCases: (t["use_cases"] as? [String]) ?? [],
                evidence: (t["evidence"] as? [String]) ?? [],
                components: (t["components"] as? [String]) ?? [],
                recentActivity: (t["recent_activity"] as? [String: Any]).map { ra in
                    ((ra["entries"] as? [[String: Any]]) ?? []).map { ActivityEntry(name: str($0["name"]), count: $0["count"] as? Int ?? 0, lastRun: $0["last_run"] as? Int) }
                },
                activityUnreadable: ((t["recent_activity"] as? [String: Any])?["unreadable"] as? [String]) ?? [],
                organisationNote: str(t["organisation_note"])
            )
        }
        let overlapItems: [OverlapFinding] = ((aRaw["overlap"] as? [[String: Any]]) ?? []).map { o in
            OverlapFinding(
                capability: str(o["capability"]),
                label: str(o["label"]),
                plain: str(o["plain"]),
                level: SensitivityLevel(str(o["level"])),
                tools: (o["tools"] as? [String]) ?? []
            )
        }
        let sameCatItems: [SameCategoryFinding] = ((aRaw["same_category"] as? [[String: Any]]) ?? []).map { c in
            SameCategoryFinding(
                category: str(c["category"]),
                label: str(c["label"]),
                tools: (c["tools"] as? [String]) ?? []
            )
        }
        self.agents = AgentsSection(
            collectedAt: aRaw["collected_at"] as? Int,
            asRoot: aRaw["as_root"] as? Bool ?? false,
            agents: parsedAgents,
            monitoringCount: aRaw["monitoring_count"] as? Int ?? 0,
            overlap: overlapItems,
            sameCategory: sameCatItems,
            capabilityOrder: (aRaw["capability_order"] as? [String]) ?? [],
            capabilities: capsMap,
            organisationName: str((aRaw["organisation"] as? [String: Any])?["name"]),
            organisationContact: str((aRaw["organisation"] as? [String: Any])?["contact"]),
            privacyNoticeURL: str((aRaw["organisation"] as? [String: Any])?["privacy_notice_url"])
        )

        // Instances
        self.instances = ((payload["instances"] as? [[String: Any]]) ?? []).map { i in
            let od: [OnDemandItem] = ((i["on_demand"] as? [[String: Any]]) ?? []).map { q in
                OnDemandItem(
                    name: str(q["name"]),
                    kind: str(q["kind"]),
                    label: str(q["label"]),
                    seen: q["seen"] as? Int ?? 0,
                    errors: q["errors"] as? Int ?? 0,
                    firstSeen: q["first_seen"] as? Int ?? 0,
                    lastSeen: q["last_seen"] as? Int ?? 0,
                    lastError: str(q["last_error"]),
                    sql: str(q["sql"])
                )
            }
            return OsqueryInstanceInfo(
                id: str(i["id"]),
                name: str(i["name"]),
                binary: str(i["binary"]),
                socket: str(i["socket"]),
                loggerPath: str(i["logger_path"]),
                loggerPlugin: str(i["logger_plugin"]),
                configPlugin: str(i["config_plugin"]),
                config: str(i["config"]),
                server: str(i["server"]),
                scheduleReadable: i["schedule_readable"] as? Bool ?? false,
                resultsReadable: i["results_readable"] as? Bool ?? false,
                resultsOnDisk: i["results_on_disk"] as? Bool ?? false,
                needsAdmin: i["needs_admin"] as? Bool ?? false,
                note: str(i["note"]),
                onDemandEnabled: i["on_demand_enabled"] as? Bool ?? false,
                onDemandLogging: i["on_demand_logging"] as? Bool ?? false,
                onDemandInterval: i["on_demand_interval"] as? Int ?? 60,
                onDemand: od
            )
        }

        // Summary
        let sRaw = payload["summary"] as? [String: Any] ?? [:]
        let lvRaw = sRaw["levels"] as? [String: Int] ?? [:]
        let themeItems: [ThemeSummary] = ((sRaw["themes"] as? [[String: Any]]) ?? []).map { t in
            ThemeSummary(
                theme: str(t["theme"]),
                label: str(t["label"]),
                blurb: str(t["blurb"]),
                reports: t["reports"] as? Int ?? 0,
                runsPerDay: t["runs_per_day"] as? Int ?? 0,
                level: SensitivityLevel(str(t["level"]))
            )
        }
        self.summary = ReportsSummary(
            collectedAt: sRaw["collected_at"] as? Int,
            source: str(sRaw["source"]),
            reportsScheduled: sRaw["reports_scheduled"] as? Int ?? 0,
            reportsNotScheduled: sRaw["reports_not_scheduled"] as? Int ?? 0,
            runsPerDay: sRaw["runs_per_day"] as? Int ?? 0,
            rowsInLatestResults: sRaw["rows_in_latest_results"] as? Int ?? 0,
            lowCount: lvRaw["low"] ?? 0,
            mediumCount: lvRaw["medium"] ?? 0,
            highCount: lvRaw["high"] ?? 0,
            themes: themeItems,
            knowledge: str(sRaw["knowledge"])
        )

        // Reports
        func parseRows(_ rawRows: [[String: Any]]) -> (cols: [String], rows: [TableRow]) {
            var cols: [String] = []
            var seen = Set<String>()
            for row in rawRows {
                for k in row.keys.sorted() where seen.insert(k).inserted {
                    cols.append(k)
                }
            }
            let mapped = rawRows.enumerated().map { idx, row in
                var dict: [String: String] = [:]
                for c in cols {
                    if let v = row[c] { dict[c] = str(v) }
                }
                return TableRow(id: idx, values: dict)
            }
            return (cols, mapped)
        }

        self.reports = ((payload["reports"] as? [[String: Any]]) ?? []).map { r in
            let eRaw = r["explanation"] as? [String: Any] ?? [:]
            let exp = ReportExplanation(
                theme: str(eRaw["theme"]),
                themeLabel: str(eRaw["theme_label"]),
                level: SensitivityLevel(str(eRaw["level"])),
                levelMeaning: str(eRaw["level_meaning"]),
                sentence: str(eRaw["sentence"]),
                schedule: str(eRaw["schedule"]),
                found: str(eRaw["found"]),
                reads: (eRaw["reads"] as? [String]) ?? [],
                purpose: (eRaw["purpose"] as? [String]) ?? [],
                cannotSee: (eRaw["cannot_see"] as? [String]) ?? [],
                dataNotes: (eRaw["data_notes"] as? [String]) ?? [],
                tables: (eRaw["tables"] as? [String]) ?? [],
                tablesNotInGuide: (eRaw["tables_not_in_guide"] as? [String]) ?? [],
                source: str(eRaw["source"])
            )
            let latestParsed = parseRows((r["latest_rows"] as? [[String: Any]]) ?? [])
            let addedParsed = parseRows((r["added"] as? [[String: Any]]) ?? [])
            let removedParsed = parseRows((r["removed"] as? [[String: Any]]) ?? [])
            let hist = ((r["history"] as? [[String: Any]]) ?? []).enumerated().map { idx, h in
                HistoryPoint(id: idx, time: h["t"] as? Int ?? 0, count: h["n"] as? Int ?? 0)
            }
            let instID = str(r["instance_id"])
            let name = str(r["name"])
            return ReportItem(
                id: "\(instID):\(name)",
                name: name,
                title: str(r["title"]),
                scope: str(r["scope"]),
                instance: str(r["instance"]),
                instanceID: instID,
                scheduled: r["scheduled"] as? Bool ?? false,
                scheduleKnown: r["schedule_known"] as? Bool ?? false,
                query: str(r["query"]),
                intervalSeconds: r["interval_seconds"] as? Int,
                interval: str(r["interval"]),
                executions: r["executions"] as? Int,
                wallTimeMs: r["wall_time_ms"] as? Int,
                denylisted: r["denylisted"] as? Bool ?? false,
                loggedRuns: r["logged_runs"] as? Int ?? 0,
                lastResultAt: r["last_result_at"] as? Int,
                rowCount: r["rows"] as? Int ?? 0,
                columns: latestParsed.cols,
                latestRows: latestParsed.rows,
                addedColumns: addedParsed.cols,
                addedRows: addedParsed.rows,
                removedColumns: removedParsed.cols,
                removedRows: removedParsed.rows,
                history: hist,
                payload: str(r["payload"]),
                explanation: exp
            )
        }
    }
}

func relativeTime(_ t: Int?) -> String {
    guard let t, t > 0 else { return "never" }
    let s = Int(Date().timeIntervalSince1970) - t
    if s < 90 { return "just now" }
    if s < 5400 { return "\(max(1, s / 60)) min ago" }
    if s < 129600 { return "\(max(1, s / 3600)) h ago" }
    return "\(max(1, s / 86400)) days ago"
}

func formattedDate(_ t: Int?) -> String {
    guard let t, t > 0 else { return "never" }
    return Date(timeIntervalSince1970: TimeInterval(t)).formatted(date: .abbreviated, time: .standard)
}

func prettyJSON(_ raw: String) -> String {
    guard !raw.isEmpty else { return "No result logged yet." }
    if let data = raw.data(using: .utf8),
       let obj = try? JSONSerialization.jsonObject(with: data),
       let pretty = try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]) {
        return String(decoding: pretty, as: UTF8.self)
    }
    return raw
}

// MARK: - Hiding personal details

/// Replaces this Mac's name, the user's account and full name, and the serial number
/// with placeholders, so a report can be shared safely.
enum Redactor {
    nonisolated(unsafe) static var enabled = false

    static let replacements: [(String, String)] = {
        var pairs: [(String, String)] = []
        func add(_ value: String?, _ placeholder: String) {
            guard let v = value?.trimmingCharacters(in: .whitespacesAndNewlines), v.count >= 3 else { return }
            pairs.append((v, placeholder))
        }
        add(serialNumber(), "[serial number]")
        add(Host.current().localizedName, "[Mac name]")
        let host = ProcessInfo.processInfo.hostName
        add(host, "[Mac name]")
        if let short = host.split(separator: ".").first { add(String(short), "[Mac name]") }
        add(NSFullUserName(), "[user]")
        add(NSUserName(), "[user]")
        // Longest first, so a full name is replaced before the short account name inside it.
        return pairs.sorted { $0.0.count > $1.0.count }
    }()

    static func apply(_ text: String) -> String {
        guard enabled else { return text }
        return replacements.reduce(text) { $0.replacingOccurrences(of: $1.0, with: $1.1, options: .caseInsensitive) }
    }

    static func serialNumber() -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/ioreg")
        p.arguments = ["-rd1", "-c", "IOPlatformExpertDevice"]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        let text = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        p.waitUntilExit()
        guard let line = text.split(separator: "\n").first(where: { $0.contains("IOPlatformSerialNumber") }),
              let value = line.split(separator: "\"").dropLast().last else { return nil }
        return String(value)
    }
}

extension HubData {
    func jsonReportData() -> Data? {
        guard Redactor.enabled else { return rawJSON }
        return Data(Redactor.apply(String(decoding: rawJSON, as: UTF8.self)).utf8)
    }

    func markdownReport() -> String { Redactor.apply(plainMarkdownReport()) }

    private func plainMarkdownReport() -> String {
        var lines: [String] = [
            "# Transparency Hub Report",
            "",
            "- **Generated:** \(formattedDate(Int(Date().timeIntervalSince1970)))",
            "- **Monitoring or management tools found:** \(agents.monitoringCount)",
            "- **Scheduled osquery reports:** \(summary.reportsScheduled) (~\(summary.runsPerDay) runs/day)",
            "",
            "## Tools on This Mac",
            "",
        ]
        for t in agents.agents where t.category != "other" {
            lines.append("### \(t.name) (\(t.categoryLabel))")
            if !t.vendor.isEmpty {
                lines.append("- **Signed by:** \(t.vendor)\(t.teamID.isEmpty ? "" : " (Team ID `\(t.teamID)`)")")
            }
            for c in t.capabilities {
                lines.append("- **[\(c.level.label)] \(c.label):** \(c.plain)")
                for e in c.evidence { lines.append("  - \(e)") }
            }
            if !t.documented.isEmpty {
                lines.append("- **Documented by vendor:** \(t.documented.joined(separator: "; "))")
            }
            lines.append("")
        }
        if !agents.overlap.isEmpty || !agents.sameCategory.isEmpty {
            lines.append("## Overlapping Capabilities")
            lines.append("")
            for o in agents.overlap {
                lines.append("- **\(o.plain):** \(o.tools.joined(separator: ", "))")
            }
            for c in agents.sameCategory {
                lines.append("- **\(c.label):** \(c.tools.joined(separator: ", "))")
            }
            lines.append("")
        }
        let scheduled = reports.filter(\.scheduled)
        if !scheduled.isEmpty {
            lines.append("## Scheduled osquery Reports (\(scheduled.count))")
            lines.append("")
            for r in scheduled {
                lines.append("- **\(r.title)** (`\(r.interval)`, \(r.explanation.level.label)): \(r.explanation.sentence)")
            }
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }
}
