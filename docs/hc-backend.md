# hc runtime backend

hc is an experimental session-provider backend for herdr-core, the terminal core under Herdr.app.
It provides task terminals while Treehouse continues to provide git worktrees, the same split tmux uses.
herdr-core is not Herdr 1: the `herdr` backend ([`herdr-backend.md`](herdr-backend.md)) talks to the `herdr` multiplexer, and the two share no socket, id space, or CLI.
[`configuration.md`](configuration.md#runtime-backend-configbackend--fm_backend) owns shared selection and metadata semantics.
This page owns operator setup and supported limits; the adapter header in `bin/backends/hc.sh` explains implementation decisions.
[`verification/runtime-backends.md`](verification/runtime-backends.md#hc) records what was exercised against a real core.

## Setup

Prerequisites:

- Herdr Core at version 0.1.20 or later, self-identifying as `hc x.y.z`, and a core speaking protocol generation 1.
  Binary resolution uses an executable `FM_HC_BIN` override first, then `herdr-core` on `PATH`, then the `hc` alias.
  `hc` starts its own core on first use.
  [`bin/fm-install-hc.sh`](../bin/fm-install-hc.sh) owns installation usage and the checksum-verified release pin; updates remain operator-run.
- `jq` for JSON responses.
- The universal harness and toolchain requirements in [`configuration.md`](configuration.md#toolchain).

Select hc explicitly with local `config/backend` containing `hc`, `FM_BACKEND=hc` for one launch, or an explicit request to Firstmate.
An explicit setting always wins; see "Runtime auto-detection" below for when hc is also selected automatically.

The core a task lands on is the one `HC_SESSION` names when the task is spawned, or hc's `default` session when it is unset.
The Herdr app shows the terminals of the session it bound at launch, `default` unless the app was started with a different `HC_SESSION`.

## Runtime auto-detection

hc is auto-detected only on the Herdr app's terminal-level signal, never on bare `HC_TERMINAL_*` markers: hc stamps them into every process an hc terminal starts, and an app-created terminal's env is deliberately identical to any other hc terminal's - the app sends `TERM_PROGRAM=herdr` in its `terminal.run` call, but the core's `child_env` normalizes that to `ghostty` for every child, app-created or not.
What marks a terminal as the app's is its core-side record: the app stamps `herdr.space`/`herdr.tab` labels on every terminal it creates, and a non-empty `herdr.space` is the exact condition under which the app projects a terminal into its window.
[Backend selection order](configuration.md#backend-selection-order) owns precedence; this section owns the app-terminal signal.

Exactly one signal selects hc, after every other surface marker has had its say:

- `app-terminal`: this process's own `HC_TERMINAL_ID` terminal carries a non-empty `herdr.space` label in its core's record.
  The check is read-only and gated: a unix connect must first prove `HC_TERMINAL_SOCKET` live, because `hc` starts a core on contact with a missing socket and a bare `hc get` could create state; then one `hc get` reads the label through the resolved binary.
  Missing markers, a dead socket, a missing or unusable `hc`/`jq` toolchain, a `get` failure, or an empty label are all a miss, never a detection.

A live `herdr-app.sock` or an open window is deliberately not a signal: every process on the host can see it, so it cannot tell a Firstmate inside an app terminal from one on a bare shell while the window happens to be open elsewhere.
Live testing against the real app confirmed the ambiguity - marker-less processes selected hc solely because a window existed - so only the terminal-level claim above can auto-select hc.
A captain who wants a shell outside the app to spawn hc workers sets `config/backend`, `FM_BACKEND`, or `--backend` explicitly.

The signal binds the core a spawn would actually reach, the `HC_SESSION` (else `default`) session, and requires it to be running already, because the adapter's container ensure starts a missing core and detection must never start one.
`bin/fm-backend.sh` resolves that core's socket without calling `hc`: an `FM_HC_SOCKET` pin, else `$XDG_RUNTIME_DIR/herdr-core/<session>.sock` when `XDG_RUNTIME_DIR` is set, else `${XDG_STATE_HOME:-~/.local/state}/herdr-core/<session>/<session>.sock`, the layout measured on hc 0.1.14.
`app-terminal` additionally requires `HC_TERMINAL_SOCKET` to be that same socket, so a labeled terminal on some other core never steers a spawn.
The app shows the session it bound at launch, so a captain whose app runs a session other than `default` sets the same `HC_SESSION` for Firstmate or selects hc explicitly.

An explicit `--backend`, `FM_BACKEND`, or `config/backend` always wins over detection.
Inside the classic Herdr TUI, `HERDR_ENV=1` wins before the app signal is consulted, so the `herdr` backend keeps its behavior; inside tmux, `$TMUX` wins the same way, so a marker-less or contradictory process on either surface never sees the app check at all.
A contradictory marker set (for example another surface's marker alongside the app's) keeps the earlier surface's verdict rather than switching - ambiguous input means no automatic switch.
When a live hc terminal is present but no usable hc toolchain resolves (an executable `FM_HC_BIN`, or `herdr-core`/`hc` on `PATH` reporting `hc x.y.z` at or above the adapter's verified minimum, plus `jq` - the same version gate the spawn's container check applies), detection does not switch and a notice names the missing piece instead; a bare terminal marker set is still never a detection.
An auto-detected hc prints a stderr notice naming the winning signal and how to opt out; [Task shape and metadata](#task-shape-and-metadata) owns its task record.

Auto-detected hc spawns carry the same `herdr.space`/`herdr.tab` labels an explicit hc spawn does, so workers appear in the captain's window without the app ever being started by Firstmate.
The app is local GUI presentation only; detection reads the terminal's core-side label without requiring a live app window, so a surviving labeled terminal can still select hc after the GUI closes.
Nothing here changes the remote `herdr` path.

A `--secondmate` spawn under an auto-detected hc launches on hc like any other kind; see [Secondmates](#secondmates).
Away-mode supervisor discovery is owned by [Away-mode supervisor backend](configuration.md#away-mode-supervisor-backend-fm_supervisor_backend--fm_supervisor_target); see [Away mode](#away-mode) for what hc supplies.

## Task shape and metadata

Each task is one hc terminal running the user's login shell in the project directory, started with `--outlive-parent --no-notify` so it keeps running when its parent's program ends and hc never types notes into that parent.
Its parent is the hc terminal the launching supervisor itself runs in, which is what the Herdr app's Agents panel nests sub-agents by: a navigator under the primary, and a worker under the home that spawned it.
That terminal must be live on the same core as the new task, reached through a live `HC_TERMINAL_SOCKET` that is the session's own socket; otherwise the task starts with `--no-parent`.
Its own space and tab labels keep it in its own pane rather than folded into the parent's tab.
A crewmate or scout leases its Treehouse copy durably, as on Herdr, and the terminal's shell is then moved into it.
The copy is never read off the terminal, because a terminal whose program wraps the real shell, such as `distrobox enter`, reports that host-side wrapper as its foreground for good, and the wrapper's folder never follows the shell inside.
On a native-Windows bash host, where `uname -s` matches `MINGW*`, `MSYS*`, or `CYGWIN*`, the terminal's login shell is the host's bash started as a login shell (`cygpath -w /usr/bin/bash` with `-l`), because `bin/fm-spawn.sh` types bash commands into the terminal and hc's own default shell there is not bash.
Under Git for Windows that bash is Git Bash, and it starts in the project directory; see the Windows row in [`verification/runtime-backends.md`](verification/runtime-backends.md#hc) and the MSYS2 and Cygwin limit below.
If `cygpath` cannot resolve that path, task creation refuses before calling hc.
The terminal carries these labels:

| Label | Value | Purpose |
| --- | --- | --- |
| `firstmate.task` | `fm-<id>` | Task identity checked before input or close. |
| `firstmate.home` | `<hometag>` from `bin/fm-backend-hometag-lib.sh` | Keeps two homes with the same task id apart. |
| `herdr.space` | `FM_HC_SPACE`, default `fm-<hometag>`; a secondmate's own home tag for a `--secondmate` launch | Groups a home's tasks in one Herdr.app space. |
| `herdr.tab` | `<hometag>-fm-<id>` | One Herdr.app tab per task. |

```text
backend=hc
backend_detect=app-terminal
window=<session>:<address>
hc_session=<session>
hc_terminal=<address>
hc_core=<core id>
```

`backend_detect=` is `app-terminal` only when that signal automatically selected hc; an explicitly selected hc writes no `backend_detect=` line.
`hc_core=` is the `core.id` that `hc server status` reported for the session's core at spawn; a core that reports none leaves it out, and [Recovery](#recovery) then refuses to call that task's endpoint gone.

`<address>` is hc's terminal address such as `t7`.
Every adapter call sets exactly the recorded `HC_SESSION` and drops any inherited `HC_SOCKET`, which hc would otherwise prefer, so a task keeps reaching its own core even when the caller's environment names another one.
`FM_HC_SOCKET` is the deliberate socket pin tests and labs use instead of an inherited `HC_SOCKET`.
An input, capture, or close that carries the task label refuses a terminal whose `firstmate.task` or `firstmate.home` label does not match, and a close without a label still refuses a terminal that lacks this home's labels.

## Operations

| Operation | hc command |
| --- | --- |
| Container ensure | `hc server status` plus the `hello` generation handshake over `hc connect` |
| Create task | `hc run --bg --parent <supervisor terminal> --outlive-parent --no-notify --cwd <project> --label ...`, or `--no-parent` with no supervisor terminal on that core, plus `<host-bash> -l` on Windows |
| Capture | `hc read --lines <n>` |
| Visible capture | `hc read --lines 0` |
| Send a line and submit | `hc send` |
| Submit with confirmation | `hc send --wait`; see submit safety under Limits |
| Named key | `hc keys` |
| Current path | `hc get`, the foreground process's `cwd` when it is a shell or a harness; otherwise one marker-delimited `pwd` sent with `hc send` and read back with `hc read` |
| Busy state | `hc get`, native `status.state` (`working` is busy) |
| Agent state | `hc get`, the foreground process and its process group, through the shared classifier |
| Close | `hc kill`, then `hc rm`, then `hc get` must answer not found |
| Core identity | `hc server status`, `core.id` |
| Name a space | `herdr-app ls`, then `herdr-app do space.rename`, only while the app window is open |

## Secondmates

A `--secondmate` spawn on hc opens the mate's terminal in its own home with the ordinary task labels, so the launching home's record owns it and that home's control, teardown, and liveness calls address it unchanged.
Its `herdr.space` is the mate's own home space, `fm-<the mate's home tag>`, which is the space that mate's own crew lands in, so a navigator and its workers group together in the Herdr app; an explicit `FM_HC_SPACE` still wins.
A mate's crew spawned from inside that terminal auto-detects hc through the `app-terminal` signal above, because the terminal carries a `herdr.space` label.
Those workers carry the mate's own home tag, so a forced retirement of the mate closes them as that home.

## Space names

The Herdr app names a space nobody named after where its first terminal is, so every Firstmate space used to read as the repository name.
After a fresh hc spawn, [`bin/po-theme.sh`](../bin/po-theme.sh) `hc-spaces` names the spaces that spawn touched after the home's labels: the task's space under the launching home's label (a `--secondmate` launch's space under that secondmate's label), and the space the launching supervisor's own terminal shows in under the launching home's label.
The labels are the persona theme's workspace labels ([`pixeloven/persona-themes.md`](pixeloven/persona-themes.md)), `firstmate` and `2ndmate-<id>` when no theme is selected.
A space is renamed only while it carries the app's automatic name or one of its label's accept-set words, so a name a person chose is never replaced.
`bin/po-theme.sh relabel --hc` renames the same spaces for every hc record of the home after a theme switch.
Both skip a record whose recorded terminal no longer carries this home's label and that record's own task label, so a stale address the core reused for another terminal never names that terminal's space.
Both only run `herdr-app ls` and `herdr-app do`, never a bare `herdr-app`, which would open the window; a closed window leaves the names alone and never fails a spawn.

## Recovery

hc has a recovery-grade agent-state classifier, so [`bin/fm-control.sh`](../bin/fm-control.sh) `exit` and `relaunch` run on hc tasks, and [`bin/fm-secondmate-restart.sh`](../bin/fm-secondmate-restart.sh) restarts hc secondmates through that relaunch; [`agent-control.md`](agent-control.md) owns the verbs.
A terminal whose program ended reads `finished` and classifies `missing`, as does a structured not found.
hc can prove such an endpoint gone, because a core keeps its terminal records across a core stop and restart (a terminal the stopped core ended reads `finished`), never reuses a terminal address, and reports a `core.id` that survives that restart.
The proof re-reads the terminal through its recorded session, which starts that session's core when it is stopped, and requires the answering core's `core.id` to equal the recorded `hc_core=`; another core under the same session name (another state root, say) proves nothing, and a record without `hc_core=` refuses.
A relaunch whose terminal is proven gone creates one fresh terminal in the recorded session, in the recorded worktree, only while that session still reaches the recorded core.
Creating a task terminal first removes a `finished` terminal carrying the same task and home labels, so a rebind or a secondmate respawn leaves one terminal per task.
[`bin/fm-crew-state.sh`](../bin/fm-crew-state.sh) reads an unreadable hc task through the same recorded-core recheck, so only the recorded core's answer reads as gone, and another core's answer or a record without `hc_core=` reads unreachable.

Moving an existing task from another backend onto hc is not supported: a relaunch keeps the backend its record names, so a task reaches hc only through a new dispatch.
A Herdr task's presentation journal and project-group placement have no hc-side owner, which is what a guarded in-place move would need first.

## Away mode

A Firstmate running in an hc terminal, including a Herdr app terminal, can enter away and quiet mode.
The away daemon injects escalations into that terminal through this adapter: it defers while `hc get` reports the agent working or the visible screen does not prove an empty composer, and a digest counts as delivered only when `hc send --wait` proves the turn or the composer reads empty afterwards.
When the daemon needs a terminal of its own (`bin/fm-afk-launch.sh start`), it gets a parentless terminal on the captain's core carrying this home's `firstmate.home` label and its own `firstmate.task` label but no `herdr.space`, so the Herdr app never shows it; stop closes it only while it still carries those labels.

## Limits

- `hc send` always presses Enter, so hc cannot type without submitting.
  `bin/fm-spawn.sh` pastes and submits the spawn launch line with `hc send` and consumes the Enter that follows it.
- Submitting a message uses one bounded `hc send --wait`.
  A started turn or a still-working wait confirms it natively; otherwise the adapter falls back to the composer screen, with Enter retries only for a proven pending composer.
  A blocked terminal (exit 9) returns `unknown` without typing or retrying and is never forced.
- hc reports one foreground process per terminal.
  When that process is a launcher, the adapter also reads the rest of its process group from `ps`, which works only for terminals on the local machine.
- Right after a terminal starts, `hc get` can report no foreground process yet, and agent state reads `unreadable` until the shell is up.
- A terminal whose program wraps the real shell, such as `distrobox enter`, reports the wrapper as its foreground for good.
  The current path then types one probe into the terminal, which is why only `bin/fm-spawn.sh` reads it, and only before a launch or on a relaunch's agent-free terminal.
  Agent state cannot see a harness inside such a wrapper and reads `ambiguous`, so `exit` and `relaunch` refuse those tasks.
- A core outside a container reports folders in the host's spelling, such as `/var/home/u` where distrobox shows `/home/u`; the spawn compares folders by identity as well as by resolved path.
- On a native-Windows host, only Git for Windows is measured starting the worker shell in the project directory.
  A standalone MSYS2 or Cygwin bash is unmeasured: their stock login profile changes to the home directory unless `CHERE_INVOKING` is set, and Firstmate does not set it.
- A worker inherits `HC_SESSION`, `HC_TERMINAL_ID`, `HC_TERMINAL_SOCKET`, and `HC_SCOPE` from its terminal, and the `config/launch-env-allowlist` floor keeps them; whether a real harness then reports native status under Firstmate's launch is not verified.
- Naming a Herdr.app space needs the open app window; see [Space names](#space-names).
  The `herdr.space`/`herdr.tab` label contract above is the app's documented bridge (its window projects labeled terminals as spaces/tabs and keeps unlabeled ones hidden), verified against a real window: [`verification/runtime-backends.md`](verification/runtime-backends.md#hc) records the live exercise.
- hc has no event stream this adapter consumes; supervision polls like tmux.

## Tests

`tests/fm-backend-hc.test.sh` pins the adapter against a fake `hc`, and drives the real secondmate and wrapped-shell crewmate spawns, parent linkage, space naming, `exit`, `relaunch`, secondmate restart, and secondmate liveness recovery against a lifecycle-modelling fake core and fake `treehouse` and `herdr-app`.
`tests/fm-backend-hc-liveness-live-e2e.test.sh` is the default-on live guard: it launches every installed harness bare in a private core and requires `alive`.
`tests/fm-backend-hc-smoke.test.sh` drives the real binary in an isolated lab; [`bin/fm-hc-lab.sh`](../bin/fm-hc-lab.sh) owns the isolation and metadata-tripwire contract, and [`tests/hc-test-safety.sh`](../tests/hc-test-safety.sh) owns guarded test teardown.
`tests/fm-backend-hc-appdetect-smoke.test.sh` runs a real `bin/fm-spawn.sh` spawn in the same kind of lab for the app-terminal and explicit cases, checks that the worker's hc parent is the launching terminal and that cleanup leaves that terminal live, and checks that a live app window never selects hc for a marker-less process and starts nothing for a session with no running core.
The smokes skip when no resolved Core binary or `jq` is available; provisioning and teardown failures fail the test.
For CI coverage, see [`configuration.md`](configuration.md#runtime-backend-configbackend--fm_backend); the workflow requires `jq` and rejects the `hc not found` skip.
[`bin/fm-hc-ci-cleanup.sh`](../bin/fm-hc-ci-cleanup.sh) owns job-end cleanup mechanics.
