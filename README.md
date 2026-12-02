# Transparency Hub

See which tools can watch or manage your Mac, what each one is allowed to do, and what osquery-based tools ask about it.

Work Macs often run several agents at once: an EDR, an MDM, an identity agent, an osquery tool, an experience monitor. Each vendor describes itself. Transparency Hub asks macOS instead.

## What it finds

Every finding comes from something macOS records, so it works for any vendor, including ones it has never heard of.

| Evidence | What it means |
| --- | --- |
| Endpoint Security system extensions and entitlements | The tool can see every program that starts and files that change |
| Network extensions and entitlements | The tool can see, filter, or route network traffic |
| Privacy permissions granted by configuration profiles | Full Disk Access, Input Monitoring, Screen Recording, Accessibility, and others |
| MDM enrollment | The server can install apps and settings, lock, or erase the Mac |
| Launch daemons | The tool runs as root from startup |
| Running `osqueryd` processes | The tool can ask SQL questions about the Mac |

Code signatures name the vendor and Team ID. A small catalog (`catalog/agents.json`) adds a product name, a category, and what the vendor documents, such as remote shells or query consoles. Observed capabilities and documented features are always shown apart.

When more than one tool can do the same thing, the hub says so. On a typical company Mac, three or four tools can watch every program start.

## osquery, whoever runs it

The hub finds every running `osqueryd`, reads its flags, and works out which product launched it. For each instance it shows:

- Every scheduled query, how often it runs, and the exact result it sent
- A plain-language explanation from a guide to 74 osquery tables (`catalog/tables.json`), with no AI and no network
- What each query cannot see, and how personal its data is

It also reads osquery's own status logs for on-demand queries, such as an admin's live query. osquery logs these by name when they fail, and every one when the `distributed_loginfo` flag is on. The hub says which applies, so you know whether the list is complete.

Some tools, such as Kolide and Elastic, send results through their own osquery plugins and keep no copy on the Mac. The hub still shows what they ask and how often, and says plainly that the answers are not on disk. Notes on how each tool runs osquery live in the catalog. Nothing depends on the organization publishing its configuration: the SQL, schedule, and results come from the running osquery.

## Simple and detailed

Simple mode answers "what can see me" in a sentence per tool. Detailed mode shows the evidence behind every mark: the system extension, the entitlement, the profile that granted the permission, the SQL, the payload.

## Run it

Needs macOS 13 or later and Xcode command line tools to build. The built app has no other dependencies.

```bash
./build.sh
```

```bash
open "$HOME/Applications/Transparency Hub.app"
```

The app asks for an administrator password once per launch. Configuration profiles, osquery flag files, and osquery logs are root-only. A small collector copies them into a folder only you can read, and exits when the app quits. The app only reads. It does not change any tool or setting.

## CLI for scripts and AI agents

The app is also a CLI, linked as `~/.local/bin/thub`.

```bash
sudo thub agents
```

```bash
thub overlap --json
```

```bash
thub reports --json
```

```bash
thub ondemand
```

```bash
thub evidence --json
```

Every command takes `--json`. Without `sudo`, `thub` reads the copy the app keeps.

## Add a tool to the catalog

Detection does not need the catalog, so an unknown tool still shows up with its signer and capabilities. To give it a name, add an entry to `catalog/agents.json`:

```json
{"id": "example", "name": "Example EDR", "category": "edr",
 "match": {"team_ids": ["ABCDE12345"], "bundle_prefixes": ["com.example."], "labels": ["com.example."]},
 "documented": ["Remote shell for admins"]}
```

Only add a Team ID you have seen in a real signature (`codesign -dvv <path>`). Keep documented features to what the vendor's own documentation says.

## Optional AI

Detailed mode can ask an AI model for a longer explanation of a report, and so can `thub ask <report>`. It runs only when you ask.

The hub tries a local model first, so nothing leaves the Mac and nothing costs money. Any OpenAI-compatible server works, such as llama.cpp's `llama-server`, Ollama, or LM Studio. The default address is `http://127.0.0.1:8089/v1`:

```bash
llama-server -m ~/models/<model>.gguf --host 127.0.0.1 --port 8089
```

To use another address, set `THUB_AI_URL`, or run `defaults write io.github.transparency-hub aiURL <url>`.

If no local model is running, the hub falls back to the Claude Code CLI with your own sign-in. Every answer says which one wrote it. AI answers can overstate what a report sees, so the built-in explanation stays the main one.

## Limits

- Privacy permissions you granted yourself in System Settings live in a database macOS protects even from root, so the hub shows only permissions granted by profiles.
- An entitlement means a tool is allowed to use Endpoint Security or network extensions. It does not prove what the tool collects.
- Tools that send data without osquery do not reveal their queries. The hub shows what they can access, not what they collect.
- On-demand queries show up only when osquery logs them: by default only failures, unless `distributed_loginfo` is on. Their SQL is not logged.

## Layout

| Path | What it is |
| --- | --- |
| `Sources/Evidence.swift` | Reads macOS evidence: signatures, extensions, profiles, launchd, osquery |
| `Sources/Agents.swift` | Groups evidence by vendor, applies the catalog, finds overlap |
| `Sources/Core.swift` | osquery reports and the table guide explainer |
| `Sources/CLI.swift`, `Sources/App.swift` | The `thub` CLI and the app window |
| `Sources/AI.swift` | Optional explanations: local model first, Claude as fallback |
| `Resources/index.html` | The page |
| `catalog/` | Tool catalog and osquery table guide |

## License

MIT
