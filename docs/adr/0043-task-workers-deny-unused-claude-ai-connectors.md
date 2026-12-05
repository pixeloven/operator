# ADR-0043: Claude task workers launch without the unused claude.ai connectors

- **Status:** Accepted
- **Date:** 2026-12-05
- **Deciders:** The operator
- **Source:** The operator's 2026-12-05 decision on the main-lane Reddit proposals, proposal 1 option (b), amended the same day to keep Hugging Face

## Context

A Claude ship or scout worker loads every connector linked to the operator's claude.ai account.
Four of them, Gmail, Google Calendar, Google Drive, and Notion, serve no deploy or recon work, yet each worker paid for them in its first turn: about 115 deferred tool names and four server-instruction blocks.
Hugging Face looked unused too, but three worker sessions called it in the 14 days before this decision, for model work in the visual-production and lattice projects.
Claude Code's `deniedMcpServers` setting refuses a matching server wherever it is defined, including the claude.ai connectors it fetches itself, and matches a connector by its display name, such as `"claude.ai Gmail"`.
`bin/fm-spawn.sh` already passes ship and scout workers an inline `--settings` JSON object, while a secondmate gets its own settings file and the operator's interactive session gets neither.

## Decision

The inline `--settings` JSON of a Claude ship or scout launch carries `deniedMcpServers` with one `serverName` entry each for `claude.ai Gmail`, `claude.ai Google Calendar`, `claude.ai Google Drive`, and `claude.ai Notion`.
Context7 stays available, because it serves library documentation lookups in project work, and Hugging Face stays because workers use it for model work.
A secondmate's settings file and the operator's own session are unchanged and keep every connector.

ADR-0001 remains the default, and the upstream files this exception touches are one settings hunk in `bin/fm-spawn.sh`, one section in `.agents/skills/harness-adapters/references/harness/claude.md`, the expected launch settings in `tests/fm-spawn-dispatch-profile.test.sh` and `tests/fm-backend-orca.test.sh`, and this ADR's entry in `docs/documentation-audiences.json`.

## Consequences

Claude task workers start with a smaller first turn and without the four connectors' standing instructions.
Workers still pay for Hugging Face's tool names and skill descriptions, which is the price of keeping its model work available.
A task that genuinely needs one of those connectors cannot reach it from a ship or scout until the list changes.
A connector renamed on claude.ai, or one that gains a ` (N)` suffix from a name collision, escapes the deny by name until the list is updated.
Other runtimes do not load claude.ai connectors, so they are unaffected.
Future upstream merges have one more `bin/fm-spawn.sh` hunk and three more expected launch strings to review.

## Alternatives considered

- **Drop every connector with `disableClaudeAiConnectors`.** Rejected because the operator chose to keep Context7 for library documentation.
- **Also deny Hugging Face.** Rejected because worker sessions use it for model work.
- **Deny by `serverUrl` pattern.** Rejected for now because the display names are what Claude Code documents for connectors, and a URL pattern would hard-code each vendor's endpoint.
- **Put the deny list in user settings.** Rejected because that also removes the connectors from the operator's own session and secondmates.
- **Make the list configurable per home.** Rejected as scope beyond the decision; a home that needs a different list can follow up with its own change.
