# Contributing

Thank you for helping. The most useful contributions are catalogue entries and fixes to the osquery table guide.

## Catalogue entries

`catalog/agents.json` names tools. Detection works without it, so an entry only adds a name, a category, documented features, and notes.

- **Team IDs:** add one only if you have seen it in a real code signature (`codesign -dvv <path>`) or in the vendor's own MDM documentation, such as a system extension or privacy profile.
- **Sources:** list where each identifier and documented feature comes from. Mark anything from a community source, such as a forum post or another vendor's guide, as secondary.
- **Documented features:** describe what the vendor's documentation says the tool can do, in plain words. Do not describe what it does by default.
- **Shared Team IDs:** some vendors sign many products with one Team ID. Match those products by bundle ID prefix instead.

### Activity logs (scripts and checks that ran)

A tool can list the local logs where it records each script or check it runs. The app then shows a "Recent scripts and checks" list for that tool: name, how many times, and the last run. Add this only from a log you have seen on a real Mac.

```json
"activity_logs": [
  {
    "path": "/var/log/example.log",
    "pattern": "^(?<time>\\w{3} \\w{3} \\d{2} \\d{2}:\\d{2}:\\d{2}) .*Running script (?<name>.+)$",
    "time_format": "EEE MMM dd HH:mm:ss",
    "source": "Line seen in /var/log/example.log on a Mac running Example 1.2, macOS 15"
  }
]
```

- **`path`:** a log file, or a folder; with a folder, `files` is a regular expression for which file names to read.
- **`pattern`:** a regular expression, matched per line. The `name` group is required; `time` is optional.
- **`time_format`:** how to read the `time` group ([Unicode date pattern](https://unicode-org.github.io/icu/userguide/format_parse/datetime/)). Leave it out if the log has no times.
- **`source`:** the tool version and macOS version where you saw the line. Paste one example line, with any device name, user name, or serial number removed, in the pull request.
- Logs are read as the signed-in user, never with a password, and only the last 2 MB of each file. A log the user cannot read is listed as unreadable rather than hidden.

## Writing and design

Wording follows [Fleet's writing guide](https://fleetdm.com/handbook/company/writing): short sentences, plain English, active voice, and sentence case for headings, buttons, and labels inside the window. Menu bar items keep the macOS convention of title case. No fear and no hype: describe what a tool can do, calmly and exactly, and avoid words like "seamless" or "robust". Use "device", not "endpoint", except in product or category names.

Colours come from Fleet's core palette in `Sources/Palette.swift`, without Fleet Green, and fonts and controls stay native to macOS. Check new screens in both light and dark mode: `THUB_APPEARANCE=dark THUB_SCREENSHOT_DIR=/tmp/shots scripts/make-screenshots.sh`.

## Table guide

`catalog/tables.json` explains osquery tables in plain words. Each entry must only claim what the table's columns can return. Check against the osquery schema before changing an entry.

## Building & Testing from Source

Requires macOS 13 or later and the Xcode command line tools:

```bash
git clone https://github.com/AdamBaali/transparency-hub.git
cd transparency-hub
./build.sh
open "$HOME/Applications/Transparency Hub.app"
```

Run the test suite and demo data checks:

```bash
python3 demo/make-demo.py
THUB_HOME=demo/home thub agents
./test.sh
```

To update the native screenshots in `docs/screenshots/`:

```bash
scripts/make-screenshots.sh
```

## Signing, Packaging & Notarisation

For maintainers with Apple Developer ID certificates:

```bash
SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" ./build.sh dist
SIGN_INSTALLER_IDENTITY="Developer ID Installer: Your Name (TEAMID)" scripts/build-pkg.sh
scripts/notarize.sh
```

`build.sh dist` signs the universal binary and bundle with the hardened runtime, entitlements (`Resources/Entitlements.plist`), and a secure timestamp, and zips the app into `dist/`. `scripts/build-pkg.sh` creates an MDM-ready `.pkg` installer in `dist/`. `scripts/notarize.sh` submits the `.zip` and `.pkg`, staples the tickets, and validates them with Gatekeeper. The release workflow in `.github/workflows/release.yml` runs automatically on version tags (`v*`).

## Code & Layout

| Path | What it is |
| --- | --- |
| `Sources/Evidence.swift` | Reads macOS evidence: code signatures, system extensions, configuration profiles, MDM enrolment, launchd, and osquery |
| `Sources/Agents.swift` | Groups evidence by vendor, applies the catalogue, finds overlap |
| `Sources/Core.swift` | osquery reports, on-demand queries, and the table guide |
| `Sources/Models.swift`, `Sources/Store.swift`, `Sources/Views.swift` | Native SwiftUI & Swift Charts macOS interface, plus report export and redaction |
| `Sources/AppleAI.swift` | Optional explanation with Apple's on-device model |
| `Sources/CLI.swift`, `Sources/App.swift` | The `thub` CLI and AppKit host |
| `Resources/` | App icon and Hardened Runtime entitlements |
| `catalog/` | Tool catalogue and osquery table guide |
| `demo/` | Made-up demo Mac for screenshots and tests |
| `scripts/` | Packaging, notarisation, screenshot, and icon scripts |

- Keep the code vendor neutral. Anything specific to a tool belongs in the catalogue.
- The app must stay read-only, and nothing may leave the Mac.

## Writing style

Short, plain sentences in British English. Comments explain why, not what.
