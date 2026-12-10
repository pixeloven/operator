#!/usr/bin/env bash
# Live driver: real bin/fm-watch.sh against a disposable lab home and a real
# private tmux server holding a navigator (secondmate) window.
# Usage: live-lab-driver.sh <scenario> <worktree>
#   scenario: paused | decision | crewmate | due
set -u
SCEN=$1; WT=$2; E=$(dirname "$0")
LAB=$(mktemp -d "${TMPDIR:-/tmp}/fm-lab.XXXXXX")
"$WT/bin/fm-lab-home.sh" create "$LAB" >/dev/null
TD=$("$WT/bin/fm-lab-home.sh" tmux-dir "$LAB")
SOCK="$TD/tmux-$(id -u)/fm-lab"
T() { TMUX_TMPDIR="$TD" tmux -L fm-lab "$@"; }
cleanup() { [ -S "$SOCK" ] && tmux -S "$SOCK" kill-server 2>/dev/null; "$WT/bin/fm-lab-home.sh" teardown "$LAB" >/dev/null 2>&1; rm -rf "$LAB"; }
trap cleanup EXIT
kind=secondmate; [ "$SCEN" = crewmate ] && kind=ship
T new-session -d -s lab -n fm-sm1 -x 120 -y 30 "bash -c 'printf \"idle awaiting external\\n\"; exec sleep 100000'"
sleep 1
printf 'window=lab:fm-sm1\nkind=%s\n' "$kind" > "$LAB/state/sm1.meta"
case "$SCEN" in
  due) printf "paused: rate limit resets, until %s, then resuming\n" "$(date -u -r $(( $(date +%s) - 60 )) +%Y-%m-%dT%H:%M:%SZ)" > "$LAB/state/sm1.status" ;;
  decision) printf 'needs-decision [at=%s] [key=open-q]: which option\npaused: awaiting the upstream release\n' "$(date +%s)" > "$LAB/state/sm1.status" ;;
  *) printf 'paused: awaiting the upstream release\nThe release window opens tomorrow.\n' > "$LAB/state/sm1.status" ;;
esac
back=$(( $(date +%s) - 500 )); touch -mt "$(date -r "$back" '+%Y%m%d%H%M.%S')" "$LAB/state/sm1.status"
echo "== scenario=$SCEN kind=$kind lab=$LAB"
echo "== tmux windows on private lab socket:"; T list-windows -a -F '#{session_name}:#{window_name} pane_cmd=#{pane_current_command}'
run=0
while [ $run -lt 4 ]; do
  run=$((run+1))
  echo "== watcher run $run (FM_PAUSE_RESURFACE_SECS=240, POLL=1, bounded 25s)"
  env -u NO_MISTAKES_GATE -u FM_GATE_REFUSE_BYPASS -u FM_ROOT_OVERRIDE -u FM_STATE_OVERRIDE -u FM_DATA_OVERRIDE -u FM_CONFIG_OVERRIDE -u FM_PROJECTS_OVERRIDE \
    FM_HOME="$LAB" TMUX="$SOCK,$$,0" TMUX_TMPDIR="$TD" FM_PAUSE_RESURFACE_SECS=240 FM_POLL=1 FM_SIGNAL_GRACE=1 \
    FM_CHECK_INTERVAL=999999 FM_HEARTBEAT=999999 \
    "$WT/bin/fm-watch.sh" > "$LAB/watch.out" 2>&1 &
  pid=$!
  for _ in $(seq 1 25); do kill -0 $pid 2>/dev/null || break; sleep 1; done
  if kill -0 $pid 2>/dev/null; then echo "-> watcher still blocking after 25s (no wake to main)"; kill $pid; wait $pid 2>/dev/null
  else wait $pid; echo "-> watcher exited rc=$? (WAKE delivered to main):"; sed 's/^/   | /' "$LAB/watch.out"; fi
  # firstmate handles the wake: drain and acknowledge the queue, as the primary does
  err="$LAB/drain.err"
  FM_HOME="$LAB" "$WT/bin/fm-wake-drain.sh" >/dev/null 2>"$err"
  seq=$(sed -n 's/^WAKE_ACK_REQUIRED:.*--ack-through \([0-9][0-9]*\) --recovery-generation .*$/\1/p' "$err")
  gen=$(sed -n 's/^WAKE_ACK_REQUIRED:.*--ack-through [0-9][0-9]* --recovery-generation \([A-Za-z0-9._-]*\)$/\1/p' "$err")
  [ -n "$seq" ] && FM_HOME="$LAB" "$WT/bin/fm-wake-drain.sh" --ack-through "$seq" --recovery-generation "$gen" >/dev/null 2>&1 && echo "   (firstmate drained+acked wake queue through $seq)"
done
echo "== state/.watch-triage.log (sm1 lines):"; grep -F 'fm-sm1' "$LAB/state/.watch-triage.log" 2>/dev/null | sed 's/^/   | /' | tail -15
echo "== state/.wake-queue:"; cat "$LAB/state/.wake-queue" 2>/dev/null | sed 's/^/   | /'
echo "== paused-resurfaced marker:"; ls "$LAB/state" | grep paused-resurfaced || echo "   (none)"
