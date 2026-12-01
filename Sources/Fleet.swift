// Fleet plugin: policies, labels, and the device record. Fleet runs policies and labels as
// distributed queries, which osquery does not log on the host, so this file
// reads them from Fleet's device API (the one Fleet Desktop's "My device" page
// uses) and re-runs their SQL on this Mac to check Fleet's answers.
import Foundation

let deviceTokenFile = "/opt/orbit/identifier"
let fleetURLFile = "/opt/orbit/fleet_url.txt"

// MARK: - Fetching (device token auth, read-only)

func fleetURL() -> String? {
    // fleet_url.txt is root-only, so the collector keeps a copy for the user.
    for p in [fleetURLFile, copyDir().appendingPathComponent("fleet_url").path] {
        if let s = try? String(contentsOfFile: p, encoding: .utf8) {
            let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty { return t }
        }
    }
    return nil
}

/// GET /api/latest/fleet/device/<token>. Returns raw JSON, or nil when offline or not enrolled.
func fetchDevice() -> Data? {
    guard let base = fleetURL(),
          let token = (try? String(contentsOfFile: deviceTokenFile, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines),
          !token.isEmpty, let url = URL(string: "\(base)/api/latest/fleet/device/\(token)") else { return nil }
    var req = URLRequest(url: url, timeoutInterval: 20)
    req.setValue("application/json", forHTTPHeaderField: "Accept")
    let done = DispatchSemaphore(value: 0)
    var result: Data?
    URLSession.shared.dataTask(with: req) { data, resp, _ in
        if (resp as? HTTPURLResponse)?.statusCode == 200 { result = data }
        done.signal()
    }.resume()
    _ = done.wait(timeout: .now() + 25)
    return result
}

func loadDevice() -> [String: Any]? {
    let data = (getuid() == 0 ? fetchDevice() : nil) ?? (try? Data(contentsOf: copyDir().appendingPathComponent("device.json")))
    guard let d = data else { return nil }
    return (try? JSONSerialization.jsonObject(with: d)) as? [String: Any]
}

// MARK: - Fleet presence

/// Fleet's extras only apply when fleetd is installed.
func fleetPresent() -> Bool { FileManager.default.fileExists(atPath: deviceTokenFile) }

/// The osquery instance fleetd runs, which has Fleet's extension tables.
func fleetInstance() -> (binary: String, socket: String)? {
    guard let o = osqueryInstances(processes()).first(where: { str($0["socket"]).hasPrefix("/opt/orbit/") }) else { return nil }
    return (str(o["binary"]), str(o["socket"]))
}

/// Root-only Fleet file the user-side app needs.
func fleetCollect(out: URL) {
    if let u = try? String(contentsOfFile: fleetURLFile, encoding: .utf8) {
        try? u.write(to: out.appendingPathComponent("fleet_url"), atomically: true, encoding: .utf8)
    }
}

// MARK: - Assembling policies and labels

func normalizedHash(_ q: String) -> String { sha256Hex(normalizeSQL(q)) }

/// Policies that apply to this Mac: the ones Fleet shows the user, plus hidden ones
/// that the published GitOps scopes to this Mac's fleet, platform, and labels.
func assemblePolicies(device: [String: Any]?, knowledge: Knowledge, checks: [String: Any]?) -> [[String: Any]] {
    let host = device?["host"] as? [String: Any] ?? [:]
    let fleet = str(host["fleet_name"])
    let myLabels = Set(((host["labels"] as? [[String: Any]]) ?? []).map { str($0["name"]) })
    let visible = (host["policies"] as? [[String: Any]]) ?? []
    let published = knowledge.publishedPolicies.filter { p in
        let f = str(p["fleet"]); guard f == "Global" || f == fleet else { return false }
        let plat = str(p["platform"]); if !plat.isEmpty && !plat.contains("darwin") { return false }
        let inc = (p["labels_include_any"] as? [String]) ?? [], exc = (p["labels_exclude_any"] as? [String]) ?? []
        if !inc.isEmpty && myLabels.isDisjoint(with: inc) { return false }
        return myLabels.isDisjoint(with: exc)
    }
    let localChecks = (checks?["policies"] as? [String: [String: Any]]) ?? [:]
    var out: [[String: Any]] = []
    var names = Set<String>()
    func build(_ name: String, fleetView: [String: Any]?, pub: [String: Any]?) -> [String: Any] {
        let query = str(pub?["query"])
        let local = localChecks[name]
        let response = fleetView.map { str($0["response"]) }
        var item: [String: Any] = [
            "name": name,
            "description": str(fleetView?["description"] ?? pub?["description"]),
            "resolution": str(fleetView?["resolution"] ?? pub?["resolution"]),
            "critical": (fleetView?["critical"] as? Bool) ?? (pub?["critical"] as? Bool) ?? false,
            "hidden": fleetView == nil,
            "fleet_response": response.flatMap { $0.isEmpty ? nil : $0 }.map { $0 as Any } ?? NSNull(),
            "query": query,
            "query_source": str(pub?["query_source"]).isEmpty ? "not published" : str(pub?["query_source"]),
            "source": str(pub?["source"]),
            "install_software": (pub?["install_software"] as? Bool) ?? false,
            "local": local.map { $0 as Any } ?? NSNull(),
        ]
        var e = knowledge.explain(title: name, query: query, rows: [], interval: nil)
        e.removeValue(forKey: "found"); e.removeValue(forKey: "schedule")
        item["explanation"] = e
        // Agreement means the published SQL gives Fleet's answer on this Mac.
        if let r = response, !r.isEmpty, let l = local?["result"] as? String, l == "pass" || l == "fail" {
            item["consistent"] = (r == l)
        } else {
            item["consistent"] = NSNull()
        }
        return item
    }
    for v in visible {
        let name = str(v["name"])
        names.insert(name)
        out.append(build(name, fleetView: v, pub: published.first { str($0["name"]) == name } ?? knowledge.publishedPolicies.first { str($0["name"]) == name }))
    }
    for p in published where !names.contains(str(p["name"])) {
        names.insert(str(p["name"]))
        out.append(build(str(p["name"]), fleetView: nil, pub: p))
    }
    return out.sorted { a, b in
        (a["hidden"] as! Bool ? 1 : 0, str(a["name"]).lowercased()) < (b["hidden"] as! Bool ? 1 : 0, str(b["name"]).lowercased())
    }
}

func assembleLabels(device: [String: Any]?, knowledge: Knowledge, checks: [String: Any]?) -> [[String: Any]] {
    let host = device?["host"] as? [String: Any] ?? [:]
    let localChecks = (checks?["labels"] as? [String: [String: Any]]) ?? [:]
    return ((host["labels"] as? [[String: Any]]) ?? []).map { l in
        let name = str(l["name"]), query = str(l["query"])
        let pub = knowledge.publishedLabels[name]
        var item: [String: Any] = [
            "name": name,
            "description": str(l["description"]),
            "label_type": str(l["label_type"]),
            "membership_type": str(l["label_membership_type"]),
            "query": query,
            "published": pub.map { p -> [String: Any] in
                ["source": str(p["source"]), "sql_matches": query.isEmpty ? NSNull() : (normalizedHash(query) == str(p["query_sha256"])) as Any]
            }.map { $0 as Any } ?? NSNull(),
            "local": localChecks[name].map { $0 as Any } ?? NSNull(),
        ]
        var e = knowledge.explain(title: name, query: query, rows: [], interval: nil)
        e.removeValue(forKey: "found"); e.removeValue(forKey: "schedule")
        item["explanation"] = e
        // Fleet lists only labels this Mac belongs to, so a local row confirms membership.
        if let r = localChecks[name]?["result"] as? String, r == "pass" || r == "fail" {
            item["consistent"] = (r == "pass")
        } else {
            item["consistent"] = NSNull()
        }
        return item
    }.sorted { str($0["name"]).lowercased() < str($1["name"]).lowercased() }
}

/// Runs every policy and label query on this Mac. Needs root. A query that returns
/// a row passes, which is how Fleet scores policies and dynamic labels.
func runChecks(device: [String: Any]?, knowledge: Knowledge) -> [String: Any] {
    var pol: [String: Any] = [:], lab: [String: Any] = [:]
    guard let inst = fleetInstance() else { return ["ran_at": Int(Date().timeIntervalSince1970), "policies": pol, "labels": lab, "error": "fleetd's osquery is not running"] }
    func check(_ sql: String) -> [String: Any] {
        let r = runLocalSQL(sql, binary: inst.binary, socket: inst.socket)
        if let rows = r.rows { return ["result": rows.isEmpty ? "fail" : "pass", "rows": rows.count, "ms": r.ms] }
        return ["result": "error", "error": r.error ?? "", "ms": r.ms]
    }
    for p in assemblePolicies(device: device, knowledge: knowledge, checks: nil) {
        let q = str(p["query"]); if !q.isEmpty { pol[str(p["name"])] = check(q) }
    }
    for l in assembleLabels(device: device, knowledge: knowledge, checks: nil) {
        let q = str(l["query"]); if !q.isEmpty { lab[str(l["name"])] = check(q) }
    }
    return ["ran_at": Int(Date().timeIntervalSince1970), "policies": pol, "labels": lab]
}

func loadChecks() -> [String: Any]? {
    guard let d = try? Data(contentsOf: copyDir().appendingPathComponent("checks.json")) else { return nil }
    return (try? JSONSerialization.jsonObject(with: d)) as? [String: Any]
}

// MARK: - Device record

/// What Fleet stores about this Mac, grouped for people. Values come straight from Fleet.
func deviceRecord(_ device: [String: Any]?) -> [String: Any]? {
    guard let h = device?["host"] as? [String: Any] else { return nil }
    func pick(_ keys: [(String, String)]) -> [[String: Any]] {
        keys.compactMap { k, label in
            guard let v = h[k], !(v is NSNull), str(v) != "" else { return nil }
            return ["label": label, "value": v]
        }
    }
    let geo = h["geolocation"] as? [String: Any]
    var network = pick([("primary_ip", "Private IP address"), ("primary_mac", "MAC address"), ("public_ip", "Public IP address"), ("timezone", "Time zone")])
    if let geo { network.append(["label": "Location from public IP", "value": [str(geo["city_name"]), str(geo["country_iso"])].filter { !$0.isEmpty }.joined(separator: ", ")]) }
    let people = ((h["end_users"] as? [[String: Any]]) ?? []).flatMap { u -> [[String: Any]] in
        [["label": "Name from your identity provider", "value": str(u["idp_full_name"])],
         ["label": "Identity provider username", "value": str(u["idp_username"])],
         ["label": "Department", "value": str(u["idp_department"])],
         ["label": "Other emails", "value": ((u["other_emails"] as? [[String: Any]]) ?? []).map { str($0["email"]) }.joined(separator: ", ")]]
            .filter { str($0["value"]) != "" }
    } + ((h["users"] as? [[String: Any]]) ?? []).map { ["label": "Local account", "value": "\(str($0["username"])) (uid \(str($0["uid"])))"] }
    let software = ((h["software"] as? [[String: Any]]) ?? []).map { s -> [String: Any] in
        ["name": str(s["display_name"]).isEmpty ? str(s["name"]) : str(s["display_name"]), "version": str(s["version"]), "source": str(s["source"]),
         "last_opened_at": s["last_opened_at"] ?? NSNull(), "vulnerabilities": ((s["vulnerabilities"] as? [Any]) ?? []).count,
         "path": ((s["installed_paths"] as? [String]) ?? []).first ?? ""]
    }.sorted { str($0["name"]).lowercased() < str($1["name"]).lowercased() }
    let mdm = h["mdm"] as? [String: Any] ?? [:]
    let issues = h["issues"] as? [String: Any] ?? [:]
    return [
        "fleet": str(h["fleet_name"]),
        "sections": [
            ["title": "Identity", "items": pick([("display_name", "Name"), ("computer_name", "Computer name"), ("hostname", "Host name"), ("hardware_serial", "Serial number"), ("uuid", "Hardware UUID"), ("fleet_name", "Fleet")])],
            ["title": "People", "items": people],
            ["title": "Network", "items": network],
            ["title": "Hardware", "items": pick([("hardware_model", "Model"), ("cpu_brand", "Processor"), ("memory", "Memory (bytes)"), ("gigs_total_disk_space", "Disk size (GB)"), ("gigs_disk_space_available", "Disk free (GB)"), ("disk_encryption_enabled", "Disk encryption on")])],
            ["title": "System", "items": pick([("os_version", "macOS"), ("osquery_version", "osquery"), ("orbit_version", "fleetd"), ("fleet_desktop_version", "Fleet Desktop"), ("last_restarted_at", "Last restart"), ("last_enrolled_at", "Enrolled in Fleet"), ("seen_time", "Last seen by Fleet")])
                + [["label": "MDM", "value": [str(mdm["name"]), str(mdm["enrollment_status"])].filter { !$0.isEmpty }.joined(separator: ", ")]]],
            ["title": "Custom fields", "items": ((h["custom_host_vitals"] as? [[String: Any]]) ?? []).map { ["label": str($0["name"]), "value": str($0["value"])] }],
            ["title": "Issues Fleet tracks", "items": [
                ["label": "Failing policies", "value": issues["failing_policies_count"] ?? 0],
                ["label": "Hidden policies", "value": issues["hidden_policies_count"] ?? 0],
                ["label": "Critical vulnerabilities in installed software", "value": issues["critical_vulnerabilities_count"] ?? 0]]],
        ],
        "software": software,
        "software_count": software.count,
        "software_with_last_opened": software.filter { !($0["last_opened_at"] is NSNull) }.count,
    ]
}
