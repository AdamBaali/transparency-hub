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

// MARK: - Configuration profiles and MDM (works without root via system_profiler; root uses profiles CLI)

private func extractProfilePayload(
    type: String,
    content: [String: Any],
    item: [String: Any],
    tcc: inout [[String: Any]],
    mdmServer: inout String?,
    sysextTeams: inout [String],
    filters: inout [String]
) {
    switch type {
    case "com.apple.TCC.configuration-profile-policy":
        for (service, entries) in (content["Services"] as? [String: Any]) ?? [:] {
            for e in (entries as? [[String: Any]]) ?? [] {
                let allowed: Bool
                if let b = e["Allowed"] as? Bool { allowed = b }
                else if let i = e["Allowed"] as? Int { allowed = i != 0 }
                else if let s = e["Allowed"] as? String {
                    allowed = s == "1" || s.caseInsensitiveCompare("true") == .orderedSame || s.caseInsensitiveCompare("yes") == .orderedSame
                } else if let auth = e["Authorization"] as? String {
                    allowed = auth == "Allow" || auth == "AllowStandardUserToSetSystemService"
                } else {
                    allowed = false
                }
                let ident = str(e["Identifier"])
                let identType = str(e["IdentifierType"]).isEmpty ? (ident.hasPrefix("/") ? "path" : "bundleID") : str(e["IdentifierType"])
                tcc.append(["service": service, "identifier": ident, "identifier_type": identType, "allowed": allowed])
            }
        }
    case "com.apple.mdm":
        mdmServer = (content["ServerURL"] as? String) ?? (item["ServerURL"] as? String) ?? mdmServer
    case "com.apple.system-extension-policy":
        sysextTeams += (content["AllowedTeamIdentifiers"] as? [String]) ?? []
        sysextTeams += ((content["AllowedSystemExtensions"] as? [String: Any]) ?? [:]).keys
    case "com.apple.webcontent-filter":
        filters.append(str(content["FilterDataProviderBundleIdentifier"] ?? content["PluginBundleID"]))
    default:
        break
    }
}

func profilesEvidence() -> (profiles: [[String: Any]], mdmServer: String?, readable: Bool) {
    if getuid() == 0 {
        let xml = run("/usr/bin/profiles", ["show", "-output", "stdout-xml"])
        guard let root = try? PropertyListSerialization.propertyList(from: Data(xml.utf8), format: nil) as? [String: Any] else {
            return ([], nil, false)
        }
        var out: [[String: Any]] = []
        var mdmServer: String?
        for (scope, value) in root {
            for p in (value as? [[String: Any]]) ?? [] {
                var tcc: [[String: Any]] = [], payloadTypes: [String] = [], sysextTeams: [String] = [], filters: [String] = []
                for item in (p["ProfileItems"] as? [[String: Any]]) ?? [] {
                    let type = (item["PayloadType"] as? String) ?? ""
                    payloadTypes.append(type)
                    let content = item["PayloadContent"] as? [String: Any] ?? [:]
                    extractProfilePayload(type: type, content: content, item: item,
                                          tcc: &tcc, mdmServer: &mdmServer, sysextTeams: &sysextTeams, filters: &filters)
                }
                out.append(["scope": scope, "identifier": str(p["ProfileIdentifier"]), "name": str(p["ProfileDisplayName"]),
                            "organization": str(p["ProfileOrganization"]), "payload_types": payloadTypes, "tcc": tcc,
                            "system_extension_teams": sysextTeams, "content_filters": filters])
            }
        }
        return (out, mdmServer, true)
    }

    // Standard users can read installed configuration profiles via system_profiler without admin privileges.
    let jsonText = run("/usr/sbin/system_profiler", ["SPConfigurationProfileDataType", "-json"])
    guard let root = (try? JSONSerialization.jsonObject(with: Data(jsonText.utf8))) as? [String: Any],
          let groups = root["SPConfigurationProfileDataType"] as? [[String: Any]] else {
        return ([], nil, false)
    }
    var out: [[String: Any]] = []
    var mdmServer: String?
    for group in groups {
        let scope = str(group["_name"]).isEmpty ? "_computerlevel" : str(group["_name"])
        for p in (group["_items"] as? [[String: Any]]) ?? [] {
            var tcc: [[String: Any]] = [], payloadTypes: [String] = [], sysextTeams: [String] = [], filters: [String] = []
            for item in (p["_items"] as? [[String: Any]]) ?? [] {
                let type = str(item["_name"])
                payloadTypes.append(type)
                let content: [String: Any]
                if let raw = item["spconfigprofile_payload_data"] as? String,
                   let parsed = (try? PropertyListSerialization.propertyList(from: Data(raw.utf8), format: nil)) as? [String: Any] {
                    content = parsed
                } else {
                    content = [:]
                }
                extractProfilePayload(type: type, content: content, item: item,
                                      tcc: &tcc, mdmServer: &mdmServer, sysextTeams: &sysextTeams, filters: &filters)
            }
            out.append(["scope": scope, "identifier": str(p["spconfigprofile_profile_identifier"]),
                        "name": str(p["_name"]), "organization": str(p["spconfigprofile_organization"]),
                        "payload_types": payloadTypes, "tcc": tcc,
                        "system_extension_teams": sysextTeams, "content_filters": filters])
        }
    }
    return (out, mdmServer, true)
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

// MARK: - System security baseline

private func runStatus(_ exe: String, _ args: [String]) -> String {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: exe)
    p.arguments = args
    let out = Pipe(), err = Pipe()
    p.standardOutput = out
    p.standardError = err
    guard (try? p.run()) != nil else { return "" }
    let outStr = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        .trimmingCharacters(in: .whitespacesAndNewlines)
    let errStr = String(decoding: err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        .trimmingCharacters(in: .whitespacesAndNewlines)
    p.waitUntilExit()
    return outStr.isEmpty ? errStr : outStr
}

func systemSecurityStatus() -> [String: Any] {
    let fv = runStatus("/usr/bin/fdesetup", ["status"])
    let sip = runStatus("/usr/bin/csrutil", ["status"])
    let gk = runStatus("/usr/sbin/spctl", ["--status"])
    let fw = runStatus("/usr/libexec/ApplicationFirewall/socketfilterfw", ["--getglobalstate"])
    return [
        "filevault": ["enabled": fv.contains("FileVault is On"), "detail": fv],
        "sip": ["enabled": sip.lowercased().contains("enabled"), "detail": sip],
        "gatekeeper": ["enabled": gk.lowercased().contains("assessments enabled"), "detail": gk],
        "firewall": ["enabled": fw.lowercased().contains("enabled") || fw.contains("State = 1") || fw.contains("State = 2"), "detail": fw],
    ]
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
    let (profiles, mdmServer, profilesReadable) = profilesEvidence()
    return [
        "schema_version": schemaVersion,
        "collected_at": Int(Date().timeIntervalSince1970),
        "as_root": getuid() == 0,
        "profiles_readable": profilesReadable,
        "security": systemSecurityStatus(),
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
    let evURL = copyDir().appendingPathComponent("evidence.json")
    let hasCustomHome = ProcessInfo.processInfo.environment["THUB_HOME"] != nil
    if let d = try? Data(contentsOf: evURL),
       let e = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] {
        if hasCustomHome { return e }
        let age = (try? FileManager.default.attributesOfItem(atPath: evURL.path)[.modificationDate] as? Date).map { Date().timeIntervalSince($0) } ?? .infinity
        if age <= 600, e["as_root"] as? Bool == true { return e }
    }
    return collectEvidence()
}
