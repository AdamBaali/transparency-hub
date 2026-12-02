# Contributing

Thank you for helping. The most useful contributions are catalogue entries and fixes to the osquery table guide.

## Catalogue entries

`catalog/agents.json` names tools. Detection works without it, so an entry only adds a name, a category, documented features, and notes.

- **Team IDs:** add one only if you have seen it in a real code signature (`codesign -dvv <path>`) or in the vendor's own MDM documentation, such as a system extension or privacy profile.
- **Sources:** list where each identifier and documented feature comes from. Mark anything from a community source, such as a forum post or another vendor's guide, as secondary.
- **Documented features:** describe what the vendor's documentation says the tool can do, in plain words. Do not describe what it does by default.
- **Shared Team IDs:** some vendors sign many products with one Team ID. Match those products by bundle ID prefix instead.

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
