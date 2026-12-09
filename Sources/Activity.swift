// Scripts and checks that IT tools logged as having run on this Mac (issue #1).
// Everything vendor-specific lives in the catalogue's `activity_logs` field: a log file or folder,
// and a pattern whose named groups pick out the script name and, optionally, the time.
// Logs are read as the current user, so there is never a password prompt; unreadable logs are listed.
import Foundation

/// Reads at most this much from the end of each log, so large logs stay fast to scan.
private let tailBytes = 2_000_000

private func tail(_ path: String) -> String? {
    guard let h = FileHandle(forReadingAtPath: path) else { return nil }
    defer { try? h.close() }
    let size = (try? h.seekToEnd()) ?? 0
    try? h.seek(toOffset: size > UInt64(tailBytes) ? size - UInt64(tailBytes) : 0)
    guard let d = try? h.readToEnd() else { return nil }
    return String(decoding: d, as: UTF8.self)
}

/// Parses a logged time. Formats without a year (common in syslog-style logs) get the most recent
/// year that does not put the time in the future.
private func parseTime(_ s: String, format: String) -> Int? {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.dateFormat = format
    guard var date = f.date(from: s.trimmingCharacters(in: .whitespaces)) else { return nil }
    if !format.contains("y") {
        let cal = Calendar(identifier: .gregorian)
        var c = cal.dateComponents([.month, .day, .hour, .minute, .second], from: date)
        c.year = cal.component(.year, from: Date())
        date = cal.date(from: c) ?? date
        if date > Date().addingTimeInterval(86400) { date = cal.date(byAdding: .year, value: -1, to: date) ?? date }
    }
    return Int(date.timeIntervalSince1970)
}

/// The files a log entry points at: the file itself, or the matching files in a folder.
private func activityLogFiles(_ spec: [String: Any]) -> [String] {
    let path = str(spec["path"])
    var isDir: ObjCBool = false
    guard FileManager.default.fileExists(atPath: path, isDirectory: &isDir) else { return [] }
    guard isDir.boolValue else { return [path] }
    var re: NSRegularExpression?
    if let pattern = spec["files"] as? String {
        // A pattern that does not compile matches nothing, rather than every file in the folder.
        guard let compiled = try? NSRegularExpression(pattern: pattern) else { return [] }
        re = compiled
    }
    return ((try? FileManager.default.contentsOfDirectory(atPath: path)) ?? []).sorted().filter { f in
        guard let re else { return true }
        return re.firstMatch(in: f, range: NSRange(f.startIndex..., in: f)) != nil
    }.map { "\(path)/\($0)" }
}

/// Recent script and check runs for one catalogue tool: name, how many times, and the last run.
func recentActivity(tool: [String: Any]) -> [String: Any]? {
    guard let specs = tool["activity_logs"] as? [[String: Any]], !specs.isEmpty else { return nil }
    struct Seen { var count = 0; var last: Int?; var order = 0 }
    var seen: [String: Seen] = [:]
    var order = 0
    var unreadable: [String] = [], read: [String] = []
    for spec in specs {
        guard let re = try? NSRegularExpression(pattern: str(spec["pattern"]), options: [.anchorsMatchLines]) else { continue }
        let format = str(spec["time_format"])
        for file in activityLogFiles(spec) {
            guard let text = tail(file) else { unreadable.append(file); continue }
            read.append(file)
            for m in re.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                guard let r = Range(m.range(withName: "name"), in: text) else { continue }
                let name = text[r].trimmingCharacters(in: .whitespaces)
                if name.isEmpty { continue }
                var t: Int?
                if !format.isEmpty, let tr = Range(m.range(withName: "time"), in: text) { t = parseTime(String(text[tr]), format: format) }
                order += 1
                var s = seen[name] ?? Seen()
                s.count += 1
                s.order = order
                if let t, t >= (s.last ?? 0) { s.last = t }
                seen[name] = s
            }
        }
    }
    // A log path that does not exist means the tool does not keep that log here: not worth reporting.
    if read.isEmpty && unreadable.isEmpty { return nil }
    let entries = seen.sorted { ($0.value.last ?? 0, $0.value.order) > ($1.value.last ?? 0, $1.value.order) }
        .map { ["name": $0.key, "count": $0.value.count, "last_run": $0.value.last as Any? ?? NSNull()] as [String: Any] }
    return ["entries": entries, "logs_read": read, "unreadable": unreadable]
}
