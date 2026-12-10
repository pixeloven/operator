#!/usr/bin/env bash
# Live driver: firstmate steers a busy worker through real bin/fm-send.sh, then
# the real bin/fm-watch.sh polls it on a disposable lab home + private tmux server.
# Usage: live-lab-busy-steer.sh <secondmate|ship> <worktree>
set -u
KIND=$1; WT=$2
LAB=$(cd "$(mktemp -d "${TMPDIR:-/tmp}/fm-lab.XXXXXX")" && pwd -P)   # physical path: the gate lab check requires it
"$WT/bin/fm-lab-home.sh" create "$LAB" >/dev/null
TD=$("$WT/bin/fm-lab-home.sh" tmux-dir "$LAB"); SOCK="$TD/tmux-$(id -u)/fm-lab"
T() { TMUX_TMPDIR="$TD" tmux -L fm-lab "$@"; }
cleanup() { [ -S "$SOCK" ] && tmux -S "$SOCK" kill-server 2>/dev/null; "$WT/bin/fm-lab-home.sh" teardown "$LAB" >/dev/null 2>&1; rm -rf "$LAB"; }
trap cleanup EXIT
mkdir -p "$LAB/bin"; printf '#include <unistd.h>\nint main(void){for(;;)pause();}\n' > "$LAB/bin/grok.c"; cc -o "$LAB/bin/grok" "$LAB/bin/grok.c"   # stand-in long-running process named like the harness binary
T new-session -d -s lab -n fm-t1 -x 120 -y 30 "bash -c 'printf \"working on long routed task\\nBUSYTOKEN active\\n\"; exec ${DEAD:+bash #}$LAB/bin/grok'"
sleep 1
printf 'window=lab:fm-t1\nkind=%s\nharness=grok\nbackend=tmux\n' "$KIND" > "$LAB/state/t1.meta"
ENV=(env -u NO_MISTAKES_GATE -u FM_GATE_REFUSE_BYPASS -u FM_ROOT_OVERRIDE -u FM_STATE_OVERRIDE -u FM_DATA_OVERRIDE -u FM_CONFIG_OVERRIDE -u FM_PROJECTS_OVERRIDE
  FM_HOME="$LAB" TMUX="$SOCK,$$,0" TMUX_TMPDIR="$TD" FM_BUSY_REGEX=BUSYTOKEN FM_TASK_INBOX_GRACE_SECS=0 FM_TASK_INBOX_BUSY_MAX=2 ${BUSY_TURN_MAX:+FM_BUSY_TURN_MAX_SECS=$BUSY_TURN_MAX})
echo "== kind=$KIND dead_agent=${DEAD:-0} busy_turn_max_secs=${BUSY_TURN_MAX:-default 3600} code=$WT"; echo "== pane:"; T capture-pane -p -t lab:fm-t1 | sed '/^$/d;s/^/   | /'
echo "== firstmate steers t1 via bin/fm-send.sh"
"${ENV[@]}" "$WT/bin/fm-send.sh" t1 "please also check the follow-up" 2>&1 | sed 's/^/   | /'; echo "   rc=${PIPESTATUS[0]}"
ls "$LAB/state/t1.inbox/" | sed 's/^/   inbox: /'
for f in "$LAB"/state/t1.inbox/*.msg; do touch -t 202001010000 "$f"; done   # past any grace
echo "== real watcher, POLL=1, bounded 30s"
"${ENV[@]}" FM_POLL=1 FM_SIGNAL_GRACE=1 FM_CHECK_INTERVAL=999999 FM_HEARTBEAT=999999 "$WT/bin/fm-watch.sh" > "$LAB/watch.out" 2>&1 &
pid=$!
for _ in $(seq 1 30); do kill -0 $pid 2>/dev/null || break; sleep 1; done
if kill -0 $pid 2>/dev/null; then echo "-> watcher still blocking after 30s (no wake to main)"; kill $pid; wait $pid 2>/dev/null
else wait $pid; echo "-> watcher exited (WAKE delivered to main):"; sed 's/^/   | /' "$LAB/watch.out"; fi
echo "== busy deferral record (state/t1.inbox/.busy-state: msg, count, first-busy-epoch):"; cat "$LAB/state/t1.inbox/.busy-state" 2>/dev/null | sed 's/^/   | /' || echo "   (none)"
echo "== wake-queue:"; cut -f3- "$LAB/state/.wake-queue" 2>/dev/null | sed 's/^/   | /'
echo "== unread steer still on disk:"; ls "$LAB/state/t1.inbox/"*.msg 2>/dev/null | sed 's#.*/#   #'
