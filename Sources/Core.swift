// Shared by the app and the CLI: finds osquery's data on this Mac, whoever runs
// osquery, parses it, and explains each report from the table guide.
import CryptoKit
import Foundation

let schemaVersion = 1
let logFiles = ["osqueryd.snapshots.log", "osqueryd.results.log"]

func appSupportDir() -> URL {
    // THUB_HOME points the app at another folder, such as the demo data used for screenshots.
    if let h = ProcessInfo.processInfo.environment["THUB_HOME"] { return URL(fileURLWithPath: h) }
    return FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/TransparencyHub")
}
func copyDir() -> URL { appSupportDir().appendingPathComponent("data") }

/// Where the optional background helper (the TransparencyHub-Helper .pkg) keeps a copy that every
/// local user can read, so osquery reports show without an administrator password. THUB_SHARED_DIR
/// overrides it for tests; with THUB_HOME set and no override, there is no shared folder.
func sharedDir() -> URL? {
    let env = ProcessInfo.processInfo.environment
    if let s = env["THUB_SHARED_DIR"] { return URL(fileURLWithPath: s) }
    if env["THUB_HOME"] != nil { return nil }
    return URL(fileURLWithPath: "/Library/Application Support/TransparencyHub/data")
}

func collectedAt(_ dir: URL) -> Int? {
    (try? String(contentsOf: dir.appendingPathComponent("collected_at"), encoding: .utf8))
        .flatMap { Int($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
}

/// The copy to read: the helper's shared folder or the app's own (from Unlock osquery), whichever is newer.
func readDir() -> URL {
    let own = copyDir()
    guard let shared = sharedDir(), let s = collectedAt(shared) else { return own }
    return s >= (collectedAt(own) ?? 0) ? shared : own
}

// MARK: - osquery instances

/// Reads the live schedule from a running osqueryd through its extension socket. Needs root.
func readLiveSchedule(binary: String, socket: String) -> [[String: Any]]? {
    guard FileManager.default.fileExists(atPath: socket) else { return nil }
    let r = runLocalSQL("SELECT name, query, interval, executions, last_executed, denylisted, output_size, wall_time_ms FROM osquery_schedule",
                        binary: binary, socket: socket)
    return r.rows
}

func readPacks(binary: String, socket: String) -> [String]? {
    guard FileManager.default.fileExists(atPath: socket) else { return nil }
    return runLocalSQL("SELECT name FROM osquery_packs", binary: binary, socket: socket).rows?.map { str($0["name"]) }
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
    if let t = catalog.match(team: team, bundle: str(ms["identifier"]), path: str(o["manager_path"])) { return str(t["name"]) }
    if !str(ms["org"]).isEmpty { return str(ms["org"]) }
    return "osquery"
}

// MARK: - On-demand (distributed) queries

/// osquery's own status logs, newest last. They are small, so keep the last 30.
func statusLogFiles(_ dir: String) -> [String] {
    let files = (try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []
    return Array(files.filter { $0.range(of: "^osqueryd\\.(INFO|WARNING|ERROR)\\.\\d{8}-", options: .regularExpression) != nil }.sorted().suffix(30))
}

/// Names on-demand queries with the patterns tools document in the catalog. Unknown names stay as they are.
func classifyOnDemand(_ name: String, catalog: Catalog) -> (kind: String, label: String) {
    for t in catalog.tools {
        for p in (t["query_names"] as? [[String: String]]) ?? [] {
            guard let re = p["pattern"], let kind = p["kind"],
                  let rx = try? NSRegularExpression(pattern: re),
                  let m = rx.firstMatch(in: name, range: NSRange(location: 0, length: (name as NSString).length)) else { continue }
            let tail = m.numberOfRanges > 1 ? (name as NSString).substring(with: m.range(at: 1)) : name
            return (kind, Int(tail) != nil ? "#\(tail)" : tail.replacingOccurrences(of: "_", with: " "))
        }
    }
    return ("On-demand query", name)
}

/// On-demand queries that osquery mentions in its status logs. osquery logs a query's name
/// when it fails, and every query when the distributed_loginfo flag is on.
func onDemandQueries(in dir: URL, catalog: Catalog) -> [[String: Any]] {
    let lineRe = try! NSRegularExpression(pattern: "^([IWE])(\\d{2})(\\d{2}) (\\d{2}:\\d{2}:\\d{2})\\.\\d+ .*?\\] (Error executing|Executing)? ?distributed query:? ([A-Za-z0-9_.-]+):? ?(.*)$")
    var byName: [String: [String: Any]] = [:]
    let fmt = DateFormatter(); fmt.dateFormat = "yyyyMMdd HH:mm:ss"; fmt.timeZone = .current
    for f in (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? [] where f.hasPrefix("osqueryd.") && f.range(of: "\\.\\d{8}-", options: .regularExpression) != nil {
        // glog lines carry month and day but no year, so take the year from the file name.
        let year = f.range(of: "\\d{8}", options: .regularExpression).map { String(f[$0].prefix(4)) } ?? "1970"
        guard let text = try? String(contentsOf: dir.appendingPathComponent(f), encoding: .utf8) else { continue }
        for line in text.split(separator: "\n") where line.contains("distributed query") {
            let l = String(line), ns = l as NSString
            guard let m = lineRe.firstMatch(in: l, range: NSRange(location: 0, length: ns.length)) else { continue }
            let name = ns.substring(with: m.range(at: 6))
            let rest = m.range(at: 7).location == NSNotFound ? "" : ns.substring(with: m.range(at: 7))
            let isError = ns.substring(with: m.range(at: 1)) == "E" || (m.range(at: 5).location != NSNotFound && ns.substring(with: m.range(at: 5)) == "Error executing")
            let t = fmt.date(from: "\(year)\(ns.substring(with: m.range(at: 2)))\(ns.substring(with: m.range(at: 3))) \(ns.substring(with: m.range(at: 4)))").map { Int($0.timeIntervalSince1970) } ?? 0
            var item = byName[name] ?? { let c = classifyOnDemand(name, catalog: catalog); return ["name": name, "kind": c.kind, "label": c.label, "seen": 0, "errors": 0, "first_seen": t, "last_seen": t] }()
            item["seen"] = (item["seen"] as! Int) + 1
            item["first_seen"] = min(item["first_seen"] as! Int, t); item["last_seen"] = max(item["last_seen"] as! Int, t)
            if isError { item["errors"] = (item["errors"] as! Int) + 1; item["last_error"] = rest }
            // With distributed_loginfo some builds log the SQL after the name.
            else if rest.range(of: "^\\s*(SELECT|WITH)\\b", options: [.regularExpression, .caseInsensitive]) != nil { item["sql"] = rest }
            byName[name] = item
        }
    }
    return byName.values.sorted { ($0["last_seen"] as! Int) > ($1["last_seen"] as! Int) }
}

// MARK: - Collecting (root)

/// Copies root-only data into `out` so the signed-in user can read it: the evidence
/// file, and for each osquery on the Mac its live schedule and result logs.
func collectOnce(out: URL, owner: String?, forceEvidence: Bool = false) {
    let fm = FileManager.default
    try? fm.createDirectory(at: out, withIntermediateDirectories: true)
    // The full evidence scan reads code signatures and profiles, so refresh it every 5 minutes or on explicit refresh.
    let evFile = out.appendingPathComponent("evidence.json")
    let age = (try? fm.attributesOfItem(atPath: evFile.path)[.modificationDate] as? Date).map { Date().timeIntervalSince($0) } ?? .infinity
    var ev: [String: Any] = ["osquery": osqueryInstances(processes())]
    if forceEvidence || age > 300 {
        ev = collectEvidence()
        if let d = try? JSONSerialization.data(withJSONObject: ev) { try? d.write(to: evFile, options: .atomic) }
    }
    let osqBase = out.appendingPathComponent("osquery")
    var activeIDs = Set<String>()
    for o in (ev["osquery"] as? [[String: Any]]) ?? [] {
        let id = str(o["id"])
        activeIDs.insert(id)
        let dir = osqBase.appendingPathComponent(id)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        if let d = try? JSONSerialization.data(withJSONObject: o) { try? d.write(to: dir.appendingPathComponent("meta.json"), options: .atomic) }
        if let sched = readLiveSchedule(binary: str(o["binary"]), socket: str(o["socket"])),
           let data = try? JSONSerialization.data(withJSONObject: sched) {
            try? data.write(to: dir.appendingPathComponent("schedule.json"), options: .atomic)
        }
        if let packs = readPacks(binary: str(o["binary"]), socket: str(o["socket"])),
           let data = try? JSONSerialization.data(withJSONObject: packs) {
            try? data.write(to: dir.appendingPathComponent("packs.json"), options: .atomic)
        }
        for f in logFiles + statusLogFiles(str(o["logger_path"])) {
            if let d = try? Data(contentsOf: URL(fileURLWithPath: "\(str(o["logger_path"]))/\(f)")) {
                try? d.write(to: dir.appendingPathComponent(f), options: .atomic)
            }
        }
    }
    for oldID in (try? fm.contentsOfDirectory(atPath: osqBase.path)) ?? [] where !activeIDs.contains(oldID) {
        try? fm.removeItem(at: osqBase.appendingPathComponent(oldID))
    }
    try? String(Int(Date().timeIntervalSince1970)).write(to: out.appendingPathComponent("collected_at"), atomically: true, encoding: .utf8)
}

/// Hands the copied files to the signed-in user and keeps them private to that user.
func fixOwnership(_ out: URL, owner: String?, shared: Bool = false) {
    if shared {
        // The helper's copy: owned by root, readable by local users (group staff), never by others.
        for (tool, args) in [("/usr/sbin/chown", ["-R", "root:staff", out.path]), ("/bin/chmod", ["-R", "u=rwX,g=rX,o=", out.path])] {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: tool)
            p.arguments = args
            try? p.run(); p.waitUntilExit()
        }
        return
    }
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

func parseName(_ name: String, packs: [String] = []) -> (scope: String, title: String) {
    // osquery names pack queries pack_<pack>_<query>. Pack names can contain underscores,
    // so match the real pack names from osquery_packs, longest first.
    for p in packs.sorted(by: { $0.count > $1.count }) where !p.isEmpty {
        for prefix in ["pack_\(p)_", "pack/\(p)/"] where name.hasPrefix(prefix) {
            if p == "Global" { return ("All hosts", String(name.dropFirst(prefix.count))) }
            if p.hasPrefix("team-") { return ("Team " + p.dropFirst(5), String(name.dropFirst(prefix.count))) }
            return ("Pack " + p, String(name.dropFirst(prefix.count)))
        }
    }
    // Some servers name packs Global or team-<N>. Plain osquery packs write pack/<pack>/<name> or pack_<pack>_<name>.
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
    var instances: [(meta: [String: Any], dir: URL, schedule: [[String: Any]]?, packs: [String])] = []
    if live {
        for o in osqueryInstances(processes()) {
            instances.append((o, URL(fileURLWithPath: str(o["logger_path"])),
                              readLiveSchedule(binary: str(o["binary"]), socket: str(o["socket"])),
                              readPacks(binary: str(o["binary"]), socket: str(o["socket"])) ?? []))
        }
    } else {
        var seenIDs = Set<String>()
        let base = readDir().appendingPathComponent("osquery")
        for id in (try? FileManager.default.contentsOfDirectory(atPath: base.path)) ?? [] {
            let dir = base.appendingPathComponent(id)
            guard let m = (try? Data(contentsOf: dir.appendingPathComponent("meta.json"))).flatMap({ (try? JSONSerialization.jsonObject(with: $0)) as? [String: Any] }) else { continue }
            let text = try? String(contentsOf: dir.appendingPathComponent("schedule.json"), encoding: .utf8)
            let s = text.flatMap { t in t.firstIndex(of: "[").flatMap { (try? JSONSerialization.jsonObject(with: Data(t[$0...].utf8))) as? [[String: Any]] } }
            let packs = (try? Data(contentsOf: dir.appendingPathComponent("packs.json"))).flatMap { (try? JSONSerialization.jsonObject(with: $0)) as? [String] } ?? []
            seenIDs.insert(str(m["id"]))
            instances.append((m, dir, s, packs))
        }
        // Standard users can still detect running osquery processes, read world-readable status logs,
        // and discover whether schedules/logs require administrator unlock.
        if ProcessInfo.processInfo.environment["THUB_HOME"] == nil {
            for o in osqueryInstances(processes()) {
                let id = str(o["id"])
                guard !seenIDs.contains(id) else { continue }
                let socket = str(o["socket"])
                let binary = str(o["binary"])
                instances.append((o, URL(fileURLWithPath: str(o["logger_path"])),
                                  readLiveSchedule(binary: binary, socket: socket),
                                  readPacks(binary: binary, socket: socket) ?? []))
            }
        }
    }

    struct Run { var time: Int; var rows: [[String: Any]]; var raw: String }
    var reports: [[String: Any]] = []
    // Two instances from the same tool get their server or config folder added to the name.
    let baseNames = instances.map { instanceName($0.meta, catalog: catalog) }
    func displayName(_ i: Int) -> String {
        let base = baseNames[i]
        guard baseNames.filter({ $0 == base }).count > 1 else { return base }
        let m = instances[i].meta, flags = m["flags"] as? [String: String] ?? [:]
        let detail = str(m["server"]).isEmpty ? ((flags["config_path"] ?? str(m["socket"])) as NSString).deletingLastPathComponent.split(separator: "/").suffix(2).joined(separator: "/") : str(m["server"])
        return "\(base) (\(detail))"
    }
    for (idx, inst) in instances.enumerated() {
        let instName = displayName(idx)
        let scheduleKnown = inst.schedule != nil
        var runs: [String: [Run]] = [:]
        // Differential lines: one per added or removed row, batched by the run that produced them.
        var diffs: [String: [(time: Int, batch: String, action: String, row: [String: Any], raw: String)]] = [:]
        for f in logFiles {
            guard let text = try? String(contentsOf: inst.dir.appendingPathComponent(f), encoding: .utf8) else { continue }
            for line in text.split(separator: "\n") {
                guard let obj = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any],
                      let name = obj["name"] as? String else { continue }
                let time = int(obj["unixTime"]) ?? 0
                if let snap = obj["snapshot"] as? [[String: Any]] {
                    runs[name, default: []].append(Run(time: time, rows: snap, raw: String(line)))
                } else if let cols = obj["columns"] as? [String: Any] {
                    diffs[name, default: []].append((time, "\(time)-\(str(obj["epoch"]))-\(str(obj["counter"]))", str(obj["action"]), cols, String(line)))
                } else if let batch = obj["diffResults"] as? [String: Any] {
                    // Batched event format: one line holds every added and removed row.
                    for (action, key) in [("removed", "removed"), ("added", "added")] {
                        for row in (batch[key] as? [[String: Any]]) ?? [] {
                            diffs[name, default: []].append((time, "\(time)-\(str(obj["epoch"]))-\(str(obj["counter"]))", action, row, String(line)))
                        }
                    }
                }
            }
        }
        // Replay additions and removals so each run shows the full result, as a snapshot would.
        for (name, lines) in diffs {
            // Identical rows can appear more than once (an IPv4 and an IPv6 listener), so count them.
            var state: [String: (row: [String: Any], count: Int)] = [:]
            var order: [String] = []
            var grouped: [String: [(time: Int, batch: String, action: String, row: [String: Any], raw: String)]] = [:]
            for l in lines.sorted(by: { $0.time < $1.time }) {
                if grouped[l.batch] == nil { order.append(l.batch) }
                grouped[l.batch, default: []].append(l)
            }
            for b in order {
                let ls = grouped[b]!
                for l in ls {
                    let k = rowKey(l.row)
                    let n = (state[k]?.count ?? 0) + (l.action == "removed" ? -1 : 1)
                    state[k] = n > 0 ? (l.row, n) : nil
                }
                runs[name, default: []].append(Run(time: ls[0].time, rows: state.values.flatMap { Array(repeating: $0.row, count: $0.count) },
                                                   raw: ls.map(\.raw).joined(separator: "\n")))
            }
        }
        var byName: [String: [String: Any]] = [:]
        for s in inst.schedule ?? [] { if let n = s["name"] as? String { byName[n] = s } }
        for n in runs.keys where byName[n] == nil { byName[n] = [:] }

        for (name, s) in byName {
            let (scope, title) = parseName(name, packs: inst.packs)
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
                // When the schedule cannot be read, a report with results still ran, so do not call it retired.
                "scheduled": !s.isEmpty || (!scheduleKnown && !history.isEmpty),
                "schedule_known": scheduleKnown,
                "query": query,
                "interval_seconds": interval as Any,
                "interval": scheduleKnown ? humanInterval(interval) : "schedule unknown",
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
            reports.append(r)
        }
    }
    reports.sort { a, b in
        let ka = "\(a["instance"]!)\u{0}\(a["scope"]!)\u{0}\(str(a["title"]).lowercased())"
        let kb = "\(b["instance"]!)\u{0}\(b["scope"]!)\u{0}\(str(b["title"]).lowercased())"
        return ka < kb
    }
    let collected: Int? = live ? Int(Date().timeIntervalSince1970)
        : collectedAt(readDir())
    return Snapshot(collectedAt: collected, source: live ? "live" : "copy", reports: reports,
                    instances: instances.enumerated().map { idx, inst in
                        var m = inst.meta
                        let flags = m["flags"] as? [String: String] ?? [:]
                        let scheduleReadable = inst.schedule != nil
                        let resultsReadable = logFiles.contains { FileManager.default.isReadableFile(atPath: inst.dir.appendingPathComponent($0).path) }
                        m["name"] = displayName(idx)
                        m["schedule_readable"] = scheduleReadable
                        m["results_readable"] = resultsReadable
                        m["needs_admin"] = !scheduleReadable && !resultsReadable
                        // Only osquery's filesystem logger keeps results on the Mac.
                        m["results_on_disk"] = str(m["logger_plugin"]).split(separator: ",").contains("filesystem")
                        let plugin = str(m["config_plugin"])
                        m["config"] = !str(m["server"]).isEmpty ? str(m["server"])
                            : plugin == "filesystem" ? (flags["config_path"] ?? "/var/osquery/osquery.conf")
                            : "\(plugin) plugin, served by \(m["name"]!)"
                        m["on_demand"] = onDemandQueries(in: inst.dir, catalog: catalog)
                        // What the catalog says about how this tool runs osquery, if anything.
                        let ms = inst.meta["manager_signer"] as? [String: Any] ?? [:], os = inst.meta["signer"] as? [String: Any] ?? [:]
                        let tool = catalog.match(team: str(ms["team_id"]), bundle: str(ms["identifier"]), path: str(inst.meta["manager_path"]))
                            ?? catalog.match(team: str(os["team_id"]), path: str(inst.meta["binary"]))
                        m["note"] = str(tool?["osquery_note"])
                        // osquery leaves distributed queries off unless told otherwise.
                        m["on_demand_enabled"] = flags["disable_distributed"] == "false"
                        m["on_demand_logging"] = flags["distributed_loginfo"] == "true"
                        m["on_demand_interval"] = int(flags["distributed_interval"]) ?? 60
                        m.removeValue(forKey: "flags")
                        return m
                    })
}

// MARK: - Explaining

let levelRank = ["low": 0, "medium": 1, "high": 2]

struct Knowledge {
    let raw: [String: Any]
    let tables: [String: [String: String]]
    let themes: [String: [String: String]]
    let levels: [String: String]
    let path: String

    /// An admin can replace the built-in guide by placing knowledge.json in
    /// /Library/Application Support/TransparencyHub.
    static func load() -> Knowledge {
        for p in ["/Library/Application Support/TransparencyHub/knowledge.json", appSupportDir().appendingPathComponent("knowledge.json").path] {
            if let d = FileManager.default.contents(atPath: p), let k = Knowledge(data: d, path: p) { return k }
        }
        return Knowledge(data: Data(builtinKnowledgeJSON.utf8), path: "built-in")!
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

/// Everything the app needs; `thub ui-data` prints the same JSON payload.
func uiPayload(knowledge: Knowledge, mode: String) -> [String: Any] {
    let catalog = Catalog.load()
    let snap = loadSnapshot(knowledge: knowledge, catalog: catalog)
    let agents = buildAgents(loadEvidence(), catalog: catalog)
    let state = scanState(agents: agents, snap: snap)
    return [
        "agents": agents,
        "scan_state": state,
        "changes": changesSinceSeen(current: state, capabilities: catalog.capabilities),
        "categories": catalog.categories,
        "instances": snap.instances,
        "summary": summarize(snap, knowledge: knowledge),
        "reports": snap.reports,
        "levels": knowledge.levels,
        "themes": knowledge.themes,
        "ai_available": appleAIAvailable(),
        "mode": mode,
    ]
}
