# The soft-fork contract

`pixeloven/operator` is a **soft fork** of [`kunchenguid/firstmate`](https://github.com/kunchenguid/firstmate)
(MIT, © 2026 Kun Chen). This page is the operating rule; the reasoning lives in
[ADR-0001](../adr/0001-soft-fork-of-firstmate.md),
[ADR-0002](../adr/0002-seeded-with-full-upstream-history.md), and the bounded exceptions in
[ADR-0008](../adr/0008-autonomous-delivery-lane.md) and
[ADR-0011](../adr/0011-operator-github-hosted-runner-routing.md), which supersedes
[ADR-0009](../adr/0009-operator-arc-runner-routing.md) and whose runner-label clause
[ADR-0027](../adr/0027-pinned-github-hosted-runner-images.md) amends, plus
[ADR-0012](../adr/0012-notification-reconciliation.md),
[ADR-0013](../adr/0013-archived-captain-hold-completion.md),
[ADR-0016](../adr/0016-persona-themed-at-the-edge.md),
[ADR-0018](../adr/0018-security-policy-file.md), which claims `.github/SECURITY.md` and no upstream hunk, and
[ADR-0019](../adr/0019-crew-machine-level-delivery.md), which claims a `po-*` helper and no upstream hunk, and
[ADR-0042](../adr/0042-navigator-reorganisation-tool.md), which claims the navigator reorganisation helper and no upstream hunk.
[ADR-0041](../adr/0041-bug-fix-carries-in-one-register.md) amends ADR-0001 so that a bug fix to an upstream file is a carry recorded in the carry register rather than a new ADR.
[ADR-0014](../adr/0014-stale-lock-publication-serialization.md)'s stale-lock exception was withdrawn and carries no hunks.
[ADR-0015](../adr/0015-companion-tools-from-upstream-sources.md) superseded the companion-distribution exception of
[ADR-0010](../adr/0010-pixeloven-companion-forks-own-distribution.md).

## The rule, in one line

**We add by default. We edit upstream files only for the exact downstream surfaces accepted by an ADR, or for a bug fix carried under a register row.**

## Fork point

| | |
|---|---|
| Upstream | `https://github.com/kunchenguid/firstmate` |
| Fork commit | `6789876442d0fb6da9f70d86399a2930c5073ae2` |
| Commit subject | `chore: ignore scratchpad/ at the repo root (#2359)` |
| Commit date | 2026-08-13 |
| Seed method | full upstream history pushed unchanged; `main` = the fork commit |

Upstream is fetched into the neutral ref `refs/remotes/firstmate-upstream/main`, never into a remote named `upstream`, `github`, or `origin` (see [`upstream-merges.md`](upstream-merges.md#2-the-standing-procedure)).
To see everything PixelOven has changed, at any time:

```sh
git diff 6789876442d0fb6da9f70d86399a2930c5073ae2..main
```

## Where our code goes

| Surface | Path | Note |
|---|---|---|
| Runtime backends | `bin/backends/` | new adapter files only |
| Skills | `.agents/skills/po-*` | the `po-` prefix exists so upstream can never collide with us |
| Fork scripts | `bin/po-*` | claimed by ADR-0016 for the persona theme helper; ADR-0019 adds the `crew` delivery helper, ADR-0040 the Herdr crew regroup library, ADR-0041 the carry register helper, and ADR-0042 the navigator reorganisation tool |
| Fork tests | `tests/po-*` | claimed by ADR-0016, ADR-0019, ADR-0040, and ADR-0042, and holding ADR-0041's carry register tests; upstream's runner picks them up by name |
| Documentation | `docs/pixeloven/` | |
| Decisions | `docs/adr/` | |
| CI we own | `.github/workflows/pixeloven-*.yml` | |
| Security policy | `.github/SECURITY.md` | claimed by ADR-0018 |
| Upstream lineage check | `bin/fm-pixeloven-upstream-check.sh` | canonical ancestry verification for the operator upstream pin |
| Upstream lineage tests | `tests/fm-pixeloven-upstream-check.test.sh` | behavioral lineage and failure contract |

Anything that does not fit one of these needs a new ADR that says why and which namespace it claims, unless it is a bug fix to an upstream file, which is a [carry](#carries-and-the-carry-register).
ADRs 0008, 0011 through 0013, 0015, 0016, 0022 through 0026, 0028 through 0033, 0035 through 0040, 0043, and 0044 list the exact existing upstream files that may carry their bounded downstream hunks.
[`carries.tsv`](carries.tsv), the carry register, records each namespace above and each of those files with its owning ADR, and gate A4 reads it.

Nothing inside the upstream surface is renamed or rewritten in place - not the `fm-*` scripts, not the `FM_*` variables, not the vocabulary in upstream text.
What agents say and what people type is themed per home at the edge ([ADR-0016](../adr/0016-persona-themed-at-the-edge.md), [`persona-themes.md`](persona-themes.md)).
The reasoning, and the prose rule that "the operator" means the human (G-7), are in [`identity.md`](identity.md).

The contract is **enforced on every pull request** by [`pixeloven-gates.yml`](../../.github/workflows/pixeloven-gates.yml).
Its complete assertions and failure conditions are documented in [`identity.md`](identity.md#5-assertions--the-grep-evidence).

## Bounded upstream-file exceptions

`README.md` carries a single delimited PixelOven banner block at the very top, pointing here.
Nothing else in it is changed.
This remains the identity exception recorded in ADR-0001.

Companion tools are acquired exactly as upstream acquires them, so no upstream file carries a PixelOven tool-source hunk ([ADR-0015](../adr/0015-companion-tools-from-upstream-sources.md)).
Assertion A8 fails if a tracked file outside decision and documentation history selects a PixelOven companion fork again.

ADR-0005 Amendment 1 owns the shared Merging section in `CONTRIBUTING.md` and its one `Merging: ` pointer line in `AGENTS.md`, which assertion A9 holds to one line.
ADR-0008 owns the isolated unsigned delivery lane and ADR-0022 its one `docs/configuration.md` section for an operator-configured GitHub credential helper, ADR-0011 owns the exact standard GitHub-hosted workflow routing exceptions, ADR-0012 owns the exact notification-reconciliation exceptions, ADR-0013 owns the archived captain-hold completion exception, ADR-0015 owns the documentation-audience entries that classify PixelOven prose, and ADR-0016 owns the persona hunks: one line in `AGENTS.md` and the worker-vocabulary and themed-vocative hunks in `bin/fm-dod-lib.sh`, which assertion A9 holds to exactly the lines that ADR lists.
ADR-0021 is retired: the sixth synchronization brought upstream's Herdr slash-popup composer fix, and every path it carried returned to upstream bytes.
ADR-0023 lets `bin/fm-pr-merge.sh` accept a repeated `--allow-red` waiver, with its tests, until an upstream synchronization brings an equivalent change.
ADR-0024 is retired: the seventh synchronization brought upstream's own Claude support for `config/crew-exclude-tools`, so its hunks returned to upstream's version and its example list was removed.
ADR-0025 carries a timing deflake in `tests/fm-remote-job.test.sh` until an upstream synchronization brings an equivalent change; its `tests/fm-remote-secondmate-lifecycle-e2e.test.sh` hunk retired when the fifth synchronization brought upstream's equal fix.
ADR-0026 carries the secondmate restart reliability fixes and `disableAgentView` on Firstmate-launched Claude agents in the control, liveness, restart, watch, and spawn scripts, their documentation, and their tests, until an upstream synchronization brings an equivalent change.
ADR-0028 carries the wake drain's Bash 5.2-safe INT and TERM traps in `bin/fm-wake-lib.sh`, `bin/fm-wake-drain.sh`, and their wake-queue tests, until an upstream synchronization brings an equivalent change.
ADR-0029 lets `bin/fm-test-run.sh` carry one measured duration-hint row per PixelOven-owned test script in its portable-serial hint table, and a twelfth portable serial shard in that file and `.github/workflows/ci.yml` until upstream's own count reaches twelve.
ADR-0030 is retired: the seventh synchronization brought upstream's `pendingBashComponents` fake-host field, and `tests/fm-calm-pi-extension.test.sh` now differs from upstream only by ADR-0020's theme-module fixture copies.
ADR-0031 carries hc secondmate spawns and recovery-grade hc `exit` and `relaunch` in the spawn, control, liveness, teardown, and herdr-core install scripts, the herdr-core pin assertion in `.github/workflows/ci.yml`, their documentation, and `tests/fm-backend-hc.test.sh`, until an upstream synchronization brings an equivalent change.
ADR-0032 moves `fm_trap_exit` to `bin/fm-trap-lib.sh` and carries the remaining Bash 5.2-safe signal traps, including the lock-handoff helper's, in the scripts, test fixtures, and inventory row it lists, until an upstream synchronization brings an equivalent change.
ADR-0033 carries hc parent linkage, the hc durable worktree lease with identity-based folder checks, the hc space-rename mechanism, and the one spawn line that names Herdr desktop app spaces through `bin/po-theme.sh`, in `bin/backends/hc.sh`, `bin/fm-spawn.sh`, their documentation, `tests/fm-backend-hc.test.sh`, and `tests/fm-backend-hc-appdetect-smoke.test.sh`, until an upstream synchronization brings an equivalent change.
ADR-0035 carries `--partition KofN` support in `bin/fm-lint.sh`, its partition regression in `tests/fm-lint.test.sh`, and a third lint partition in the `.github/workflows/ci.yml` matrix, until an upstream synchronization brings partition-count support or a third partition of its own.
ADR-0036 carries the test harness's signal-before-EXIT trap order in `tests/lib.sh` and its regression case in `tests/fm-test-fixture-cleanup.test.sh`, until an upstream synchronization brings an equivalent change.
ADR-0037 lets `bin/fm-test-run.sh` carry operator-CI median duration hints in `portable_serial_weight_hints` for inherited portable serial scripts whose median differs from the inherited hint by more than 30,000 ms, refreshed or retired at each upstream synchronization.
ADR-0038 lets a secondmate launch carry its launcher's `https://github.com` credential helpers into its delivery lane through one `bin/fm-spawn.sh` hunk and one paragraph in ADR-0022's `docs/configuration.md` section with a qualifying clause on that file's Orca source-mode `GIT_CONFIG_NOSYSTEM=1` sentence, while ship and scout lanes stay unchanged.
ADR-0039 carries the read-only secondmate endpoint occupant check in `bin/fm-backend.sh`, `bin/fm-secondmate-liveness-lib.sh`, and `bin/fm-session-start.sh`, whose lines in the theme-registered `bin/fm-session-start.sh` are `lib` rows in the hook registry, and its regression cases in `tests/fm-secondmate-liveness.test.sh` and `tests/fm-session-start.test.sh`, until an upstream synchronization brings an equivalent change.
ADR-0040 carries the Herdr regroup of a relaunched secondmate's own crew workspaces in PixelOven's `bin/po-herdr-regroup-lib.sh`, called from one `bin/fm-spawn.sh` hunk and described in one `docs/herdr-backend.md` paragraph, until an upstream synchronization brings an equivalent change.
ADR-0043 lets a Claude ship or scout launch deny the claude.ai Gmail, Google Calendar, Google Drive, and Notion connectors through one settings hunk in `bin/fm-spawn.sh`, one section of the Claude harness-adapters reference, and the expected launch settings in two spawn tests, while secondmates and the operator's own session keep every connector.
ADR-0044 carries hc away mode, an hc supervisor named only from its own core, and the crew-state classifier's recorded-core reading of an hc task, in `bin/fm-supervisor-target-lib.sh`, `bin/fm-supervise-daemon.sh`, `bin/fm-afk-launch.sh`, and `bin/fm-crew-state.sh`, whose lines in the two theme-registered scripts are `lib` rows in the hook registry, with their documentation and tests, until an upstream synchronization brings an equivalent change.

## Carries and the carry register

A carry is a change to an upstream file that the fork keeps until upstream has an equivalent.
[`carries.tsv`](carries.tsv) lists every path the fork may change relative to the upstream pin, one row per path and owner: the namespaces, each file an accepted ADR claims, and each bug-fix carry.
Its header owns the row format, and `bin/po-carries.sh` owns the checks gates A4 and A9 run on it ([ADR-0041](../adr/0041-bug-fix-carries-in-one-register.md)).

A bug fix needs a register row, not an ADR.
It corrects upstream behavior that is wrong by upstream's own contract, such as a defect, a flaky test, or a Bash or platform incompatibility, and keeps upstream's design, contracts, and defaults.
Patch the upstream file in place, as upstream could take the change, keep the diff minimal, and add one `fix` row per changed file with a note saying what it fixes.
In a file that carries theme hooks, gate A9 then accepts the fix's lines while still holding the hooks to their registered rows.
A feature, a PixelOven-only behavior, a changed contract or default, or a new namespace is a decision and still needs an ADR.

Each bug fix is offered upstream, and each offer needs the operator's approval for that one offer; the offer's link goes in the row's `upstream` column.
A carry retires itself: when an upstream synchronization brings an equivalent change, the merge takes upstream's version of the file and drops the row.
Gate A4 fails on a `fix` row whose file is back at upstream bytes, and prints a note for an ADR's self-retiring row in that state.
A theme-hook file still differs by its hooks after its fix is spent, so gate A9 also fails on a `fix` row whose theme-hook file changes no line beyond its registered hooks.

## The contribution principle

The operator's standing principle for changing upstream behavior ([ADR-0041](../adr/0041-bug-fix-carries-in-one-register.md) records it in the operator's words):

- Consider whether our approach to each enhancement still makes sense.
- A fix patches the existing upstream file.
- A feature keeps its changes to upstream as small as it can, but not at the expense of progress.
- Firstmate's architecture, patterns, and design are respected, and still open to challenge.
- What we build that could benefit others is shared upstream, one approved offer at a time.

## Taking upstream changes

1. Upstream merges are **scheduled, reviewed pull requests**. Never automatic,
   never a bot that self-merges, never a background job (requirement O-2).
2. Every merge records its before/after distance in
   [`upstream-tracking.md`](upstream-tracking.md).
3. A merge is code review, not a formality: this repository's files execute
   inside every agent turn, and workers launch with their harness permission
   gates disabled (see [supply-chain-read.md](supply-chain-read.md)).

```sh
git fetch --no-tags https://github.com/kunchenguid/firstmate.git main:refs/remotes/firstmate-upstream/main
git log --oneline main..firstmate-upstream/main     # what's new
git merge --no-ff firstmate-upstream/main           # on a branch, into a PR
```

## Contributing

[`CONTRIBUTING.md`](../../CONTRIBUTING.md) is upstream's file, kept byte-identical except for the shared Merging section that [ADR-0005 Amendment 1](../adr/0005-agent-self-improvement-is-pr-gated.md#amendment-1-the-shared-merge-table-2026-12-05) carries ([ADR-0015](../adr/0015-companion-tools-from-upstream-sources.md)).
Its workflow applies here with `pixeloven/operator` as the parent repository and your fork of `operator` as the `no-mistakes init --fork-url` target.
The `Require no-mistakes` check enforces the same delivery evidence on every pull request to this repository.

## Releasing

`operator` cuts its own semver tags from `v0.1.0`. **Consumers pin our tags —
never upstream, never a raw SHA** (requirement O-3,
[ADR-0006](../adr/0006-operator-cuts-its-own-release-tags.md)). The policy, what
a tag means, how it relates to an upstream merge, and the CI cost of this
repository are in [`releases.md`](releases.md).

## Attribution

`LICENSE` is upstream's MIT license, retained verbatim and unmodified. `NOTICE`
records the attribution and the fork point. Because history was seeded whole,
`git blame` attributes every upstream line to its actual author.

## What we never do

- Push anything to `kunchenguid/*` or any other upstream repository without
  per-instance approval from the operator (requirement G-5).
- Rewrite history on `main` — it would destroy the merge base with upstream and
  make the whole contract unimplementable.
