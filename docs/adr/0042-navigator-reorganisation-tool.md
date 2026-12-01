# ADR-0042: Navigators are reorganised with one PixelOven tool, starting with inventory and move

- **Status:** Accepted
- **Date:** 2026-11-28
- **Deciders:** The operator
- **Source:** the navigator rename and reorganisation design (recon report, 2026-11-27), reviewed and approved by the operator; the operator's decisions of 2026-11-27 and 2026-11-28
- **Amended:** 2026-11-29 by [Amendment 1: rename](#amendment-1-rename-2026-11-29), under decision 7; Amendment 1 revised 2026-11-30 (decisions 2, 4, and 7) after the first live rename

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

## Amendment 1: rename (2026-11-29)

### Context

Step 2 of the reorganisation gives the navigators new names: fire-risk becomes venture, pixeloven becomes lattice, and harmony becomes platform.
The operator approved the step-2 plan on 2026-11-29.
On 2026-11-30 the first live rename, fire-risk to venture, left the charter naming the parent status log and steering inbox by the old id, and `rename pixeloven lattice` was refused because main and another navigator also hold a lattice clone; the operator chose to fix the tool, and decisions 2, 4, and 7 below carry that revision.
A navigator's name is the identity triple plus about fifteen main-home records keyed by it, and a half-finished rename makes the watcher, the parent channel, and relaunch quietly skip that navigator.

### Decision

1. `bin/po-navigator.sh rename <old> <new>` is the second slice: one guarded command with the same journal, before and after snapshot, count check, and resume as `move`, and a `--dry-run` that prints the plan and changes nothing.
2. A rename refuses, with a plain reason and nothing changed, when the navigator runs on another machine, has work in flight, has unread steering messages or unanswered requests, has a handoff, nudge, or notification still pending, or when the new name is taken.
   The new name is one lowercase word and decision 6 applies: a repository the navigator's own route or home registers is allowed with a warning, even when other homes also hold a copy, because a project list is a clone list, not ownership.
   A repository registered only by other homes, an origin owner or org, a reserved word, and a name already in the alias table are refused.
3. The navigator is stopped and restarted only through upstream's own lifecycle owners: `bin/fm-control.sh exit` before, and afterwards `bin/fm-control.sh relaunch` in the recorded endpoint, or the dead-navigator respawn (`bin/fm-spawn.sh <id> --secondmate`) when that endpoint is gone.
   The rename holds both names' liveness locks throughout, so the watcher cannot relaunch the navigator mid-rename, and holds their spawn and control locks while records move.
4. Every record carrying the name changes in one run: the route line's id, the home's marker, the endpoint record, the state files and read positions, the request records, the charter folder, and the harness and account pins.
   Records move by rename, so the status log keeps its bytes and file identity, nothing replays as new, and no decision is lost or duplicated; the model setting moves with its pin.
   Derived files the restart regenerates are dropped instead of carried.
   The charter names the parent channel by absolute main-home path, and the restarted navigator writes to and reads from those paths, so every `<main>/state/<old>.<suffix>` path in the home's `data/charter.md` and the main home's charter brief and launch brief is rewritten to the new name as a journaled step, and verification fails while one still names the old id.
5. The recorded workspace and its tab are renamed by their recorded ids to the new name's labels, so the label always equals the name, as the design's open choice 1 recommended.
6. Old names stay readable through the alias table `data/navigator-aliases.md` in the main home, one `- <old> -> <new> (renamed YYYY-MM-DD)` row per rename; history files are never rewritten.
7. Prose that still says the old name (routing text, charters, preferences) is listed for a hand fix and never rewritten, because the old names are also repository, org, and product names; the channel paths of decision 4 are records, not prose.
8. An interrupted rename resumes forward from its journal when the same command runs again, and the records are verified before the restart.
   This replaces the design's automatic reverse on failure; undoing a finished rename is renaming back, which the alias table allows.
9. This amendment also claims `tests/po-navigator-herdr-e2e.test.sh`.

### Consequences

Each live rename still needs its own operator go, and runs from an attended main-home session.
A rename while work is in flight, a remote navigator, merge, split, and wind-down stay out of scope.
A rename never renames a repository, org, or product.
The restart prompts the navigator once that it was renamed; outcome rows, reports, and the status log keep the old name inside their history.

### Verification

`tests/po-navigator.test.sh` builds lab task forces and proves that a dry run writes nothing, that every refusal leaves the homes byte-identical, that the status log moves byte-identical as the same file with the decision fold for the new name equal to the old one's, that request records, pins, the steering inbox, the read positions, and the charter's channel paths are re-keyed while bare words and lookalike paths stay, that a channel path left behind fails verification, that a repository the navigator's own route registers warns even when main and another navigator hold copies while one only another home registers refuses, that an interrupted rename resumes, and that a rename whose counts do not add up exits 3 without claiming success or restarting.
`tests/po-navigator-herdr-e2e.test.sh` proves against a real lab Herdr session that the restart reuses the recorded workspace, tab, and pane, renames them, keeps the pinned setting, and that with the pane gone the respawn lands in the same workspace rather than minting a second one.
