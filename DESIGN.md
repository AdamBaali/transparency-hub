# Design

## Principles

- **Ask the OS, not the vendor.** Capabilities come only from evidence macOS records. The catalog adds names and documented features, and the page shows those apart.
- **Work for any tool.** Vendors are grouped by code-signing Team ID. An unknown tool still appears with its signer and what it is allowed to do.
- **Local and free.** Explanations come from bundled guides, not AI. Optional AI and the Fleet plugin are the only parts that use the network.
- **Simple first.** One sentence per tool and per query, with evidence one click away.
- **Read-only.** Root is used only to read files macOS protects, and the collector exits with the app.

## Capability levels

| Level | Capabilities |
| --- | --- |
| High | Endpoint Security, network traffic, input monitoring, screen recording, Full Disk Access, Accessibility |
| Medium | Device management, SQL questions |
| Low | Always running as root, other privacy permissions |

## Overlap

A capability counts as overlapping when two or more tools have evidence for it. Categories overlap when two or more catalog tools share one, such as two EDRs.

## Plugins

Tool-specific data sources live in their own file and only run when that tool is present. Fleet is the first: `Sources/Fleet.swift` reads Fleet's device API with the host's device token and re-runs policy and label SQL locally to check Fleet's answers.
