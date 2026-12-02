// Typed, Sendable-friendly view models mapped from the shared Core/Agents payload.
import Foundation
import SwiftUI

enum ViewMode: String, CaseIterable, Identifiable {
    case simple
    case detailed
    var id: String { rawValue }
    var label: String { self == .simple ? "Simple" : "Detailed" }
}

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
        case .low: return .green
        case .medium: return .orange
        case .high: return .red
        }
    }

    static func < (lhs: SensitivityLevel, rhs: SensitivityLevel) -> Bool { lhs.rank < rhs.rank }
    init(_ raw: String) { self = SensitivityLevel(rawValue: raw.lowercased()) ?? .low }
}

enum SidebarItem: Hashable {
    case overview
    case tools
    case systemSecurity
    case tool(String)
    case osqueryReports
    case osqueryInstances
}

struct SecurityCheck: Hashable {
    let enabled: Bool
    let detail: String
}

struct SecurityPosture: Hashable {
    let fileVault: SecurityCheck
    let sip: SecurityCheck
    let gatekeeper: SecurityCheck
    let firewall: SecurityCheck
    let mdmEnrolled: Bool
    let depEnrolled: Bool
    let userApproved: Bool
    let mdmServer: String
}

struct ProfileItem: Identifiable, Hashable {
    let id: String
    let name: String
    let identifier: String
    let organisation: String
    let scope: String
    let payloadTypes: [String]
    let tccCount: Int
    let hasMDM: Bool
    let hasSystemExtension: Bool
    let hasWebFilter: Bool

    func matches(_ query: String) -> Bool {
        guard !query.isEmpty else { return true }
        let hay = ([name, identifier, organisation, scope] + payloadTypes).joined(separator: " ").lowercased()
        return hay.contains(query.lowercased())
    }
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

    var highestLevel: SensitivityLevel {
        capabilities.map(\.level).max() ?? .low
    }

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

struct HubData {
    let agents: AgentsSection
    let security: SecurityPosture
    let profiles: [ProfileItem]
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
                components: (t["components"] as? [String]) ?? []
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
            capabilities: capsMap
        )

        // Security posture & MDM
        let secRaw = payload["security"] as? [String: Any] ?? [:]
        func check(_ key: String) -> SecurityCheck {
            let d = secRaw[key] as? [String: Any] ?? [:]
            return SecurityCheck(enabled: d["enabled"] as? Bool ?? false, detail: str(d["detail"]))
        }
        let mdmRaw = payload["mdm"] as? [String: Any] ?? [:]
        self.security = SecurityPosture(
            fileVault: check("filevault"),
            sip: check("sip"),
            gatekeeper: check("gatekeeper"),
            firewall: check("firewall"),
            mdmEnrolled: mdmRaw["mdm"] as? Bool ?? false,
            depEnrolled: mdmRaw["dep"] as? Bool ?? false,
            userApproved: mdmRaw["user_approved"] as? Bool ?? false,
            mdmServer: str(mdmRaw["server"])
        )

        // Configuration profiles
        let rawProfiles = (payload["profiles"] as? [[String: Any]]) ?? []
        self.profiles = rawProfiles.enumerated().map { idx, p in
            let types = (p["payload_types"] as? [String]) ?? []
            let ident = str(p["identifier"])
            let display = str(p["name"]).isEmpty ? ident : str(p["name"])
            let tcc = (p["tcc"] as? [[String: Any]]) ?? []
            let sysext = (p["system_extension_teams"] as? [String]) ?? []
            let filters = (p["content_filters"] as? [String]) ?? []
            return ProfileItem(
                id: "\(idx):\(ident)",
                name: display,
                identifier: ident,
                organisation: str(p["organization"]),
                scope: str(p["scope"]),
                payloadTypes: types,
                tccCount: tcc.count,
                hasMDM: types.contains("com.apple.mdm"),
                hasSystemExtension: !sysext.isEmpty || types.contains("com.apple.system-extension-policy"),
                hasWebFilter: !filters.isEmpty || types.contains("com.apple.webcontent-filter")
            )
        }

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

extension HubData {
    func jsonReportData() -> Data? { rawJSON }

    func markdownReport() -> String {
        var lines: [String] = [
            "# Transparency Hub Report",
            "",
            "- **Generated:** \(formattedDate(Int(Date().timeIntervalSince1970)))",
            "- **Monitoring or management tools found:** \(agents.monitoringCount)",
            "- **Scheduled osquery reports:** \(summary.reportsScheduled) (~\(summary.runsPerDay) runs/day)",
            "",
            "## System Security Baseline",
            "",
            "- **FileVault:** \(security.fileVault.enabled ? "Enabled" : "Not enabled") (\(security.fileVault.detail.isEmpty ? "unknown" : security.fileVault.detail))",
            "- **System Integrity Protection:** \(security.sip.enabled ? "Enabled" : "Not enabled") (\(security.sip.detail.isEmpty ? "unknown" : security.sip.detail))",
            "- **Gatekeeper:** \(security.gatekeeper.enabled ? "Enabled" : "Not enabled") (\(security.gatekeeper.detail.isEmpty ? "unknown" : security.gatekeeper.detail))",
            "- **Application Firewall:** \(security.firewall.enabled ? "Enabled" : "Not enabled") (\(security.firewall.detail.isEmpty ? "unknown" : security.firewall.detail))",
            "- **MDM Enrolment:** \(security.mdmEnrolled ? "Enrolled" + (security.mdmServer.isEmpty ? "" : " (\(security.mdmServer))") : "Not enrolled")",
            "- **Installed Configuration Profiles:** \(profiles.count)",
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
