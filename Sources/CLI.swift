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
  thub reports [--json] [--all]      Scheduled reports (--all adds ones that no longer run)
  thub report <name> [--json]        One report: explanation, schedule, latest result

Fleet (when fleetd is installed):
  thub policies [--json]             Policies on this Mac, shown and hidden, with Fleet's and a local answer
  thub labels [--json]               Labels this Mac is in, with their SQL and a local check
  thub device [--json]               What Fleet stores about this Mac: identity, people, network, software
  thub check                         Re-run policy and label SQL on this Mac (root, or asks the app)
  thub coverage [--json]             Tables the reports use that the guide does not explain
  thub collect [--out DIR] [--owner USER] [--loop PID]
                                    Copy fleetd's logs for non-root use (run as root)

<name> matches the full name, the title, or a unique part of either.
Without root, thub reads the copy the app keeps. Run with sudo to read everything directly.
Exit codes: 0 ok, 1 usage error, 2 no data, 3 no or many matching reports,
4 a scheduled report's SQL differs from its published definition (coverage).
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
            "published_description": (r["published"] as? [String: Any])?["description"] ?? NSNull(),
            "sql_matches_published": (r["published"] as? [String: Any])?["sql_matches"] ?? NSNull()]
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
        let exact = snap.reports.filter { $0["name"] as! String == q || ($0["title"] as! String).caseInsensitiveCompare(q) == .orderedSame }
        let partial = snap.reports.filter { ($0["name"] as! String).localizedCaseInsensitiveContains(q) }
        let hits = exact.isEmpty ? partial : exact
        guard hits.count == 1, let r = hits.first else {
            fail(hits.isEmpty ? "No report matches \"\(q)\"." : "\(hits.count) reports match \"\(q)\":\n" + hits.map { "  " + ($0["name"] as! String) }.joined(separator: "\n"), 3)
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
        if let p = r["published"] as? [String: Any] {
            print("\nPublished by your organization:")
            print(wrap(str(p["description"]).replacingOccurrences(of: "\n", with: " ")))
            print("  Source: \(str(p["source"]))")
            let m = p["sql_matches"] as? Bool
            print("  SQL on this Mac matches the published SQL: \(m == nil ? "cannot check, the report no longer runs" : (m! ? "yes" : "NO"))")
            print("  Results also sent to a log destination: \(p["automations_enabled"] as? Bool == true ? "yes" : "no")")
            if p["discard_data"] as? Bool == true { print("  Fleet does not keep the results.") }
        } else {
            print("\nNot found in the published GitOps definitions.")
        }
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
        let device = loadDevice()
        guard device != nil else { fail("No device record. Open the app once, or run with sudo while online.", 2) }
        let checks = loadChecks()
        let items = cmd == "policies" ? assemblePolicies(device: device, knowledge: knowledge, checks: checks)
                                      : assembleLabels(device: device, knowledge: knowledge, checks: checks)
        if json { printJSON(["schema_version": schemaVersion, "checks_ran_at": checks?["ran_at"] ?? NSNull(), cmd: items]); exit(0) }
        if cmd == "policies" {
            let hidden = items.filter { $0["hidden"] as! Bool }.count
            print("\(items.count) policies apply to this Mac: \(items.count - hidden) shown in Fleet Desktop, \(hidden) hidden.")
            print("Local check: this Mac re-runs each policy's published SQL. \(checks.map { "Last run \(ago($0["ran_at"] as? Int))." } ?? "Not run yet: sudo thub check")\n")
            print(pad("FLEET", 7) + pad("LOCAL", 7) + pad("AGREE", 7) + pad("SHOWN", 7) + "POLICY")
            for p in items {
                let agree = p["consistent"] as? Bool
                print(pad(str(p["fleet_response"]).isEmpty ? "-" : str(p["fleet_response"]), 7)
                      + pad(str((p["local"] as? [String: Any])?["result"]).isEmpty ? "-" : str((p["local"] as? [String: Any])?["result"]), 7)
                      + pad(agree == nil ? "-" : (agree! ? "yes" : "NO"), 7) + pad(p["hidden"] as! Bool ? "hidden" : "yes", 7) + str(p["name"]))
            }
        } else {
            print("This Mac is in \(items.count) labels. Fleet only reports labels a Mac belongs to.\n")
            print(pad("TYPE", 13) + pad("LOCAL", 9) + pad("PUBLISHED", 11) + "LABEL")
            for l in items {
                let pub = (l["published"] as? [String: Any]).map { ($0["sql_matches"] as? Bool).map { $0 ? "matches" : "DIFFERS" } ?? "no SQL" } ?? "-"
                let local = (l["consistent"] as? Bool).map { $0 ? "member" : "NOT" } ?? (str(l["query"]).isEmpty ? "no SQL" : "-")
                print(pad(str(l["membership_type"]), 13) + pad(local, 9) + pad(pub, 11) + str(l["name"]))
            }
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
            print("Asked the running app to re-check policies and labels. Or run: sudo thub check")
            exit(0)
        }
        let device = loadDevice()
        let checks = runChecks(device: device, knowledge: knowledge)
        let p = checks["policies"] as! [String: Any], l = checks["labels"] as! [String: Any]
        if json { printJSON(checks); exit(0) }
        print("Ran \(p.count) policy and \(l.count) label queries on this Mac. See: thub policies, thub labels")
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
        var unpublished: [String] = [], mismatched: [String] = [], verified: [String] = []
        for r in snap.reports {
            let title = r["title"] as! String
            for t in (r["explanation"] as! [String: Any])["tables_not_in_guide"] as! [String] { missing[t, default: []].append(title) }
            guard r["scheduled"] as? Bool == true else { continue }
            switch (r["published"] as? [String: Any])?["sql_matches"] as? Bool {
            case nil: unpublished.append(title)
            case true?: verified.append(title)
            case false?: mismatched.append(title)
            }
        }
        if json {
            printJSON(["schema_version": schemaVersion, "knowledge": knowledge.path, "published": knowledge.publishedPath,
                       "tables_not_in_guide": missing, "sql_matches_published": verified,
                       "sql_differs_from_published": mismatched, "not_published": unpublished])
            exit(mismatched.isEmpty ? 0 : 4)
        }
        print("Table guide: \(knowledge.path), \(knowledge.tables.count) tables.")
        print(missing.isEmpty ? "  Every table used by these reports is in the guide." : "  Tables not in the guide:")
        for (t, titles) in missing.sorted(by: { $0.key < $1.key }) { print("  \(t): used by \(titles.joined(separator: ", "))") }
        print("Published definitions: \(knowledge.publishedPath), \(knowledge.publishedReports.count) reports.")
        print("  \(verified.count) scheduled reports match their published SQL.")
        for t in mismatched { print("  SQL DIFFERS from published: \(t)") }
        for t in unpublished { print("  Not published: \(t)") }
        exit(mismatched.isEmpty ? 0 : 4)

    default:
        fail(usage, 1)
    }
}
