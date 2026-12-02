// Native macOS interface built with SwiftUI, AppKit, and Swift Charts.
// Compatible with macOS 13.0 (Ventura) and later.
import AppKit
import Charts
import SwiftUI

private let isScreenshotCapture = ProcessInfo.processInfo.environment["THUB_SCREENSHOT_DIR"] != nil

struct ContentView: View {
    @ObservedObject var store: HubStore

    var body: some View {
        NavigationSplitView {
            SidebarView(store: store)
                .navigationSplitViewColumnWidth(min: 210, ideal: 240, max: 300)
        } detail: {
            VStack(spacing: 0) {
                if !store.bannerDismissed && (store.collectorStatus == .prompting || store.collectorStatus == .cancelled || store.collectorStatus == .error) {
                    CollectorBannerView(store: store)
                }
                DetailRouterView(store: store)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .navigationSplitViewStyle(.balanced)
        .navigationTitle(navigationTitle)
        .navigationSubtitle(navigationSubtitle)
        .searchable(text: $store.searchText, placement: .toolbar, prompt: searchPrompt)
        .toolbar {
            ToolbarItemGroup(placement: .automatic) {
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
                        ProgressView()
                            .controlSize(.small)
                            .help("Refreshing…")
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
                } label: {
                    Label("Export", systemImage: "square.and.arrow.up")
                }
                .disabled(store.data == nil)
                .help("Export or copy report")
            }
        }
    }

    private var navigationTitle: String {
        switch store.selection {
        case .overview: return "Transparency Hub"
        case .tools: return "All Tools"
        case .systemSecurity: return "System Security"
        case .tool(let id):
            return store.data?.agents.agents.first(where: { $0.id == id })?.name ?? "Tool"
        case .osqueryReports: return "osquery Reports"
        case .osqueryInstances: return "osquery Instances"
        }
    }

    private var navigationSubtitle: String {
        guard let data = store.data else { return "Reading what this Mac records…" }
        switch store.selection {
        case .overview, .tools:
            return "\(data.agents.monitoringCount) monitoring or management tools"
        case .systemSecurity:
            return "\(data.profiles.count) configuration \(data.profiles.count == 1 ? "profile" : "profiles") installed"
        case .tool(let id):
            return data.agents.agents.first(where: { $0.id == id })?.categoryLabel ?? ""
        case .osqueryReports:
            return "\(data.summary.reportsScheduled) scheduled · refreshed \(relativeTime(data.summary.collectedAt))"
        case .osqueryInstances:
            return "\(data.instances.count) running \(data.instances.count == 1 ? "instance" : "instances")"
        }
    }

    private var searchPrompt: String {
        switch store.selection {
        case .overview, .tools, .tool: return "Search tools or evidence"
        case .systemSecurity: return "Search configuration profiles"
        case .osqueryReports: return "Search reports or SQL"
        case .osqueryInstances: return "Search instances or on-demand queries"
        }
    }
}

// MARK: - Sidebar & Routing

private struct SidebarView: View {
    @ObservedObject var store: HubStore

    var body: some View {
        List(selection: $store.selection) {
            Section("This Mac") {
                Label("Overview", systemImage: "eye")
                    .tag(SidebarItem.overview)
                Label("All Tools", systemImage: "shield.lefthalf.filled")
                    .badge(store.data?.agents.monitoringCount ?? 0)
                    .tag(SidebarItem.tools)
                Label("System Security", systemImage: "lock.shield")
                    .badge(store.data?.profiles.count ?? 0)
                    .tag(SidebarItem.systemSecurity)
            }

            if let tools = store.data?.agents.agents.filter({ $0.category != "other" }), !tools.isEmpty {
                Section("Detected Tools") {
                    ForEach(tools) { tool in
                        HStack(spacing: 8) {
                            Image(systemName: tool.symbolName)
                                .foregroundColor(.accentColor)
                                .frame(width: 18)
                            Text(tool.name)
                                .lineLimit(1)
                            Spacer()
                            SensitivityDot(level: tool.highestLevel)
                        }
                        .tag(SidebarItem.tool(tool.id))
                    }
                }
            }

            if let data = store.data, (!data.instances.isEmpty || !data.reports.isEmpty) {
                let onDemandTotal = data.instances.reduce(0) { $0 + $1.onDemand.count }
                Section("osquery") {
                    Label("Scheduled Reports", systemImage: "doc.text.magnifyingglass")
                        .badge(data.summary.reportsScheduled)
                        .tag(SidebarItem.osqueryReports)
                    Label("Instances & On-Demand", systemImage: "bolt.horizontal.circle")
                        .badge(onDemandTotal)
                        .tag(SidebarItem.osqueryInstances)
                }
            }
        }
        .modifier(SidebarListStyleModifier())
    }
}

private struct SidebarListStyleModifier: ViewModifier {
    func body(content: Content) -> some View {
        if isScreenshotCapture {
            content.listStyle(.inset)
        } else {
            content.listStyle(.sidebar)
        }
    }
}

private struct DetailRouterView: View {
    @ObservedObject var store: HubStore

    var body: some View {
        if let data = store.data {
            switch store.selection {
            case .overview:
                OverviewView(data: data, store: store)
            case .tools:
                ToolsListView(data: data, store: store)
            case .systemSecurity:
                SystemSecurityView(data: data, store: store)
            case .tool(let id):
                if let tool = data.agents.agents.first(where: { $0.id == id }) {
                    ToolDetailView(tool: tool, mode: store.mode, store: store)
                } else {
                    OverviewView(data: data, store: store)
                }
            case .osqueryReports:
                OsqueryReportsView(data: data, store: store)
            case .osqueryInstances:
                OsqueryInstancesView(data: data, store: store)
            }
        } else {
            VStack(spacing: 12) {
                ProgressView()
                    .controlSize(.large)
                Text("Reading what this Mac records…")
                    .foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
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
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundColor(.orange)
                Text(store.collectorStatus == .cancelled
                     ? "Administrator access was not granted. System evidence and profiles are still shown; only root-protected osquery schedules and logs remain locked."
                     : "Could not read root-protected osquery files (\(store.collectorMessage)).")
                    .font(.callout)
                    .lineLimit(2)
            }
            Spacer()
            if store.collectorStatus != .prompting {
                Button("Try Again") { store.unlockOsqueryAsAdmin() }
                    .controlSize(.small)
                Button {
                    store.bannerDismissed = true
                } label: {
                    Image(systemName: "xmark")
                }
                .buttonStyle(.borderless)
                .help("Dismiss")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color(nsColor: .controlBackgroundColor))
        .overlay(Divider(), alignment: .bottom)
    }
}

// MARK: - Overview

private struct OverviewView: View {
    let data: HubData
    @ObservedObject var store: HubStore

    private var sq: String { store.searchText.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var monitoringTools: [AgentTool] {
        data.agents.agents.filter { $0.category != "other" && $0.matches(sq) }
    }
    private var otherTools: [AgentTool] {
        data.agents.agents.filter { $0.category == "other" && $0.matches(sq) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if sq.isEmpty {
                    heroCard
                    if !data.agents.overlap.isEmpty || !data.agents.sameCategory.isEmpty {
                        overlapCard
                    }
                } else {
                    filterSummaryBar
                }

                if !monitoringTools.isEmpty {
                    matrixCard
                    toolsSection
                } else if otherTools.isEmpty {
                    EmptyStateView(
                        symbol: "magnifyingglass",
                        title: "No tools match “\(sq)”",
                        message: "Try a vendor name, capability, or Team ID.",
                        actionTitle: "Clear Search"
                    ) {
                        store.searchText = ""
                    }
                    .padding(.vertical, 40)
                }

                if !otherTools.isEmpty {
                    GroupBox {
                        DisclosureGroup(isExpanded: Binding(get: { !sq.isEmpty || store.showOtherSoftware }, set: { store.showOtherSoftware = $0 })) {
                            Text(otherTools.map(\.name).joined(separator: ", "))
                                .font(.callout)
                                .foregroundColor(.secondary)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.top, 6)
                        } label: {
                            Text("Other background software: \(otherTools.count) items with no monitoring permissions found")
                                .font(.headline)
                        }
                    }
                }
            }
            .padding(24)
            .frame(maxWidth: 1080, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
    }

    private var heroCard: some View {
        let all = data.agents.agents.filter { $0.category != "other" }
        let esCount = all.filter { $0.capabilities.contains { $0.id == "endpoint_security" } }.count
        let fdaCount = all.filter { $0.capabilities.contains { $0.id == "full_disk_access" } }.count
        let netCount = all.filter { $0.capabilities.contains { $0.id == "network" } }.count
        let uiCount = all.filter { $0.capabilities.contains { $0.id == "input_monitoring" || $0.id == "screen_recording" } }.count

        return VStack(alignment: .leading, spacing: 14) {
            Text("\(data.agents.monitoringCount) \(data.agents.monitoringCount == 1 ? "tool" : "tools") can monitor or manage this Mac.")
                .font(.title2.bold())
            Text("Found from what macOS itself records: Endpoint Security and network extensions, privacy permissions granted by configuration profiles, background services, device management enrolment, and osquery. Names come from code signatures, not vendor claims.")
                .foregroundColor(.secondary)

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 190), spacing: 12)], spacing: 12) {
                MetricTile(title: "Watch program starts", count: esCount, symbol: "terminal", color: esCount > 0 ? .red : .secondary)
                MetricTile(title: "Read protected files", count: fdaCount, symbol: "folder.badge.person.crop", color: fdaCount > 0 ? .red : .secondary)
                MetricTile(title: "See network traffic", count: netCount, symbol: "network", color: netCount > 0 ? .red : .secondary)
                MetricTile(title: "Keyboard or screen", count: uiCount, symbol: "rectangle.dashed.badge.record", color: uiCount > 0 ? .red : .secondary)
            }
        }
        .padding(18)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.primary.opacity(0.08), lineWidth: 1))
    }

    private var overlapCard: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 6) {
                Label("More than one tool does the same thing", systemImage: "exclamationmark.triangle.fill")
                    .font(.headline)
                    .foregroundColor(.orange)

                ForEach(data.agents.overlap) { o in
                    let phrase = o.plain.prefix(1).lowercased() + o.plain.dropFirst()
                    Text("• \(o.tools.count) tools \(phrase): \(o.tools.joined(separator: ", "))")
                        .font(.callout)
                }
                ForEach(data.agents.sameCategory) { c in
                    Text("• \(c.tools.count) tools in \(c.label.lowercased()): \(c.tools.joined(separator: ", "))")
                        .font(.callout)
                }

                Text("Overlap is common in large organisations. Each tool adds data collection, so it helps to know which one needs which access.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .padding(.top, 2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var filterSummaryBar: some View {
        HStack {
            Text("Showing \(monitoringTools.count) monitoring \(monitoringTools.count == 1 ? "tool" : "tools") matching “\(sq)”")
                .font(.callout)
            Spacer()
            Button("Clear Search") { store.searchText = "" }
                .buttonStyle(.link)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
    }

    private var matrixCard: some View {
        let capIds = data.agents.capabilityOrder.filter { cap in
            cap != "other_permission" && monitoringTools.contains { $0.capabilities.contains { $0.id == cap } }
        }
        let multi = Set(data.agents.overlap.map(\.capability))

        return GroupBox("What each tool can do") {
            VStack(alignment: .leading, spacing: 10) {
                Text("Each mark is backed by evidence on this Mac. Highlighted rows are covered by more than one tool.")
                    .font(.caption)
                    .foregroundColor(.secondary)

                ScrollView(.horizontal, showsIndicators: true) {
                    Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 8) {
                        GridRow {
                            Text("")
                            ForEach(monitoringTools) { t in
                                Text(t.name)
                                    .font(.caption.weight(.semibold))
                                    .lineLimit(2)
                                    .multilineTextAlignment(.center)
                                    .frame(minWidth: 74)
                            }
                        }
                        Divider()
                        ForEach(capIds, id: \.self) { capID in
                            if let def = data.agents.capabilities[capID] {
                                GridRow {
                                    HStack(spacing: 8) {
                                        SensitivityDot(level: def.level)
                                        Text(def.plain)
                                            .font(.callout)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                    .frame(minWidth: 220, maxWidth: 300, alignment: .leading)

                                    ForEach(monitoringTools) { t in
                                        if let match = t.capabilities.first(where: { $0.id == capID }) {
                                            Image(systemName: "checkmark.circle.fill")
                                                .foregroundColor(def.level.color)
                                                .help(match.evidence.joined(separator: "\n"))
                                                .frame(maxWidth: .infinity)
                                        } else {
                                            Text("")
                                                .frame(maxWidth: .infinity)
                                        }
                                    }
                                }
                                .padding(.vertical, 4)
                                .padding(.horizontal, 6)
                                .background(
                                    multi.contains(capID)
                                        ? Color.orange.opacity(0.10)
                                        : Color.clear,
                                    in: RoundedRectangle(cornerRadius: 6)
                                )
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var toolsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Tools on this Mac")
                .font(.headline)
            ForEach(monitoringTools) { tool in
                Button {
                    store.selection = .tool(tool.id)
                } label: {
                    ToolSummaryCard(tool: tool, mode: store.mode)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

private struct MetricTile: View {
    let title: String
    let count: Int
    let symbol: String
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: symbol)
                    .foregroundColor(color)
                Spacer()
                Text("\(count)")
                    .font(.title2.bold().monospacedDigit())
            }
            Text(title)
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .padding(12)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Color.primary.opacity(0.06), lineWidth: 1))
    }
}

private struct ToolSummaryCard: View {
    let tool: AgentTool
    let mode: ViewMode

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    ToolIconView(tool: tool, size: 20)
                    Text(tool.name)
                        .font(.headline)
                    ChipView(text: tool.categoryLabel)
                    Spacer()
                    Text(tool.vendor.isEmpty ? "Signer unknown" : "Signed by \(tool.vendor)\(tool.teamID.isEmpty ? "" : " · \(tool.teamID)")")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Image(systemName: "chevron.right")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                FlowCapsView(capabilities: tool.capabilities.filter { $0.id != "other_permission" })

                if !tool.documented.isEmpty {
                    Text("**Vendor documents:** \(tool.documented.joined(separator: "; ")).")
                        .font(.callout)
                        .foregroundColor(.secondary)
                } else {
                    Text("Not in the catalog. Found from its macOS permissions only.")
                        .font(.callout)
                        .foregroundColor(.secondary)
                }

                if mode == .detailed && !tool.evidence.isEmpty {
                    Divider()
                    ForEach(tool.evidence.prefix(5), id: \.self) { line in
                        Text("• \(line)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    if tool.evidence.count > 5 {
                        Text("Open tool for all \(tool.evidence.count) evidence items…")
                            .font(.caption)
                            .foregroundColor(.accentColor)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

// MARK: - Tools List & Tool Detail (Grouped System Settings style)

private struct ToolsListView: View {
    let data: HubData
    @ObservedObject var store: HubStore

    private var sq: String { store.searchText.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var monitoring: [AgentTool] { data.agents.agents.filter { $0.category != "other" && $0.matches(sq) } }
    private var other: [AgentTool] { data.agents.agents.filter { $0.category == "other" && $0.matches(sq) } }

    var body: some View {
        Form {
            Section("Monitoring & Management Tools (\(monitoring.count))") {
                if monitoring.isEmpty {
                    Text(sq.isEmpty ? "No monitoring or management tools found." : "No tools match “\(sq)”.")
                        .foregroundColor(.secondary)
                } else {
                    ForEach(monitoring) { tool in
                        Button {
                            store.selection = .tool(tool.id)
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: tool.symbolName)
                                    .font(.title3)
                                    .foregroundColor(.accentColor)
                                    .frame(width: 26)
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 6) {
                                        Text(tool.name).font(.headline)
                                        SensitivityBadge(level: tool.highestLevel)
                                    }
                                    Text(tool.categoryLabel)
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                                Spacer()
                                Text("\(tool.capabilities.count) \(tool.capabilities.count == 1 ? "capability" : "capabilities")")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                Image(systemName: "chevron.right")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if !other.isEmpty {
                Section("Other Background Software (\(other.count))") {
                    ForEach(other) { item in
                        LabeledContent(item.name) {
                            Text(item.vendor.isEmpty ? item.id : item.vendor)
                                .foregroundColor(.secondary)
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}

private struct ToolDetailView: View {
    let tool: AgentTool
    let mode: ViewMode
    @ObservedObject var store: HubStore

    private var existingPaths: [String] { localPaths(for: tool) }

    var body: some View {
        Form {
            Section {
                HStack(spacing: 14) {
                    ToolIconView(tool: tool, size: 44)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(tool.name)
                            .font(.title2.bold())
                        Text(tool.categoryLabel)
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    SensitivityBadge(level: tool.highestLevel, suffix: "highest")
                }
                .padding(.vertical, 4)

                LabeledContent("Signed by") {
                    Text(tool.vendor.isEmpty ? "Unknown signer" : tool.vendor)
                        .textSelection(.enabled)
                }
                if !tool.teamID.isEmpty {
                    LabeledContent("Team ID") {
                        Text(tool.teamID)
                            .font(.body.monospaced())
                            .textSelection(.enabled)
                    }
                }
                LabeledContent("In Catalog") {
                    Text(tool.known ? "Yes" : "No (detected from macOS permissions)")
                }

                HStack(spacing: 10) {
                    if let firstPath = existingPaths.first {
                        Button {
                            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: firstPath)])
                        } label: {
                            Label("Reveal in Finder", systemImage: "folder")
                        }
                    }
                    Button {
                        store.openSystemSettings("com.apple.preference.security?Privacy_AllFiles")
                    } label: {
                        Label("Open Privacy & Security", systemImage: "gearshape")
                    }
                }
            }

            Section("Capabilities Observed on This Mac") {
                if tool.capabilities.isEmpty {
                    Text("No monitoring capabilities observed.")
                        .foregroundColor(.secondary)
                } else {
                    ForEach(tool.capabilities) { cap in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                SensitivityBadge(level: cap.level, customText: cap.label)
                                Spacer()
                            }
                            if !cap.plain.isEmpty {
                                Text(cap.plain)
                                    .font(.callout)
                            }
                            if mode == .detailed && !cap.evidence.isEmpty {
                                ForEach(cap.evidence, id: \.self) { line in
                                    Text("• \(line)")
                                        .font(.caption.monospaced())
                                        .foregroundColor(.secondary)
                                        .textSelection(.enabled)
                                }
                            }
                        }
                        .padding(.vertical, 3)
                    }
                }
            }

            if mode == .detailed {
                let extra = tool.evidence.filter { ev in !tool.capabilities.contains { $0.evidence.contains(ev) } }
                if !extra.isEmpty {
                    Section("Additional Evidence") {
                        ForEach(extra, id: \.self) { line in
                            Text(line)
                                .font(.caption.monospaced())
                                .foregroundColor(.secondary)
                                .textSelection(.enabled)
                        }
                    }
                }
            }

            Section("Vendor Documentation") {
                if !tool.documented.isEmpty {
                    ForEach(tool.documented, id: \.self) { item in
                        Label(item, systemImage: "doc.text")
                    }
                } else {
                    Text("No catalog entry. Everything above comes strictly from macOS evidence.")
                        .foregroundColor(.secondary)
                }
                if !tool.useCases.isEmpty {
                    LabeledContent("Typical uses") {
                        Text(tool.useCases.joined(separator: ", "))
                            .multilineTextAlignment(.trailing)
                    }
                }
                if !tool.osqueryNote.isEmpty {
                    Text(tool.osqueryNote)
                        .font(.callout)
                        .foregroundColor(.secondary)
                }
                if mode == .detailed && !tool.sources.isEmpty {
                    ForEach(tool.sources, id: \.self) { src in
                        if let url = URL(string: src), src.hasPrefix("http") {
                            Link(src, destination: url)
                        } else {
                            Text(src).foregroundColor(.secondary)
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - System Security & Profiles

private struct SystemSecurityView: View {
    let data: HubData
    @ObservedObject var store: HubStore

    private var sq: String { store.searchText.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var filteredProfiles: [ProfileItem] { data.profiles.filter { $0.matches(sq) } }

    var body: some View {
        let sec = data.security
        Form {
            Section("Security Baseline") {
                SecurityRow(title: "FileVault Disk Encryption", check: sec.fileVault)
                SecurityRow(title: "System Integrity Protection", check: sec.sip)
                SecurityRow(title: "Gatekeeper", check: sec.gatekeeper)
                SecurityRow(title: "Application Firewall", check: sec.firewall)
                LabeledContent("MDM Enrolment") {
                    if sec.mdmEnrolled {
                        HStack(spacing: 6) {
                            Image(systemName: "checkmark.shield.fill").foregroundColor(.green)
                            Text([
                                sec.mdmServer.isEmpty ? "Enrolled" : sec.mdmServer,
                                sec.depEnrolled ? "Apple Business Manager" : nil,
                                sec.userApproved ? "User Approved" : nil,
                            ].compactMap { $0 }.joined(separator: " · "))
                            .foregroundColor(.secondary)
                        }
                    } else {
                        Text("Not enrolled").foregroundColor(.secondary)
                    }
                }
            }

            Section("Verify in System Settings") {
                HStack(spacing: 10) {
                    Button {
                        store.openSystemSettings("com.apple.preference.security?Privacy_AllFiles")
                    } label: {
                        Label("Privacy & Security", systemImage: "hand.raised")
                    }
                    Button {
                        store.openSystemSettings("com.apple.LoginItems-Settings.extension")
                    } label: {
                        Label("Login Items & Extensions", systemImage: "puzzlepiece.extension")
                    }
                    Button {
                        store.openSystemSettings("com.apple.Profiles-Settings.extension")
                    } label: {
                        Label("Device Management", systemImage: "doc.badge.gearshape")
                    }
                }
            }

            Section("Installed Configuration Profiles (\(filteredProfiles.count))") {
                if filteredProfiles.isEmpty {
                    Text(sq.isEmpty ? "No configuration profiles found." : "No profiles match “\(sq)”.")
                        .foregroundColor(.secondary)
                } else {
                    ForEach(filteredProfiles) { prof in
                        VStack(alignment: .leading, spacing: 5) {
                            HStack {
                                Text(prof.name).font(.headline)
                                Spacer()
                                Text("\(prof.payloadTypes.count) \(prof.payloadTypes.count == 1 ? "payload" : "payloads")")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            Text(prof.identifier + (prof.organisation.isEmpty ? "" : " · \(prof.organisation)"))
                                .font(.caption.monospaced())
                                .foregroundColor(.secondary)
                                .textSelection(.enabled)
                            HStack(spacing: 6) {
                                if prof.tccCount > 0 {
                                    ChipView(text: "Privacy (TCC): \(prof.tccCount)")
                                }
                                if prof.hasMDM {
                                    ChipView(text: "MDM")
                                }
                                if prof.hasSystemExtension {
                                    ChipView(text: "System Extensions")
                                }
                                if prof.hasWebFilter {
                                    ChipView(text: "Web Filter")
                                }
                            }
                        }
                        .padding(.vertical, 3)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}

private struct SecurityRow: View {
    let title: String
    let check: SecurityCheck

    var body: some View {
        LabeledContent(title) {
            HStack(spacing: 6) {
                Image(systemName: check.enabled ? "checkmark.shield.fill" : "exclamationmark.shield.fill")
                    .foregroundColor(check.enabled ? .green : .orange)
                Text(check.detail.isEmpty ? (check.enabled ? "Enabled" : "Not enabled") : check.detail)
                    .foregroundColor(.secondary)
            }
        }
    }
}

// MARK: - osquery Reports

private struct OsqueryReportsView: View {
    let data: HubData
    @ObservedObject var store: HubStore

    private var sq: String { store.searchText.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var filteredReports: [ReportItem] { data.reports.filter { $0.matches(sq) } }

    var body: some View {
        if data.reports.isEmpty && store.needsAdminForOsquery {
            EmptyStateView(
                symbol: "lock.shield",
                title: "osquery schedules and logs are protected",
                message: "osquery is running on this Mac, but macOS restricts its socket and snapshot logs to root. Everything else in Transparency Hub works without a password. Unlock below if you have an administrator account and want to inspect individual osquery reports.",
                actionTitle: store.collectorStatus == .prompting ? "Waiting for permission…" : "Unlock osquery Reports…"
            ) {
                store.unlockOsqueryAsAdmin()
            }
        } else if data.reports.isEmpty {
            EmptyStateView(
                symbol: "doc.text.magnifyingglass",
                title: "No osquery reports found",
                message: "No scheduled query results or live schedules were found for osquery on this Mac.",
                actionTitle: nil,
                action: nil
            )
        } else if store.mode == .simple {
            simpleReportsView
        } else {
            detailedReportsView
        }
    }

    private var simpleReportsView: some View {
        let scheduled = filteredReports.filter(\.scheduled)
        let grouped = reportsByTheme(scheduled)
        let oldCount = data.reports.filter { !$0.scheduled }.count

        return ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if sq.isEmpty {
                    summaryHeroCard
                } else {
                    HStack {
                        Text("Showing \(scheduled.count) reports matching “\(sq)”")
                            .font(.callout)
                        Spacer()
                        Button("Clear Search") { store.searchText = "" }.buttonStyle(.link)
                    }
                    .padding(10)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
                }

                if grouped.isEmpty {
                    EmptyStateView(
                        symbol: "magnifyingglass",
                        title: "No reports match “\(sq)”",
                        message: "Try searching by report title, table name, or SQL keyword.",
                        actionTitle: "Clear Search"
                    ) { store.searchText = "" }
                } else {
                    ForEach(grouped, id: \.theme) { group in
                        SimpleThemeSection(group: group, store: store)
                    }
                }

                if oldCount > 0 {
                    Text("\(oldCount) older \(oldCount == 1 ? "report" : "reports") left results on this Mac but no longer run. Switch to Detailed to inspect them.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            .padding(24)
            .frame(maxWidth: 1020, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
    }

    private var summaryHeroCard: some View {
        let s = data.summary
        let od = data.instances.flatMap(\.onDemand)
        let liveQueries = od.filter { $0.kind == "Live query run by an admin" }.count
        let levelSegments: [(label: String, count: Int, color: Color)] = [
            ("Low (device facts)", s.lowCount, .green),
            ("Medium (apps & patterns)", s.mediumCount, .orange),
            ("High (activity over time)", s.highCount, .red),
        ]

        return GroupBox {
            HStack(alignment: .top, spacing: 24) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("This Mac runs \(s.reportsScheduled) \(s.reportsScheduled == 1 ? "report" : "reports"), about \(s.runsPerDay.formatted()) times a day.")
                        .font(.title3.bold())

                    Chart(levelSegments, id: \.label) { seg in
                        BarMark(
                            x: .value("Reports", seg.count),
                            y: .value("All", "Sensitivity")
                        )
                        .foregroundStyle(seg.color)
                    }
                    .chartXAxis(.hidden)
                    .chartYAxis(.hidden)
                    .frame(height: 16)
                    .clipShape(RoundedRectangle(cornerRadius: 6))

                    HStack(spacing: 14) {
                        ForEach(levelSegments, id: \.label) { seg in
                            HStack(spacing: 5) {
                                Circle().fill(seg.color).frame(width: 8, height: 8)
                                Text("\(seg.count) \(seg.label)")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(alignment: .leading, spacing: 6) {
                    LabeledContent("On-demand logged", value: "\(od.count)")
                    LabeledContent("Admin live queries", value: "\(liveQueries)")
                    LabeledContent("Explanations", value: "On-device guide")
                    LabeledContent("Refreshed", value: relativeTime(s.collectedAt))
                }
                .font(.callout)
                .frame(width: 260)
            }
            .padding(4)
        }
    }

    private var detailedReportsView: some View {
        let grouped = reportsByTheme(filteredReports)
        let selected = data.reports.first(where: { $0.id == store.selectedReportID })

        return HSplitView {
            List(selection: $store.selectedReportID) {
                Text("All Reports Overview")
                    .font(.headline)
                    .tag(String?.none)

                ForEach(grouped, id: \.theme) { group in
                    Section(group.label) {
                        ForEach(group.reports) { r in
                            HStack(spacing: 8) {
                                SensitivityDot(level: r.explanation.level)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(r.title)
                                        .font(.callout)
                                        .lineLimit(1)
                                    Text("\(r.scheduled ? r.interval : "no longer runs") · \(r.rowCount) rows")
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
            .frame(minWidth: 250, idealWidth: 290, maxWidth: 360)

            Group {
                if let selected {
                    ReportDetailView(report: selected, aiAvailable: data.aiAvailable, store: store)
                } else {
                    ReportsOverviewDetailView(data: data)
                }
            }
            .frame(minWidth: 460, maxWidth: .infinity, maxHeight: .infinity)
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

    private struct SimpleThemeSection: View {
        let group: ThemeGroup
        @ObservedObject var store: HubStore

        var body: some View {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Text(group.label).font(.headline)
                    if !group.blurb.isEmpty {
                        Text(group.blurb).font(.subheadline).foregroundColor(.secondary)
                    }
                    Spacer()
                    Text("\(group.reports.count) \(group.reports.count == 1 ? "report" : "reports") · \(group.runsPerDay)/day")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                GroupBox {
                    VStack(spacing: 0) {
                        ForEach(Array(group.reports.enumerated()), id: \.element.id) { idx, r in
                            if idx > 0 { Divider() }
                            DisclosureGroup(
                                isExpanded: Binding(
                                    get: { store.expandedSimpleReportID == r.id },
                                    set: { store.expandedSimpleReportID = $0 ? r.id : nil }
                                )
                            ) {
                                VStack(alignment: .leading, spacing: 10) {
                                    HStack(alignment: .top, spacing: 24) {
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text("Why your organisation runs it").font(.caption.bold())
                                            ForEach(r.explanation.purpose, id: \.self) { Text("• \($0)").font(.caption).foregroundColor(.secondary) }
                                        }
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text("What it cannot see").font(.caption.bold())
                                            ForEach(r.explanation.cannotSee, id: \.self) { Text("• \($0)").font(.caption).foregroundColor(.secondary) }
                                        }
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    }

                                    HStack {
                                        SensitivityBadge(level: r.explanation.level)
                                        Text(r.explanation.found).font(.caption).foregroundColor(.secondary)
                                        Spacer()
                                        Button("Show Evidence") {
                                            store.selectedReportID = r.id
                                            store.mode = .detailed
                                        }
                                        .buttonStyle(.link)
                                    }
                                }
                                .padding(.vertical, 8)
                            } label: {
                                HStack(spacing: 10) {
                                    SensitivityDot(level: r.explanation.level)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(r.title).font(.body.weight(.medium))
                                        Text(r.explanation.sentence).font(.callout).foregroundColor(.secondary)
                                    }
                                    Spacer()
                                    Text(r.interval)
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                                .padding(.vertical, 4)
                            }
                        }
                    }
                }
            }
        }
    }
}

private struct ReportsOverviewDetailView: View {
    let data: HubData

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                GroupBox("All reports by theme") {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Source: \(data.summary.source == "live" ? "osquery's logs" : "collected copy"), refreshed \(relativeTime(data.summary.collectedAt)). Guide: \(data.summary.knowledge).")
                            .font(.callout)
                            .foregroundColor(.secondary)

                        Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 8) {
                            GridRow {
                                Text("Theme").font(.caption.bold()).foregroundColor(.secondary)
                                Text("Reports").font(.caption.bold()).foregroundColor(.secondary)
                                Text("Runs/day").font(.caption.bold()).foregroundColor(.secondary)
                                Text("Highest level").font(.caption.bold()).foregroundColor(.secondary)
                            }
                            Divider()
                            ForEach(data.summary.themes) { t in
                                GridRow {
                                    VStack(alignment: .leading) {
                                        Text(t.label).font(.body.weight(.medium))
                                        Text(t.blurb).font(.caption).foregroundColor(.secondary)
                                    }
                                    Text("\(t.reports)").monospacedDigit()
                                    Text("\(t.runsPerDay)").monospacedDigit()
                                    SensitivityBadge(level: t.level)
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                GroupBox("For scripts and AI agents") {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("The same data is available from the `thub` command with `--json` output:")
                            .font(.callout)
                            .foregroundColor(.secondary)
                        let cmds = "thub summary --json\nthub reports --json\nthub report \"listening ports\" --json\nthub coverage"
                        Text(cmds)
                            .font(.caption.monospaced())
                            .textSelection(.enabled)
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                        Button("Copy Commands") { copyToPasteboard(cmds) }
                            .controlSize(.small)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(22)
        }
    }
}

private struct ReportDetailView: View {
    let report: ReportItem
    let aiAvailable: Bool
    @ObservedObject var store: HubStore

    var body: some View {
        let e = report.explanation
        let aiState = store.aiStates[report.id] ?? .idle

        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                GroupBox {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("\(report.scope) · \(e.themeLabel)")
                            .font(.caption)
                            .foregroundColor(.secondary)

                        HStack(alignment: .firstTextBaseline) {
                            Text(report.title)
                                .font(.title2.bold())
                                .textSelection(.enabled)
                            Spacer()
                            SensitivityBadge(level: e.level, suffix: "personal data")
                        }

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ChipView(text: report.scheduled ? "Runs \(report.interval)" : "No longer runs")
                                if let execs = report.executions {
                                    ChipView(text: "\(execs) runs since osquery started")
                                }
                                ChipView(text: "\(report.loggedRuns) results on disk")
                                ChipView(text: "Last result \(relativeTime(report.lastResultAt))")
                                if let ms = report.wallTimeMs, let execs = report.executions, execs > 0 {
                                    ChipView(text: "\(Int((Double(ms) / Double(execs)).rounded())) ms/run")
                                }
                                if report.denylisted {
                                    ChipView(text: "Stopped by osquery watchdog")
                                }
                            }
                        }

                        if report.history.count >= 2 {
                            VStack(alignment: .leading, spacing: 4) {
                                Chart(report.history) { pt in
                                    BarMark(
                                        x: .value("Run", "#\(pt.id + 1)"),
                                        y: .value("Rows", max(0, pt.count))
                                    )
                                    .cornerRadius(4)
                                    .foregroundStyle(Color.accentColor)
                                }
                                .chartXAxis(.hidden)
                                .frame(height: 54)
                                Text("Row count across \(report.history.count) logged runs")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            .padding(.top, 4)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                GroupBox("In plain language") {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("\(e.sentence) \(e.found)")
                            .font(.body)

                        HStack(alignment: .top, spacing: 24) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Why your organisation runs it").font(.subheadline.bold())
                                if e.purpose.isEmpty {
                                    Text("Not in the guide.").font(.callout).foregroundColor(.secondary)
                                } else {
                                    ForEach(e.purpose, id: \.self) { Text("• \($0)").font(.callout) }
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)

                            VStack(alignment: .leading, spacing: 4) {
                                Text("What it cannot see").font(.subheadline.bold())
                                if e.cannotSee.isEmpty {
                                    Text("Not in the guide.").font(.callout).foregroundColor(.secondary)
                                } else {
                                    ForEach(e.cannotSee, id: \.self) { Text("• \($0)").font(.callout) }
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }

                        if !e.dataNotes.isEmpty {
                            Text("Data that adds detail: \(e.dataNotes.joined(separator: "; ")).")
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
                                    .background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                            case .failed(let msg):
                                Text(msg).font(.callout).foregroundColor(.orange)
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
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                GroupBox("Where this comes from") {
                    Text("The SQL and schedule come from the running osquery's own schedule table. The result is the exact line osquery wrote to its log before sending it on. Nothing here comes from the vendor or your organisation's description of it.")
                        .font(.callout)
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                GroupBox("What it found on this Mac") {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Latest result: \(formattedDate(report.lastResultAt)) · \(report.rowCount) \(report.rowCount == 1 ? "row" : "rows")")
                            .font(.callout)
                            .foregroundColor(.secondary)
                        ResultsTableView(columns: report.columns, rows: report.latestRows, limit: 200)

                        if !report.addedRows.isEmpty {
                            Text("Added since previous run (\(report.addedRows.count))")
                                .font(.subheadline.bold())
                                .foregroundColor(.green)
                            ResultsTableView(columns: report.addedColumns, rows: report.addedRows, limit: 50)
                        }
                        if !report.removedRows.isEmpty {
                            Text("Removed since previous run (\(report.removedRows.count))")
                                .font(.subheadline.bold())
                                .foregroundColor(.orange)
                            ResultsTableView(columns: report.removedColumns, rows: report.removedRows, limit: 50)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                GroupBox {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("The question it asks").font(.headline)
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
                            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))

                        DisclosureGroup("Exact result osquery sent", isExpanded: $store.showRawPayload) {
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
                                .frame(maxHeight: 280)
                                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                            }
                            .padding(.top, 6)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(22)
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
                Grid(alignment: .topLeading, horizontalSpacing: 14, verticalSpacing: 6) {
                    GridRow {
                        ForEach(columns, id: \.self) { col in
                            Text(col)
                                .font(.caption.bold())
                                .foregroundColor(.secondary)
                                .frame(minWidth: 70, alignment: .leading)
                        }
                    }
                    Divider()
                    ForEach(shown) { row in
                        GridRow {
                            ForEach(columns, id: \.self) { col in
                                Text(row.values[col] ?? "")
                                    .font(.caption.monospaced())
                                    .textSelection(.enabled)
                                    .frame(minWidth: 70, maxWidth: 340, alignment: .leading)
                            }
                        }
                    }
                }
                .padding(8)
            }
            .frame(maxHeight: 320)
            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.primary.opacity(0.08), lineWidth: 1))

            if rows.count > limit {
                Text("Showing \(limit) of \(rows.count) rows.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
    }
}

// MARK: - osquery Instances & On-Demand

private struct OsqueryInstancesView: View {
    let data: HubData
    @ObservedObject var store: HubStore

    private var sq: String { store.searchText.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        Form {
            ForEach(data.instances) { inst in
                let reportCount = data.reports.filter { $0.instanceID == inst.id && $0.scheduled }.count
                let filteredOD = inst.onDemand.filter {
                    sq.isEmpty || "\($0.kind) \($0.label) \($0.name) \($0.sql)".localizedCaseInsensitiveContains(sq)
                }

                Section(inst.name) {
                    LabeledContent("Config", value: inst.config)
                    LabeledContent("Logger plugin", value: inst.loggerPlugin)
                    LabeledContent("Scheduled queries", value: inst.scheduleReadable ? "\(reportCount)" : "Protected (root required)")
                    LabeledContent("Results on disk", value: inst.resultsOnDisk ? "Yes" : "No (streamed directly)")
                    LabeledContent("On-demand polling", value: inst.onDemandEnabled ? "Every \(inst.onDemandInterval)s" : "Off")
                    LabeledContent("On-demand logging", value: inst.onDemandLogging ? "All queries logged" : "Only failures logged (unless distributed_loginfo is enabled)")

                    if !inst.note.isEmpty {
                        Text(inst.note)
                            .font(.callout)
                            .foregroundColor(.secondary)
                    }

                    if inst.needsAdmin && store.collectorStatus != .running {
                        Button {
                            store.unlockOsqueryAsAdmin()
                        } label: {
                            Label("Unlock schedules & logs with administrator password…", systemImage: "lock.open")
                        }
                    }

                    if filteredOD.isEmpty {
                        Text(sq.isEmpty ? "No on-demand queries recorded in osquery's status logs." : "No on-demand queries match “\(sq)”.")
                            .font(.callout)
                            .foregroundColor(.secondary)
                    } else {
                        ForEach(filteredOD.prefix(100)) { q in
                            VStack(alignment: .leading, spacing: 3) {
                                HStack {
                                    Text(q.label).font(.body.weight(.medium))
                                    Spacer()
                                    ChipView(text: q.kind)
                                }
                                HStack(spacing: 12) {
                                    Text("Last seen \(relativeTime(q.lastSeen))")
                                    Text("Seen \(q.seen)x")
                                    if q.errors > 0 {
                                        Text("\(q.errors) failed").foregroundColor(.orange)
                                    }
                                }
                                .font(.caption)
                                .foregroundColor(.secondary)
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Shared Components

private struct SensitivityDot: View {
    let level: SensitivityLevel
    var body: some View {
        Circle()
            .fill(level.color)
            .frame(width: 8, height: 8)
            .help("\(level.label) personal data level")
    }
}

private struct SensitivityBadge: View {
    let level: SensitivityLevel
    var customText: String? = nil
    var suffix: String? = nil

    var body: some View {
        let text = customText ?? (suffix.map { "\(level.label) \($0)" } ?? level.label)
        Text(text)
            .font(.caption.weight(.medium))
            .padding(.horizontal, 9)
            .padding(.vertical, 3)
            .background(level.color.opacity(0.15), in: Capsule())
            .foregroundColor(level.color)
    }
}

private struct ChipView: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.caption)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 9)
            .padding(.vertical, 3)
            .background(Color.primary.opacity(0.07), in: Capsule())
            .foregroundColor(.secondary)
    }
}

private struct FlowCapsView: View {
    let capabilities: [CapabilityEvidence]
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(capabilities) { cap in
                    SensitivityBadge(level: cap.level, customText: cap.label)
                }
            }
        }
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
                .font(.system(size: 40))
                .foregroundColor(.secondary)
            Text(title)
                .font(.title3.bold())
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
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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
                .font(.system(size: size * 0.65))
                .foregroundColor(.accentColor)
                .frame(width: size, height: size)
                .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: max(5, size * 0.22), style: .continuous))
        }
    }
}
