#!/usr/bin/env bash
# Live: real fm-crew-state.sh no-run fallback against a real hc lab core.
set -u
ROOT=$1
cd "$ROOT"
src=$(sed -n '1,418p' tests/fm-crew-state.test.sh); src=${src//'$(dirname "${BASH_SOURCE[0]}")'/$ROOT/tests}; eval "$src"
reset_fakes
export FM_HC_BIN=${FM_HC_BIN:-$HOME/.local/bin/herdr-core}
LAB="$ROOT/bin/fm-hc-lab.sh"
ses=$($LAB name crewst); $LAB provision "$ses" >/dev/null || { echo "provision failed"; exit 1; }
sock=$($LAB socket "$ses")
hcx() { (unset HC_TERMINAL_ID HC_TERMINAL_SOCKET HC_SCOPE HC_SOCKET; export HC_SESSION="$ses" FM_HC_SOCKET="$sock"; . "$ROOT/bin/fm-backend.sh"; fm_backend_source hc; "$@"); }
core=$(hcx fm_backend_hc_core_id "$ses"); echo "lab=$ses real core id=$core"
addr=$(hcx fm_backend_hc_cli "$ses" run --bg --json --no-parent --outlive-parent --no-notify --cwd /tmp --label firstmate.task=fm-feat-live1 | jq -r .address); sleep 2
echo "crew terminal: $ses:$addr"
mk() { # name core-line
  local d; d=$(new_case "$1"); make_repo_on_branch "$d/wt" "fm/feat-$1"; make_fakebin "$d" >/dev/null
  if [ "$2" = - ]; then extra=(); else extra=("$2"); fi
  fm_write_meta "$d/state/feat-$1.meta" "window=$ses:$addr" "worktree=$d/wt" "kind=ship" "backend=hc" "harness=claude" "hc_session=$ses" "hc_terminal=$addr" "${extra[@]}"
  printf '%s' "$d"
}
cs() { (unset HC_TERMINAL_ID HC_TERMINAL_SOCKET HC_SOCKET; HC_SESSION="$ses" FM_HC_SOCKET="$sock" run_crew_state "$1" "$2"); }
d1=$(mk live1 "hc_core=$core")
echo "--- A) terminal alive (shell only), recorded core matches:"; cs "$d1" feat-live1; echo "--- A2 same, with bash -x trace of fallback:"; (unset HC_TERMINAL_ID HC_TERMINAL_SOCKET HC_SOCKET; HC_SESSION="$ses" FM_HC_SOCKET="$sock" PATH="$d1/fakebin:$PATH" FM_STATE_OVERRIDE="$d1/state" bash -x "$CREW_STATE" feat-live1 2>&1 | grep -E "absence_recheck|core_id|server status|AGENT_STATE=|pane_readable" | head -20)
hcx fm_backend_hc_cli "$ses" kill "$addr" >/dev/null 2>&1 || hcx fm_backend_hc_cli "$ses" close "$addr" >/dev/null 2>&1
sleep 1; echo "after killing terminal, hc get: $(hcx fm_backend_hc_cli "$ses" get --json "$addr" 2>&1 | jq -c '{state,error}' 2>/dev/null)"
echo "--- B) terminal killed, record names this core (hc_core=$core):"; cs "$d1" feat-live1
d2=$(mk other "hc_core=c-some-other-core")
echo "--- C) terminal killed, record names ANOTHER core:"; cs "$d2" feat-other
d3=$(mk nocore -)
echo "--- D) terminal killed, record has no hc_core:"; cs "$d3" feat-nocore
$LAB teardown "$ses" >/dev/null && echo "lab torn down"
rm -rf "$TMP_ROOT"
