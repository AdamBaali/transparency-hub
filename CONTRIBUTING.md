# Contributing

Thank you for helping. The most useful contributions are catalog entries and fixes to the osquery table guide.

## Catalog entries

`catalog/agents.json` names tools. Detection works without it, so an entry only adds a name, a category, documented features, and notes.

- **Team IDs:** add one only if you have seen it in a real code signature (`codesign -dvv <path>`) or in the vendor's own MDM documentation, such as a system extension or privacy profile.
- **Sources:** list where each identifier and documented feature comes from. Mark anything from a community source, such as a forum post or another vendor's guide, as secondary.
- **Documented features:** describe what the vendor's documentation says the tool can do, in plain words. Do not describe what it does by default.
- **Shared Team IDs:** some vendors sign many products with one Team ID. Match those products by bundle ID prefix instead.

## Table guide

`catalog/tables.json` explains osquery tables in plain words. Each entry must only claim what the table's columns can return. Check against the osquery schema before changing an entry.

## Code

- Keep the code vendor neutral. Anything specific to a tool belongs in the catalog.
- The app must stay read-only, and nothing may leave the Mac.
- Test with the demo data (`python3 demo/make-demo.py`, then `THUB_HOME=demo/home thub agents`) and on a real Mac.

## Writing style

Short, plain sentences in British English. Comments explain why, not what.
