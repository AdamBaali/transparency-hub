// Collects what macOS itself records about monitoring and management software.
// Nothing here depends on a vendor: tools are found by what the OS lets them do.
import Foundation
import Security

// MARK: - Code signatures

struct Signer {
    var teamID: String
    var org: String          // from the signing certificate, such as "Okta, Inc."
    var identifier: String   // bundle or code identifier
    var endpointSecurity: Bool
    var networkExtension: Bool
    var apple: Bool

    var json: [String: Any] {
        ["team_id": teamID, "org": org, "identifier": identifier, "endpoint_security": endpointSecurity,
         "network_extension": networkExtension, "apple": apple]
    }
}

private var signerCache: [String: Signer?] = [:]

/// Reads the code signature with the Security framework. Fast, and works without root.
func signer(_ path: String) -> Signer? {
    if let hit = signerCache[path] { return hit }
    var code: SecStaticCode?
    var info: CFDictionary?
    guard SecStaticCodeCreateWithPath(URL(fileURLWithPath: path) as CFURL, [], &code) == errSecSuccess, let code,
          SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation | kSecCSRequirementInformation), &info) == errSecSuccess,
          let d = info as? [String: Any] else { signerCache[path] = .some(nil); return nil }
    let team = (d[kSecCodeInfoTeamIdentifier as String] as? String) ?? ""
    var org = ""
    if let certs = d[kSecCodeInfoCertificates as String] as? [SecCertificate], let first = certs.first,
       let summary = SecCertificateCopySubjectSummary(first) as String? {
        // "Developer ID Application: Okta, Inc. (B7F62B65BN)" becomes "Okta, Inc."
        org = summary.replacingOccurrences(of: "^(Developer ID Application|Apple Development|Apple Distribution|Mac Developer|3rd Party Mac Developer Application): ", with: "", options: .regularExpression)
            .replacingOccurrences(of: " \\([A-Z0-9]{10}\\)$", with: "", options: .regularExpression)
    }
    // App Store apps carry Apple's distribution certificate; the identifier names them better.
    if org == "Apple Mac OS Application Signing" { org = (d[kSecCodeInfoIdentifier as String] as? String) ?? "" }
    let ent = d[kSecCodeInfoEntitlementsDict as String] as? [String: Any] ?? [:]
    let s = Signer(
        teamID: team, org: org, identifier: (d[kSecCodeInfoIdentifier as String] as? String) ?? "",
        endpointSecurity: ent["com.apple.developer.endpoint-security.client"] as? Bool == true,
        networkExtension: ent["com.apple.developer.networking.networkextension"] != nil,
        apple: team.isEmpty && (org.contains("Software Signing") || org.hasPrefix("Apple")))
    signerCache[path] = s
    return s
}

// MARK: - Helpers

func run(_ exe: String, _ args: [String]) -> String {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: exe)
    p.arguments = args
    let out = Pipe()
    p.standardOutput = out
    p.standardError = FileHandle.nullDevice
    guard (try? p.run()) != nil else { return "" }
    let data = out.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return String(decoding: data, as: UTF8.self)
}

func bundleExecutable(_ bundle: String) -> String? {
    guard let b = Bundle(path: bundle) else { return nil }
    return b.executablePath
}

// MARK: - Processes

struct Proc { var pid: Int; var ppid: Int; var user: String; var path: String; var args: [String] }

func processes() -> [Proc] {
    var byPid: [Int: Proc] = [:]
    for line in run("/bin/ps", ["-axo", "pid=,ppid=,user=,comm="]).split(separator: "\n") {
        // ps pads columns with runs of spaces, and maxSplits counts the empty pieces between them,
        // so split fully and rejoin the path, which may itself contain single spaces.
        let f = line.split(separator: " ", omittingEmptySubsequences: true)
        guard f.count >= 4, let pid = Int(f[0]), let ppid = Int(f[1]) else { continue }
        byPid[pid] = Proc(pid: pid, ppid: ppid, user: String(f[2]), path: f[3...].joined(separator: " "), args: [])
    }
    for line in run("/bin/ps", ["-axww", "-o", "pid=,args="]).split(separator: "\n") {
        let t = line.trimmingCharacters(in: .whitespaces)
        guard let sp = t.firstIndex(of: " "), let pid = Int(t[..<sp]) else { continue }
        // Splitting on spaces is good enough for flags; paths with spaces only matter for argv[0].
        byPid[pid]?.args = t[sp...].split(separator: " ").map(String.init)
    }
    return Array(byPid.values)
}

// MARK: - System extensions

func systemExtensions() -> [[String: Any]] {
    var out: [[String: Any]] = []
    var category = ""
    for line in run("/usr/bin/systemextensionsctl", ["list"]).split(separator: "\n") {
        if line.hasPrefix("--- ") {
            category = String(line.dropFirst(4).split(separator: " ").first ?? "")
                .replacingOccurrences(of: "com.apple.system_extension.", with: "")
            continue
        }
        let f = line.split(separator: "\t").map { $0.trimmingCharacters(in: .whitespaces) }
        guard f.count >= 6, f[2].count == 10 else { continue }
        let bundle = f[3].components(separatedBy: " (").first ?? f[3]
        out.append(["category": category, "enabled": f[0] == "*", "active": f[1] == "*", "team_id": f[2],
                    "bundle_id": bundle, "name": f[4], "state": f[5]])
    }
    return out
}

// MARK: - Launch daemons and agents

func launchItems() -> [[String: Any]] {
    var dirs = [("/Library/LaunchDaemons", "daemon"), ("/Library/LaunchAgents", "agent")]
    let users = (try? FileManager.default.contentsOfDirectory(atPath: "/Users")) ?? []
    for u in users where !u.hasPrefix(".") && u != "Shared" { dirs.append(("/Users/\(u)/Library/LaunchAgents", "user agent")) }
    var out: [[String: Any]] = []
    for (dir, kind) in dirs {
        for f in (try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? [] where f.hasSuffix(".plist") && !f.hasPrefix("com.apple.") {
            guard let d = NSDictionary(contentsOfFile: "\(dir)/\(f)") as? [String: Any] else { continue }
            let program = (d["Program"] as? String) ?? ((d["ProgramArguments"] as? [String])?.first) ?? ""
            var item: [String: Any] = ["label": (d["Label"] as? String) ?? String(f.dropLast(6)), "kind": kind, "program": program, "plist": "\(dir)/\(f)"]
            if !program.isEmpty, let s = signer(program) { item["signer"] = s.json }
            out.append(item)
        }
    }
    return out
}

// MARK: - Configuration profiles and MDM (root for full detail)

func profilesEvidence() -> (profiles: [[String: Any]], mdmServer: String?) {
    guard getuid() == 0 else { return ([], nil) }
    let xml = run("/usr/bin/profiles", ["show", "-output", "stdout-xml"])
    guard let root = try? PropertyListSerialization.propertyList(from: Data(xml.utf8), format: nil) as? [String: Any] else { return ([], nil) }
    var out: [[String: Any]] = []
    var mdmServer: String?
    for (scope, value) in root {
        for p in (value as? [[String: Any]]) ?? [] {
            var tcc: [[String: Any]] = [], payloadTypes: [String] = [], sysextTeams: [String] = [], filters: [String] = []
            for item in (p["ProfileItems"] as? [[String: Any]]) ?? [] {
                let type = (item["PayloadType"] as? String) ?? ""
                payloadTypes.append(type)
                let content = item["PayloadContent"] as? [String: Any] ?? [:]
                switch type {
                case "com.apple.TCC.configuration-profile-policy":
                    for (service, entries) in (content["Services"] as? [String: Any]) ?? [:] {
                        for e in (entries as? [[String: Any]]) ?? [] {
                            let allowed = (e["Allowed"] as? Bool) ?? (e["Allowed"] as? Int).map { $0 != 0 }
                                ?? ((e["Authorization"] as? String).map { $0 == "Allow" || $0 == "AllowStandardUserToSetSystemService" } ?? false)
                            tcc.append(["service": service, "identifier": str(e["Identifier"]), "identifier_type": str(e["IdentifierType"]), "allowed": allowed])
                        }
                    }
                case "com.apple.mdm":
                    mdmServer = (content["ServerURL"] as? String) ?? (item["ServerURL"] as? String) ?? mdmServer
                case "com.apple.system-extension-policy":
                    sysextTeams += (content["AllowedTeamIdentifiers"] as? [String]) ?? []
                    sysextTeams += ((content["AllowedSystemExtensions"] as? [String: Any]) ?? [:]).keys
                case "com.apple.webcontent-filter":
                    filters.append(str(content["FilterDataProviderBundleIdentifier"] ?? content["PluginBundleID"]))
                default: break
                }
            }
            out.append(["scope": scope, "identifier": str(p["ProfileIdentifier"]), "name": str(p["ProfileDisplayName"]),
                        "organization": str(p["ProfileOrganization"]), "payload_types": payloadTypes, "tcc": tcc,
                        "system_extension_teams": sysextTeams, "content_filters": filters])
        }
    }
    return (out, mdmServer)
}

func enrollmentStatus() -> [String: Any] {
    let s = run("/usr/bin/profiles", ["status", "-type", "enrollment"])
    return ["dep": s.contains("Enrolled via DEP: Yes"), "mdm": s.contains("MDM enrollment: Yes"),
            "user_approved": s.contains("User Approved"), "raw": s.trimmingCharacters(in: .whitespacesAndNewlines)]
}

// MARK: - osquery instances

/// Finds every running osquery daemon, whoever installed it, and reads its flags.
func osqueryInstances(_ procs: [Proc]) -> [[String: Any]] {
    let byPid = Dictionary(procs.map { ($0.pid, $0) }, uniquingKeysWith: { a, _ in a })
    var out: [[String: Any]] = []
    // Tools rename osqueryd (JumpCloud ships jcosqueryi), so match any osquery binary started with flags.
    for p in procs where (p.path as NSString).lastPathComponent.lowercased().contains("osquery") && p.args.dropFirst().contains(where: { $0.hasPrefix("--") }) {
        // The watcher process carries the flags; its worker child is the same binary.
        if let parent = byPid[p.ppid], parent.path == p.path { continue }
        var flags: [String: String] = [:]
        func absorb(_ list: [String]) {
            var i = 0
            while i < list.count {
                let a = list[i]
                guard a.hasPrefix("--") else { i += 1; continue }
                let body = String(a.dropFirst(2))
                if let eq = body.firstIndex(of: "=") {
                    flags[String(body[..<eq])] = String(body[body.index(after: eq)...])
                } else if i + 1 < list.count, !list[i + 1].hasPrefix("--") {
                    flags[body] = list[i + 1]; i += 1
                } else {
                    flags[body] = "true"
                }
                i += 1
            }
        }
        absorb(Array(p.args.dropFirst()))
        if let ff = flags["flagfile"], let text = try? String(contentsOfFile: ff, encoding: .utf8) {
            absorb(text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.hasPrefix("#") })
        }
        // Never keep secrets in the evidence file.
        for k in flags.keys where k.contains("secret") || k.contains("token") || k.contains("key") { flags[k] = "(hidden)" }
        let parent = byPid[p.ppid]
        let manager = parent.flatMap { $0.pid == 1 ? nil : $0.path }
        let socket = flags["extensions_socket"] ?? "/var/osquery/osquery.em"
        out.append([
            "id": String(sha256Hex(socket).prefix(10)),
            "pid": p.pid, "binary": p.path, "socket": socket,
            "logger_path": flags["logger_path"] ?? "/var/log/osquery",
            "logger_plugin": flags["logger_plugin"] ?? "filesystem",
            "config_plugin": flags["config_plugin"] ?? "filesystem",
            "server": flags["tls_hostname"] ?? "",
            "manager_path": manager as Any,
            "manager_signer": manager.flatMap { signer($0)?.json } as Any,
            "signer": signer(p.path)?.json as Any,
            "endpoint_security_events": flags["disable_endpointsecurity"] == "false",
            "file_events": flags["enable_file_events"] == "true",
            "flags": flags,
        ])
    }
    return out
}

// MARK: - Apps

func installedApps() -> [[String: Any]] {
    var out: [[String: Any]] = []
    for dir in ["/Applications", "/Applications/Utilities", "/Library/Application Support"] {
        for f in (try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? [] where f.hasSuffix(".app") {
            let path = "\(dir)/\(f)"
            let info = NSDictionary(contentsOfFile: "\(path)/Contents/Info.plist") as? [String: Any] ?? [:]
            out.append(["name": String(f.dropLast(4)), "bundle_id": str(info["CFBundleIdentifier"]), "path": path])
        }
    }
    return out
}

// MARK: - All evidence

func collectEvidence() -> [String: Any] {
    let procs = processes()
    var running: [[String: Any]] = []
    var seen = Set<String>()
    for p in procs where p.path.hasPrefix("/") && !seen.contains(p.path) {
        seen.insert(p.path)
        // Apple's own programs are part of macOS, not a third-party tool.
        if p.path.hasPrefix("/System/") || p.path.hasPrefix("/usr/libexec/") || p.path.hasPrefix("/usr/sbin/") || p.path.hasPrefix("/sbin/") { continue }
        guard let s = signer(p.path), !s.apple else { continue }
        running.append(["path": p.path, "user": p.user, "pid": p.pid, "signer": s.json])
    }
    let (profiles, mdmServer) = profilesEvidence()
    return [
        "schema_version": schemaVersion,
        "collected_at": Int(Date().timeIntervalSince1970),
        "as_root": getuid() == 0,
        "system_extensions": systemExtensions(),
        "launch_items": launchItems(),
        "running": running,
        "profiles": profiles,
        "mdm": enrollmentStatus().merging(["server": mdmServer as Any]) { a, _ in a },
        "osquery": osqueryInstances(procs),
        "apps": installedApps(),
    ]
}

func loadEvidence() -> [String: Any] {
    if getuid() == 0 { return collectEvidence() }
    // Root sees profiles and osquery flag files. Without root, use the collector's copy if it exists.
    if let d = try? Data(contentsOf: copyDir().appendingPathComponent("evidence.json")),
       let e = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] { return e }
    return collectEvidence()
}
