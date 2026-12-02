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

<p align="center"><img src="docs/screenshots/native-overview.png" width="880" alt="Transparency Hub overview showing monitoring tools, capability matrix, and overlap"></p>

> Screenshots use the made-up demo Mac in `demo/`, not a real device.

## Why

Work Macs often run several agents at once: an EDR, an MDM, an identity agent, a network client, and an osquery tool. People who use the Mac rarely see what any of them can actually do, so they assume the worst.

Transparency Hub asks macOS instead. It is a native SwiftUI app, read-only, runs entirely on the Mac, opens without an administrator password prompt, and works for any vendor — including tools it has never heard of.

## Download & Install

Download the latest release from [Releases](https://github.com/AdamBaali/transparency-hub/releases):

- **Installer package (`TransparencyHub-*.pkg`)** — Double-click to install `/Applications/Transparency Hub.app` and `/usr/local/bin/thub`, or deploy via Fleet, Jamf, Kandji, or Munki.
- **App archive (`TransparencyHub-*.zip`)** — Unzip and drag `Transparency Hub.app` to `/Applications`.
- **Checksums (`SHA256SUMS.txt`)** — Verify downloads with `shasum -a 256 -c SHA256SUMS.txt`.

## What it shows

| Evidence macOS records | What it means |
| --- | --- |
| Endpoint Security extensions & entitlements | Can see every program that starts and files that change |
| Network extensions & entitlements | Can see, filter, or route network traffic |
| Configuration profile privacy grants | Full Disk Access, Input Monitoring, Screen Recording, Accessibility, and more |
| MDM enrolment & installed profiles | Can install apps and settings, lock, or erase the Mac |
| System security baseline | FileVault, System Integrity Protection, Gatekeeper, and Application Firewall status |
| Launch daemons | Runs as root from startup |
| Running `osqueryd` processes | Can ask SQL questions about the Mac |

- **Vendor-neutral detection:** Code signatures name each vendor and Team ID. A catalog of 43 common tools (`catalog/agents.json`) adds product names, categories, and vendor-documented features — always shown separately from observed OS evidence, with overlaps highlighted.
- **Simple & Detailed views:** Switch between plain-language summaries and full entitlement, profile, and SQL evidence.
- **System Security & Profiles:** Inspect FileVault, SIP, Gatekeeper, Firewall, MDM enrolment, and installed profiles with one-click shortcuts into System Settings.
- **Native macOS tools:** Real app icons, **Reveal in Finder** for installed binaries, and Markdown or JSON report export.

## osquery, whoever runs it

Transparency Hub finds every running osquery, reads its flags, and works out which product launched it. For each scheduled query it shows how often it runs, its sensitivity level, the exact result logged, row-count history with Swift Charts, and a plain-language explanation from a built-in guide to 74 osquery tables. It also parses osquery status logs for on-demand queries and labels tools that keep no results on disk.

<p align="center"><img src="docs/screenshots/native-report-detail.png" width="880" alt="Detailed osquery report showing run history chart, plain-language explanation, results table, and SQL"></p>

## Privacy and permissions

- **Read-only & local:** Changes no tool, setting, or file, and sends nothing off the Mac.
- **No password prompt on launch:** Standard (non-admin) users see tools, capabilities, MDM enrolment, system security, and configuration profiles immediately. Only root-protected osquery schedules and snapshot logs require elevation, available on demand via **Unlock osquery**.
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

Without `sudo`, `thub` reads everything macOS permits directly (including configuration profiles via System Profiler) or any copy saved by **Unlock osquery**. Run with `sudo` to read root-only osquery schedules and snapshot logs from the terminal.

## Limits

- Privacy permissions granted manually in System Settings live in a TCC database protected even from root, so only profile-granted permissions are shown.
- An entitlement shows what a tool is allowed to use, not what it actually collects.
- Tools that do not use osquery do not reveal their queries.
- On-demand queries appear only when osquery logs them (failures by default, or all queries when `distributed_loginfo` is enabled).

## Contributing

Want to add a tool to `catalog/agents.json`, improve `catalog/tables.json`, or build from source? See [CONTRIBUTING.md](CONTRIBUTING.md).

## Licence

MIT. See [LICENSE](LICENSE).
