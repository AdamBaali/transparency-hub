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

<p align="center"><img src="docs/screenshots/native-overview.png" width="880" alt="Overview: five tools found on a Mac, capability matrix, and where they overlap"></p>

> Screenshots use the made-up demo Mac in `demo/`, not a real device.

## Why

Work Macs often run several agents at once: an EDR, an MDM, an identity agent, a network client, and an osquery tool. Each vendor describes itself. People who use the Mac rarely see what any of them can actually do, so they assume the worst.

Transparency Hub asks macOS instead. It is a native SwiftUI app, read-only, runs entirely on the Mac, opens without an administrator password prompt, and works for any vendor — including tools it has never heard of.

## Download & Install

Download the latest release from [Releases](https://github.com/AdamBaali/transparency-hub/releases):

- **Installer package (`TransparencyHub-*.pkg`)** — Double-click to install `/Applications/Transparency Hub.app` and `/usr/local/bin/thub`, or deploy via Fleet, Jamf, Kandji, or Munki.
- **App archive (`TransparencyHub-*.zip`)** — Unzip and drag `Transparency Hub.app` to `/Applications`.
- **Checksums (`SHA256SUMS.txt`)** — Verify downloads with `shasum -a 256 -c SHA256SUMS.txt`.

## What it finds

| Evidence macOS records | What it means |
| --- | --- |
| Endpoint Security system extensions and entitlements | The tool can see every program that starts and files that change |
| Network extensions and entitlements | The tool can see, filter, or route network traffic |
| Privacy permissions granted by configuration profiles | Full Disk Access, Input Monitoring, Screen Recording, Accessibility, and more |
| MDM enrolment | The server can install apps and settings, lock, or erase the Mac |
| Launch daemons | The tool runs as root from startup |
| Running `osqueryd` processes | The tool can ask SQL questions about the Mac |

Code signatures name each vendor and Team ID. A catalogue of 44 common tools (`catalog/agents.json`) — EDRs, MDMs, osquery platforms, identity and network agents, DLP, digital experience tools such as Nexthink and Workspace ONE DEEM, and activity monitors — adds a product name, a category, and what the vendor documents, such as remote shells or query consoles. What was observed and what a vendor documents are always shown apart. When more than one tool can do the same thing, the hub highlights the overlap.

## Simple and Detailed

Simple mode answers "what can see me" in plain language. Detailed mode shows the exact macOS evidence behind every capability — system extensions, entitlements, configuration profiles, catalogue sources, SQL, and logged results — plus **Reveal in Finder** and Markdown/JSON export (with an option to hide personal details).

## osquery, whoever runs it

Transparency Hub finds every running osquery, reads its flags, and works out which product launched it. For each scheduled query it shows how often it runs, its sensitivity level, the exact result it sent, row-count history with Swift Charts, and a plain-language explanation written from a guide to 74 osquery tables. It also reads osquery's status logs for on-demand queries and labels tools that keep no results on disk.

<p align="center"><img src="docs/screenshots/native-osquery.png" width="880" alt="osquery reports summary with Swift Charts sensitivity bar and grouped queries"></p>

<p align="center"><img src="docs/screenshots/native-report-detail.png" width="880" alt="Detailed osquery report: plain-language explanation, run history chart, result table, and SQL"></p>

## Privacy and permissions

- **Read-only & local:** Changes no tool, setting, or file, and sends nothing off the Mac.
- **No password prompt on launch:** Standard (non-admin) users see tools, capabilities, configuration profiles, and MDM enrolment immediately. Only root-protected osquery schedules and snapshot logs require elevation, available on demand via **Unlock osquery**.
- **Privacy-safe sharing:** **Export › Hide Personal Details** (and `thub ... --redact`) replaces the Mac's name, your name, and the serial number locally before sharing a report.
- **Optional on-device AI:** On Macs with Apple Intelligence, a button can ask Apple's on-device model for a longer explanation of a report.

## CLI

When installed via the `.pkg`, `thub` is linked at `/usr/local/bin/thub`. Every command supports `--json`:

```bash
thub agents
thub overlap
thub reports --json
thub ondemand
thub --version
```

Add `--redact` to any command, or turn on **Export › Hide Personal Details** in the app, to replace this Mac's name, your name, and the serial number before sharing a report.

Without `sudo`, `thub` reads everything macOS permits directly (including configuration profiles via System Profiler) or any copy saved by **Unlock osquery**. Run with `sudo` to read root-only osquery schedules and snapshot logs from the terminal.

## Limits

- Privacy permissions you granted yourself in System Settings live in a TCC database macOS protects even from root, so the hub shows only permissions granted by profiles.
- An entitlement means a tool is allowed to use Endpoint Security or network extensions. It does not prove what the tool collects.
- Tools that do not use osquery do not reveal their queries. The hub shows what they can access, not what they collect.
- On-demand queries appear only when osquery logs them: by default only failures, unless `distributed_loginfo` is on.
- MDM and RMM scripts and custom attributes (Jamf Extension Attributes, Intune custom attributes, Workspace ONE sensors, Nexthink Remote Actions, and similar) are not shown yet. Local logs usually prove only *that* they ran; the script itself is typically deleted after running or kept on the server. See [#1](https://github.com/AdamBaali/transparency-hub/issues/1).

## Roadmap

- [See which IT scripts and checks ran on my Mac](https://github.com/AdamBaali/transparency-hub/issues/1)
- [See osquery reports without an admin password](https://github.com/AdamBaali/transparency-hub/issues/2)
- [Show what changed since the last scan](https://github.com/AdamBaali/transparency-hub/issues/3)
- [Add more tools to the catalogue](https://github.com/AdamBaali/transparency-hub/issues/5) (good first issue)
- [Signed release and Homebrew Cask](https://github.com/AdamBaali/transparency-hub/issues/6)

## Contributing

Want to add a tool to `catalog/agents.json`, improve `catalog/tables.json`, or build from source? See [CONTRIBUTING.md](CONTRIBUTING.md).

## Licence

MIT. See [LICENSE](LICENSE).
