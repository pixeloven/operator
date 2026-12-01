# Reorganising navigators

Navigators are reorganised like teams in a human organisation: work moves to the home whose goal it serves, with nothing lost on the way.
[ADR-0042](../adr/0042-navigator-reorganisation-tool.md) owns the decision, `bin/po-navigator.sh --help` owns the exact commands and steps, and the agent-only `po-navigator` skill owns when the spotter runs them.
This page owns what the tool counts, what a move and a rename carry, and how to read their results.

The tool runs only from the main home, in an attended session.
It has `inventory`, `move`, and `rename`; merge, split, and retirement come in later slices.

## What a home counts

| Count | Main | A navigator |
|---|---|---|
| Open, in flight, queued, held, Done | its own `data/backlog.md` | its home's `data/backlog.md` |
| Open decisions | its captain-held queued items, because a hold in main is the decision itself | the open decisions on its channel in the main home, forwarded holds and its own raised decisions alike |
| Past requests | none | the main home's request records for it, with how many are unresolved |

`inventory` also lists the drift already present: a decision still open for an item that is no longer held, a held item with no open decision, identity records that disagree, a route whose `projects:` list differs from the home's own project registry, and an item open in two homes.
It writes nothing, so it is safe to run at any time.
`--repo` and `--match` list candidate items for a move; deciding what belongs in a slice stays the spotter's judgment.

## What a move carries

| Thing | Where it goes |
|---|---|
| The items | one atomic backlog move from the old home to the new one; a set that depends on an in-flight item is refused |
| A forwarded decision | held in the new home with the same question and until-date, then closed on the old channel |
| A navigator's own raised decision on an item | a captain hold on that item in the new home, whose text is the exact question and options plus where it came from |
| Report folders the item names | copied into the new home; the originals stay |
| Where it came from | one line added to each moved item |

Every move first prints its plan; `--dry-run` stops there and changes nothing.
A real move keeps a journal and before and after snapshots in the main home's `state/po-navigator/`, and reports success only when the counts add up: the old home lost exactly the moved items and decisions, and the new home gained exactly them.
A move that stops partway says so, and running the same command again resumes it.
A move whose counts do not add up exits 3 with what failed, and the snapshots show the difference.

## Before and after a move

- Before moving work to a navigator, make sure that navigator has each item's project registered; the move refuses otherwise and names the project.
- After a move that changes what a navigator owns, update its route's `projects:` list and scope under the secondmate-provisioning skill; the move names the gap but never edits routing text.
- Reconcile pre-existing drift first when it touches the items being moved, so the before and after counts start clean.

## What a rename carries

A navigator's name lives in about fifteen main-home records that must all agree, so a rename changes them together, with the navigator stopped, in one command.

| Thing | What happens to it |
|---|---|
| Its route, home marker, and endpoint record | the id changes; the summary, scope, and home stay |
| Its status log | moves as one file with the same bytes, so its open decisions and every read position carry over and nothing replays as new |
| Its steering inbox, read positions, relaunch ledger, and other keyed state | move to the new name |
| Its past requests | re-keyed to the new name, resolved ones too |
| Its charter folder and its harness and account pins | move to the new name; a pinned model and effort stay what they were |
| The parent channel paths in its charter | every absolute main-home status log and steering inbox path in the home's charter and main's charter brief now names the new id, because the restarted navigator writes to and reads from them |
| Its workspace and tab | renamed to the new name's labels by their recorded ids |
| Its backlog and its own home | untouched, because the home path holds no name |
| History under the old name | kept as written; `data/navigator-aliases.md` in the main home maps old names to new |
| Prose that says the old name | listed for a hand fix, never rewritten, because the old names are also repository, org, and product names |

A rename refuses, and changes nothing, while the navigator has work in flight, unread messages, unanswered requests, or a pending handoff, while it runs on another machine, and when the new name is taken.
The new name is one lowercase word; a name matching a repository the navigator's own route or home registers is allowed with a warning, even when other homes also hold a copy, and a repository only other homes register is refused.

Every rename first prints its plan; `--dry-run` stops there.
A real rename stops the navigator, changes the records, checks that nothing was lost, then restarts it once under the new name and tells it once that it was renamed.
The restart reuses its recorded workspace: a pane with no agent is relaunched in place, and a pane that is gone is stood back up in the renamed workspace.
A rename that stops partway says so, and running the same command again resumes it; one whose counts do not add up exits 3 before restarting anything, with the snapshots showing the difference.
To undo a finished rename, rename back; the alias table allows it.
