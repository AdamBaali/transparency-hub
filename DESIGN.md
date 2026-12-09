# Design

## Principles

- **Ask the OS, not the vendor.** Capabilities come only from evidence macOS records. The catalogue adds names and documented features, and the page shows those apart.
- **Work for any tool.** Vendors are grouped by code-signing Team ID. An unknown tool still appears with its signer and what it is allowed to do.
- **Local and free.** Explanations come from bundled guides, not AI. An optional button asks Apple Intelligence's on-device model for a longer answer, only when the user clicks it and only on Macs where Apple Intelligence is on. Nothing leaves the Mac.
- **Simple first.** One sentence per tool and per query, with evidence one click away.
- **Native macOS app.** Built with SwiftUI, AppKit, and Swift Charts, with no embedded browser or local web server.
- **Works without admin.** Standard users see tools, capabilities, profile privacy grants (via System Profiler), and MDM enrolment with zero password prompts. Elevation is optional, only for root-protected osquery schedules and logs, and the collector it starts exits with the app. IT can instead install the helper package, a LaunchDaemon that keeps a copy local users can read.
- **Calm and native.** Fleet's core colours and writing style, with macOS fonts, controls, and system accent. Levels use Fleet Black tones, darker for more access, rather than alarm colours.
- **Privacy-safe sharing.** Reports can replace the Mac's name, the user's name, and the serial number locally before exporting or copying.

## Capability levels

| Level | Capabilities |
| --- | --- |
| High | Endpoint Security, network traffic, input monitoring, screen recording, Full Disk Access, Accessibility |
| Medium | Device management, SQL questions |
| Low | Always running as root, other privacy permissions |

## Overlap

A capability counts as overlapping when two or more tools have evidence for it. Categories overlap when two or more catalogue tools share one, such as two EDRs.

## Vendor neutrality

The code knows no vendor. Everything vendor-specific lives in `catalog/agents.json`: names, matching rules, documented features, osquery notes, and on-demand query naming patterns. Each entry lists its sources and marks community sources, so anyone can check or correct it.
