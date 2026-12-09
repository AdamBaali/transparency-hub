// What changed since the user last looked: new or removed tools, capabilities, and osquery reports.
// The baseline is the scan the user last marked as seen, not the previous scan, because the app
// rescans every 30 seconds and a note that vanished on the next rescan would be easy to miss.
import Foundation

func seenStateURL() -> URL { appSupportDir().appendingPathComponent("last-seen.json") }

/// A small, stable summary (no timestamps) of one scan: tool name -> capability ids, and scheduled report keys -> titles.
func scanState(agents: [String: Any], snap: Snapshot) -> [String: Any] {
    var tools: [String: [String]] = [:]
    for t in (agents["agents"] as? [[String: Any]]) ?? [] where str(t["category"]) != "other" {
        tools[str(t["name"])] = ((t["capabilities"] as? [[String: Any]]) ?? []).map { str($0["id"]) }.sorted()
    }
    var reports: [String: String] = [:]
    for r in snap.reports where r["scheduled"] as? Bool == true {
        reports["\(str(r["instance"])) \(str(r["name"]))"] = str(r["title"])
    }
    return ["schema_version": 1, "tools": tools, "reports": reports]
}

func loadSeenState() -> [String: Any]? {
    guard let d = try? Data(contentsOf: seenStateURL()) else { return nil }
    return (try? JSONSerialization.jsonObject(with: d)) as? [String: Any]
}

/// Returns false when the baseline could not be written, so callers do not claim it was saved.
@discardableResult
func saveSeenState(_ state: [String: Any]) -> Bool {
    var state = state
    state["saved_at"] = Int(Date().timeIntervalSince1970)  // added here so the app's payload fingerprint stays stable
    let url = seenStateURL()
    try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    guard let d = try? JSONSerialization.data(withJSONObject: state, options: [.prettyPrinted, .sortedKeys]),
          (try? d.write(to: url, options: .atomic)) != nil else { return false }
    return true
}

/// Compares the current scan with the seen baseline. With no baseline yet, the current scan becomes
/// the baseline and nothing is reported, so a first run never lists every tool as new.
func changesSinceSeen(current: [String: Any], capabilities: [String: [String: String]]) -> [String: Any] {
    guard let seen = loadSeenState() else {
        saveSeenState(current)
        return ["first_scan": true, "since": NSNull(), "items": [] as [Any]]
    }
    let before = (seen["tools"] as? [String: [String]]) ?? [:]
    let now = (current["tools"] as? [String: [String]]) ?? [:]
    var items: [[String: Any]] = []
    func add(_ kind: String, _ change: String, _ subject: String, _ text: String, level: String = "") {
        items.append(["kind": kind, "change": change, "subject": subject, "text": text, "level": level])
    }
    func plain(_ cap: String) -> String { capabilities[cap]?["plain"] ?? cap }
    func level(_ cap: String) -> String { capabilities[cap]?["level"] ?? "low" }

    for name in now.keys.sorted() where before[name] == nil {
        let caps = now[name] ?? []
        let top = caps.filter { level($0) == "high" }.map(plain)
        add("tool", "added", name, top.isEmpty ? "New tool: \(name)" : "New tool: \(name). \(top.joined(separator: "; "))",
            level: caps.contains { level($0) == "high" } ? "high" : caps.contains { level($0) == "medium" } ? "medium" : "low")
    }
    for name in before.keys.sorted() where now[name] == nil {
        add("tool", "removed", name, "No longer found: \(name)")
    }
    for name in now.keys.sorted() {
        guard let old = before[name], let new = now[name] else { continue }
        for c in Set(new).subtracting(old).sorted() { add("capability", "added", name, "\(name) gained: \(plain(c))", level: level(c)) }
        for c in Set(old).subtracting(new).sorted() { add("capability", "removed", name, "\(name) lost: \(plain(c))", level: level(c)) }
    }

    // Root-only osquery files can be readable on one scan and not the next (sudo, the app's unlock).
    // Compare reports only when both scans saw some, so losing access is not reported as removals.
    let oldReports = (seen["reports"] as? [String: String]) ?? [:]
    let newReports = (current["reports"] as? [String: String]) ?? [:]
    if !oldReports.isEmpty && !newReports.isEmpty {
        for k in newReports.keys.sorted() where oldReports[k] == nil { add("report", "added", newReports[k]!, "New osquery report: \(newReports[k]!)") }
        for k in oldReports.keys.sorted() where newReports[k] == nil { add("report", "removed", oldReports[k]!, "osquery report stopped: \(oldReports[k]!)") }
    }
    return ["first_scan": false, "since": seen["saved_at"] ?? NSNull(), "items": items]
}
