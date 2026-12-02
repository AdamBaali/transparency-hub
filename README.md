<p align="center"><img src="docs/icon.png" width="128" alt=""></p>

<h1 align="center">Transparency Hub</h1>

<p align="center">See which tools can watch or manage your Mac, what each one is allowed to do, and what osquery-based tools ask about it.<br>Evidence from macOS itself, not from vendor claims.</p>

<p align="center"><img src="docs/screenshots/overview.png" width="860" alt="Overview: five tools found on a Mac, where they overlap, and what each can do"></p>

> Screenshots use the made-up demo Mac in `demo/`, not a real device.

## Why

Work Macs often run several agents at once: an EDR, an MDM, an identity agent, a network client, an osquery tool. Each vendor describes itself. People who use the Mac rarely see what any of them can actually do, so they assume the worst.

Transparency Hub asks macOS instead. It is read-only, runs entirely on the Mac, and works for any vendor, including ones it has never heard of.

## What it finds

| Evidence macOS records | What it means |
| --- | --- |
| Endpoint Security system extensions and entitlements | The tool can see every program that starts and files that change |
| Network extensions and entitlements | The tool can see, filter, or route network traffic |
| Privacy permissions granted by configuration profiles | Full Disk Access, Input Monitoring, Screen Recording, Accessibility, and more |
| MDM enrolment | The server can install apps and settings, lock, or erase the Mac |
| Launch daemons | The tool runs as root from startup |
| Running `osqueryd` processes | The tool can ask SQL questions about the Mac |

Code signatures name each vendor and Team ID. A catalog of 43 common tools (`catalog/agents.json`) adds a product name, a category, and what the vendor documents, such as remote shells or query consoles. What was observed and what a vendor documents are always shown apart.

When more than one tool can do the same thing, the hub says so.

## osquery, whoever runs it

The hub finds every running osquery, reads its flags, and works out which product launched it. For each one it shows every scheduled query, how often it runs, the exact result it sent, and a plain-language explanation written from a guide to 74 osquery tables. No AI and no network are involved.

It also reads osquery's own status logs for on-demand queries, such as an admin's live query, and says whether that list is complete. Tools that keep no results on the Mac are labelled as such.

<p align="center"><img src="docs/screenshots/report-detail.png" width="860" alt="One osquery report: what it looks at, why, what it cannot see, the result, and the SQL"></p>

## Simple and detailed

Simple mode answers "what can see me" in a sentence per tool. Detailed mode shows the evidence behind every mark: the system extension, the entitlement, the profile that granted the permission, the SQL, and the result.

<p align="center"><img src="docs/screenshots/overview-evidence.png" width="860" alt="Detailed mode with the evidence behind each capability"></p>

## Install

Signed and notarised builds will be published on the [Releases](https://github.com/AdamBaali/transparency-hub/releases) page.

Until then, build it yourself. You need macOS 13 or later and the Xcode command line tools:

```bash
git clone https://github.com/AdamBaali/transparency-hub.git
```

```bash
cd transparency-hub && ./build.sh
```

```bash
open "$HOME/Applications/Transparency Hub.app"
```

The build is a universal app for Apple silicon and Intel Macs.

## Privacy and permissions

- **Read-only.** The hub changes no tool, setting, or file it reports on.
- **Stays on the Mac.** Nothing is sent anywhere.
- **One password prompt.** Configuration profiles and osquery's files are readable only by root. When the app starts, it asks for an administrator password once and starts a small collector that copies them into a folder only you can read. The collector stops when the app quits.
- **AI is optional and on-device.** On Macs with Apple Intelligence, a button can ask Apple's on-device model for a longer explanation of a report. Everything else uses no AI.

## CLI for scripts and agents

The app is also a command-line tool, linked as `~/.local/bin/thub` by `build.sh`. Every command takes `--json`.

```bash
sudo thub agents
```

```bash
thub overlap
```

```bash
thub reports --json
```

```bash
thub ondemand
```

Without `sudo`, `thub` reads the copy the app keeps.

## Try it with demo data

```bash
python3 demo/make-demo.py
```

```bash
THUB_HOME=demo/home thub agents
```

## Add a tool to the catalog

Detection does not need the catalog, so an unknown tool still shows up with its signer and capabilities. To give it a name, add an entry to `catalog/agents.json`:

```json
{"id": "example", "name": "Example EDR", "category": "edr",
 "match": {"team_ids": ["ABCDE12345"], "bundle_prefixes": ["com.example."], "labels": ["com.example."]},
 "documented": ["Remote shell for admins"],
 "sources": ["https://example.com/docs/mdm-deployment"]}
```

Only add a Team ID you have seen in a real signature (`codesign -dvv <path>`) or in the vendor's own MDM documentation, and list your sources. See [CONTRIBUTING.md](CONTRIBUTING.md).

## Signing and notarisation

For maintainers with an Apple Developer ID:

```bash
SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" ./build.sh dist
```

```bash
scripts/notarize.sh
```

`build.sh dist` signs with the hardened runtime and a secure timestamp, and zips the app into `dist/`. `scripts/notarize.sh` submits it, staples the ticket, and checks it with Gatekeeper. The release workflow in `.github/workflows/release.yml` does the same on GitHub when the signing secrets are set, and publishes an unsigned build when they are not.

## Limits

- Privacy permissions you granted yourself in System Settings live in a database macOS protects even from root, so the hub shows only permissions granted by profiles.
- An entitlement means a tool is allowed to use Endpoint Security or network extensions. It does not prove what the tool collects.
- Tools that do not use osquery do not reveal their queries. The hub shows what they can access, not what they collect.
- On-demand queries appear only when osquery logs them: by default only failures, unless `distributed_loginfo` is on.

## Layout

| Path | What it is |
| --- | --- |
| `Sources/Evidence.swift` | Reads macOS evidence: signatures, extensions, profiles, launchd, osquery |
| `Sources/Agents.swift` | Groups evidence by vendor, applies the catalog, finds overlap |
| `Sources/Core.swift` | osquery reports, on-demand queries, and the table guide |
| `Sources/AppleAI.swift` | Optional explanation with Apple's on-device model |
| `Sources/CLI.swift`, `Sources/App.swift` | The `thub` CLI and the app window |
| `Resources/` | The page and the app icon |
| `catalog/` | Tool catalog and osquery table guide |
| `demo/` | Made-up demo Mac for screenshots and tests |
| `scripts/` | Notarisation and icon scripts |

## Licence

MIT. See [LICENSE](LICENSE).
