# ADR-0044: Run away mode on hc and read hc tasks in the crew-state classifier

- **Status:** Proposed
- **Date:** 2026-12-06
- **Deciders:** The operator
- **Source:** Follow-ups 2 and 3 of [pull request #59](https://github.com/pixeloven/operator/pull/59); amends the scope of [ADR-0031](0031-hc-secondmates-and-recovery.md)

## Context

ADR-0031 runs navigators on hc so they appear in the Herdr desktop app, and holds every hc liveness reading to the core the task was created on.
Two inherited paths still treated hc as unknown after it landed.

When its usual read failed, `bin/fm-crew-state.sh` read an hc task through the adapter's general agent-state classifier, which takes a `not_found` or finished answer from whichever core the session reaches.
hc addresses count per core, so an answer from another core read as proof the task's terminal was gone.

The backend capability table in `bin/fm-backend.sh` answered `no` for hc's `supervisor` flag, so the away daemon refused an hc supervisor at startup, and `bin/fm-afk-launch.sh` could not create a daemon terminal on hc.
A Firstmate running in a Herdr app terminal, which is an hc terminal, therefore could not enter away or quiet mode.
`bin/fm-supervisor-target-lib.sh` already named an hc supervisor from its terminal markers, but trusted the marker pair without checking which core it came from.
Upstream `kunchenguid/firstmate` at the eighth synchronization's pin `3999bba` has the same refusal and the same core-blind reading.
`bin/fm-supervise-daemon.sh` and `bin/fm-afk-launch.sh` carry ADR-0020 theme hooks, so gate A9 holds every line they change to a hook registry row.

## Decision

ADR-0001 remains the default, and the following inherited files may carry these bounded changes:

- `bin/fm-crew-state.sh`: reading an hc task's endpoint through the hc adapter's recorded-core recheck when the usual read fails, so only the recorded core's answer reads gone, and another core's answer or a record without `hc_core=` reads unreachable.
- `bin/fm-supervisor-target-lib.sh`: naming an hc supervisor target only while `HC_TERMINAL_SOCKET` is the socket of the core its `HC_SESSION` reaches, while the backend still reads hc from the marker pair alone.
- `bin/fm-backend.sh`: answering `yes` for hc's `supervisor` capability, from which the away daemon derives its supported backends.
- `bin/fm-supervise-daemon.sh`: the hc branches of its target and backend provenance, and its comments and usage text naming hc.
- `bin/fm-afk-launch.sh`: creating, recording, checking, and closing the daemon's own hc terminal on the captain's core, with Firstmate labels and no `herdr.space`, so the desktop app never shows it.
- The `lib` plumbing rows for those two theme-hook files in `.agents/skills/po-theme/surfaces.tsv`, so A9 still holds both files to their pin diff.
- `docs/configuration.md`, `docs/hc-backend.md`, and `docs/verification/runtime-backends.md`: the sentences and verification record describing these behaviors.
- `tests/fm-crew-state.test.sh`, `tests/fm-daemon.test.sh`, `tests/fm-afk-launch.test.sh`, and the supervisor row of `tests/fm-backend.test.sh`'s capability table: the regression cases for these behaviors.

Moving an existing task from another backend onto hc remains outside this exception, as ADR-0031 states.
Every other backend's behavior, and the away-mode posture of a primary on any other backend, are unchanged.
The change is kept minimal so it can be offered upstream through the normal contribution path; this exception does not publish it.
When an upstream synchronization brings an equivalent change, that merge takes upstream's version of these files and drops this ADR's rows from the carry register and the hook registry.

## Consequences

A Firstmate in a Herdr app terminal can enter away and quiet mode, and the away daemon reaches it through the hc adapter's busy, composer, and submit checks.
A marker pair from another core never names a supervisor, so the daemon refuses at startup rather than injecting into an unrelated terminal at the same address.
Recovery reads a finished hc task as gone only from its recorded core.
The composer check reads hc's unstyled visible screen, so a harness whose idle composer shows dim placeholder text may defer injection rather than deliver; that is the safe direction, and a live check with a real harness is still open.
Until an upstream synchronization brings an equivalent change, every synchronization has these files as an explicit contact surface to review.

## Verification

`tests/fm-crew-state.test.sh` pins the recorded-core reading against a fake hc.
`tests/fm-daemon.test.sh` pins supervisor discovery on the own core, refusal of another core's markers, and digest injection through the real hc adapter against a fake hc.
`tests/fm-afk-launch.test.sh` creates and closes the daemon terminal in a real hc lab session.
[`runtime-backends.md`](../verification/runtime-backends.md#lab-runtime-directory-and-away-mode) records the lab run.

## Alternatives considered

- **Keep refusing hc in away mode.** Rejected because a Firstmate in the Herdr desktop app then has no away or quiet posture.
- **Name the hc supervisor from the marker pair alone.** Rejected because hc addresses count per core, so a pair from another core names an unrelated terminal.
- **Move the hc away-mode code into a PixelOven library.** Rejected because the change fits the existing per-backend arms and is shaped to be offered upstream as is.
