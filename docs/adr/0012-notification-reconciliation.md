# ADR-0012: Notification reconciliation may modify bounded upstream surfaces

- **Status:** Accepted
- **Date:** 2026-09-08
- **Deciders:** The operator
- **Source:** Process-result notification reliability reconciliation

## Context

Reliable process-result presentation crosses the inherited process-event runner, durable wake queue, watcher, agent handling procedure, operator documentation, and their focused tests.
Implementing that behavior only in a new PixelOven namespace would leave the inherited clients on the old notification path and would not fix delivery.

ADR-0001 otherwise prohibits editing upstream files, and the existing exceptions do not authorize notification behavior in these surfaces.
The exception therefore needs to be explicit and no broader than the cross-layer path exercised by the change.

## Decision

ADR-0001 remains the default, but the following existing upstream files may carry narrowly reviewed process-result notification reconciliation hunks:

- `bin/fm-procevent-lib.sh`
- `bin/fm-procevent.sh`
- `bin/fm-wake-lib.sh`
- `bin/fm-watch.sh`
- `docs/configuration.md`
- `docs/remote-secondmates.md`
- `docs/verification/process-event-sources.md`
- `tests/fm-backend-herdr-presentation-e2e.test.sh`
- `tests/fm-pi-watch-extension.test.sh`
- `tests/fm-procevent.test.sh`
- `tests/fm-wake-queue.test.sh`
- `tests/fm-watch-triage-busy.test.sh`, where upstream #8431 moved the process-event cases out of `tests/fm-watch-triage.test.sh` (eighth synchronization)

[`docs/configuration.md`](../configuration.md#process-to-event-sources-stateprocevent) remains the single owner of the durability and presentation contract.
The remote-secondmate page carries only the client-path consequence.
The core is one pending row per captured result at enqueue and sequence-aware presentation markers that retire once their rows are acknowledged, built on upstream's single locked append core and its worker-owned board routing.
The bounded-recovery retry in `tests/fm-backend-herdr-presentation-e2e.test.sh` absorbs upstream's refuse-by-default bounded session-lock acquire when two homes recover concurrently.
The task-inbox lock and secondmate-reconcile hunks that accompanied this change were superseded upstream and returned to upstream bytes in the first stage of the `v0.3.0` synchronization.
In the second stage, the handling skill and the `bin/fm-bootstrap.sh` post-lock record re-check returned to upstream bytes: the skill's bounded re-announcement wording stays true under this reconciliation, and upstream's non-recursive steal mutex removed the lock refusal the re-check absorbed.
In `bin/fm-wake-lib.sh`, the recovery floor for a lost or malformed wake counter keeps only what upstream lacks: it refuses an append when a non-empty queue cannot be read, and it raises the floor past every sequence-bearing process-event presentation marker.
It no longer scans the queue itself, because `fm_wake_append_locked` already raises every append past the queue's highest row with upstream's exact decimal-text pass from upstream #6467, under the same queue lock and over the same row filter.
The removed scan compared awk numbers, so it was equivalent except next to the 64-bit limit, where it rounded a row up and overflowed bash's counter.
`tests/fm-wake-queue.test.sh` covers a lost counter beside a row next to that limit, beside markers that outrank every row, and beside an unreadable queue.
Upstream's opt-in `config/procevent-publish-once` from the eighth synchronization offers one pending row per result behind a flag; this reconciliation keeps that publication unconditional, so the flag changes nothing here and `docs/configuration.md` says so.
Every other upstream file remains outside this exception.
Renames, broad rewrites, unrelated cleanup, and changes to preserved fleet state or historical evidence remain prohibited.

## Consequences

The inherited clients can implement and test one coherent notification path without pretending those changes are additive-only.
Future upstream merges have an explicit eleven-file contact surface to review.
The fork-contract gate accepts exactly these paths while continuing to reject unrelated upstream-file changes.

## Verification

The focused executable tests exercise capture, queueing, presentation, replay, acknowledgement, marker retirement, and watcher continuity through their public script interfaces.
The fork-contract workflow compares the complete tree against the current upstream pin and rejects any path outside the PixelOven namespaces and accepted ADR exceptions.

## Alternatives considered

- **Implement a parallel PixelOven-only notification stack.** Rejected because inherited clients would keep using the unreliable path and two notification control planes would drift.
- **Allow every inherited process-event or watcher file.** Rejected because the change needs only the exact files listed above.
- **Treat the existing `docs/configuration.md` exception as sufficient.** Rejected because ADR-0010 authorizes only companion-distribution and documentation-audience hunks in that file.
