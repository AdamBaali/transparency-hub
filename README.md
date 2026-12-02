<p align="center"><img src="docs/icon.png" width="128" alt=""></p>

<h1 align="center">Transparency Hub</h1>

<p align="center">See which tools can watch or manage your Mac, what each one is allowed to do, and what osquery-based tools ask about it.<br>Evidence from macOS itself, not from vendor claims.</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-13%2B-blue" alt="macOS 13+">
  <img src="https://img.shields.io/badge/arch-arm64%20%26%20Intel-blue" alt="Universal arm64 & Intel">
  <img src="https://img.shields.io/badge/UI-Native%20SwiftUI-orange" alt="Native SwiftUI">
  <img src="https://img.shields.io/badge/mode-Read--Only-success" alt="Read-Only">
  <img src="https://img.shields.io/badge/admin-Not%20Required-success" alt="No Admin Required">
  <img src="https://img.shields.io/badge/licence-MIT-lightgrey" alt="MIT Licence">
</p>

<p align="center"><img src="docs/screenshots/overview.png" width="880" alt="Overview: native macOS window showing five tools, capability matrix, and overlap"></p>

> Screenshots show the made-up demo Mac in `demo/`, not a real device.

## Why

Work Macs often run several agents at once: an EDR, an MDM, an identity agent, a network client, an osquery tool. Each vendor describes itself. People who use the Mac rarely see what any of them can actually do, so they assume the worst.

Transparency Hub asks macOS instead. It is a native SwiftUI app, read-only, runs entirely on the Mac, works without administrator rights on launch, and handles any vendor — including ones it has never heard of.

## Download & Install

Download the latest signed and notarised release from the [Releases](https://github.com/AdamBaali/transparency-hub/releases) page:

- **Installer package (`TransparencyHub-*.pkg`)** — Double-click to install `/Applications/Transparency Hub.app` and link the `thub` CLI at `/usr/local/bin/thub`, or deploy directly with Fleet, Jamf, Kandji, or Munki.
- **App archive (`TransparencyHub-*.zip`)** — Unzip and drag `Transparency Hub.app` to `/Applications`.
- **Checksums (`SHA256SUMS.txt`)** — Verify downloads with `shasum -a 256 -c SHA256SUMS.txt`.

## What it finds

| Evidence macOS records | What it means |
| --- | --- |
| Endpoint Security system extensions and entitlements | The tool can see every program that starts and files that change |
| Network extensions and entitlements | The tool can see, filter, or route network traffic |
| Privacy permissions granted by configuration profiles | Full Disk Access, Input Monitoring, Screen Recording, Accessibility, and more |
| MDM enrolment and installed profiles | The server can install apps and settings, lock, or erase the Mac |
| System security baseline | FileVault, System Integrity Protection, Gatekeeper, and Application Firewall status |
| Launch daemons | The tool runs as root from startup |
| Running `osqueryd` processes | The tool can ask SQL questions about the Mac |

Code signatures name each vendor and Team ID. A catalog of 43 common tools (`catalog/agents.json`) adds a product name, a category, and what the vendor documents, such as remote shells or query consoles. What was observed and what a vendor documents are always shown apart.

When more than one tool can do the same thing, the hub highlights the overlap.

## Native macOS features

- **Simple and Detailed views** — Switch between plain-language summaries and full code-signing, entitlement, profile, and SQL evidence.
- **System Security & Profiles** — Inspect FileVault, SIP, Gatekeeper, Firewall, MDM enrolment, and all installed configuration profiles, with one-click shortcuts into System Settings.
- **Native tools inspection** — Real app icons, **Reveal in Finder** for installed binaries, and clickable vendor documentation sources.
- **Export & share** — Export a full Markdown or JSON report, or copy a Markdown summary directly to the Clipboard.

<p align="center"><img src="docs/screenshots/overview-evidence.png" width="880" alt="Detailed tool evidence: code signature, capabilities, macOS evidence, and vendor documentation"></p>

<p align="center"><img src="docs/screenshots/system-security.png" width="880" alt="System Security baseline, System Settings links, and installed configuration profiles"></p>

## osquery, whoever runs it

The hub finds every running osquery, reads its flags, and works out which product launched it. For each scheduled query it shows how often it runs, its sensitivity level, the exact result it sent, row-count history with Swift Charts, and a plain-language explanation written from a guide to 74 osquery tables. No AI and no network are involved.

It also reads osquery's own status logs for on-demand queries, such as an admin's live query, and states whether that list is complete. Tools that keep no results on the Mac are labelled as such.

<p align="center"><img src="docs/screenshots/osquery-reports.png" width="880" alt="osquery reports summary with Swift Charts sensitivity breakdown"></p>

<p align="center"><img src="docs/screenshots/report-detail.png" width="880" alt="Detailed osquery report with run history chart, plain-language explanation, results table, and SQL"></p>

## Privacy and permissions

- **Read-only.** The hub changes no tool, setting, or file it reports on.
- **Stays on the Mac.** Nothing is sent anywhere.
- **No password prompt on launch.** Standard (non-admin) users can open the app immediately: configuration profiles, MDM enrolment, system security status, extensions, launch items, and running processes are read without administrator privileges. Only root-protected osquery sockets and snapshot logs require elevation, which is strictly optional via **Unlock osquery** when present.
- **AI is optional and on-device.** On Macs with Apple Intelligence, a button can ask Apple's on-device model for a longer explanation of a report. Everything else uses no AI.

## CLI for scripts and agents

When installed via the `.pkg`, `thub` is linked at `/usr/local/bin/thub`. Every command takes `--json`.

```bash
thub agents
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

```bash
thub --version
```

Without `sudo`, `thub` reads everything macOS permits directly (including configuration profiles via System Profiler) or any copy saved by **Unlock osquery**. Run with `sudo` if you want live root-only osquery schedules and snapshot logs from the terminal.

## Limits

- Privacy permissions you granted yourself in System Settings live in a database macOS protects even from root, so the hub shows only permissions granted by profiles.
- An entitlement means a tool is allowed to use Endpoint Security or network extensions. It does not prove what the tool collects.
- Tools that do not use osquery do not reveal their queries. The hub shows what they can access, not what they collect.
- On-demand queries appear only when osquery logs them: by default only failures, unless `distributed_loginfo` is on.

## Contributing

Want to add a tool to `catalog/agents.json`, improve `catalog/tables.json`, or build from source? See [CONTRIBUTING.md](CONTRIBUTING.md).

## Licence

MIT. See [LICENSE](LICENSE).
