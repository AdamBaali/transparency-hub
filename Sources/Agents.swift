// Turns evidence into a list of tools, what each one can do, and where tools overlap.
// Capabilities come only from evidence. The catalog adds names and documented features.
import Foundation

struct Catalog {
    let raw: [String: Any]
    var tools: [[String: Any]] { (raw["tools"] as? [[String: Any]]) ?? [] }
    var capabilities: [String: [String: String]] { (raw["capabilities"] as? [String: [String: String]]) ?? [:] }
    var categories: [String: [String: Any]] { (raw["categories"] as? [String: [String: Any]]) ?? [:] }
    var tcc: [String: [String: String]] { (raw["tcc_services"] as? [String: [String: String]]) ?? [:] }

    static func load() -> Catalog {
        for p in ["/Library/Application Support/TransparencyHub/agents.json", appSupportDir().appendingPathComponent("agents.json").path] {
            if let d = FileManager.default.contents(atPath: p), let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] { return Catalog(raw: o) }
        }
        return Catalog(raw: (try? JSONSerialization.jsonObject(with: Data(builtinAgentsJSON.utf8))) as? [String: Any] ?? [:])
    }

    /// The catalog tool that one piece of evidence belongs to, if any.
    func match(team: String = "", bundle: String = "", label: String = "", name: String = "", host: String = "", path: String = "") -> [String: Any]? {
        tools.first { t in
            let m = t["match"] as? [String: [String]] ?? [:]
            if !path.isEmpty, (m["paths"] ?? []).contains(where: { path.hasPrefix($0) }) { return true }
            if !team.isEmpty, (m["team_ids"] ?? []).contains(team) { return true }
            if !bundle.isEmpty, (m["bundle_prefixes"] ?? []).contains(where: { bundle.hasPrefix($0) }) { return true }
            if !label.isEmpty, (m["labels"] ?? []).contains(where: { label.hasPrefix($0) }) { return true }
            if !name.isEmpty, (m["names"] ?? []).contains(where: { name.localizedCaseInsensitiveContains($0) }) { return true }
            if !host.isEmpty, (m["mdm_hosts"] ?? []).contains(where: { host.hasSuffix($0) }) { return true }
            return false
        }
    }
}

private final class AgentBuilder {
    var key: String
    var tool: [String: Any]?
    var org = "", teamID = ""
    var caps: [String: [String]] = [:]     // capability -> evidence sentences
    var evidence: [String] = []
    var components = Set<String>()
    init(key: String) { self.key = key }
    func add(_ cap: String?, _ text: String) {
        if let cap { if !(caps[cap] ?? []).contains(text) { caps[cap, default: []].append(text) } }
        if !evidence.contains(text) { evidence.append(text) }
    }
}

func buildAgents(_ ev: [String: Any], catalog: Catalog) -> [String: Any] {
    let org = Organisation.load()
    var builders: [String: AgentBuilder] = [:]
    var teamToKey: [String: String] = [:]

    // One key per tool: the catalog tool if known, otherwise the code signing team.
    func builder(team: String, org: String = "", bundle: String = "", label: String = "", name: String = "", host: String = "", path: String = "") -> AgentBuilder {
        let t = catalog.match(team: team, bundle: bundle, label: label, name: name, host: host, path: path)
        var key = t.map { "tool:\(str($0["id"]))" } ?? (team.isEmpty ? "" : (teamToKey[team] ?? "team:\(team)"))
        if key.isEmpty { key = host.isEmpty ? "unknown:\(bundle.isEmpty ? (label.isEmpty ? name : label) : bundle)" : "mdm:\(host)" }
        if !team.isEmpty, t != nil { teamToKey[team] = key }
        let b = builders[key] ?? AgentBuilder(key: key)
        if b.tool == nil { b.tool = t }
        // Prefer the signer whose Team ID the catalog names for this tool, such as a management tool over the osquery build it ships.
        let own = ((b.tool?["match"] as? [String: [String]])?["team_ids"] ?? []).contains(team)
        if b.org.isEmpty || (own && !org.isEmpty) { b.org = org.isEmpty ? b.org : org }
        if b.teamID.isEmpty || own { b.teamID = team.isEmpty ? b.teamID : team }
        builders[key] = b
        return b
    }
    func s(_ any: Any?) -> [String: Any] { any as? [String: Any] ?? [:] }
    let tccMap = catalog.tcc

    // System extensions: the strongest public signal, shown in System Settings too.
    for x in (ev["system_extensions"] as? [[String: Any]]) ?? [] {
        let b = builder(team: str(x["team_id"]), bundle: str(x["bundle_id"]), name: str(x["name"]))
        b.components.insert(str(x["bundle_id"]))
        let active = x["active"] as? Bool == true
        let cat = str(x["category"])
        let cap = cat == "endpoint_security" ? "endpoint_security" : cat.contains("network") ? "network" : nil
        b.add(active ? cap : nil, "System extension \(str(x["name"])) (\(cat.replacingOccurrences(of: "_", with: " ")), \(active ? "active" : "inactive"))")
    }
    // Running programs with powerful entitlements.
    for r in (ev["running"] as? [[String: Any]]) ?? [] {
        let sg = s(r["signer"])
        // Ordinary apps are not interesting here; only programs that can watch the system are.
        guard sg["endpoint_security"] as? Bool == true || sg["network_extension"] as? Bool == true else { continue }
        let b = builder(team: str(sg["team_id"]), org: str(sg["org"]), bundle: str(sg["identifier"]), name: (str(r["path"]) as NSString).lastPathComponent, path: str(r["path"]))
        if sg["endpoint_security"] as? Bool == true {
            b.components.insert(str(r["path"]))
            b.add("endpoint_security", "Running program \(str(r["path"])) holds the Endpoint Security entitlement")
        }
        if sg["network_extension"] as? Bool == true {
            b.components.insert(str(r["path"]))
            b.add("network", "Running program \(str(r["path"])) holds the network extension entitlement")
        }
    }
    // Launch daemons run as root at startup.
    for l in (ev["launch_items"] as? [[String: Any]]) ?? [] {
        let sg = s(l["signer"])
        if sg["apple"] as? Bool == true { continue }
        let b = builder(team: str(sg["team_id"]), org: str(sg["org"]), bundle: str(sg["identifier"]), label: str(l["label"]), name: (str(l["program"]) as NSString).lastPathComponent, path: str(l["program"]))
        b.components.insert(str(l["label"]))
        b.add(str(l["kind"]) == "daemon" ? "always_on" : nil, "Launch \(str(l["kind"])) \(str(l["label"])) runs \(str(l["program"]))")
    }
    // Privacy permissions granted by configuration profiles.
    for p in (ev["profiles"] as? [[String: Any]]) ?? [] {
        for g in (p["tcc"] as? [[String: Any]]) ?? [] where g["allowed"] as? Bool == true {
            let id = str(g["identifier"])
            let sg = id.hasPrefix("/") ? signer(id) : nil
            // A grant can name a path that is not installed yet, so match the path itself too.
            let b = builder(team: sg?.teamID ?? "", org: sg?.org ?? "", bundle: sg?.identifier ?? (id.hasPrefix("/") ? "" : id),
                            name: (id as NSString).lastPathComponent, path: id.hasPrefix("/") ? id : "")
            let svc = str(g["service"])
            let m = tccMap[svc]
            b.add(m?["capability"] ?? "other_permission", "\(m?["label"] ?? svc) granted to \(id) by profile \(str(p["identifier"]))")
        }
    }
    // MDM enrolment: the server named in the MDM profile manages the Mac.
    let mdm = s(ev["mdm"])
    if mdm["mdm"] as? Bool == true {
        let host = URL(string: str(mdm["server"]))?.host ?? ""
        let b = builder(team: "", host: host.isEmpty ? "unknown-mdm" : host)
        let profiles = ((ev["profiles"] as? [[String: Any]]) ?? []).count
        b.add("device_management", "Enrolled in MDM\(host.isEmpty ? "" : " with \(host)")\(mdm["dep"] as? Bool == true ? " through Apple Business Manager" : "")\(mdm["user_approved"] as? Bool == true ? ", user approved" : "")")
        if profiles > 0 { b.add(nil, "\(profiles) configuration profiles installed on this Mac") }
    }
    // osquery: SQL questions, attributed to the program that runs osquery.
    for o in (ev["osquery"] as? [[String: Any]]) ?? [] {
        let ms = s(o["manager_signer"]), os = s(o["signer"])
        let b = str(ms["team_id"]).isEmpty
            ? builder(team: str(os["team_id"]), org: str(os["org"]), bundle: "io.osquery.", path: str(o["binary"]))
            : builder(team: str(ms["team_id"]), org: str(ms["org"]), bundle: str(ms["identifier"]), path: str(o["manager_path"]))
        let server = str(o["server"])
        b.add("sql_queries", "osquery \(server.isEmpty ? "with a local config" : "managed by \(server)") (socket \(str(o["socket"])))")
        if o["endpoint_security_events"] as? Bool == true { b.add("endpoint_security", "osquery is set to collect Endpoint Security events") }
        if o["file_events"] as? Bool == true { b.add(nil, "osquery file events are on") }
    }
    // Apps named in the catalog, so known tools show up even when idle.
    for a in (ev["apps"] as? [[String: Any]]) ?? [] {
        guard catalog.match(bundle: str(a["bundle_id"]), name: str(a["name"])) != nil else { continue }
        let b = builder(team: "", bundle: str(a["bundle_id"]), name: str(a["name"]))
        b.add(nil, "App installed: \(str(a["path"]))")
    }

    let capsDef = catalog.capabilities
    let rank = ["high": 0, "medium": 1, "low": 2]
    var agents: [[String: Any]] = builders.values.map { b in
        let t = b.tool
        let category = str(t?["category"]).isEmpty ? (b.caps.keys.contains { $0 != "always_on" } ? "other_monitoring" : "other") : str(t?["category"])
        let name = str(t?["name"]).isEmpty ? (b.org.isEmpty ? b.key.components(separatedBy: ":").last ?? b.key : b.org) : str(t?["name"])
        let caps = b.caps.keys.sorted { (rank[capsDef[$0]?["level"] ?? "low"] ?? 3, $0) < (rank[capsDef[$1]?["level"] ?? "low"] ?? 3, $1) }
        return [
            "id": b.key, "name": name, "vendor": b.org, "team_id": b.teamID,
            "category": category,
            "category_label": str((catalog.categories[category] ?? [:])["label"]).isEmpty ? (category == "other_monitoring" ? "Unrecognised tool with monitoring permissions" : "Other") : str((catalog.categories[category] ?? [:])["label"]),
            "known": t != nil,
            "capabilities": caps.map { c in ["id": c, "label": capsDef[c]?["label"] ?? c, "plain": capsDef[c]?["plain"] ?? "", "level": capsDef[c]?["level"] ?? "low", "evidence": b.caps[c] ?? []] },
            "documented": (t?["documented"] as? [String]) ?? [],
            "sources": (t?["sources"] as? [String]) ?? [],
            "osquery_note": str(t?["osquery_note"]),
            "recent_activity": t.flatMap(recentActivity) ?? NSNull(),
            "organisation_note": org.note(toolID: str(t?["id"]), name: name),
            "use_cases": ((catalog.categories[category] ?? [:])["use_cases"] as? [String]) ?? [],
            "evidence": b.evidence,
            "components": b.components.sorted(),
        ]
    }
    // Most powerful tools first; background software that only runs at startup goes last.
    func score(_ a: [String: Any]) -> Int {
        ((a["capabilities"] as? [[String: Any]]) ?? []).reduce(0) { $0 + ([ "high": 100, "medium": 10, "low": 1 ][str($1["level"])] ?? 0) }
    }
    agents.sort { (str($0["category"]) == "other" ? 1 : 0, -score($0), str($0["name"])) < (str($1["category"]) == "other" ? 1 : 0, -score($1), str($1["name"])) }

    let monitoring = agents.filter { str($0["category"]) != "other" }
    var overlap: [[String: Any]] = []
    for (cap, def) in capsDef where cap != "always_on" && cap != "other_permission" {
        let who = monitoring.filter { (($0["capabilities"] as? [[String: Any]]) ?? []).contains { str($0["id"]) == cap } }.map { str($0["name"]) }
        if who.count >= 2 { overlap.append(["capability": cap, "label": def["label"] ?? cap, "plain": def["plain"] ?? "", "level": def["level"] ?? "", "tools": who]) }
    }
    overlap.sort { (rank[str($0["level"])] ?? 3, -(($0["tools"] as? [String])?.count ?? 0)) < (rank[str($1["level"])] ?? 3, -(($1["tools"] as? [String])?.count ?? 0)) }
    var sameCategory: [[String: Any]] = []
    for (cat, def) in catalog.categories where cat != "other" {
        let who = monitoring.filter { str($0["category"]) == cat }.map { str($0["name"]) }
        if who.count >= 2 { sameCategory.append(["category": cat, "label": str(def["label"]), "tools": who]) }
    }
    return [
        "schema_version": schemaVersion,
        "collected_at": ev["collected_at"] ?? NSNull(),
        "as_root": ev["as_root"] ?? false,
        "agents": agents,
        "monitoring_count": monitoring.count,
        "overlap": overlap,
        "same_category": sameCategory,
        "organisation": org.json,
        "capability_order": capsDef.keys.sorted { (rank[capsDef[$0]?["level"] ?? "low"] ?? 3, $0) < (rank[capsDef[$1]?["level"] ?? "low"] ?? 3, $1) },
        "capabilities": capsDef,
    ]
}
