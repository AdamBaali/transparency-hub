// Command line interface. Text for people, --json for agents and scripts.
import Foundation

let usage = """
thub: see which tools monitor or manage this Mac, what each one can do, and what
osquery-based tools ask about it. Read-only.

Usage:
  thub agents [--json]               Every monitoring or management tool found, with its capabilities and evidence
  thub overlap [--json]              Capabilities and categories that more than one tool covers
  thub evidence [--json]             The raw macOS evidence the findings come from
  thub changes [--json] [--mark-seen]
                                    New or removed tools, capabilities, and osquery reports since you last marked them seen

osquery (any tool that runs osquery):
  thub summary [--json]              What osquery reports collect, by theme
  thub ondemand [--json]             On-demand queries osquery has logged, such as live queries
  thub reports [--json] [--all]      Scheduled reports (--all adds ones that no longer run)
  thub report <name> [--json]        One report: explanation, schedule, latest result

  thub coverage [--json] [--all]     Tables the reports use that the guide does not explain
  thub collect [--out DIR] [--owner USER | --shared] [--loop PID]
                                    Copy root-only data for the app (run as root); --shared makes it readable by local users
  thub app                           Open the Transparency Hub window
  thub version [--json]              Print the version number

<name> matches the full name, the title, or a unique part of either.
Add --redact to any command to replace this Mac's name, your name, and the serial number.
Without sudo, thub reads everything macOS permits directly (including profiles) plus the newest osquery copy saved by the app or the background helper.
Exit codes: 0 ok, 1 usage error, 2 no data, 3 no or many matching reports.
"""

func printJSON(_ obj: Any) {
    let d = try! JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    FileHandle.standardOutput.write(Data(Redactor.apply(String(decoding: d, as: UTF8.self)).utf8))
    print()
}

/// Every CLI line goes through here, so --redact covers all commands.
fileprivate func print(_ items: Any..., separator: String = " ", terminator: String = "\n") {
    Swift.print(Redactor.apply(items.map { "\($0)" }.joined(separator: separator)), terminator: terminator)
}

func fail(_ msg: String, _ code: Int32) -> Never {
    FileHandle.standardError.write(Data((msg + "\n").utf8))
    exit(code)
}

func ago(_ t: Int?) -> String {
    guard let t else { return "never" }
    let s = Int(Date().timeIntervalSince1970) - t
    if s < 90 { return "\(s)s ago" }
    if s < 5400 { return "\(s / 60) min ago" }
    if s < 129600 { return "\(s / 3600) h ago" }
    return "\(s / 86400) days ago"
}

func pad(_ s: String, _ n: Int) -> String { s.count >= n ? String(s.prefix(n)) : s + String(repeating: " ", count: n - s.count) }

func wrap(_ text: String, indent: String = "  ", width: Int = 88) -> String {
    var lines: [String] = [], line = ""
    for w in text.split(separator: " ") {
        if line.count + w.count + 1 > width - indent.count, !line.isEmpty { lines.append(indent + line); line = "" }
        line += (line.isEmpty ? "" : " ") + w
    }
    if !line.isEmpty { lines.append(indent + line) }
    return lines.joined(separator: "\n")
}

func brief(_ r: [String: Any]) -> [String: Any] {
    let e = r["explanation"] as! [String: Any]
    return ["name": r["name"]!, "title": r["title"]!, "scope": r["scope"]!, "scheduled": r["scheduled"]!,
            "interval_seconds": r["interval_seconds"]!, "interval": r["interval"]!, "rows": r["rows"]!,
            "last_result_at": r["last_result_at"]!, "theme": e["theme"]!, "level": e["level"]!, "sentence": e["sentence"]!,
            "instance": r["instance"]!]
}

func requireData(_ snap: Snapshot) {
    if snap.reports.isEmpty {
        fail("No osquery data found. Run with sudo, open the Transparency Hub app once so it keeps a copy, or ask IT to install the Transparency Hub Helper package.", 2)
    }
}

func runCLI(_ args: [String]) -> Never {
    var rest = Array(args.dropFirst())
    let json = rest.contains("--json"); rest.removeAll { $0 == "--json" }
    let all = rest.contains("--all"); rest.removeAll { $0 == "--all" }
    Redactor.enabled = rest.contains("--redact"); rest.removeAll { $0 == "--redact" }
    let cmd = rest.first ?? "help"
    let knowledge = Knowledge.load()

    switch cmd {
    case "help", "-h", "--help":
        print(usage); exit(0)

    case "version", "-v", "--version":
        if json { printJSON(["version": appVersion]); exit(0) }
        print("thub \(appVersion)")
        exit(0)

    case "app", "gui":
        runApp()

    case "collect":
        var out = copyDir(), owner: String?, parent: Int32?, shared = false
        var i = 1
        while i < rest.count {
            switch rest[i] {
            case "--out":
                guard i + 1 < rest.count else { fail(usage, 1) }
                out = URL(fileURLWithPath: rest[i + 1]); i += 2
            case "--owner":
                guard i + 1 < rest.count else { fail(usage, 1) }
                owner = rest[i + 1]; i += 2
            case "--shared":
                shared = true; i += 1
            case "--loop":
                guard i + 1 < rest.count else { fail(usage, 1) }
                parent = Int32(rest[i + 1]); i += 2
            default: fail(usage, 1)
            }
        }
        guard getuid() == 0 else { fail("collect must run as root: sudo thub collect", 1) }
        let request = out.appendingPathComponent("refresh-request")
        var forceEvidence = false
        repeat {
            collectOnce(out: out, owner: owner, forceEvidence: forceEvidence)
            forceEvidence = false
            fixOwnership(out, owner: owner, shared: shared)
            // In loop mode, stop when the app quits so no root process outlives it.
            if let parent {
                for _ in 0..<30 {
                    sleep(1)
                    if kill(parent, 0) != 0 { break }
                    if FileManager.default.fileExists(atPath: request.path) {
                        try? FileManager.default.removeItem(at: request)
                        forceEvidence = true
                        break
                    }
                }
                if kill(parent, 0) != 0 { break }
            }
        } while parent != nil
        exit(0)

    case "summary":
        let snap = loadSnapshot(knowledge: knowledge); requireData(snap)
        let s = summarize(snap, knowledge: knowledge)
        if json { printJSON(s); exit(0) }
        let lv = s["levels"] as! [String: Int]
        print("This Mac runs \(s["reports_scheduled"]!) osquery reports, about \(s["runs_per_day"]!) times a day in total.")
        print("Personal data level: \(lv["low"]!) low, \(lv["medium"]!) medium, \(lv["high"]!) high. Data from \(snap.source == "live" ? "osquery's logs" : "the app's copy"), \(ago(snap.collectedAt)).\n")
        for t in s["themes"] as! [[String: Any]] {
            let n = t["reports"] as! Int
            print("\(t["label"]!): \(n) report\(n == 1 ? "" : "s"), \(t["runs_per_day"]!) runs a day, up to \(t["level"]!)")
            print(wrap(t["blurb"] as! String))
        }
        exit(0)

    case "reports":
        let snap = loadSnapshot(knowledge: knowledge); requireData(snap)
        let list = snap.reports.filter { all || $0["scheduled"] as? Bool == true }
        if json { printJSON(["schema_version": schemaVersion, "collected_at": snap.collectedAt as Any, "source": snap.source, "reports": list.map(brief)]); exit(0) }
        print(pad("THEME", 20) + pad("LEVEL", 8) + pad("SCHEDULE", 18) + pad("ROWS", 6) + "REPORT")
        for r in list {
            let e = r["explanation"] as! [String: Any]
            print(pad(e["theme_label"] as! String, 20) + pad(e["level"] as! String, 8) + pad(r["interval"] as! String, 18)
                  + pad(String(r["rows"] as! Int), 6) + (r["title"] as! String))
        }
        exit(0)

    case "report":
        guard rest.count >= 2 else { fail("Usage: thub report <name> [--json]", 1) }
        let q = rest[1...].joined(separator: " ")
        let snap = loadSnapshot(knowledge: knowledge); requireData(snap)
        // Match "name", "title", or "<instance> <name>" so reports with the same name in two osquery instances can be told apart.
        func full(_ r: [String: Any]) -> String { "\(r["instance"]!) \(r["name"]!)" }
        let exact = snap.reports.filter { $0["name"] as! String == q || ($0["title"] as! String).caseInsensitiveCompare(q) == .orderedSame || full($0) == q }
        let partial = snap.reports.filter { full($0).localizedCaseInsensitiveContains(q) }
        let hits = exact.isEmpty ? partial : exact
        guard hits.count == 1, let r = hits.first else {
            fail(hits.isEmpty ? "No report matches \"\(q)\"." : "\(hits.count) reports match \"\(q)\". Add the instance name:\n" + hits.map { "  " + full($0) }.joined(separator: "\n"), 3)
        }
        if json { var out = r; out["schema_version"] = schemaVersion; printJSON(out); exit(0) }
        let e = r["explanation"] as! [String: Any]
        print("\(r["title"]!)  (\(r["scope"]!))")
        print("\(e["theme_label"]!) · personal data level: \(e["level"]!) · \(r["interval"]!) · last result \(ago(r["last_result_at"] as? Int))\n")
        print(wrap(e["sentence"] as! String, indent: ""))
        print(wrap("\(e["found"]!) \((r["added"] as! [Any]).count) added and \((r["removed"] as! [Any]).count) removed since the run before.", indent: ""))
        for (head, key) in [("Why your organisation runs it", "purpose"), ("What it cannot see", "cannot_see"), ("Data that adds detail", "data_notes")] {
            let items = e[key] as! [String]
            if items.isEmpty { continue }
            print("\n\(head):")
            for i in items { print(wrap("- " + i)) }
        }
        print("\nLevel \(e["level"]!): \(e["level_meaning"]!)")
        let sql = (r["query"] as! String)
        print("\nSQL:\n" + (sql.isEmpty ? "  (not in the live schedule)" : sql.split(separator: "\n").map { "  " + $0 }.joined(separator: "\n")))
        let rows = r["latest_rows"] as! [[String: Any]]
        if !rows.isEmpty {
            print("\nLatest result (first 5 of \(rows.count) rows):")
            for row in rows.prefix(5) {
                print("  " + row.keys.sorted().map { "\($0)=\(str(row[$0]).prefix(60))" }.joined(separator: "  "))
            }
        }
        exit(0)

    case "ondemand":
        let snap = loadSnapshot(knowledge: knowledge)
        if json { printJSON(["schema_version": schemaVersion, "instances": snap.instances.map { ["name": $0["name"]!, "on_demand_enabled": $0["on_demand_enabled"]!, "on_demand_logging": $0["on_demand_logging"]!, "on_demand": $0["on_demand"]!] }]); exit(0) }
        if snap.instances.isEmpty { fail("No osquery found on this Mac.", 2) }
        for i in snap.instances {
            let items = i["on_demand"] as! [[String: Any]]
            print("\(i["name"]!): on-demand queries are \(i["on_demand_enabled"] as! Bool ? "on, checked every \(i["on_demand_interval"]!) seconds" : "off").")
            print(i["on_demand_logging"] as! Bool ? "osquery logs every on-demand query by name." : "osquery only logs on-demand queries that fail. The distributed_loginfo flag would log all of them.")
            print("\nSeen in osquery's logs: \(items.count)")
            for q in items {
                print("  \(pad(str(q["kind"]), 30))\(pad(str(q["label"]), 40))last \(ago(q["last_seen"] as? Int))\((q["errors"] as! Int) > 0 ? ", \(q["errors"]!) failed" : "")")
            }
            print()
        }
        exit(0)

    case "agents", "overlap", "evidence":
        let ev = loadEvidence()
        if cmd == "evidence" { printJSON(ev); exit(0) }
        let a = buildAgents(ev, catalog: Catalog.load())
        if json { printJSON(cmd == "agents" ? a : ["schema_version": schemaVersion, "overlap": a["overlap"]!, "same_category": a["same_category"]!]); exit(0) }
        let agents = a["agents"] as! [[String: Any]]
        if ev["as_root"] as? Bool != true {
            let hasOsquery = !((ev["osquery"] as? [[String: Any]]) ?? []).isEmpty
            if ev["profiles_readable"] as? Bool == true {
                print(hasOsquery
                    ? "Note: running without sudo. Configuration profiles were read via System Profiler; root-protected osquery schedules and logs require sudo.\n"
                    : "Note: running without sudo. Configuration profiles were read via System Profiler.\n")
            } else {
                print("Note: without root, configuration profiles and osquery flag files are not read. Run with sudo for the full picture.\n")
            }
        }
        if cmd == "agents" {
            print("\(a["monitoring_count"]!) tools can monitor or manage this Mac. This shows what each is allowed to do; what it actually collects depends on how your organisation has set it up.\n")
            let org = a["organisation"] as? [String: Any] ?? [:]
            let orgName = str(org["name"])
            var orgLine: [String] = []
            if !orgName.isEmpty { orgLine.append("Managed by \(orgName).") }
            if !str(org["contact"]).isEmpty { orgLine.append("Questions: \(str(org["contact"])).") }
            if !str(org["privacy_notice_url"]).isEmpty { orgLine.append("Privacy notice: \(str(org["privacy_notice_url"]))") }
            if !orgLine.isEmpty { print(wrap(orgLine.joined(separator: " "), indent: "") + "\n") }
            printInShort(a)
            for t in agents where str(t["category"]) != "other" {
                print("\(t["name"]!)  [\(t["category_label"]!)]\(str(t["vendor"]).isEmpty ? "" : "  signed by \(t["vendor"]!)")\(str(t["team_id"]).isEmpty ? "" : " (\(t["team_id"]!))")")
                for c in t["capabilities"] as! [[String: Any]] {
                    print("  \(pad(str(c["level"]).uppercased(), 7))\(c["plain"]!)")
                    for e in (c["evidence"] as! [String]).prefix(3) { print(wrap("- " + e, indent: "           ")) }
                }
                if !str(t["organisation_note"]).isEmpty {
                    print(wrap("Why \(orgName.isEmpty ? "your organisation" : orgName) runs it: \(str(t["organisation_note"]))", indent: "  "))
                }
                let doc = t["documented"] as! [String]
                if !doc.isEmpty { print("  Documented by the vendor: " + doc.joined(separator: "; ")) }
                if let ra = t["recent_activity"] as? [String: Any] {
                    let entries = (ra["entries"] as? [[String: Any]]) ?? []
                    print("  Recent scripts and checks\(entries.isEmpty ? ": none logged recently" : " (the log shows that each ran, not what it did):")")
                    for e in entries.prefix(10) {
                        print("    \(pad(str(e["name"]), 52)) \(e["count"]!)×, last \(ago(e["last_run"] as? Int))")
                    }
                    if entries.count > 10 { print("    … \(entries.count - 10) more in thub agents --json") }
                    for p in (ra["unreadable"] as? [String]) ?? [] { print("    Could not read \(p) without sudo.") }
                }
                print()
            }
            let other = agents.filter { str($0["category"]) == "other" }.map { str($0["name"]) }
            if !other.isEmpty { print(wrap("Other background software (no monitoring permissions found): " + other.joined(separator: ", "), indent: "")) }
            print("\nNext: thub overlap (what tools double up on), thub summary (what osquery collects), thub report <name> (one report in detail).")
        } else {
            let o = a["overlap"] as! [[String: Any]], c = a["same_category"] as! [[String: Any]]
            if o.isEmpty && c.isEmpty { print("No capability is covered by more than one tool.") }
            for x in o { print("\((x["tools"] as! [String]).count) tools can do this: \(x["plain"]!)\n  " + (x["tools"] as! [String]).joined(separator: ", ")) }
            for x in c { print("\((x["tools"] as! [String]).count) tools in the same category, \(x["label"]!):\n  " + (x["tools"] as! [String]).joined(separator: ", ")) }
        }
        exit(0)

    case "changes":
        let markSeen = rest.contains("--mark-seen")
        let catalog = Catalog.load()
        let state = scanState(agents: buildAgents(loadEvidence(), catalog: catalog), snap: loadSnapshot(knowledge: knowledge, catalog: catalog))
        var c = changesSinceSeen(current: state, capabilities: catalog.capabilities)
        if markSeen && c["first_scan"] as? Bool != true, !saveSeenState(state) {
            fail("Could not save to \(seenStateURL().path), so the list was not cleared.", 1)
        }
        let items = c["items"] as! [[String: Any]]
        if json { c["schema_version"] = schemaVersion; c["marked_seen"] = markSeen || c["first_scan"] as? Bool == true; printJSON(c); exit(0) }
        if c["first_scan"] as? Bool == true {
            print("Saved this scan as the starting point. Run thub changes later to see what is new.")
            exit(0)
        }
        let since = ago(c["since"] as? Int)
        if items.isEmpty {
            print("Nothing changed since you last marked it seen (\(since)).")
            exit(0)
        }
        print("\(items.count) change\(items.count == 1 ? "" : "s") since you last marked it seen (\(since)):")
        for i in items {
            let added = str(i["change"]) == "added"
            let tag = added && str(i["level"]) == "high" ? "HIGH " : ""
            print(wrap("\(added ? "+" : "-") \(tag)\(i["text"]!)", indent: "  "))
        }
        print(markSeen ? "\nMarked as seen." : "\nRun thub changes --mark-seen to clear this list.")
        exit(0)

    case "ui-data":
        // The app's page data, for testing the page in a browser.
        printJSON(uiPayload(knowledge: knowledge, mode: rest.count > 1 ? rest[1] : "simple")); exit(0)

    case "coverage":
        let snap = loadSnapshot(knowledge: knowledge); requireData(snap)
        var missing: [String: [String]] = [:]
        for r in snap.reports where all || r["scheduled"] as? Bool == true {
            guard let e = r["explanation"] as? [String: Any],
                  let unlisted = e["tables_not_in_guide"] as? [String] else { continue }
            let title = str(r["title"])
            for t in unlisted where !(missing[t] ?? []).contains(title) {
                missing[t, default: []].append(title)
            }
        }
        if json { printJSON(["schema_version": schemaVersion, "knowledge": knowledge.path, "tables_not_in_guide": missing]); exit(0) }
        print("Table guide: \(knowledge.path), \(knowledge.tables.count) tables.")
        print(missing.isEmpty ? "  Every table used by these reports is in the guide." : "  Tables not in the guide:")
        for (t, titles) in missing.sorted(by: { $0.key < $1.key }) { print("  \(t): used by \(titles.joined(separator: ", "))") }
        exit(0)

    default:
        fail("thub: unknown command \"\(cmd)\". Run thub help to see every command.", 1)
    }
}

/// A plain-language digest before the per-tool detail: which tools hold each
/// high-level capability, and which high-level capabilities no tool was found with.
fileprivate func printInShort(_ a: [String: Any]) {
    let agents = (a["agents"] as! [[String: Any]]).filter { str($0["category"]) != "other" }
    let defs = a["capabilities"] as! [String: [String: String]]
    let order = a["capability_order"] as! [String]
    func holders(_ cap: String) -> [String] {
        agents.filter { (($0["capabilities"] as? [[String: Any]]) ?? []).contains { str($0["id"]) == cap } }.map { str($0["name"]) }
    }
    let high = order.filter { defs[$0]?["level"] == "high" }
    let found = high.filter { !holders($0).isEmpty }
    let absent = high.filter { holders($0).isEmpty }
    guard !agents.isEmpty else { return }
    print("In short:")
    for c in found {
        print(wrap("- \(defs[c]?["plain"] ?? c): \(holders(c).joined(separator: ", "))"))
    }
    if !absent.isEmpty {
        var labels = absent.map { (defs[$0]?["label"] ?? $0).lowercased() }
        if labels.count > 1 { labels[labels.count - 1] = "or " + labels[labels.count - 1] }
        let names = labels.joined(separator: labels.count > 2 ? ", " : " ")
        print(wrap("- No tool was found that \(names). Permissions you granted yourself in System Settings cannot be checked, only ones granted by profile."))
    }
    print()
}
