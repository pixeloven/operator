# Architecture Decision Records

Durable decisions for `operator`. One file per decision, numbered, never edited
after acceptance — a decision that changes gets a **new** ADR that supersedes
the old one.

Format follows the PixelOven decision-record convention:
Context → Decision → Consequences → Alternatives considered.
Use [`_template.md`](_template.md).

## Index

| ADR | Title | Status | Source |
|-----|-------|--------|--------|
| [0001](0001-soft-fork-of-firstmate.md) | Soft fork of firstmate, additive-only | Accepted (option (c) amended for bug fixes by ADR-0041) | Program plan D-01, O-1, O-2 |
| [0002](0002-seeded-with-full-upstream-history.md) | Seeded with full upstream history at the pin | Accepted | Task A0.1 |
| [0003](0003-pixeloven-org-private-until-review.md) | PixelOven org, private until a go-public review | Accepted | Program plan D-02, G-6 |
| [0004](0004-the-name-operator.md) | The name `operator`, and "the operator" is the human | Accepted | Program plan D-03, G-7 |
| [0005](0005-agent-self-improvement-is-pr-gated.md) | Agent self-improvement is PR-gated | Accepted | Program plan D-05, O-4 |
| [0006](0006-operator-cuts-its-own-release-tags.md) | operator cuts its own release tags | Accepted | Program plan O-3 |
| [0007](0007-pixeloven-ci-in-its-own-workflow-namespace.md) | PixelOven CI lives in its own workflow namespace | Accepted | Task A1.2; O-1, G-2, G-6 |
| [0008](0008-autonomous-delivery-lane.md) | Autonomous delivery lane | Accepted | Separate interactive human signing from autonomous delivery |
| [0009](0009-operator-arc-runner-routing.md) | `operator` Linux CI routes through the PixelOven ARC pool | Superseded by ADR-0011 | PR #10 remediation |
| [0010](0010-pixeloven-companion-forks-own-distribution.md) | PixelOven companion forks own distribution | Superseded by ADR-0015 | `operator` upstream synchronization and companion-fork migration |
| [0011](0011-operator-github-hosted-runner-routing.md) | `operator` CI uses standard GitHub-hosted runners | Accepted (Node.js provisioning clause superseded by ADR-0015; label clause amended by ADR-0027) | Hosted-runner remediation after PR #11 |
| [0012](0012-notification-reconciliation.md) | Notification reconciliation may modify bounded upstream surfaces | Accepted | Process-result notification reliability reconciliation |
| [0013](0013-archived-captain-hold-completion.md) | Archived captain-hold completion may modify bounded upstream surfaces | Accepted | Captain-approved archived answer compatibility |
| [0014](0014-stale-lock-publication-serialization.md) | Stale-lock publication serialization may modify bounded upstream surfaces | Withdrawn 2026-10-22 | Hosted stale-lock scheduling race correction |
| [0015](0015-companion-tools-from-upstream-sources.md) | Companion tools are acquired from upstream sources | Accepted | Captain decisions for the five-stage upstream synchronization |
| [0016](0016-persona-themed-at-the-edge.md) | Persona and vocabulary are themed at the edge, never rewritten in place | Accepted | Captain decisions on persona customization |
| [0017](0017-go-public-criteria.md) | Go-public criteria for every public PixelOven repository | Accepted | ADR-0003 go-public review; retroactive review of `operator` |
| [0018](0018-security-policy-file.md) | PixelOven claims `.github/SECURITY.md` for its security policy | Accepted | Go-public review decision D5 |
| [0019](0019-crew-machine-level-delivery.md) | `crew` reaches workers through the machine-level install that dotfiles maintains | Accepted (per-plugin commit pins superseded 2026-11-20 by one crew release tag) | Crew-everywhere investigation; closes the parked crew delivery decisions |
| [0020](0020-themes-first-class.md) | Themes are a first-class feature | Accepted (A9 clause amended by ADR-0041) | operator decisions on persona completion; amends ADR-0016 |
| [0021](0021-carry-upstream-herdr-slash-popup-fix.md) | Carry upstream's Herdr slash-popup composer fix until a sync brings it | Retired by the sixth synchronization | Herdr send-failure investigation; self-retiring upstream carry |
| [0022](0022-delivery-lane-github-credential-helper.md) | The delivery lane may carry an operator-configured GitHub credential helper | Accepted | Worker GitHub credentials from a non-personal source |
| [0023](0023-repeatable-allow-red-waiver.md) | The merge script accepts several named red-check waivers | Accepted | Two-check waived merge stopped on the single-waiver limit |
| [0024](0024-worker-connector-deny-list.md) | Claude workers honor config/crew-exclude-tools | Retired by the seventh synchronization | Worker tooling investigation; operator review chose one local list |
| [0025](0025-remote-test-timing-deflake.md) | Carry a timing deflake for two inherited remote tests until a sync brings it | Accepted (e2e leg retired by the fifth synchronization) | "Behavior portable serial 5" CI shard failing on main and pull requests |
| [0026](0026-carry-secondmate-restart-fixes.md) | Carry the secondmate restart fixes until a sync brings them | Accepted | Navigator restart diagnosis report; self-retiring local carry |
| [0027](0027-pinned-github-hosted-runner-images.md) | Linux CI may pin a standard GitHub-hosted runner image version | Accepted | Fifth upstream synchronization; amends ADR-0011 |
| [0028](0028-carry-wake-drain-signal-trap-fix.md) | Carry the wake drain signal-trap fix until a sync brings it | Accepted (`fm_trap_exit` moved to `bin/fm-trap-lib.sh` by ADR-0032) | "Behavior portable serial 6" drain survived TERM on Bash 5.2; self-retiring local carry |
| [0029](0029-pixeloven-test-duration-hints.md) | The test runner may carry duration hints for PixelOven-owned tests and a twelfth serial shard | Accepted (shard hunk retired by the eighth synchronization) | Sixth upstream synchronization tripped the unmeasured-script and shard-packing bounds |
| [0030](0030-carry-upstream-pi-calm-fake-host-field.md) | Carry upstream's Pi Calm fake-host field until a sync brings it | Retired by the seventh synchronization | "Behavior portable serial 11" Pi Calm fake host broke on Pi 1.5.1; self-retiring upstream carry |
| [0031](0031-hc-secondmates-and-recovery.md) | Run secondmates on hc with recovery-grade exit and relaunch | Accepted | Navigators invisible in the Herdr desktop app; self-retiring local carry |
| [0032](0032-carry-remaining-signal-trap-fixes.md) | Carry the remaining Bash 5.2-safe signal traps until a sync brings them | Accepted | ADR-0028's follow-up for the lock-handoff helper and other plain traps; self-retiring local carry |
| [0033](0033-hc-agent-hierarchy-and-themed-spaces.md) | Nest hc tasks under their supervisor, lease their copies, and name app spaces from the theme | Proposed | Flat Agents panel and repository-named spaces in the Herdr desktop app; a wrapped hc worker recorded the primary clone |
| [0034](0034-design-systems-independent-of-themes.md) | Design systems are chosen independently of themes | Accepted | Design-system rows DS1-DS5 and DS7-DS9 of the op-themes-review-ds investigation |
| [0035](0035-carry-three-lint-partitions.md) | Carry a third CI lint partition until a sync brings one | Retired by the eighth synchronization | "Lint 1" cancelled at the 30-minute job timeout on main and open pull requests; self-retiring local carry |
| [0036](0036-carry-test-harness-trap-order.md) | Carry the test harness's signal-before-EXIT trap order until a sync brings it | Accepted | "Behavior portable serial 5" dead-pid case lost its fixtures on Bash 5.2; self-retiring local carry |
| [0037](0037-operator-ci-serial-duration-hints.md) | The test runner may carry operator-CI duration hints for inherited serial scripts | Accepted | "Behavior portable serial 11" cancelled at the 30-minute job timeout on pull request #67; refreshed or retired at each sync |
| [0038](0038-navigator-lane-carries-github-credential-helper.md) | A secondmate's delivery lane carries its launcher's GitHub credential helper | Proposed | Navigator teardown landed-work checks failed without GitHub credentials |
| [0039](0039-carry-secondmate-occupant-check.md) | Carry the secondmate endpoint occupant check until a sync brings it | Accepted | A navigator's recorded Herdr pane read alive while it hosted the primary session; self-retiring local carry |
| [0040](0040-carry-secondmate-crew-regroup.md) | Carry the Herdr regroup of a relaunched secondmate's crew until a sync brings it | Accepted | Pull request #78: a relaunched navigator's crew stayed under another parent; self-retiring local carry |
| [0041](0041-bug-fix-carries-in-one-register.md) | Bug-fix carries are rows in one carry register | Accepted | Architecture review of upstream synchronization; amends ADR-0001 and ADR-0020 |
| [0042](0042-navigator-reorganisation-tool.md) | Navigators are reorganised with one PixelOven tool, starting with inventory and move | Accepted (amended 2026-11-29 by the rename slice) | Navigator rename and reorganisation design; the operator's decisions of 2026-11-27 and 2026-11-28 |
| [0043](0043-task-workers-deny-unused-claude-ai-connectors.md) | Claude task workers launch without the unused claude.ai connectors | Accepted | The operator's 2026-12-05 decision on the main-lane Reddit proposals |
| [0044](0044-hc-away-mode-and-crew-state.md) | Run away mode on hc and read hc tasks in the crew-state classifier | Proposed | Follow-ups 2 and 3 of pull request #59; amends the scope of ADR-0031 |

Exceptions to ADR-0017's go-public criteria that the operator has approved are recorded in
[`0017-go-public-exceptions.md`](0017-go-public-exceptions.md).

## Conventions

- **Status** is `Proposed`, `Accepted`, or `Superseded by ADR-XXXX`.
- Requirement IDs (`G-n`, `O-n`, `P-n`, `V-n`, `H-n`) and decision IDs (`D-nn`)
  refer to the *PixelOven Agent Stack — Program Plan*.
- Any deviation from that plan is a new ADR, never a silent change.
