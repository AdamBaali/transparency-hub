<p align="center"><img src="docs/icon.png" width="112" alt=""></p>

<h1 align="center">Transparency Hub</h1>

<p align="center">See which tools can watch or manage your Mac, what each one is allowed to do, and what osquery asks about it.<br>Built on evidence from macOS itself — not vendor claims.</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-13%2B-blue" alt="macOS 13+">
  <img src="https://img.shields.io/badge/arch-arm64%20%26%20Intel-blue" alt="Universal arm64 & Intel">
  <img src="https://img.shields.io/badge/UI-Native%20SwiftUI-orange" alt="Native SwiftUI">
  <img src="https://img.shields.io/badge/mode-Read--Only-success" alt="Read-Only">
  <img src="https://img.shields.io/badge/admin-Not%20Required-success" alt="No Admin Required">
  <img src="https://img.shields.io/badge/licence-MIT-lightgrey" alt="MIT Licence">
</p>

<p align="center"><img src="docs/screenshots/native-overview.png" width="880" alt="Overview: five tools found on a Mac, capability matrix, and where they overlap"></p>

> Screenshots use the synthetic demo Mac in `demo/`, not a real device.

## Install

Download from [Releases](https://github.com/AdamBaali/transparency-hub/releases), or build locally with `./build.sh`:

- **`TransparencyHub-*.pkg`** — Installs `/Applications/Transparency Hub.app` and `/usr/local/bin/thub` (ready for Fleet, Jamf, Kandji, or Munki).
- **`TransparencyHub-*.zip`** — Standalone app bundle; drag `Transparency Hub.app` to `/Applications`.
- **`TransparencyHub-Helper-*.pkg`** (optional, for IT) — Lets standard users see osquery reports with no password. See [For IT teams](#for-it-teams).

### For IT teams

Some osquery files are readable only by root, so without help the app asks for an administrator password (**Unlock osquery**). Deploy `TransparencyHub-Helper-*.pkg` alongside the main package to avoid that:

- It installs one LaunchDaemon, `io.github.adambaali.transparency-hub.collector`, which runs `thub collect --shared` every 4 minutes.
- That copies osquery schedules, logs, and the macOS evidence to `/Library/Application Support/TransparencyHub/data`, owned by root and readable by local users (group `staff`). It only reads, changes no osquery setting, and sends nothing off the Mac.
- The app and `thub` read whichever copy is newer: this one or the app's own. **Unlock osquery** only appears when neither exists.
- On a Mac shared by several people, every local user can read that copy, including osquery results about the whole Mac.

To remove it:

```bash
sudo launchctl bootout system/io.github.adambaali.transparency-hub.collector
sudo rm /Library/LaunchDaemons/io.github.adambaali.transparency-hub.collector.plist
sudo rm -rf "/Library/Application Support/TransparencyHub/data"
sudo pkgutil --forget io.github.adambaali.transparency-hub.helper
```

## What it shows

- **Who can see this Mac:** Reads code signatures, Endpoint Security and network extensions, profile-granted privacy permissions (Full Disk Access, Screen Recording, Input Monitoring, Accessibility), MDM enrolment, launch daemons, and running `osqueryd` instances. Matches 44 tools in [`catalog/agents.json`](catalog/agents.json), keeps macOS evidence separate from vendor claims, and highlights overlap.
- **osquery reports:** Inspects any running osquery, explains scheduled queries in plain language from [`catalog/tables.json`](catalog/tables.json) (74 tables), charts run history, and surfaces logged results and on-demand queries.
- **Recent scripts and checks:** For tools whose catalogue entry names a local activity log, lists the scripts and checks it logged as having run: name, how many times, and when. The log shows that each one ran, not what it did.
- **What changed:** A note at the top lists tools, capabilities, and osquery reports that appeared or disappeared since you last clicked **Got It**.
- **Simple & Detailed views + safe export:** Switch between plain English and raw evidence, reveal binaries in Finder, or export Markdown/JSON with **Hide Personal Details** to strip your name, Mac name, and serial number.

<p align="center"><img src="docs/screenshots/native-osquery.png" width="880" alt="osquery reports summary with Swift Charts sensitivity bar and grouped queries"></p>

<p align="center"><img src="docs/screenshots/native-report-detail.png" width="880" alt="Detailed osquery report: plain-language explanation, run history chart, result table, and SQL"></p>

## Privacy

- **Read-only & offline:** Changes nothing and sends nothing off the Mac.
- **No password prompt on launch:** Standard users see tools, capabilities, profiles, and MDM enrolment straight away. **Unlock osquery** is optional for root-only osquery schedules and logs, and not needed at all where IT has installed the helper package.
- **Optional on-device AI:** Uses Apple's local model only when clicked on supported Macs.

## CLI

```bash
thub agents
thub overlap
thub changes                    # new or removed since you last marked them seen
thub reports --json
thub evidence --json --redact   # strips Mac name, user name, and serial number
```

Every command supports `--json` and `--redact`. Run with `sudo` to read root-only osquery files directly from the terminal.

## Limits

- User-granted permissions in System Settings live in a macOS-protected TCC database; only profile-granted permissions are readable.
- Entitlements show what a tool *can* use (such as Endpoint Security), not what it actually sends.
- Scripts and checks from MDM and RMM tools (Jamf policies, Intune scripts, Munki, Nexthink Remote Actions) appear only once a catalogue entry names that tool's log; none are in the catalogue yet. Entries checked against a real log are welcome — see [CONTRIBUTING.md](CONTRIBUTING.md#activity-logs-scripts-and-checks-that-ran) and [#1](https://github.com/AdamBaali/transparency-hub/issues/1).
- On-demand osquery queries appear only when osquery logs them.

## Roadmap, Contributing & Licence

See open user stories in [Issues](https://github.com/AdamBaali/transparency-hub/issues), architecture notes in [DESIGN.md](DESIGN.md), and contributor guidelines in [CONTRIBUTING.md](CONTRIBUTING.md). Released under the [MIT Licence](LICENSE).
