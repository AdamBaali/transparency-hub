// What the organisation says about its own tools: who manages the Mac, who to ask, where its privacy
// notice is, and why each tool is installed. macOS evidence shows what a tool is allowed to do; only the
// organisation can say why it runs it, which is what a monitoring notice needs and what employees ask.
//
// Sources, first found wins:
//   1. A configuration profile for io.github.adambaali.transparency-hub (managed preferences), the usual
//      way Mac admins configure apps. Keys: OrganisationName, Contact, PrivacyNoticeURL, ToolNotes.
//   2. /Library/Application Support/TransparencyHub/organisation.json
//   3. organisation.json in the user's Transparency Hub folder (or THUB_HOME, used by tests and the demo).
// The JSON file uses the same keys in snake_case: organisation_name, contact, privacy_notice_url, tool_notes.
import Foundation

let preferencesDomain = "io.github.adambaali.transparency-hub" as CFString

struct Organisation {
    var name = ""
    var contact = ""
    var privacyNoticeURL = ""
    /// Catalogue tool id (such as "crowdstrike") or tool name, either case, to the organisation's note.
    var toolNotes: [String: String] = [:]
    var source = ""

    var isEmpty: Bool { name.isEmpty && contact.isEmpty && privacyNoticeURL.isEmpty && toolNotes.isEmpty }

    static func load() -> Organisation {
        if ProcessInfo.processInfo.environment["THUB_HOME"] == nil, let o = fromManagedPreferences() { return o }
        for url in [URL(fileURLWithPath: "/Library/Application Support/TransparencyHub/organisation.json"),
                    appSupportDir().appendingPathComponent("organisation.json")] {
            if ProcessInfo.processInfo.environment["THUB_HOME"] != nil, url.path.hasPrefix("/Library/") { continue }
            if let d = try? Data(contentsOf: url), let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] {
                var org = Organisation(name: str(o["organisation_name"]), contact: str(o["contact"]),
                                       privacyNoticeURL: str(o["privacy_notice_url"]),
                                       toolNotes: (o["tool_notes"] as? [String: String]) ?? [:])
                org.source = url.path
                if !org.isEmpty { return org }
            }
        }
        return Organisation()
    }

    private static func fromManagedPreferences() -> Organisation? {
        guard CFPreferencesAppValueIsForced("OrganisationName" as CFString, preferencesDomain)
                || CFPreferencesAppValueIsForced("ToolNotes" as CFString, preferencesDomain) else { return nil }
        func value(_ key: String) -> Any? { CFPreferencesCopyAppValue(key as CFString, preferencesDomain) }
        var org = Organisation(name: (value("OrganisationName") as? String) ?? "", contact: (value("Contact") as? String) ?? "",
                               privacyNoticeURL: (value("PrivacyNoticeURL") as? String) ?? "",
                               toolNotes: (value("ToolNotes") as? [String: String]) ?? [:])
        org.source = "configuration profile"
        return org.isEmpty ? nil : org
    }

    /// The note for a tool, matched on its catalogue id or its name, ignoring case.
    func note(toolID: String, name: String) -> String {
        for (k, v) in toolNotes where k.caseInsensitiveCompare(toolID) == .orderedSame || k.caseInsensitiveCompare(name) == .orderedSame {
            return v
        }
        return ""
    }

    var json: [String: Any] {
        ["name": name, "contact": contact, "privacy_notice_url": privacyNoticeURL, "source": source]
    }
}
