// Command line interface. Text for people, --json for agents and scripts.
import Foundation

let usage = """
thub: see which tools monitor or manage this Mac, what each one can do, and what
osquery-based tools ask about it. Read-only.

Usage:
  thub agents [--json]               Every monitoring or management tool found, with its capabilities and evidence
  thub overlap [--json]              Capabilities and categories that more than one tool covers
  thub evidence [--json]             The raw macOS evidence the findings come from

osquery (any tool that runs osquery):
  thub summary [--json]              What osquery reports collect, by theme
  thub ondemand [--json]             On-demand queries osquery has logged, such as live queries
  thub reports [--json] [--all]      Scheduled reports (--all adds ones that no longer run)
  thub report <name> [--json]        One report: explanation, schedule, latest result

Fleet (when fleetd is installed):
  thub policies [--json]             Policies on this Mac, shown and hidden, with Fleet's and a local answer
  thub labels [--json]               Labels this Mac is in, with their SQL and a local check
  thub device [--json]               What Fleet stores about this Mac: identity, people, network, software
  thub check                         Re-run label SQL on this Mac (root, or asks the app)
  thub coverage [--json]             Tables the reports use that the guide does not explain
  thub collect [--out DIR] [--owner USER] [--loop PID]
                                    Copy fleetd's logs for non-root use (run as root)

<name> matches the full name, the title, or a unique part of either.
Without root, thub reads the copy the app keeps. Run with sudo to read everything directly.
Exit codes: 0 ok, 1 usage error, 2 no data, 3 no or many matching reports.
"""

func printJSON(_ obj: Any) {
    let d = try! JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    FileHandle.standardOutput.write(d)
    print()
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
        fail("No osquery data found. Run with sudo, or open the Transparency Hub app once so it keeps a copy.", 2)
    }
}

func runCLI(_ args: [String]) -> Never {
    var rest = Array(args.dropFirst())
    let json = rest.contains("--json"); rest.removeAll { $0 == "--json" }
    let all = rest.contains("--all"); rest.removeAll { $0 == "--all" }
    let cmd = rest.first ?? "help"
    let knowledge = Knowledge.load()

    switch cmd {
    case "help", "-h", "--help":
        print(usage); exit(0)

    case "collect":
        var out = copyDir(), owner: String?, parent: Int32?
        var i = 1
        while i < rest.count {
            switch rest[i] {
            case "--out": out = URL(fileURLWithPath: rest[i + 1]); i += 2
            case "--owner": owner = rest[i + 1]; i += 2
            case "--loop": parent = Int32(rest[i + 1]); i += 2
            default: fail(usage, 1)
            }
        }
        guard getuid() == 0 else { fail("collect must run as root: sudo thub collect", 1) }
        var lastDevice = 0, lastCheck = 0
        let request = out.appendingPathComponent("check-request")
        repeat {
            collectOnce(out: out, owner: owner)
            let now = Int(Date().timeIntervalSince1970)
            // The device record changes slowly; every 5 minutes is enough and keeps load on Fleet low.
            if fleetPresent(), now - lastDevice >= 300, let d = fetchDevice() {
                try? d.write(to: out.appendingPathComponent("device.json"), options: .atomic)
                lastDevice = now
            }
            // Local checks repeat Fleet's own policy and label queries, so run them hourly,
            // like Fleet does, or right away when the app asks.
            if fleetPresent(), now - lastCheck >= 3600 || FileManager.default.fileExists(atPath: request.path) {
                try? FileManager.default.removeItem(at: request)
                let device = (try? Data(contentsOf: out.appendingPathComponent("device.json")))
                    .flatMap { (try? JSONSerialization.jsonObject(with: $0)) as? [String: Any] }
                if device != nil, let d = try? JSONSerialization.data(withJSONObject: runChecks(device: device, knowledge: knowledge)) {
                    try? d.write(to: out.appendingPathComponent("checks.json"), options: .atomic)
                    lastCheck = now
                }
            }
            fixOwnership(out, owner: owner)
            // In loop mode, stop when the app quits so no root process outlives it.
            if let parent {
                for _ in 0..<30 {
                    sleep(1)
                    if kill(parent, 0) != 0 || FileManager.default.fileExists(atPath: request.path) { break }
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
        print("This Mac runs \(s["reports_scheduled"]!) Fleet reports, about \(s["runs_per_day"]!) times a day in total.")
        print("Personal data level: \(lv["low"]!) low, \(lv["medium"]!) medium, \(lv["high"]!) high. Data from \(snap.source == "live" ? "fleetd's logs" : "the app's copy"), \(ago(snap.collectedAt)).\n")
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
        for (head, key) in [("Why your organization runs it", "purpose"), ("What it cannot see", "cannot_see"), ("Data that adds detail", "data_notes")] {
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

    case "policies", "labels":
        guard fleetPresent() else { fail("fleetd is not installed on this Mac.", 2) }
        let device = loadDevice()
        guard device != nil else { fail("No device record. Open the app once, or run with sudo while online.", 2) }
        let checks = loadChecks()
        if cmd == "policies" {
            let items = assemblePolicies(device: device, knowledge: knowledge)
            let hidden = hiddenPolicyCount(device)
            if json { printJSON(["schema_version": schemaVersion, "policies": items, "hidden_count": hidden as Any]); exit(0) }
            print("Fleet shows \(items.count) policies to this Mac\(hidden.map { " and runs \($0) more it does not show" } ?? "").")
            print("Fleet does not send policy SQL to the device, so the checks themselves are not visible here.\n")
            for p in items { print(pad(str(p["fleet_response"]).isEmpty ? "-" : str(p["fleet_response"]), 7) + str(p["name"]) + (p["critical"] as? Bool == true ? "  (critical)" : "")) }
        } else {
            let items = assembleLabels(device: device, knowledge: knowledge, checks: checks)
            if json { printJSON(["schema_version": schemaVersion, "checks_ran_at": checks?["ran_at"] ?? NSNull(), "labels": items]); exit(0) }
            print("This Mac is in \(items.count) labels. Fleet sends each label's SQL to the Mac, so this Mac can check its own membership.\n")
            print(pad("TYPE", 13) + pad("THIS MAC", 10) + "LABEL")
            for l in items {
                let local = (l["consistent"] as? Bool).map { $0 ? "member" : "NOT" } ?? (str(l["query"]).isEmpty ? "no SQL" : "-")
                print(pad(str(l["membership_type"]), 13) + pad(local, 10) + str(l["name"]))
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

    case "device":
        guard let rec = deviceRecord(loadDevice()) else { fail("No device record. Open the app once, or run with sudo while online.", 2) }
        if json { var r = rec; r["schema_version"] = schemaVersion; printJSON(r); exit(0) }
        print("What Fleet stores about this Mac (fleet: \(rec["fleet"]!))")
        for s in rec["sections"] as! [[String: Any]] {
            let items = s["items"] as! [[String: Any]]
            if items.isEmpty { continue }
            print("\n\(s["title"]!):")
            for i in items { print("  " + pad(str(i["label"]), 50) + (str(i["value"]).isEmpty ? "-" : str(i["value"]))) }
        }
        print("\nSoftware: \(rec["software_count"]!) items, \(rec["software_with_last_opened"]!) with a last-opened time. Use --json for the list.")
        exit(0)

    case "check":
        if getuid() != 0 {
            try? FileManager.default.createDirectory(at: copyDir(), withIntermediateDirectories: true)
            FileManager.default.createFile(atPath: copyDir().appendingPathComponent("check-request").path, contents: nil)
            print("Asked the running app to re-check labels. Or run: sudo thub check")
            exit(0)
        }
        let device = loadDevice()
        let checks = runChecks(device: device, knowledge: knowledge)
        let l = (checks["labels"] as? [String: Any]) ?? [:]
        if json { printJSON(checks); exit(0) }
        print("Ran \(l.count) label queries on this Mac. See: thub labels")
        exit(0)

    case "agents", "overlap", "evidence":
        let ev = loadEvidence()
        if cmd == "evidence" { printJSON(ev); exit(0) }
        let a = buildAgents(ev, catalog: Catalog.load())
        if json { printJSON(cmd == "agents" ? a : ["schema_version": schemaVersion, "overlap": a["overlap"]!, "same_category": a["same_category"]!]); exit(0) }
        let agents = a["agents"] as! [[String: Any]]
        if ev["as_root"] as? Bool != true { print("Note: without root, configuration profiles and osquery flag files are not read. Run with sudo for the full picture.\n") }
        if cmd == "agents" {
            print("\(a["monitoring_count"]!) tools can monitor or manage this Mac.\n")
            for t in agents where str(t["category"]) != "other" {
                print("\(t["name"]!)  [\(t["category_label"]!)]\(str(t["vendor"]).isEmpty ? "" : "  signed by \(t["vendor"]!)")\(str(t["team_id"]).isEmpty ? "" : " (\(t["team_id"]!))")")
                for c in t["capabilities"] as! [[String: Any]] {
                    print("  \(pad(str(c["level"]).uppercased(), 7))\(c["plain"]!)")
                    for e in (c["evidence"] as! [String]).prefix(3) { print(wrap("- " + e, indent: "           ")) }
                }
                let doc = t["documented"] as! [String]
                if !doc.isEmpty { print("  Documented by the vendor: " + doc.joined(separator: "; ")) }
                print()
            }
            let other = agents.filter { str($0["category"]) == "other" }.map { str($0["name"]) }
            if !other.isEmpty { print(wrap("Other background software (no monitoring permissions found): " + other.joined(separator: ", "), indent: "")) }
        } else {
            let o = a["overlap"] as! [[String: Any]], c = a["same_category"] as! [[String: Any]]
            if o.isEmpty && c.isEmpty { print("No capability is covered by more than one tool.") }
            for x in o { print("\((x["tools"] as! [String]).count) tools can do this: \(x["plain"]!)\n  " + (x["tools"] as! [String]).joined(separator: ", ")) }
            for x in c { print("\((x["tools"] as! [String]).count) tools in the same category, \(x["label"]!):\n  " + (x["tools"] as! [String]).joined(separator: ", ")) }
        }
        exit(0)

    case "ui-data":
        // The app's page data, for testing the page in a browser.
        printJSON(uiPayload(knowledge: knowledge, mode: rest.count > 1 ? rest[1] : "simple")); exit(0)

    case "coverage":
        let snap = loadSnapshot(knowledge: knowledge); requireData(snap)
        var missing: [String: [String]] = [:]
        if json { printJSON(["schema_version": schemaVersion, "knowledge": knowledge.path, "tables_not_in_guide": missing]); exit(0) }
        print("Table guide: \(knowledge.path), \(knowledge.tables.count) tables.")
        print(missing.isEmpty ? "  Every table used by these reports is in the guide." : "  Tables not in the guide:")
        for (t, titles) in missing.sorted(by: { $0.key < $1.key }) { print("  \(t): used by \(titles.joined(separator: ", "))") }
        exit(0)

    default:
        fail(usage, 1)
    }
}
