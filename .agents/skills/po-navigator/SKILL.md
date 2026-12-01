---
name: po-navigator
description: >-
  Agent-only owner of PixelOven navigator reorganisation (ADR-0042).
  Load before moving queued work between the main home and a second mate or between two second mates, before renaming, merging, splitting, or retiring a second mate, and when the captain asks what each second mate owns or how much open work and how many decisions each one holds.
user-invocable: false
metadata:
  internal: true
---

# po-navigator

ADR-0042 owns the decision, `docs/pixeloven/navigator-reorg.md` owns what the tool counts and carries, and `bin/po-navigator.sh --help` owns the exact commands, steps, and exit status.

- Answer "what does each second mate own" from `bin/po-navigator.sh inventory`; it is read-only and spends no tokens.
- Move items between homes only with `bin/po-navigator.sh move`, never by hand-editing backlogs or channels; prefer it over `bin/fm-backlog-handoff.sh` for a local route because it also carries decisions and report folders, and keep the handoff for a remote route.
- Choose the slice yourself, using `inventory --repo` or `--match` for candidates, then run `move ... --dry-run` and read the plan before the real move.
- A refusal names its cause and changed nothing: register a missing project in the receiving home first (project-management skill), let unresolved requests settle, and reconcile a hold that also carries a separate open decision before moving it.
- Exit 3 means records changed but the move or rename did not finish or did not verify: re-run the same command to resume, and report a verification failure to the captain with its evidence rather than retrying around it.
- After a move that changes what a second mate owns, update its route's `projects:` list and scope under `secondmate-provisioning`.
- Rename a second mate only with `bin/po-navigator.sh rename <old> <new>`, never by hand-editing its records, and only on the captain's go for that rename; run `--dry-run` first and read the plan.
- A rename refusal names its cause and changed nothing: let work in flight land, unread messages be read, and unanswered requests resolve, then run it again.
- After a rename, fix the prose it lists by hand where the old word means the second mate, never by find-and-replace, because the old names are also repository, org, and product names; the charter's channel paths are already rewritten and verified.
- Merge, split, and retirement are not built yet; until they are, follow `secondmate-provisioning` and tell the captain the guarded tool does not cover them.
- A second mate name prefers a domain word; a name that matches a product or repository it owns is allowed with a warning, even when other homes hold a copy of that repository.
