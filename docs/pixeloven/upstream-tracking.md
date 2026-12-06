# Upstream tracking

Ledger of this fork's distance from `kunchenguid/firstmate`. One row per
observation or merge. Its purpose is to make the merge cadence a **measured
cost** rather than a guess — the input to the A1.4 merge rehearsal and to every
scheduling decision about upstream merges after it.

Upstream ships several commits per day and cuts **no releases**, so distance is
measured in commits, not versions.

## How to measure

```sh
git fetch --no-tags https://github.com/kunchenguid/firstmate.git \
  main:refs/remotes/firstmate-upstream/main         # neutral ref, never a remote
git rev-list --count main..firstmate-upstream/main  # commits we are behind
git log --oneline main..firstmate-upstream/main     # what they are
git diff --stat main..firstmate-upstream/main       # the conflict surface
```

[`upstream-merges.md`](upstream-merges.md#2-the-standing-procedure) explains why upstream is never added as a remote.

## Ledger

| Date | Our `main` | Upstream `main` | Behind by | Event | Notes |
|------|-----------|-----------------|-----------|-------|-------|
| 2026-08-16 | `6789876442d0` | `ef35d799a846` | **4 commits** | fork point (task A0.1) | Baseline. Recorded for the A1.4 merge rehearsal. **No merge performed** — Phase 0 seeds only. |
| 2026-08-17 | `d6d7f85` (= `v0.1.0`) | `bdae21ed09d2` | **8 commits** | **first merge** (task A1.4) | Clean: **zero conflicts**, merge wall **0.031 s**. Full record in [`upstream-merges.md`](upstream-merges.md). Pin advanced to `bdae21ed09d2`. |
| 2026-08-30 | `61539eb` | `1fbc7bb1fba2` | **86 commits** | **second merge** | Three clean merge checkpoints, **zero conflicts**, combined merge wall **0.54 s**. Upstream advanced twice during validation, and the pin was refreshed after each merge. |
| 2026-09-01 | `0c1b6e3` | `355f46fe5528` | **10 commits** | **third merge** | Ordinary two-parent merge with two resolved content conflicts. Pin advanced to `355f46fe5528`; the full conflict and distribution review is in [`upstream-merges.md`](upstream-merges.md). |
| 2026-10-21 | `09acb8af` (= `v0.2.0`) | `3847411b` | **481 commits** | observation | Upstream overlap investigation before the planned five-stage `v0.3.0` synchronization. [ADR-0015](../adr/0015-companion-tools-from-upstream-sources.md) removes the companion-distribution hunks first. **No merge performed.** |
| 2026-10-21 | `27404554` | `8fd5575b1179` | **50 commits** | **fourth merge, stage 1 of 2** | Ordinary two-parent merge with six resolved conflicted files, while upstream `main` stood 482 commits ahead at `83b70ef49e33`. Pin advanced to `8fd5575b1179`; stage 2 continues to `0e82f3ee`. Full record in [`upstream-merges.md`](upstream-merges.md). |
| 2026-10-21 | `8473c8542ddb` (stage 1 branch) | `0e82f3eebd21` | **427 commits** | **fourth merge, stage 2 of 2** | Ordinary two-parent merge with eighteen resolved conflicted files, while upstream `main` stood six commits further ahead at `bd866530a07b`. Pin advanced to `0e82f3eebd21`. Full record in [`upstream-merges.md`](upstream-merges.md). |
| 2026-11-02 | `4919eb04` | `78c69df2b0b2` | **145 commits** | **fifth merge** | Ordinary two-parent merge with eleven resolved conflicted files. ADR-0027 accepts upstream's `ubuntu-24.04` runner pin, ADR-0013 stays ahead of upstream's own archive reader, and ADR-0025's e2e leg retired. Pin advanced to `78c69df2b0b2`. Full record in [`upstream-merges.md`](upstream-merges.md). |
| 2026-11-09 | `5b7c0def` | `913bb7a7b6e6` | **56 commits** | **sixth merge** | Ordinary two-parent merge with four resolved conflicted files. ADR-0021 retired when upstream #6695 arrived, the theme hooks merged with zero conflicts, and the pin advanced to `913bb7a7b6e6`. Full record in [`upstream-merges.md`](upstream-merges.md). |
| 2026-11-20 | `767dc49e` | `427056c4181c` | **23 commits** | **seventh merge** | Ordinary two-parent merge with eight resolved conflicted files, one hunk each. ADR-0024 retired when upstream #8223 brought its own Claude support for `config/crew-exclude-tools`, and ADR-0030 retired when upstream `1d43f9cb` brought the Pi Calm fake-host field. Pin advanced to `427056c4181c`. Full record in [`upstream-merges.md`](upstream-merges.md). |
| 2026-12-06 | `0203083b` | `3999bba9e2e5` | **96 commits** | **eighth merge** | Measured before the merge: upstream's changes since the pin touch 284 files with 27,676 insertions and 7,361 deletions. Ordinary two-parent merge with 21 resolved conflicted files and 59 hunks, five of them theme-hook files. ADR-0035 and ADR-0029's shard hunk retired when upstream #8431 brought its own partitions and shards. Pin advanced to `3999bba9e2e5`. Full record in [`upstream-merges.md`](upstream-merges.md). |

The machine-readable half of this ledger is [`upstream-pin`](upstream-pin) — a
single line holding the upstream commit our tree currently contains. The
fork-contract gate reads it (assertions A4, A5, A7), so a merge that forgets to
advance it fails CI rather than drifting quietly.

## Baseline detail (2026-08-16)

- **Pin:** `6789876442d0fb6da9f70d86399a2930c5073ae2` — `chore: ignore
  scratchpad/ at the repo root (#2359)`, 2026-08-13.
- **Upstream head at fork time:** `ef35d799a846` — `fix(calm): keep Pi's export
  confirmation visible (#2461)`.
- **Distance:** 4 commits, accumulated over roughly 3 days. That is the number
  the A1.4 rehearsal starts from; expect it to be materially larger by the time
  the rehearsal runs, and record the value again then.
- Upstream also carries ~40 in-flight `fm/*` topic branches. These were
  deliberately **not** mirrored (ADR-0002) and are not part of this measurement.

## What A1.4 produced — done, 2026-08-17

The merge rehearsal was never "did it merge". It had to record:

1. Commits merged, and the wall-clock and review time it took.
2. **The conflict surface** — which files conflicted, and whether any of them
   were ours (they should not be, under the soft-fork contract; if they are,
   the contract is leaking and that is the finding).
3. Whether any merged change is consumer-visible, and therefore what semver
   bump the next tag needs ([ADR-0006](../adr/0006-operator-cuts-its-own-release-tags.md)).
4. A recommended cadence, argued from the observed cost.

All four, plus the standing procedure and the gate defect the rehearsal
uncovered, are in **[`upstream-merges.md`](upstream-merges.md)**. Headline: 8
commits, **zero conflicts**, **0.031 s** of merge, and a recommended cadence of
**every two weeks or ~15 commits, whichever comes first**.
