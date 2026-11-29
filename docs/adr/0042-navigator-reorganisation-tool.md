# ADR-0042: Navigators are reorganised with one PixelOven tool, starting with inventory and move

- **Status:** Accepted
- **Date:** 2026-11-28
- **Deciders:** The operator
- **Source:** the navigator rename and reorganisation design (recon report, 2026-11-27), reviewed and approved by the operator; the operator's decisions of 2026-11-27 and 2026-11-28

## Context

The operator reorganises navigators against changing goals the way a human organisation reorganises teams, and has done it several times, including for the persona themes.
Every past reorganisation was hand-stitched, because nothing in upstream firstmate treats it as an operation.
A navigator's name is a rule that three records must agree on: its route line in the main home's `data/secondmates.md`, the `.fm-secondmate-home` marker inside its home, and the main home's `state/<id>.meta` with its `endpoint_task_id`.
Roughly fifteen more main-home records are keyed by that id.
`bin/fm-backlog-handoff.sh` moves queued items only from main to a navigator, and carries neither the item's forwarded decision nor the report folders its body names.
The first step of the current reorganisation needs navigator-to-main and navigator-to-navigator moves now.

ADR-0001 keeps upstream files unchanged, and the fork contract asks for an ADR per new `po-*` helper.

## Decision

1. Reorganisation is one PixelOven tool, `bin/po-navigator.sh`, written only against upstream record formats, libraries, and commands, so it edits no upstream file.
   Its header and `--help` own its commands, steps, refusals, verification, and exit status.
2. This first slice is `inventory`, read-only counts of every home's open, held, and in-flight items, open decisions, and past requests with the drift already present, and `move`, which moves queued items between main and a navigator or between two navigators.
   A move journals every step, snapshots the whole task force before and after, and never reports success unless the counts add up; an interrupted move resumes from its journal.
3. A moved decision becomes an ordinary captain-held item in its new home, carrying its exact question, its options, and where it came from.
   It closes on the old channel only after it is open in the new home, so an interruption can show it twice but never lose it.
4. Report folders a moved item names are copied into the new home, and the originals stay where they were.
5. Item moves between homes wait for this command rather than being done by hand.
6. A navigator name prefers a domain word.
   A name that matches a product or repository the navigator owns is allowed with a warning, not refused.
   The rename slice applies this rule; it amends the design's stricter refusal.
7. Rename, a separate verify, the old-name table, merge, split, and retirement are later slices of the same tool, each recorded as an amendment to this ADR.
8. This ADR claims `bin/po-navigator.sh`, `tests/po-navigator.test.sh`, `docs/pixeloven/navigator-reorg.md`, the skill directory `.agents/skills/po-navigator/`, and the documentation-audience entries for those pages.

## Consequences

The step-one moves (pixeloven to main for operator and dotfiles work, pixeloven to studio for design work) run as guarded, verified operations with a dry-run plan first.
A move keeps no upstream contact surface, so upstream synchronizations need no review for it.
Pre-existing drift, such as a forwarded decision whose item is closed, is reported as already present and never fixed or counted as a loss by the move.
A move refuses a remote route, a Relay-enabled home, and an item that carries a hold plus a separate open decision; those cases still need the spotter's hand.
Routing text, the route's `projects:` list and scope, stays the spotter's judgment under the secondmate-provisioning skill; the tool names the gap.
Moved items reach a live receiving navigator through one note; a home with no live endpoint sees them at its next session start.

## Verification

`tests/po-navigator.test.sh` builds lab task forces of temporary homes and proves the inventory counts and drift, that inventory and a dry run write nothing, each move direction with its decisions and report folders, every refusal leaving the homes byte-identical, resume after an interruption, and that a move whose counts do not add up exits 3 without claiming success.
The fork-contract workflow rejects any path outside the PixelOven namespaces and accepted ADR exceptions.

## Alternatives considered

- **Extend `bin/fm-backlog-handoff.sh` and the provisioning skill upstream.** Rejected for now because it changes upstream files the fork keeps byte-identical; the tool is generic in mechanism, so a later upstream offer would be a file move.
- **Keep moving items by hand with the inventory as proof.** Rejected by the operator: the hand path is the painful process this feature exists to remove.
- **Point moved items back at the old home's report folders.** Rejected because the reference breaks when that navigator is later wound down.
- **Copy a moved decision's status line word for word.** Rejected because a held item in its new home is the same kind of record everywhere, and a raw line would be a second record of one call.
