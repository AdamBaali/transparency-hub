<p align="center"><img src="docs/icon.png" width="112" alt=""></p>

<h1 align="center">Transparency Hub</h1>

<p align="center">See which tools monitor or manage your Mac, what each one is allowed to do, and what osquery asks about it.<br>Every finding comes from what macOS itself records.</p>

<p align="center">
  <a href="https://github.com/AdamBaali/transparency-hub/actions/workflows/ci.yml"><img src="https://github.com/AdamBaali/transparency-hub/actions/workflows/ci.yml/badge.svg" alt="CI status"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/licence-MIT-lightgrey" alt="MIT Licence"></a>
</p>

<p align="center"><img src="docs/screenshots/native-overview.png" width="880" alt="Overview: five tools found on a Mac, capability matrix, and where they overlap"></p>

> Screenshots use the synthetic demo Mac in `demo/`, not a real device.

**Status:** alpha. Releases are not yet signed with a Developer ID or notarised, so macOS warns the first time you open the app ([#6](https://github.com/AdamBaali/transparency-hub/issues/6)). Requires macOS 13 or later, on Apple silicon or Intel.

## What it shows

- **Tools on this Mac:** Reads code signatures, Endpoint Security and network extensions, profile-granted privacy permissions (Full Disk Access, Screen Recording, Input Monitoring, Accessibility), MDM enrolment, launch daemons, and running `osqueryd` instances. Names 44 tools from [`catalog/agents.json`](catalog/agents.json), keeps macOS evidence separate from vendor claims, and highlights overlap. Tools not in the catalogue still appear, with their signer and permissions.
- **osquery reports:** Inspects any running osquery, explains scheduled queries in plain language from [`catalog/tables.json`](catalog/tables.json) (74 tables), charts run history, and shows logged results and on-demand queries.
- **Why each tool is there:** When IT says so in a configuration profile, each tool shows the organisation's reason for running it, with who to ask and a link to the privacy notice. macOS shows what a tool is allowed to do; only the organisation can say why.
- **What changed:** A note at the top lists tools, capabilities, and osquery reports that appeared or disappeared since you last clicked **Got it**.
- **Recent scripts and checks:** For tools whose catalogue entry names a local activity log, lists the scripts and checks it logged as having run: name, how many times, and when. The log shows that each one ran, not what it did.
- **Simple and Detailed views, and safe export:** Switch between plain English and raw evidence, reveal binaries in Finder, or export Markdown or JSON with **Hide Personal Details** to remove your name, Mac name, and serial number.

<p align="center"><img src="docs/screenshots/native-osquery.png" width="880" alt="osquery reports summary with Swift Charts sensitivity bar and grouped queries"></p>

<p align="center"><img src="docs/screenshots/native-report-detail.png" width="880" alt="Detailed osquery report: plain-language explanation, run history chart, result table, and SQL"></p>

## Install

Download from [Releases](https://github.com/AdamBaali/transparency-hub/releases), or build locally with `./build.sh`:

- **`TransparencyHub-*.pkg`:** installs `/Applications/Transparency Hub.app` and `/usr/local/bin/thub`. Suitable for deployment with Fleet, Jamf, Kandji, or Munki.
- **`TransparencyHub-*.zip`:** the app on its own; drag `Transparency Hub.app` to `/Applications`.
- **`TransparencyHub-Helper-*.pkg`** (optional, for IT): lets standard users see osquery reports with no password. See [For IT teams](#no-password-for-osquery-reports).

## Privacy

- **Offline:** Sends nothing off the Mac.
- **Changes no settings:** It reads what macOS records and changes nothing on the Mac. It writes only its own files: a copy of root-only osquery data after **Unlock osquery**, and what you last marked as seen, both in `~/Library/Application Support/TransparencyHub`.
- **No password prompt on launch:** Standard users see tools, capabilities, profiles, and MDM enrolment straight away. **Unlock osquery** is optional, for root-only osquery schedules and logs, and not needed where IT has installed the helper package.
- **Optional on-device AI:** Uses Apple's on-device model only when you click the button, on Macs where Apple Intelligence is on.

## CLI

```bash
thub agents
thub overlap
thub changes                    # new or removed since you last marked them seen
thub reports --json
thub evidence --redact          # removes Mac name, user name, and serial number
```

Run `thub help` for every command. Most support `--json`, and all of them support `--redact`. Run with `sudo` to read root-only osquery files directly.

## For IT teams

Transparency Hub works with no setup. These options make it more useful when you hand it out as part of telling employees what runs on their Mac.

### Say why each tool is there

Deploy a configuration profile for the domain `io.github.adambaali.transparency-hub`. Start from [`docs/organisation-profile.mobileconfig`](docs/organisation-profile.mobileconfig):

- `OrganisationName`, `Contact`, and `PrivacyNoticeURL` appear at the top: who manages the Mac, who to ask, and your monitoring or privacy notice.
- `ToolNotes` maps a tool to a sentence or two on why you run it and what it is not used for. Keys are catalogue ids from [`catalog/agents.json`](catalog/agents.json), such as `crowdstrike` or `jamf`, or the tool's name as the app shows it.

Without an MDM, put the same settings in `/Library/Application Support/TransparencyHub/organisation.json`, with the keys `organisation_name`, `contact`, `privacy_notice_url`, and `tool_notes`. A notice in the app supports your written monitoring notice; it does not replace it.

### With Fleet

- Add `TransparencyHub-*.pkg` as a custom package and make it available in self-service, so employees can install it from **My device** in Fleet Desktop.
- Fleet Premium can point Fleet Desktop's **Transparency** link at your own page (`fleet_desktop.transparency_url`). Fleet only accepts `http` or `https` links there, so use a page that explains your tools and how to open Transparency Hub.
- Fleet's own transparency page explains Fleet. Transparency Hub covers every tool on the Mac, so the two answer "why is Fleet here?" and "what else is?" together.

### No password for osquery reports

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

## Limits

- Permissions you grant yourself in System Settings are kept in a database macOS protects, so only permissions granted by a configuration profile are shown.
- Entitlements and permissions show what a tool is *allowed* to use (such as Endpoint Security), not what it actually collects or sends. That depends on how the organisation set it up.
- Since macOS 26.2, System Settings > Privacy & Security also shows permissions granted by device management. Transparency Hub adds the vendor names, what each permission lets a tool do, overlap between tools, osquery reports, and what changed.
- Scripts and checks from MDM and RMM tools (Jamf policies, Intune scripts, Munki, Nexthink Remote Actions) appear only once a catalogue entry names that tool's log; none are in the catalogue yet. Entries checked against a real log are welcome: see [CONTRIBUTING.md](CONTRIBUTING.md#activity-logs-scripts-and-checks-that-ran) and [#1](https://github.com/AdamBaali/transparency-hub/issues/1).
- On-demand osquery queries appear only when osquery logs them.

## Roadmap, contributing, and licence

See open user stories in [Issues](https://github.com/AdamBaali/transparency-hub/issues), architecture notes in [DESIGN.md](DESIGN.md), and contributor guidelines in [CONTRIBUTING.md](CONTRIBUTING.md). Released under the [MIT Licence](LICENSE).
