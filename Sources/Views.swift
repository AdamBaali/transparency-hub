// Native macOS interface built with SwiftUI, AppKit, and Swift Charts.
// Compatible with macOS 13.0 (Ventura) and later.
import AppKit
import Charts
import SwiftUI

private let isScreenshotCapture = ProcessInfo.processInfo.environment["THUB_SCREENSHOT_DIR"] != nil

struct ContentView: View {
    @ObservedObject var store: HubStore

    var body: some View {
        VStack(spacing: 0) {
            if !store.bannerDismissed && (store.collectorStatus == .prompting || store.collectorStatus == .cancelled || store.collectorStatus == .error) {
                CollectorBannerView(store: store)
            }
            if let data = store.data, !data.changes.isEmpty, !isScreenshotCapture {
                ChangesBannerView(data: data, store: store)
            }

            if let data = store.data {
                if store.tab == .overview || (data.reports.isEmpty && data.instances.isEmpty) {
                    OverviewTabView(data: data, store: store)
                } else {
                    ReportsTabView(data: data, store: store)
                }
            } else {
                VStack(spacing: 12) {
                    ProgressView().controlSize(.large)
                    Text("Reading what this Mac records…")
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Fleet.windowBackground)
        .navigationTitle("Transparency Hub")
        .navigationSubtitle("Based on what macOS records")
        .searchable(text: $store.searchText, placement: .toolbar, prompt: searchPrompt)
        .toolbar {
            ToolbarItem(placement: .principal) {
                if let data = store.data, !data.reports.isEmpty || !data.instances.isEmpty {
                    tabSwitcher(data: data)
                }
            }

            ToolbarItemGroup(placement: .automatic) {
                modeSwitcher

                if store.needsAdminForOsquery {
                    Button {
                        store.unlockOsqueryAsAdmin()
                    } label: {
                        Label("Unlock osquery", systemImage: "lock.open")
                    }
                    .disabled(store.collectorStatus == .prompting)
                    .help("Optionally enter an administrator password to read root-protected osquery schedules and logs")
                }

                Button {
                    store.refresh(userInitiated: true)
                } label: {
                    if store.isRefreshing {
                        ProgressView().controlSize(.small)
                    } else {
                        Label("Refresh", systemImage: "arrow.clockwise")
                    }
                }
                .disabled(store.isRefreshing)
                .help("Refresh data (⌘R)")

                Menu {
                    Button("Export Markdown Report…") { store.exportMarkdown() }
                    Button("Export JSON Report…") { store.exportJSON() }
                    Divider()
                    Button("Copy Markdown Summary") { store.copyMarkdownSummary() }
                    Divider()
                    Toggle("Hide Personal Details", isOn: $store.hidePersonalDetails)
                        .help("Replace this Mac's name, your name, and the serial number in exports")
                } label: {
                    Label("Export", systemImage: "square.and.arrow.up")
                }
                .disabled(store.data == nil)
                .help("Export or copy report")
            }
        }
    }

    @ViewBuilder
    private func tabSwitcher(data: HubData) -> some View {
        let labelFor: (HubTab) -> String = { t in
            switch t {
            case .overview: return "Tools on this Mac (\(data.agents.monitoringCount))"
            case .reports: return "osquery reports (\(data.summary.reportsScheduled))"
            }
        }
        if isScreenshotCapture {
            HStack(spacing: 2) {
                ForEach(HubTab.allCases) { t in
                    Button {
                        store.tab = t
                        store.searchText = ""
                    } label: {
                        Text(labelFor(t))
                            .font(.callout.weight(.medium))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(store.tab == t ? Color.accentColor : Color.clear, in: Capsule())
                            .foregroundColor(store.tab == t ? .white : .primary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(2)
            .background(Color.primary.opacity(0.08), in: Capsule())
        } else {
            Picker("Section", selection: $store.tab) {
                ForEach(HubTab.allCases) { t in
                    Text(labelFor(t)).tag(t)
                }
            }
            .pickerStyle(.segmented)
        }
    }

    @ViewBuilder
    private var modeSwitcher: some View {
        if isScreenshotCapture {
            HStack(spacing: 2) {
                ForEach(ViewMode.allCases) { m in
                    Button {
                        store.mode = m
                    } label: {
                        Text(m.label)
                            .font(.callout.weight(.medium))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(store.mode == m ? Color.accentColor : Color.clear, in: Capsule())
                            .foregroundColor(store.mode == m ? .white : .primary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(2)
            .background(Color.primary.opacity(0.08), in: Capsule())
        } else {
            Picker("View", selection: $store.mode) {
                ForEach(ViewMode.allCases) { m in
                    Text(m.label).tag(m)
                }
            }
            .pickerStyle(.segmented)
            .help("Switch between plain-language summaries and full evidence")
        }
    }

    private var searchPrompt: String {
        store.tab == .overview ? "Search tools" : "Search reports"
    }
}

// MARK: - Collector Banner

private struct CollectorBannerView: View {
    @ObservedObject var store: HubStore

    var body: some View {
        HStack(spacing: 10) {
            if store.collectorStatus == .prompting {
                ProgressView().controlSize(.small)
                Text("Waiting for administrator permission to read root-protected osquery schedules and logs…")
                    .font(.callout)
            } else {
                Image(systemName: store.collectorStatus == .cancelled ? "info.circle" : "exclamationmark.triangle.fill")
                    .foregroundColor(store.collectorStatus == .cancelled ? .secondary : .orange)
                Text(store.collectorStatus == .cancelled
                     ? "You cancelled the password prompt. Everything except root-only osquery schedules and logs is still shown."
                     : "Could not read root-protected osquery files (\(store.collectorMessage)).")
                    .font(.callout)
                    .lineLimit(2)
            }
            Spacer()
            if store.collectorStatus != .prompting {
                Button("Try again") { store.unlockOsqueryAsAdmin() }
                    .controlSize(.small)
                Button {
                    store.bannerDismissed = true
                } label: {
                    Image(systemName: "xmark")
                }
                .buttonStyle(.borderless)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
        .background(Color(nsColor: .controlBackgroundColor))
        .overlay(Divider(), alignment: .bottom)
    }
}

// MARK: - Organisation

/// Who manages this Mac and who to ask, when the organisation has said so in a profile or organisation.json.
private struct OrganisationLine: View {
    let agents: AgentsSection

    var body: some View {
        if !agents.organisationName.isEmpty || !agents.organisationContact.isEmpty || !agents.privacyNoticeURL.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                if !agents.organisationName.isEmpty {
                    Text("Managed by \(agents.organisationName).").font(.callout.weight(.semibold))
                }
                HStack(spacing: 14) {
                    if !agents.organisationContact.isEmpty {
                        Text("Questions: \(agents.organisationContact)").font(.callout)
                    }
                    if let url = URL(string: agents.privacyNoticeURL), agents.privacyNoticeURL.hasPrefix("http") {
                        Link("Privacy notice", destination: url).font(.callout)
                    }
                }
            }
            .padding(.top, 4)
        }
    }
}

// MARK: - Recent Scripts and Checks

private struct RecentActivityView: View {
    let entries: [ActivityEntry]
    let unreadable: [String]
    let limit: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Recent scripts and checks")
                .font(.callout.weight(.semibold))
            if entries.isEmpty && unreadable.isEmpty {
                Text("None logged recently.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            ForEach(entries.prefix(limit), id: \.self) { e in
                HStack(alignment: .firstTextBaseline) {
                    Text(Redactor.apply(e.name))
                        .font(.callout)
                        .textSelection(.enabled)
                    Spacer()
                    Text("\(e.count)× · last \(ago(e.lastRun))")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .monospacedDigit()
                }
            }
            if entries.count > limit {
                Text("\(entries.count - limit) more in Detailed view or thub agents.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            if !entries.isEmpty {
                Text("The log shows that each one ran, not what it did. Script contents stay with your IT team.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            ForEach(unreadable, id: \.self) { path in
                Text("Could not read \(path) without administrator access.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .padding(.top, 4)
    }
}

// MARK: - What Changed Banner

private struct ChangesBannerView: View {
    let data: HubData
    @ObservedObject var store: HubStore

    private var expanded: Bool { store.changesExpanded }
    private var shown: [ChangeItem] { expanded ? data.changes : Array(data.changes.prefix(3)) }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "sparkles")
                .foregroundColor(.accentColor)
            VStack(alignment: .leading, spacing: 4) {
                Text("What changed since you last looked")
                    .font(.callout.weight(.semibold))
                ForEach(shown) { item in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Image(systemName: item.added ? "plus.circle.fill" : "minus.circle.fill")
                            .foregroundColor(item.added ? (item.level == .high ? Fleet.levelHigh : .accentColor) : .secondary)
                            .font(.caption)
                        Text(Redactor.apply(item.text))
                            .font(.callout)
                            .textSelection(.enabled)
                    }
                }
                if data.changes.count > 3 {
                    Button(expanded ? "Show fewer" : "Show all \(data.changes.count)") { store.changesExpanded.toggle() }
                        .buttonStyle(.link)
                        .font(.caption)
                }
            }
            Spacer()
            Button("Got it") { store.markChangesSeen() }
                .controlSize(.small)
                .help("Hide these changes until something else changes")
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
        .background(Color(nsColor: .controlBackgroundColor))
        .overlay(Divider(), alignment: .bottom)
    }
}

// MARK: - Overview Tab ("Tools on this Mac")

private struct OverviewTabView: View {
    let data: HubData
    @ObservedObject var store: HubStore

    private var sq: String { store.searchText.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var allMonitoring: [AgentTool] { data.agents.agents.filter { $0.category != "other" } }
    private var tools: [AgentTool] { allMonitoring.filter { $0.matches(sq) } }
    private var other: [AgentTool] { data.agents.agents.filter { $0.category == "other" && $0.matches(sq) } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if sq.isEmpty {
                    heroCard
                    if !data.agents.overlap.isEmpty || !data.agents.sameCategory.isEmpty {
                        overlapCard
                    }
                } else {
                    FilterBar(
                        text: "Showing \(tools.count) of \(allMonitoring.count) tools matching “\(sq)”",
                        onClear: { store.searchText = "" }
                    )
                }

                if !tools.isEmpty {
                    matrixCard
                    ForEach(tools) { tool in
                        ToolCardView(tool: tool, mode: store.mode, orgName: data.agents.organisationName)
                    }
                } else if other.isEmpty {
                    EmptyStateView(
                        symbol: "magnifyingglass",
                        title: "No tools match “\(sq)”",
                        message: "Try a vendor name, capability, or Team ID.",
                        actionTitle: "Clear Search"
                    ) {
                        store.searchText = ""
                    }
                }

                if !other.isEmpty {
                    Card {
                        DisclosureGroup(
                            isExpanded: Binding(
                                get: { !sq.isEmpty || store.showOtherSoftware },
                                set: { store.showOtherSoftware = $0 }
                            )
                        ) {
                            Text(other.map(\.name).joined(separator: ", "))
                                .font(.callout)
                                .foregroundColor(.secondary)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.top, 8)
                        } label: {
                            Text("Other background software: \(other.count) items with no monitoring permissions found")
                                .font(.headline)
                        }
                    }
                }

                Text("Capabilities come from macOS evidence. The catalogue adds names and what each vendor documents, shown separately.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.top, 4)
            }
            .padding(24)
            .frame(maxWidth: 1040, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
    }

    private var heroCard: some View {
        let esCount = allMonitoring.filter { $0.capabilities.contains { $0.id == "endpoint_security" } }.count
        let fdaCount = allMonitoring.filter { $0.capabilities.contains { $0.id == "full_disk_access" } }.count
        let netCount = allMonitoring.filter { $0.capabilities.contains { $0.id == "network" } }.count
        let uiCount = allMonitoring.filter { $0.capabilities.contains { $0.id == "input_monitoring" || $0.id == "screen_recording" } }.count

        return Card {
            HStack(alignment: .top, spacing: 28) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("\(data.agents.monitoringCount) \(data.agents.monitoringCount == 1 ? "tool" : "tools") can monitor or manage this Mac.")
                        .font(.title2.bold())
                    Text("Found from what macOS itself records: Endpoint Security and network extensions, privacy permissions granted by configuration profiles, background services, device management enrolment, and osquery. Names come from code signatures. What each vendor documents is shown separately.")
                        .font(.callout)
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("This shows what each tool is allowed to do. What it actually collects depends on how your organisation has set it up.")
                        .font(.callout)
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    OrganisationLine(agents: data.agents)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(spacing: 0) {
                    FactRow(label: "Can see every program start", value: "\(esCount)", showDivider: true)
                    FactRow(label: "Can read protected files", value: "\(fdaCount)", showDivider: true)
                    FactRow(label: "Can see network traffic", value: "\(netCount)", showDivider: true)
                    FactRow(label: "Can see keyboard or screen", value: "\(uiCount)", showDivider: false)
                }
                .frame(width: 280)
            }
        }
    }

    private var overlapCard: some View {
        Card(padding: 0) {
            HStack(spacing: 0) {
                Rectangle()
                    .fill(Fleet.calloutEdge)
                    .frame(width: 4)
                VStack(alignment: .leading, spacing: 6) {
                    Text("More than one tool does the same thing.")
                        .font(.headline)
                    ForEach(data.agents.overlap) { o in
                        let phrase = o.plain.prefix(1).lowercased() + o.plain.dropFirst()
                        BulletRow(text: "\(o.tools.count) tools \(phrase): \(o.tools.joined(separator: ", "))")
                    }
                    ForEach(data.agents.sameCategory) { c in
                        BulletRow(text: "\(c.tools.count) tools in \(c.label.lowercased()): \(c.tools.joined(separator: ", "))")
                    }
                    Text("Overlap is common in large organisations. Each tool adds data collection, so it is worth knowing which one needs which access.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .padding(.top, 2)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Fleet.callout)
        }
    }

    private var matrixCard: some View {
        let capIds = data.agents.capabilityOrder.filter { cap in
            cap != "other_permission" && tools.contains { $0.capabilities.contains { $0.id == cap } }
        }
        let multi = Set(data.agents.overlap.map(\.capability))
        let colWidth: CGFloat = tools.count <= 5 ? 96 : 88

        return Card {
            VStack(alignment: .leading, spacing: 10) {
                Text("What each tool is allowed to do")
                    .font(.headline)
                Text("Each mark is backed by evidence on this Mac. Allowed does not mean in use. Highlighted rows are covered by more than one tool.")
                    .font(.callout)
                    .foregroundColor(.secondary)

                ScrollView(.horizontal, showsIndicators: true) {
                    VStack(spacing: 0) {
                        HStack(spacing: 0) {
                            Text("")
                                .frame(width: 360, alignment: .leading)
                                .padding(.trailing, 12)
                            ForEach(tools) { t in
                                Text(t.name)
                                    .font(.caption.weight(.semibold))
                                    .lineLimit(2)
                                    .multilineTextAlignment(.center)
                                    .frame(width: colWidth)
                            }
                        }
                        .padding(.vertical, 8)
                        .padding(.horizontal, 6)
                        Divider()

                        ForEach(capIds, id: \.self) { capID in
                            if let def = data.agents.capabilities[capID] {
                                HStack(spacing: 0) {
                                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                                        SensitivityDot(level: def.level)
                                        Text(def.plain)
                                            .font(.callout)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                    .frame(width: 360, alignment: .leading)
                                    .padding(.trailing, 12)

                                    ForEach(tools) { t in
                                        Group {
                                            if let match = t.capabilities.first(where: { $0.id == capID }) {
                                                Image(systemName: "checkmark.circle.fill")
                                                    .font(.body)
                                                    .foregroundColor(def.level.color)
                                                    .help(match.evidence.joined(separator: "\n"))
                                            } else {
                                                Text("")
                                            }
                                        }
                                        .frame(width: colWidth)
                                    }
                                }
                                .padding(.vertical, 9)
                                .padding(.horizontal, 6)
                                .background(multi.contains(capID) ? Fleet.callout : Color.clear)
                                Divider()
                            }
                        }
                    }
                    .frame(minWidth: 372 + CGFloat(tools.count) * colWidth)
                }
            }
        }
    }
}

private struct ToolCardView: View {
    let tool: AgentTool
    let mode: ViewMode
    var orgName = ""

    private var firstPath: String? { localPaths(for: tool).first }

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center, spacing: 10) {
                    ToolIconView(tool: tool, size: 24)
                    Text(tool.name)
                        .font(.title3.weight(.semibold))
                    Text(tool.categoryLabel)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.primary.opacity(0.06), in: Capsule())
                    Spacer()
                    Text(tool.vendor.isEmpty
                         ? "Signer unknown"
                         : "Signed by \(tool.vendor)\(tool.teamID.isEmpty ? "" : " · Team ID \(tool.teamID)")")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .textSelection(.enabled)
                    if let firstPath {
                        Button {
                            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: firstPath)])
                        } label: {
                            Image(systemName: "folder")
                        }
                        .buttonStyle(.borderless)
                        .help("Reveal in Finder")
                    }
                }

                let visibleCaps = tool.capabilities.filter { $0.id != "other_permission" }
                if !visibleCaps.isEmpty {
                    FlowLayout(spacing: 6) {
                        ForEach(visibleCaps) { cap in
                            CapabilityTag(label: cap.label, level: cap.level)
                        }
                    }
                }

                if !tool.organisationNote.isEmpty {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(orgName.isEmpty ? "Why your organisation runs it" : "Why \(orgName) runs it")
                            .font(.callout.weight(.semibold))
                        Text(Redactor.apply(tool.organisationNote))
                            .font(.callout)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Fleet.callout, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }

                if !tool.documented.isEmpty {
                    (Text("The vendor documents: ").bold() + Text("\(tool.documented.joined(separator: "; "))."))
                        .font(.callout)
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text("Not in the catalogue. Found from its permissions only.")
                        .font(.callout)
                        .foregroundColor(.secondary)
                }

                if !tool.useCases.isEmpty {
                    Text("Typical uses: \(tool.useCases.joined(separator: ", ")).")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                if !tool.osqueryNote.isEmpty {
                    Text(tool.osqueryNote)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                if let activity = tool.recentActivity {
                    RecentActivityView(entries: activity, unreadable: tool.activityUnreadable, limit: mode == .detailed ? 25 : 5)
                }

                if mode == .detailed {
                    Divider()
                    if !tool.sources.isEmpty {
                        HStack(spacing: 6) {
                            Text("Catalogue sources:")
                                .font(.caption)
                                .foregroundColor(.secondary)
                            ForEach(tool.sources, id: \.self) { src in
                                if let url = URL(string: src), src.hasPrefix("http") {
                                    Link(url.host ?? src, destination: url)
                                        .font(.caption)
                                } else {
                                    Text(src)
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                            }
                        }
                    }

                    Text("Evidence on this Mac")
                        .font(.subheadline.weight(.semibold))

                    ForEach(tool.capabilities) { cap in
                        VStack(alignment: .leading, spacing: 4) {
                            CapabilityTag(label: cap.label, level: cap.level)
                            ForEach(cap.evidence, id: \.self) { ev in
                                BulletRow(text: ev, monospaced: true)
                            }
                        }
                    }

                    let extra = tool.evidence.filter { ev in !tool.capabilities.contains { $0.evidence.contains(ev) } }
                    if !extra.isEmpty {
                        ForEach(extra, id: \.self) { ev in
                            BulletRow(text: ev, monospaced: true)
                        }
                    }
                }
            }
        }
    }
}

// MARK: - osquery Reports Tab

private struct ReportsTabView: View {
    let data: HubData
    @ObservedObject var store: HubStore

    private var sq: String { store.searchText.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var filteredReports: [ReportItem] { data.reports.filter { $0.matches(sq) } }

    var body: some View {
        if data.reports.isEmpty && store.needsAdminForOsquery {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Card {
                        EmptyStateView(
                            symbol: "lock.shield",
                            title: "osquery schedules and logs are protected",
                            message: "osquery is running on this Mac, and macOS lets only the administrator read its schedules and logs. Everything under Tools on this Mac works without a password. If you have an administrator account, unlock osquery to see its reports. Your IT team can also install the helper package so no password is needed.",
                            actionTitle: store.collectorStatus == .prompting ? "Waiting for permission…" : "Unlock osquery reports…"
                        ) {
                            store.unlockOsqueryAsAdmin()
                        }
                    }
                    ForEach(data.instances) { inst in
                        OsqueryInstanceCard(instance: inst, reportCount: 0, mode: store.mode)
                    }
                }
                .padding(24)
                .frame(maxWidth: 980, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
        } else if store.mode == .simple {
            simpleReportsView
        } else {
            detailedReportsView
        }
    }

    private var simpleReportsView: some View {
        let scheduled = filteredReports.filter(\.scheduled)
        let allScheduled = data.reports.filter(\.scheduled)
        let grouped = reportsByTheme(scheduled)
        let oldCount = data.reports.count - allScheduled.count

        return ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if sq.isEmpty {
                    simpleHeroCard
                    ForEach(data.instances) { inst in
                        let n = data.reports.filter { $0.instanceID == inst.id && $0.scheduled }.count
                        OsqueryInstanceCard(instance: inst, reportCount: n, mode: store.mode)
                    }
                } else {
                    FilterBar(
                        text: "Showing \(scheduled.count) of \(allScheduled.count) scheduled reports matching “\(sq)”",
                        onClear: { store.searchText = "" }
                    )
                }

                if grouped.isEmpty {
                    EmptyStateView(
                        symbol: "magnifyingglass",
                        title: "No reports match “\(sq)”",
                        message: "Try a report title, table name, or SQL keyword.",
                        actionTitle: "Clear Search"
                    ) {
                        store.searchText = ""
                    }
                } else {
                    ForEach(grouped, id: \.theme) { group in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(alignment: .firstTextBaseline, spacing: 10) {
                                Text(group.label)
                                    .font(.headline)
                                if !group.blurb.isEmpty {
                                    Text(group.blurb)
                                        .font(.callout)
                                        .foregroundColor(.secondary)
                                }
                                Spacer()
                                Text("\(group.reports.count) \(group.reports.count == 1 ? "report" : "reports") · \(group.runsPerDay) \(group.runsPerDay == 1 ? "run" : "runs") a day")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            .padding(.horizontal, 4)

                            Card(padding: 0) {
                                VStack(spacing: 0) {
                                    ForEach(Array(group.reports.enumerated()), id: \.element.id) { idx, r in
                                        if idx > 0 { Divider() }
                                        SimpleReportRow(report: r, store: store)
                                    }
                                }
                            }
                        }
                    }
                }

                let footerText = (oldCount > 0
                    ? "\(oldCount) older \(oldCount == 1 ? "report" : "reports") left results on this Mac but no longer run. Switch to Detailed to see them. "
                    : "") + "Not shown: live queries and policy checks that an admin runs on demand unless osquery logs them."
                Text(footerText)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.top, 4)
            }
            .padding(24)
            .frame(maxWidth: 1000, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
    }

    private var simpleHeroCard: some View {
        let s = data.summary
        let od = data.instances.flatMap(\.onDemand)
        let liveQueries = od.filter { $0.kind == "Live query run by an admin" }.count
        let segments: [(label: String, count: Int, color: Color)] = [
            ("low: device facts", s.lowCount, Fleet.levelLow),
            ("medium: apps, add-ons, patterns", s.mediumCount, Fleet.levelMedium),
            ("high: activity over time", s.highCount, Fleet.levelHigh),
        ]

        return Card {
            HStack(alignment: .top, spacing: 28) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("This Mac runs \(s.reportsScheduled) \(s.reportsScheduled == 1 ? "report" : "reports"), about \(s.runsPerDay.formatted()) times a day.")
                        .font(.title2.bold())

                    Chart(segments, id: \.label) { seg in
                        BarMark(
                            x: .value("Reports", seg.count),
                            y: .value("All", "Sensitivity")
                        )
                        .foregroundStyle(seg.color)
                    }
                    .chartXAxis(.hidden)
                    .chartYAxis(.hidden)
                    .frame(height: 12)
                    .clipShape(RoundedRectangle(cornerRadius: 6))

                    FlowLayout(spacing: 12) {
                        ForEach(segments, id: \.label) { seg in
                            HStack(spacing: 5) {
                                Circle().fill(seg.color).frame(width: 8, height: 8)
                                (Text("\(seg.count) ").bold() + Text(seg.label).foregroundColor(.secondary))
                                    .font(.caption)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(spacing: 0) {
                    FactRow(label: "On-demand queries in logs", value: "\(od.count)", showDivider: true)
                    FactRow(label: "Live queries run by an admin", value: "\(liveQueries)", showDivider: true)
                    FactRow(label: "Explanations", value: "Written on this Mac, no AI", showDivider: true)
                    FactRow(label: "Data refreshed", value: relativeTime(s.collectedAt), showDivider: false)
                }
                .frame(width: 300)
            }
        }
    }

    private var detailedReportsView: some View {
        let grouped = reportsByTheme(filteredReports)
        let selected = data.reports.first(where: { $0.id == store.selectedReportID })

        return HSplitView {
            List(selection: $store.selectedReportID) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Overview").font(.headline)
                    Text("All reports by theme")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .padding(.vertical, 2)
                .tag(String?.none)

                ForEach(grouped, id: \.theme) { group in
                    Section(group.label) {
                        ForEach(group.reports) { r in
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                SensitivityDot(level: r.explanation.level)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(r.title)
                                        .font(.callout)
                                        .lineLimit(1)
                                    Text("\(r.scheduled ? r.interval : "no longer runs") · \(r.rowCount) rows · \(relativeTime(r.lastResultAt))")
                                        .font(.caption2)
                                        .foregroundColor(.secondary)
                                }
                            }
                            .opacity(r.scheduled ? 1.0 : 0.6)
                            .tag(Optional(r.id))
                        }
                    }
                }
            }
            .listStyle(.inset)
            .frame(minWidth: 250, idealWidth: 280, maxWidth: 340)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let selected {
                        ReportDetailCards(report: selected, aiAvailable: data.aiAvailable, store: store)
                    } else {
                        ReportsOverviewCards(data: data)
                    }
                }
                .padding(22)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(minWidth: 480, maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private struct ThemeGroup {
        let theme: String
        let label: String
        let blurb: String
        let runsPerDay: Int
        let reports: [ReportItem]
    }

    private func reportsByTheme(_ list: [ReportItem]) -> [ThemeGroup] {
        let order = data.summary.themes.map(\.theme)
        let byTheme = Dictionary(grouping: list, by: { $0.explanation.theme })
        return byTheme.keys.sorted {
            (order.firstIndex(of: $0) ?? 99) < (order.firstIndex(of: $1) ?? 99)
        }.compactMap { key in
            guard let rs = byTheme[key], let first = rs.first else { return nil }
            let meta = data.summary.themes.first(where: { $0.theme == key })
            return ThemeGroup(
                theme: key,
                label: meta?.label ?? first.explanation.themeLabel,
                blurb: meta?.blurb ?? "",
                runsPerDay: meta?.runsPerDay ?? 0,
                reports: rs
            )
        }
    }
}

private struct SimpleReportRow: View {
    let report: ReportItem
    @ObservedObject var store: HubStore

    private var isOpen: Bool { store.expandedSimpleReportID == report.id }

    var body: some View {
        let e = report.explanation
        VStack(alignment: .leading, spacing: 0) {
            Button {
                store.expandedSimpleReportID = isOpen ? nil : report.id
            } label: {
                HStack(alignment: .top, spacing: 10) {
                    SensitivityDot(level: e.level)
                        .padding(.top, 5)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(report.title)
                            .font(.body.weight(.semibold))
                            .foregroundColor(.primary)
                        Text(e.sentence)
                            .font(.callout)
                            .foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 12)
                    Text(report.interval)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isOpen {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .top, spacing: 24) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Why your organisation runs it")
                                .font(.caption.weight(.semibold))
                            ForEach(e.purpose, id: \.self) { BulletRow(text: $0) }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        VStack(alignment: .leading, spacing: 4) {
                            Text("What it cannot see")
                                .font(.caption.weight(.semibold))
                            ForEach(e.cannotSee, id: \.self) { BulletRow(text: $0) }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    HStack(spacing: 10) {
                        CapabilityTag(label: e.level.label, level: e.level)
                        Text("\(e.found) Last result \(relativeTime(report.lastResultAt)).")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        Spacer()
                        Button("Show the evidence") {
                            store.selectedReportID = report.id
                            store.mode = .detailed
                        }
                        .buttonStyle(.link)
                    }
                }
                .padding(.leading, 36)
                .padding(.trailing, 18)
                .padding(.bottom, 14)
            }
        }
    }
}

private struct OsqueryInstanceCard: View {
    let instance: OsqueryInstanceInfo
    let reportCount: Int
    let mode: ViewMode

    var body: some View {
        let od = instance.onDemand
        let shown = mode == .simple ? Array(od.prefix(8)) : Array(od.prefix(200))

        Card {
            VStack(alignment: .leading, spacing: 10) {
                Text("osquery: \(instance.name)")
                    .font(.headline)

                FlowLayout(spacing: 6) {
                    ChipView(text: "\(reportCount) scheduled \(reportCount == 1 ? "query" : "queries")")
                    ChipView(text: "Config: \(instance.config)")
                    ChipView(text: "Results sent with: \(instance.loggerPlugin)")
                    ChipView(text: instance.resultsOnDisk ? "Keeps a copy of results on this Mac" : "Keeps no results on this Mac")
                    if !instance.scheduleReadable {
                        ChipView(text: "Schedule could not be read")
                    }
                }

                if !instance.note.isEmpty {
                    Text(instance.note)
                        .font(.callout)
                        .foregroundColor(.secondary)
                }

                Text("On-demand queries")
                    .font(.subheadline.weight(.semibold))
                    .padding(.top, 2)
                Text((instance.onDemandEnabled
                      ? "Checks for new requests every \(instance.onDemandInterval) seconds. "
                      : "On-demand queries are off for this osquery. ")
                     + (instance.onDemandLogging
                        ? "Logs every on-demand query by name."
                        : "Only logs queries that fail, unless distributed_loginfo is enabled."))
                    .font(.callout)
                    .foregroundColor(.secondary)

                if shown.isEmpty {
                    Text("None found in osquery's logs.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                } else {
                    let cols = ["kind", "query", "last seen", "times seen", "failed"]
                    let rows = shown.enumerated().map { idx, q in
                        TableRow(id: idx, values: [
                            "kind": q.kind,
                            "query": q.label,
                            "last seen": relativeTime(q.lastSeen),
                            "times seen": "\(q.seen)",
                            "failed": q.errors > 0 ? "\(q.errors)" : "",
                        ])
                    }
                    ResultsTableView(columns: cols, rows: rows, limit: 200)
                }
            }
        }
    }
}

private struct ReportsOverviewCards: View {
    let data: HubData

    var body: some View {
        let s = data.summary
        Card {
            VStack(alignment: .leading, spacing: 10) {
                Text("All reports by theme")
                    .font(.headline)
                Text("Source: \(s.source == "live" ? "osquery's logs" : "the app's copy of osquery's logs"), refreshed \(relativeTime(s.collectedAt)). Guide: \(s.knowledge).")
                    .font(.callout)
                    .foregroundColor(.secondary)

                VStack(spacing: 0) {
                    HStack {
                        Text("Theme").font(.caption.weight(.semibold)).foregroundColor(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                        Text("Reports").font(.caption.weight(.semibold)).foregroundColor(.secondary).frame(width: 70, alignment: .trailing)
                        Text("Runs/day").font(.caption.weight(.semibold)).foregroundColor(.secondary).frame(width: 80, alignment: .trailing)
                        Text("Highest").font(.caption.weight(.semibold)).foregroundColor(.secondary).frame(width: 90, alignment: .trailing)
                    }
                    .padding(.vertical, 6)
                    Divider()
                    ForEach(s.themes) { t in
                        HStack(alignment: .center) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(t.label).font(.body.weight(.medium))
                                Text(t.blurb).font(.caption).foregroundColor(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            Text("\(t.reports)").monospacedDigit().frame(width: 70, alignment: .trailing)
                            Text("\(t.runsPerDay)").monospacedDigit().frame(width: 80, alignment: .trailing)
                            HStack {
                                Spacer()
                                CapabilityTag(label: t.level.label, level: t.level)
                            }
                            .frame(width: 90)
                        }
                        .padding(.vertical, 8)
                        Divider()
                    }
                }
            }
        }

        Card {
            VStack(alignment: .leading, spacing: 8) {
                Text("For scripts and AI agents")
                    .font(.headline)
                Text("The same data is available from the thub command, with --json for machine-readable output.")
                    .font(.callout)
                    .foregroundColor(.secondary)
                let cmds = "thub summary --json\nthub reports --json\nthub report \"listening ports\" --json\nthub coverage"
                Text(cmds)
                    .font(.caption.monospaced())
                    .textSelection(.enabled)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                Button("Copy commands") { copyToPasteboard(cmds) }
                    .controlSize(.small)
            }
        }
    }
}

private struct ReportDetailCards: View {
    let report: ReportItem
    let aiAvailable: Bool
    @ObservedObject var store: HubStore

    var body: some View {
        let e = report.explanation
        let aiState = store.aiStates[report.id] ?? .idle

        Card {
            VStack(alignment: .leading, spacing: 10) {
                Text("\(report.scope) · \(e.themeLabel)")
                    .font(.caption)
                    .foregroundColor(.secondary)

                HStack(alignment: .firstTextBaseline) {
                    Text(report.title)
                        .font(.title2.bold())
                        .textSelection(.enabled)
                    Spacer()
                    CapabilityTag(label: "\(e.level.label) personal data", level: e.level)
                }

                FlowLayout(spacing: 6) {
                    ChipView(text: report.scheduled ? "Runs \(report.interval)" : "No longer runs")
                    if let execs = report.executions {
                        ChipView(text: "\(execs) runs since osquery started")
                    }
                    ChipView(text: "\(report.loggedRuns) results on disk")
                    ChipView(text: "Last result \(relativeTime(report.lastResultAt))")
                    if let ms = report.wallTimeMs, let execs = report.executions, execs > 0 {
                        ChipView(text: "\(Int((Double(ms) / Double(execs)).rounded())) ms per run")
                    }
                    if report.denylisted {
                        ChipView(text: "Stopped by osquery watchdog")
                    }
                }

                if report.history.count >= 2 {
                    VStack(alignment: .leading, spacing: 4) {
                        Chart(report.history) { pt in
                            BarMark(
                                x: .value("Run", "#\(pt.id + 1)"),
                                y: .value("Rows", max(0, pt.count))
                            )
                            .cornerRadius(3)
                            .foregroundStyle(Color.accentColor.opacity(0.85))
                        }
                        .chartXAxis(.hidden)
                        .frame(width: min(360, max(120, CGFloat(report.history.count) * 44)), height: 48)
                        Text("Row count across \(report.history.count) logged runs")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    .padding(.top, 4)
                }
            }
        }

        Card {
            VStack(alignment: .leading, spacing: 12) {
                Text("In plain language")
                    .font(.headline)
                Text("\(e.sentence) \(e.found)")

                HStack(alignment: .top, spacing: 24) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Why your organisation runs it")
                            .font(.subheadline.weight(.semibold))
                        if e.purpose.isEmpty {
                            Text("Not in the guide.").font(.callout).foregroundColor(.secondary)
                        } else {
                            ForEach(e.purpose, id: \.self) { BulletRow(text: $0) }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    VStack(alignment: .leading, spacing: 4) {
                        Text("What it cannot see")
                            .font(.subheadline.weight(.semibold))
                        if e.cannotSee.isEmpty {
                            Text("Not in the guide.").font(.callout).foregroundColor(.secondary)
                        } else {
                            ForEach(e.cannotSee, id: \.self) { BulletRow(text: $0) }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                if !e.dataNotes.isEmpty {
                    Text("Includes \(e.dataNotes.joined(separator: "; ")).")
                        .font(.callout)
                        .foregroundColor(.secondary)
                }

                Text("Explained on this Mac from the table guide (tables: \(e.tables.isEmpty ? "none" : e.tables.joined(separator: ", ")))."
                     + (e.tablesNotInGuide.isEmpty ? "" : " Not in guide: \(e.tablesNotInGuide.joined(separator: ", "))."))
                    .font(.caption)
                    .foregroundColor(.secondary)

                if aiAvailable {
                    Divider()
                    switch aiState {
                    case .loaded(let text):
                        Text(text)
                            .font(.callout)
                            .textSelection(.enabled)
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
                    case .failed(let msg):
                        Text(msg).font(.callout).foregroundColor(.secondary)
                    case .idle, .loading:
                        EmptyView()
                    }
                    HStack {
                        Button {
                            store.explainWithAppleAI(report: report)
                        } label: {
                            if case .loading = aiState {
                                HStack(spacing: 6) {
                                    ProgressView().controlSize(.small)
                                    Text("Asking Apple Intelligence…")
                                }
                            } else {
                                Label("Explain with Apple Intelligence", systemImage: "sparkles")
                            }
                        }
                        .disabled(aiState == .loading)
                        Text("Runs on-device with Apple Intelligence. Nothing leaves this Mac.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
            }
        }

        Card {
            VStack(alignment: .leading, spacing: 10) {
                Text("What it found on this Mac")
                    .font(.headline)
                Text("Latest result, \(formattedDate(report.lastResultAt)). \(report.rowCount) \(report.rowCount == 1 ? "row" : "rows").")
                    .font(.callout)
                    .foregroundColor(.secondary)

                ResultsTableView(columns: report.columns, rows: report.latestRows, limit: 200)

                if !report.addedRows.isEmpty {
                    Text("\(report.addedRows.count) rows added since the run before")
                        .font(.subheadline.weight(.semibold))
                    ResultsTableView(columns: report.addedColumns, rows: report.addedRows, limit: 50)
                }
                if !report.removedRows.isEmpty {
                    Text("\(report.removedRows.count) rows removed since the run before")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.secondary)
                    ResultsTableView(columns: report.removedColumns, rows: report.removedRows, limit: 50)
                }
            }
        }

        Card {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("The question it asks")
                        .font(.headline)
                    Spacer()
                    if !report.query.isEmpty {
                        Button("Copy SQL") { copyToPasteboard(report.query) }
                            .controlSize(.small)
                    }
                }
                Text(report.query.isEmpty ? "Not in the live schedule. This report used to run and left results on disk." : report.query)
                    .font(.caption.monospaced())
                    .textSelection(.enabled)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))

                DisclosureGroup("Exact result osquery sent") {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Spacer()
                            Button("Copy JSON") { copyToPasteboard(prettyJSON(report.payload)) }
                                .controlSize(.small)
                        }
                        ScrollView {
                            Text(prettyJSON(report.payload))
                                .font(.caption.monospaced())
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(10)
                        }
                        .frame(maxHeight: 260)
                        .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                    }
                    .padding(.top, 6)
                }
                .font(.callout)
            }
        }
    }
}

private struct ResultsTableView: View {
    let columns: [String]
    let rows: [TableRow]
    let limit: Int

    var body: some View {
        if rows.isEmpty {
            Text("No rows. The report ran and found nothing to send.")
                .font(.callout)
                .foregroundColor(.secondary)
        } else {
            let shown = Array(rows.prefix(limit))
            ScrollView([.horizontal, .vertical]) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 16) {
                        ForEach(columns, id: \.self) { col in
                            Text(col)
                                .font(.caption.weight(.semibold))
                                .foregroundColor(.secondary)
                                .frame(minWidth: 110, maxWidth: 260, alignment: .leading)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    Divider()
                    ForEach(shown) { row in
                        HStack(alignment: .top, spacing: 16) {
                            ForEach(columns, id: \.self) { col in
                                Text(row.values[col] ?? "")
                                    .font(.caption.monospaced())
                                    .textSelection(.enabled)
                                    .frame(minWidth: 110, maxWidth: 260, alignment: .leading)
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        Divider()
                    }
                }
            }
            .frame(maxHeight: 300)
            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.primary.opacity(0.08), lineWidth: 1))

            if rows.count > limit {
                Text("Showing \(limit) of \(rows.count) rows.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
    }
}

// MARK: - Shared Primitives

private struct Card<Content: View>: View {
    var padding: CGFloat = 18
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(padding)
            .background(Fleet.cardBackground, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(Fleet.cardBorder, lineWidth: 1)
            )
    }
}

private struct BulletRow: View {
    let text: String
    var monospaced = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Text("•")
                .foregroundColor(.secondary)
            Text(text)
                .font(monospaced ? .caption.monospaced() : .callout)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
    }
}

private struct FactRow: View {
    let label: String
    let value: String
    let showDivider: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(label)
                    .font(.callout)
                    .foregroundColor(.secondary)
                Spacer(minLength: 12)
                Text(value)
                    .font(.callout.weight(.semibold))
                    .monospacedDigit()
            }
            .padding(.vertical, 6)
            if showDivider { Divider() }
        }
    }
}

private struct FilterBar: View {
    let text: String
    let onClear: () -> Void

    var body: some View {
        Card(padding: 12) {
            HStack {
                Text(text).font(.callout)
                Spacer()
                Button("Clear search", action: onClear)
                    .buttonStyle(.link)
            }
        }
    }
}

private struct SensitivityDot: View {
    let level: SensitivityLevel
    var body: some View {
        Circle()
            .fill(level.color)
            .frame(width: 8, height: 8)
            .help("\(level.label) personal data level")
    }
}

private struct CapabilityTag: View {
    let label: String
    let level: SensitivityLevel

    var body: some View {
        Text(label)
            .font(.caption.weight(.medium))
            .lineLimit(1)
            .padding(.horizontal, 9)
            .padding(.vertical, 3)
            .background(level.color.opacity(0.13), in: Capsule())
            .foregroundColor(level.color)
    }
}

private struct ChipView: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.caption)
            .lineLimit(1)
            .padding(.horizontal, 9)
            .padding(.vertical, 3)
            .background(Color.primary.opacity(0.06), in: Capsule())
            .foregroundColor(.secondary)
    }
}

private struct EmptyStateView: View {
    let symbol: String
    let title: String
    let message: String
    let actionTitle: String?
    let action: (() -> Void)?

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 34))
                .foregroundColor(.secondary)
            Text(title)
                .font(.title3.weight(.semibold))
            Text(message)
                .font(.callout)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 460)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(.borderedProminent)
                    .padding(.top, 4)
            }
        }
        .padding(28)
        .frame(maxWidth: .infinity)
    }
}

/// Wrapping horizontal layout for tags and metadata chips (macOS 13+).
private struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var lineHeight: CGFloat = 0
        for sub in subviews {
            let size = sub.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > maxWidth {
                x = 0
                y += lineHeight + spacing
                lineHeight = 0
            }
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
        return CGSize(width: maxWidth.isFinite ? maxWidth : x, height: y + lineHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var lineHeight: CGFloat = 0
        for sub in subviews {
            let size = sub.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX {
                x = bounds.minX
                y += lineHeight + spacing
                lineHeight = 0
            }
            sub.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
    }
}

private func copyToPasteboard(_ text: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
}

private func localPaths(for tool: AgentTool) -> [String] {
    let fm = FileManager.default
    var candidates = tool.components.filter { $0.hasPrefix("/") }
    for ev in tool.evidence {
        for token in ev.split(separator: " ") where token.hasPrefix("/") {
            candidates.append(String(token))
        }
    }
    var seen = Set<String>()
    return candidates.filter { path in
        guard seen.insert(path).inserted else { return false }
        return fm.fileExists(atPath: path)
    }
}

private func appBundlePath(for tool: AgentTool) -> String? {
    for p in localPaths(for: tool) {
        if let range = p.range(of: ".app") {
            let bundle = String(p[..<range.upperBound])
            if FileManager.default.fileExists(atPath: bundle) { return bundle }
        }
    }
    return nil
}

private struct ToolIconView: View {
    let tool: AgentTool
    let size: CGFloat

    var body: some View {
        if let bundle = appBundlePath(for: tool) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: bundle))
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: size, height: size)
        } else {
            Image(systemName: tool.symbolName)
                .font(.system(size: size * 0.62))
                .foregroundColor(.accentColor)
                .frame(width: size, height: size)
                .background(Color.accentColor.opacity(0.11), in: RoundedRectangle(cornerRadius: max(5, size * 0.22), style: .continuous))
        }
    }
}
