// Shared by the app and the CLI: finds osquery's data on this Mac, whoever runs
// osquery, parses it, and explains each report from the table guide.
import CryptoKit
import Foundation

let schemaVersion = 1
let logFiles = ["osqueryd.snapshots.log", "osqueryd.results.log"]

func appSupportDir() -> URL {
    FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/TransparencyHub")
}
func copyDir() -> URL { appSupportDir().appendingPathComponent("data") }

// MARK: - osquery instances

/// Reads the live schedule from a running osqueryd through its extension socket. Needs root.
func readLiveSchedule(binary: String, socket: String) -> [[String: Any]]? {
    guard FileManager.default.fileExists(atPath: socket) else { return nil }
    let r = runLocalSQL("SELECT name, query, interval, executions, last_executed, denylisted, output_size, wall_time_ms FROM osquery_schedule",
                        binary: binary, socket: socket)
    return r.rows
}

/// Runs one query inside a running osqueryd, so that instance's extension tables are available.
func runLocalSQL(_ sql: String, binary: String, socket: String, timeout: TimeInterval = 60) -> (rows: [[String: Any]]?, error: String?, ms: Int) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: binary)
    p.arguments = ["-S", "--connect", socket, "--json", sql]
    let out = Pipe(), err = Pipe()
    p.standardOutput = out; p.standardError = err
    let start = Date()
    guard (try? p.run()) != nil else { return (nil, "could not start osqueryd", 0) }
    let killer = DispatchWorkItem { if p.isRunning { p.terminate() } }
    DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: killer)
    let data = out.fileHandleForReading.readDataToEndOfFile()
    let errText = String(decoding: err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    p.waitUntilExit(); killer.cancel()
    let ms = Int(Date().timeIntervalSince(start) * 1000)
    // osqueryi prints a "Connected to extension socket" banner on stdout before the JSON.
    let text = String(decoding: data, as: UTF8.self)
    if let i = text.firstIndex(of: "["),
       let rows = (try? JSONSerialization.jsonObject(with: Data(text[i...].utf8))) as? [[String: Any]] {
        return (rows, nil, ms)
    }
    let msg = errText.split(separator: "\n").filter { !$0.contains("Connected to extension socket") }.joined(separator: " ")
    return (nil, msg.isEmpty ? (p.terminationStatus == 15 ? "timed out" : "no result") : String(msg.prefix(300)), ms)
}

/// A readable name for whoever runs this osquery: the catalog tool, the signer, or plain osquery.
func instanceName(_ o: [String: Any], catalog: Catalog) -> String {
    let ms = o["manager_signer"] as? [String: Any] ?? [:]
    let team = str(ms["team_id"])
    if let t = catalog.match(team: team, bundle: str(ms["identifier"])) { return str(t["name"]) }
    if !str(ms["org"]).isEmpty { return str(ms["org"]) }
    return "osquery"
}

// MARK: - Collecting (root)

/// Copies root-only data into `out` so the signed-in user can read it: the evidence
/// file, and for each osquery on the Mac its live schedule and result logs.
func collectOnce(out: URL, owner: String?) {
    let fm = FileManager.default
    try? fm.createDirectory(at: out, withIntermediateDirectories: true)
    // The full evidence scan reads code signatures and profiles, so refresh it every 5 minutes, not every pass.
    let evFile = out.appendingPathComponent("evidence.json")
    let age = (try? fm.attributesOfItem(atPath: evFile.path)[.modificationDate] as? Date).map { Date().timeIntervalSince($0) } ?? .infinity
    var ev: [String: Any] = ["osquery": osqueryInstances(processes())]
    if age > 300 {
        ev = collectEvidence()
        if let d = try? JSONSerialization.data(withJSONObject: ev) { try? d.write(to: evFile, options: .atomic) }
    }
    for o in (ev["osquery"] as? [[String: Any]]) ?? [] {
        let dir = out.appendingPathComponent("osquery/\(str(o["id"]))")
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        if let d = try? JSONSerialization.data(withJSONObject: o) { try? d.write(to: dir.appendingPathComponent("meta.json"), options: .atomic) }
        if let sched = readLiveSchedule(binary: str(o["binary"]), socket: str(o["socket"])),
           let data = try? JSONSerialization.data(withJSONObject: sched) {
            try? data.write(to: dir.appendingPathComponent("schedule.json"), options: .atomic)
        }
        for f in logFiles {
            if let d = try? Data(contentsOf: URL(fileURLWithPath: "\(str(o["logger_path"]))/\(f)")) {
                try? d.write(to: dir.appendingPathComponent(f), options: .atomic)
            }
        }
    }
    try? String(Int(Date().timeIntervalSince1970)).write(to: out.appendingPathComponent("collected_at"), atomically: true, encoding: .utf8)
    fleetCollect(out: out)
}

/// Hands the copied files to the signed-in user and keeps them private to that user.
func fixOwnership(_ out: URL, owner: String?) {
    if let owner {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/chown")
        p.arguments = ["-R", owner, out.path]
        try? p.run(); p.waitUntilExit()
    }
    let q = Process()
    q.executableURL = URL(fileURLWithPath: "/bin/chmod")
    q.arguments = ["-R", "go-rwx", out.path]
    try? q.run(); q.waitUntilExit()
}

// MARK: - Loading

struct Snapshot {
    var collectedAt: Int?
    var source: String          // "live" when read as root, "copy" otherwise
    var reports: [[String: Any]]
    var instances: [[String: Any]]
}

func str(_ v: Any?) -> String {
    switch v {
    case let s as String: return s
    case let n as NSNumber: return n.stringValue
    case is NSNull: return ""
    case nil: return ""
    default: return "\(v!)"
    }
}
func int(_ v: Any?) -> Int? { Int(str(v)) }

func parseName(_ name: String) -> (scope: String, title: String) {
    // Fleet writes pack/<Global|team-N>/<name>. Plain osquery packs write pack/<pack>/<name> or pack_<pack>_<name>.
    let re = try! NSRegularExpression(pattern: "^pack[/_](Global|team-(\\d+))[/_](.*)$", options: [.dotMatchesLineSeparators])
    let ns = name as NSString
    if let m = re.firstMatch(in: name, range: NSRange(location: 0, length: ns.length)) {
        let title = ns.substring(with: m.range(at: 3))
        if m.range(at: 2).location != NSNotFound { return ("Team " + ns.substring(with: m.range(at: 2)), title) }
        return ("All hosts", title)
    }
    let parts = name.split(separator: "/", maxSplits: 2).map(String.init)
    if parts.count == 3, parts[0] == "pack" { return ("Pack " + parts[1], parts[2]) }
    return ("Scheduled", name)
}

func humanInterval(_ sec: Int?) -> String {
    guard let sec, sec > 0 else { return "not scheduled" }
    for (unit, size) in [("day", 86400), ("hour", 3600), ("minute", 60)] where sec >= size && sec % size == 0 {
        let n = sec / size
        return n == 1 ? "every \(unit)" : "every \(n) \(unit)s"
    }
    return "every \(sec) seconds"
}

func rowKey(_ r: [String: Any]) -> String {
    let d = (try? JSONSerialization.data(withJSONObject: r, options: .sortedKeys)) ?? Data()
    return String(decoding: d, as: UTF8.self)
}

func loadSnapshot(knowledge: Knowledge, catalog: Catalog = Catalog.load()) -> Snapshot {
    let live = getuid() == 0
    // Each osquery instance: as root read it in place, otherwise read the collector's copy.
    var instances: [(meta: [String: Any], dir: URL, schedule: [[String: Any]])] = []
    if live {
        for o in osqueryInstances(processes()) {
            instances.append((o, URL(fileURLWithPath: str(o["logger_path"])),
                              readLiveSchedule(binary: str(o["binary"]), socket: str(o["socket"])) ?? []))
        }
    } else {
        let base = copyDir().appendingPathComponent("osquery")
        for id in (try? FileManager.default.contentsOfDirectory(atPath: base.path)) ?? [] {
            let dir = base.appendingPathComponent(id)
            guard let m = (try? Data(contentsOf: dir.appendingPathComponent("meta.json"))).flatMap({ (try? JSONSerialization.jsonObject(with: $0)) as? [String: Any] }) else { continue }
            let text = (try? String(contentsOf: dir.appendingPathComponent("schedule.json"), encoding: .utf8)) ?? "[]"
            let s = text.firstIndex(of: "[").flatMap { (try? JSONSerialization.jsonObject(with: Data(text[$0...].utf8))) as? [[String: Any]] } ?? []
            instances.append((m, dir, s))
        }
    }

    struct Run { var time: Int; var rows: [[String: Any]]; var raw: String }
    var reports: [[String: Any]] = []
    for inst in instances {
        let instName = instanceName(inst.meta, catalog: catalog)
        var runs: [String: [Run]] = [:]
        for f in logFiles {
            guard let text = try? String(contentsOf: inst.dir.appendingPathComponent(f), encoding: .utf8) else { continue }
            for line in text.split(separator: "\n") {
                guard let obj = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any],
                      let name = obj["name"] as? String else { continue }
                // Snapshot logging sends the whole result; differential sends one row per line.
                let rows = (obj["snapshot"] as? [[String: Any]]) ?? [(obj["columns"] as? [String: Any]) ?? [:]]
                runs[name, default: []].append(Run(time: int(obj["unixTime"]) ?? 0, rows: rows, raw: String(line)))
            }
        }
        var byName: [String: [String: Any]] = [:]
        for s in inst.schedule { if let n = s["name"] as? String { byName[n] = s } }
        for n in runs.keys where byName[n] == nil { byName[n] = [:] }

        for (name, s) in byName {
            let (scope, title) = parseName(name)
            let history = (runs[name] ?? []).sorted { $0.time < $1.time }
            let latest = history.last
            let prev = history.count > 1 ? history[history.count - 2] : nil
            var added: [[String: Any]] = [], removed: [[String: Any]] = []
            if let latest, let prev {
                let a = Dictionary(latest.rows.map { (rowKey($0), $0) }, uniquingKeysWith: { x, _ in x })
                let b = Dictionary(prev.rows.map { (rowKey($0), $0) }, uniquingKeysWith: { x, _ in x })
                added = a.filter { b[$0.key] == nil }.map(\.value)
                removed = b.filter { a[$0.key] == nil }.map(\.value)
            }
            let interval = int(s["interval"])
            let query = str(s["query"])
            let rows = latest?.rows ?? []
            var r: [String: Any] = [
                "name": name, "title": title, "scope": scope,
                "instance": instName, "instance_id": str(inst.meta["id"]),
                "scheduled": !s.isEmpty,
                "query": query,
                "interval_seconds": interval as Any,
                "interval": humanInterval(interval),
                "executions": int(s["executions"]) as Any,
                "wall_time_ms": int(s["wall_time_ms"]) as Any,
                "denylisted": str(s["denylisted"]) == "1",
                "logged_runs": history.count,
                "last_result_at": latest?.time as Any,
                "rows": rows.count,
                "latest_rows": rows,
                "added": Array(added.prefix(200)),
                "removed": Array(removed.prefix(200)),
                "history": history.suffix(60).map { ["t": $0.time, "n": $0.rows.count] },
                "payload": latest?.raw ?? "",
            ]
            r["explanation"] = knowledge.explain(title: title, query: query, rows: rows, interval: interval)
            r["published"] = knowledge.published(title: title, query: query, interval: interval) as Any
            reports.append(r)
        }
    }
    reports.sort { a, b in
        let ka = "\(a["instance"]!)\u{0}\(a["scope"]!)\u{0}\(str(a["title"]).lowercased())"
        let kb = "\(b["instance"]!)\u{0}\(b["scope"]!)\u{0}\(str(b["title"]).lowercased())"
        return ka < kb
    }
    let collected: Int? = live ? Int(Date().timeIntervalSince1970)
        : (try? String(contentsOf: copyDir().appendingPathComponent("collected_at"), encoding: .utf8))
            .flatMap { Int($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
    return Snapshot(collectedAt: collected, source: live ? "live" : "copy", reports: reports,
                    instances: instances.map { var m = $0.meta; m["name"] = instanceName($0.meta, catalog: catalog); m.removeValue(forKey: "flags"); return m })
}

// MARK: - Explaining

let levelRank = ["low": 0, "medium": 1, "high": 2]

struct Knowledge {
    let raw: [String: Any]
    let tables: [String: [String: String]]
    let themes: [String: [String: String]]
    let levels: [String: String]
    let path: String
    var publishedReports: [String: [String: Any]] = [:]
    var publishedPolicies: [[String: Any]] = []
    var publishedLabels: [String: [String: Any]] = [:]
    var publishedSources: [[String: Any]] = []
    var publishedPath = "built-in"

    /// An admin can replace the built-in files by placing knowledge.json or
    /// published.json in /Library/Application Support/TransparencyHub, for example with a Fleet script.
    static func load() -> Knowledge {
        func firstFile(_ name: String) -> (Data, String)? {
            for p in ["/Library/Application Support/TransparencyHub/\(name)", appSupportDir().appendingPathComponent(name).path] {
                if let d = FileManager.default.contents(atPath: p) { return (d, p) }
            }
            return nil
        }
        var k: Knowledge = firstFile("knowledge.json").flatMap { Knowledge(data: $0.0, path: $0.1) }
            ?? Knowledge(data: Data(builtinKnowledgeJSON.utf8), path: "built-in")!
        let (rd, rp) = firstFile("published.json") ?? (Data(builtinPublishedJSON.utf8), "built-in")
        if let obj = (try? JSONSerialization.jsonObject(with: rd)) as? [String: Any] {
            k.publishedReports = (obj["reports"] as? [String: [String: Any]]) ?? [:]
            k.publishedPolicies = (obj["policies"] as? [[String: Any]]) ?? []
            k.publishedLabels = (obj["labels"] as? [String: [String: Any]]) ?? [:]
            k.publishedSources = (obj["sources"] as? [[String: Any]]) ?? []
            k.publishedPath = rp
        }
        return k
    }

    /// What the organization's GitOps repository says about a report, and whether
    /// the SQL running on this Mac is the SQL published there.
    func published(title: String, query: String, interval: Int?) -> [String: Any]? {
        guard let p = publishedReports[title] else { return nil }
        var out = p
        out.removeValue(forKey: "query_sha256")
        if query.isEmpty {
            out["sql_matches"] = NSNull()
        } else {
            out["sql_matches"] = sha256Hex(normalizeSQL(query)) == str(p["query_sha256"])
        }
        out["interval_matches"] = interval.map { $0 == int(p["interval"]) } as Any
        return out
    }

    init?(data: Data, path: String) {
        guard let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        raw = obj
        tables = (obj["tables"] as? [String: [String: String]]) ?? [:]
        themes = (obj["themes"] as? [String: [String: String]]) ?? [:]
        levels = (obj["levels"] as? [String: String]) ?? [:]
        self.path = path
    }

    func tablesIn(_ sql: String) -> [String] {
        // Drop comments and string literals so words inside them are not read as tables.
        var s = sql.replacingOccurrences(of: "--[^\n]*", with: " ", options: .regularExpression)
        s = s.replacingOccurrences(of: "/\\*[\\s\\S]*?\\*/", with: " ", options: .regularExpression)
        s = s.replacingOccurrences(of: "'(?:[^']|'')*'", with: "''", options: .regularExpression)
        let ns = s as NSString
        let cte = try! NSRegularExpression(pattern: "(?i)(?:\\bwith\\s+(?:recursive\\s+)?|,\\s*)([a-z_][a-z0-9_]*)\\s+as\\s*\\(")
        let ctes = Set(cte.matches(in: s, range: NSRange(location: 0, length: ns.length)).map { ns.substring(with: $0.range(at: 1)).lowercased() })
        let re = try! NSRegularExpression(pattern: "(?i)\\b(?:from|join)\\s+([a-z_][a-z0-9_]*)\\s*(\\()?")
        var out: [String] = []
        for m in re.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
            let t = ns.substring(with: m.range(at: 1)).lowercased()
            // A name followed by "(" is a function such as json_each, not a table.
            if m.range(at: 2).location != NSNotFound || ctes.contains(t) || out.contains(t) { continue }
            out.append(t)
        }
        return out
    }

    func explain(title: String, query: String, rows: [[String: Any]], interval: Int?) -> [String: Any] {
        let found = tablesIn(query)
        let known = found.filter { tables[$0] != nil }
        let unknown = found.filter { tables[$0] == nil }
        let columns = Set(rows.flatMap { $0.keys })

        // The report title states the admin's intent, so it beats the table for the theme.
        var theme: String?
        for h in (raw["title_hints"] as? [[String: String]]) ?? [] {
            if let m = h["match"], title.range(of: m, options: [.regularExpression, .caseInsensitive]) != nil { theme = h["theme"]; break }
        }
        if theme == nil {
            var count: [String: Int] = [:]
            for t in known { count[tables[t]!["theme"] ?? "other", default: 0] += 1 }
            // Most common theme wins. On a tie, the table named first in the SQL wins.
            var best = 0
            for t in known {
                let th = tables[t]!["theme"] ?? "other"
                if count[th]! > best { theme = th; best = count[th]! }
            }
        }
        let themeKey = theme ?? "other"

        var level = known.map { tables[$0]!["level"] ?? "low" }.max { levelRank[$0]! < levelRank[$1]! } ?? "low"
        var notes: [String] = []
        for rule in (raw["columns"] as? [[String: String]]) ?? [] {
            guard let m = rule["match"], let note = rule["note"],
                  columns.contains(where: { $0.range(of: m, options: [.regularExpression, .caseInsensitive]) != nil }) else { continue }
            notes.append(note)
            if let l = rule["level"], levelRank[l]! > levelRank[level]! { level = l }
        }

        // Helper tables such as users only scope the query, so leave them out of the sentence when there are others.
        let helpers: Set<String> = ["users", "groups", "user_groups", "file", "os_version", "uptime"]
        let main = known.filter { !helpers.contains($0) }.isEmpty ? known : known.filter { !helpers.contains($0) }
        let reads = uniq(main.compactMap { tables[$0]?["reads"] })
        let purposes = uniq(main.compactMap { tables[$0]?["purpose"] })
        let cannot = uniq(main.compactMap { tables[$0]?["cannot_see"] })

        var source = "guide"
        var sentence: String
        let found_ = rows.count == 1 ? "1 row" : "\(rows.count) rows"
        if !reads.isEmpty {
            sentence = "Looks at " + joinList(reads) + "."
        } else if !columns.isEmpty {
            source = "columns"
            let cols = columns.sorted().prefix(8).joined(separator: ", ")
            sentence = "Returns these fields: \(cols)."
        } else {
            source = "none"
            sentence = "No details yet. The report has not sent a result."
        }
        let schedule = interval.map { humanInterval($0) } ?? "no longer scheduled"
        return [
            "theme": themeKey,
            "theme_label": themes[themeKey]?["label"] ?? "Other",
            "level": level,
            "level_meaning": levels[level] ?? "",
            "sentence": sentence,
            "schedule": schedule,
            "found": "Last result: \(found_).",
            "reads": reads,
            "purpose": purposes,
            "cannot_see": cannot,
            "data_notes": notes,
            "tables": known,
            "tables_not_in_guide": unknown,
            "source": source,
        ]
    }
}

/// Must match import-gitops.sh: collapse whitespace, drop trailing semicolons.
func normalizeSQL(_ q: String) -> String {
    var s = q.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
    while s.hasSuffix(";") { s.removeLast() }
    return s.trimmingCharacters(in: .whitespaces)
}

func sha256Hex(_ s: String) -> String {
    SHA256.hash(data: Data(s.utf8)).map { String(format: "%02x", $0) }.joined()
}

func uniq(_ a: [String]) -> [String] { var seen = Set<String>(); return a.filter { seen.insert($0).inserted } }
func joinList(_ a: [String]) -> String {
    switch a.count {
    case 0: return ""
    case 1: return a[0]
    // Guide phrases contain commas, so semicolons keep the items apart.
    default: return a.dropLast().joined(separator: "; ") + "; plus " + a.last!
    }
}

// MARK: - Summary

func summarize(_ snap: Snapshot, knowledge: Knowledge) -> [String: Any] {
    let live = snap.reports.filter { $0["scheduled"] as? Bool == true }
    var themes: [String: [String: Any]] = [:]
    var perDay = 0.0
    var levelCounts = ["low": 0, "medium": 0, "high": 0]
    for r in live {
        let e = r["explanation"] as! [String: Any]
        let key = e["theme"] as! String
        let runs = (r["interval_seconds"] as? Int).map { $0 > 0 ? 86400.0 / Double($0) : 0 } ?? 0
        perDay += runs
        levelCounts[e["level"] as! String, default: 0] += 1
        var t = themes[key] ?? ["theme": key, "label": e["theme_label"]!, "blurb": knowledge.themes[key]?["blurb"] ?? "", "reports": 0, "runs_per_day": 0.0, "level": "low"]
        t["reports"] = (t["reports"] as! Int) + 1
        t["runs_per_day"] = (t["runs_per_day"] as! Double) + runs
        if levelRank[e["level"] as! String]! > levelRank[t["level"] as! String]! { t["level"] = e["level"] }
        themes[key] = t
    }
    let sortedThemes = themes.values.sorted { ($0["reports"] as! Int) > ($1["reports"] as! Int) }
        .map { t -> [String: Any] in var t = t; t["runs_per_day"] = Int((t["runs_per_day"] as! Double).rounded()); return t }
    return [
        "schema_version": schemaVersion,
        "collected_at": snap.collectedAt as Any,
        "source": snap.source,
        "reports_scheduled": live.count,
        "reports_not_scheduled": snap.reports.count - live.count,
        "runs_per_day": Int(perDay.rounded()),
        "rows_in_latest_results": live.reduce(0) { $0 + ($1["rows"] as! Int) },
        "levels": levelCounts,
        "themes": sortedThemes,
        "knowledge": knowledge.path,
    ]
}

/// Everything the page needs. The app sends it over the bridge; `thub ui-data` prints it.
func uiPayload(knowledge: Knowledge, mode: String) -> [String: Any] {
    let catalog = Catalog.load()
    let snap = loadSnapshot(knowledge: knowledge, catalog: catalog)
    let fleet = fleetPresent()
    let device = fleet ? loadDevice() : nil, checks = fleet ? loadChecks() : nil
    return [
        "agents": buildAgents(loadEvidence(), catalog: catalog),
        "categories": catalog.categories,
        "instances": snap.instances,
        "fleet": fleet,
        "summary": summarize(snap, knowledge: knowledge),
        "reports": snap.reports,
        "policies": device == nil ? [] : assemblePolicies(device: device, knowledge: knowledge, checks: checks),
        "labels": device == nil ? [] : assembleLabels(device: device, knowledge: knowledge, checks: checks),
        "device": deviceRecord(device) as Any,
        "checks_ran_at": checks?["ran_at"] as Any,
        "sources": knowledge.publishedSources,
        "levels": knowledge.levels,
        "themes": knowledge.themes,
        "ai_available": findClaude() != nil,
        "mode": mode,
    ]
}

func findClaude() -> String? {
    let home = FileManager.default.homeDirectoryForCurrentUser.path
    for p in ["\(home)/.local/bin/claude", "\(home)/.claude/local/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude"]
    where FileManager.default.isExecutableFile(atPath: p) { return p }
    return nil
}
