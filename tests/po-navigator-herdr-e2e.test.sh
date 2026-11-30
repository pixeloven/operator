#!/usr/bin/env bash
# tests/po-navigator-herdr-e2e.test.sh - real-Herdr end-to-end test for
# `bin/po-navigator.sh rename` (ADR-0042): the stop and the restart go through
# the real control plane and spawn, and the restart lands in the navigator's
# recorded workspace instead of minting a second one.
#
# A lab main home spawns a lab navigator with the real `bin/fm-spawn.sh
# --secondmate` on the herdr backend; its harness is an inert codex stand-in
# that records each launch and exits, so the pane is left agent-free and no
# model is ever called. The rename then stops it with `bin/fm-control.sh exit`
# (already stopped), renames the recorded workspace and tab by their recorded
# ids, and relaunches it with `bin/fm-control.sh relaunch`, which re-resolves
# the re-keyed `mate <new>:` pin. The test proves the relaunch reused the
# recorded workspace, tab, and pane, the workspace and tab carry the new name,
# no second navigator workspace exists, and the pinned setting survived.
#
# Runs only on a private, named lab session provisioned and torn down through
# bin/fm-herdr-lab.sh, never the live fleet session; every direct Herdr call
# here goes through that helper's `run`. Skips cleanly when herdr, jq, or
# tasks-axi is missing.
set -u

# shellcheck source=tests/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

for tool in herdr jq perl tasks-axi; do
  command -v "$tool" >/dev/null 2>&1 || { echo "skip: $tool not found"; exit 0; }
done

HERDR_LAB_HELPER="$ROOT/bin/fm-herdr-lab.sh"
# Spawn keeps a per-task temp root at /tmp/fm-<id>, so the ids are unique per run.
OLDID="navold$$"
NEWID="navnew$$"
HERDR_LAB_SESSION=''
TMP_ROOT=$(fm_test_tmproot po-navigator-herdr)
FM_TEST_CLEANUP_DIRS+=("$TMP_ROOT")
e2e_cleanup() {
  if [ -n "$HERDR_LAB_SESSION" ]; then
    "$HERDR_LAB_HELPER" teardown "$HERDR_LAB_SESSION" >/dev/null 2>&1 \
      || printf 'not ok - herdr lab teardown failed for %s\n' "$HERDR_LAB_SESSION" >&2
    HERDR_LAB_SESSION=''
  fi
  # Spawn leaves each state/<id>.git-hooks strip dir read-only.
  find "$TMP_ROOT" -type d -exec chmod u+rwx {} + 2>/dev/null
  rm -rf "/tmp/fm-$OLDID" "/tmp/fm-$NEWID"
  fm_test_cleanup
}
trap e2e_cleanup EXIT
fm_git_identity fmtest fmtest@example.invalid
# The lab session is the only Herdr session this test may address, so the
# pane identity inherited from the terminal that launched it must not follow.
unset HERDR_ENV HERDR_PANE_ID HERDR_TAB_ID HERDR_WORKSPACE_ID HERDR_SOCKET_PATH HERDR_SESSION

# The inert harness. Its first launch (the spawn) records itself and exits,
# leaving the pane agent-free. A later launch (the relaunch) registers with the
# lab session's agent registry and execs a long-running stand-in named codex,
# which is what the control plane's postcondition reads as a live agent
# (tests/lib.sh fm_agent_standin owns the stand-in construction).
FAKEBIN="$TMP_ROOT/fakebin"
AGENTBIN="$TMP_ROOT/agentbin"
mkdir -p "$FAKEBIN" "$AGENTBIN"
STANDIN_BIN=$(fm_agent_standin "$TMP_ROOT/standin") || { echo "skip: no long-running stand-in binary survives a rename"; exit 0; }
ln -s "$STANDIN_BIN" "$AGENTBIN/codex"
cat > "$FAKEBIN/codex" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >> "$TMP_ROOT/codex-launches"
[ "\$(wc -l < "$TMP_ROOT/codex-launches")" -ge 2 ] || exit 0
"$HERDR_LAB_HELPER" run "\$HERDR_LAB_SESSION" pane report-agent "\$HERDR_PANE_ID" --source po-navigator-e2e --agent codex --state idle >/dev/null 2>&1
exec "$AGENTBIN/codex" 600
EOF
chmod +x "$FAKEBIN/codex"
# Herdr panes take their environment from the lab server, so the stand-in
# must be first on PATH before the server is provisioned.
export PATH="$FAKEBIN:$PATH"
HERDR_LAB_SESSION=$("$HERDR_LAB_HELPER" name po-navigator) || fail "could not name a Herdr lab session"
export HERDR_LAB_SESSION
"$HERDR_LAB_HELPER" provision "$HERDR_LAB_SESSION" >/dev/null || fail "could not provision Herdr lab session $HERDR_LAB_SESSION"
lab_herdr() { "$HERDR_LAB_HELPER" run "$HERDR_LAB_SESSION" "$@"; }

MAIN="$TMP_ROOT/main"
NAV="$TMP_ROOT/nav"
mkdir -p "$MAIN/data" "$MAIN/state" "$MAIN/config" "$MAIN/bin"
printf '# Firstmate\n' > "$MAIN/AGENTS.md"
printf 'off\n' > "$MAIN/config/herdr-presentation-spaces"
mkdir -p "$NAV/data" "$NAV/state" "$NAV/config" "$NAV/bin" "$NAV/projects"
printf '# Firstmate\n' > "$NAV/AGENTS.md"
printf 'off\n' > "$NAV/config/herdr-presentation-spaces"
printf '%s\n' "$OLDID" > "$NAV/.fm-secondmate-home"
printf 'schema=fm-secondmate-parent.v1\nroute=local\nparent_home=%s\n' "$(cd "$MAIN" && pwd -P)" > "$NAV/.fm-secondmate-parent"
printf 'Lab navigator charter: nothing to do.\n' > "$NAV/data/charter.md"
printf '## In flight\n\n## Queued\n- [ ] nav-q - a queued item (repo: lab)\n\n## Done\n' > "$NAV/data/backlog.md"
printf '%s\n' projects/ state/ data/ config/ .no-mistakes/ > "$NAV/.gitignore"
git -C "$NAV" init -q -b main
git -C "$NAV" add .gitignore AGENTS.md .fm-secondmate-home .fm-secondmate-parent
git -C "$NAV" commit -qm "lab navigator home"
NAV_ABS=$(cd "$NAV" && pwd -P)
printf -- '- %s - lab navigator (home: %s; scope: lab things; projects: ; added 2026-11-29)\n' "$OLDID" "$NAV_ABS" > "$MAIN/data/secondmates.md"
printf '# Lab trial pin\nmate %s: codex gpt-6.2-sol high\n' "$OLDID" > "$MAIN/config/secondmate-harness"

export HERDR_SESSION="$HERDR_LAB_SESSION" FM_SPAWN_NO_GUARD=1 FM_SKIP_SECONDMATE_SYNC=1 FM_SKIP_SECONDMATE_INHERIT=1

wait_for() {  # <seconds> <command...>
  local deadline=$((SECONDS + $1))
  shift
  until "$@"; do
    [ "$SECONDS" -lt "$deadline" ] || return 1
    sleep 0.2
  done
}
launches() { [ -f "$TMP_ROOT/codex-launches" ] && wc -l < "$TMP_ROOT/codex-launches" | tr -d ' ' || printf '0'; }
launched_at_least() { [ "$(launches)" -ge "$1" ]; }
meta() { sed -n "s/^$2=//p" "$MAIN/state/$1.meta" | tail -1; }
labels_of() {  # <workspace-id>
  lab_herdr workspace list | jq -r --arg id "$1" '.result.workspaces[]? | select(.workspace_id == $id) | .label'
}

WS='' TAB='' PANE='' OLD_LABEL='' OUT=''
probe_dead() { [ "$(bash -c '. "$1/bin/fm-backend.sh"; fm_backend_source herdr; fm_backend_agent_state herdr "$2"' _ "$ROOT" "$(meta "$OLDID" window)")" = dead ]; }

test_lab_navigator_spawns() {
OUT=$(FM_HOME="$MAIN" FM_ROOT_OVERRIDE="$ROOT" "$ROOT/bin/fm-spawn.sh" "$OLDID" --secondmate --backend herdr 2>&1) \
  || fail "the lab navigator did not spawn: $OUT"
wait_for 20 launched_at_least 1 || { cat "$MAIN/state/$OLDID.meta" >&2; printf "%s\n" "$OUT" >&2; lab_herdr pane read "$(meta "$OLDID" herdr_pane_id)" --lines 40 >&2 || true; fail "the inert harness never launched"; }
WS=$(meta "$OLDID" herdr_workspace_id); TAB=$(meta "$OLDID" herdr_tab_id); PANE=$(meta "$OLDID" herdr_pane_id)
[ -n "$WS" ] && [ -n "$TAB" ] && [ -n "$PANE" ] || fail "the spawn recorded no herdr endpoint: $(cat "$MAIN/state/$OLDID.meta")"
OLD_LABEL=$(labels_of "$WS")
case "$OLD_LABEL" in *-"$OLDID") ;; *) fail "the navigator workspace is labeled '$OLD_LABEL', not <role>-$OLDID" ;; esac
wait_for 20 probe_dead || fail "the navigator pane never read agent-free"
pass "real herdr: a lab navigator is spawned in its own workspace $WS ($OLD_LABEL) and left agent-free"
}

test_rename_restarts_it() {

local SENDLOG="$TMP_ROOT/send.log"
# shellcheck disable=SC2016 # the hook expands its own arguments
printf '#!/usr/bin/env bash\nprintf "%%s|%%s\\n" "$1" "$2" >> "%s"\n' "$SENDLOG" > "$TMP_ROOT/send"
chmod +x "$TMP_ROOT/send"
OUT=$(FM_HOME="$MAIN" PO_NAVIGATOR_SEND="$TMP_ROOT/send" "$ROOT/bin/po-navigator.sh" rename "$OLDID" "$NEWID" 2>&1) \
  || fail "the rename failed: $OUT"
assert_contains "$OUT" "$NEWID (was $OLDID): 1 open items, 0 held, 0 open decisions, 0 past requests carried; restarted in its recorded endpoint; nothing lost (verified)" "rename outcome"
assert_not_contains "$OUT" "not its recorded workspace" "no workspace warning"
wait_for 20 launched_at_least 2 || fail "the relaunch never started the harness again"
SENDLOG_PATH=$SENDLOG
pass "real herdr: the rename stops the navigator and relaunches it under its new name"
}

test_restart_reused_the_recorded_workspace() {

assert_equals "$WS" "$(meta "$NEWID" herdr_workspace_id)" "the relaunch kept the recorded workspace"
assert_equals "$TAB" "$(meta "$NEWID" herdr_tab_id)" "the relaunch kept the recorded tab"
assert_equals "$PANE" "$(meta "$NEWID" herdr_pane_id)" "the relaunch kept the recorded pane"
assert_equals "$NEWID" "$(meta "$NEWID" endpoint_task_id)" "the record names the new id"
local NEW_LABEL TAB_LABEL COUNT
NEW_LABEL=$(labels_of "$WS")
assert_equals "${OLD_LABEL%"$OLDID"}$NEWID" "$NEW_LABEL" "the workspace carries the new name"
TAB_LABEL=$(lab_herdr tab list --workspace "$WS" | jq -r --arg id "$TAB" '.result.tabs[]? | select(.tab_id == $id) | .label')
assert_equals "fm-$NEWID" "$TAB_LABEL" "the tab carries the new name"
COUNT=$(lab_herdr workspace list | jq -r '[.result.workspaces[]? | select(.label | test("-nav(old|new)[0-9]+$"))] | length')
assert_equals "1" "$COUNT" "exactly one navigator workspace exists"
assert_equals "codex" "$(meta "$NEWID" harness)" "the relaunch used the pinned harness"
assert_equals "gpt-6.2-sol" "$(meta "$NEWID" model)" "the relaunch used the pinned model"
assert_equals "high" "$(meta "$NEWID" effort)" "the relaunch used the pinned effort"
assert_absent "$MAIN/state/$OLDID.meta" "no record left under the old name"
assert_grep "$NEWID|You were renamed from $OLDID to $NEWID" "$SENDLOG_PATH" "told once"
pass "real herdr: the relaunch reused the recorded workspace, tab, and pane, renamed them, and kept the pinned setting"
}

# The pane is closed while another tab keeps the workspace, so the endpoint
# is gone: renaming back (allowed, because the alias table records the move)
# takes the dead-navigator respawn, which must land in the same workspace.
test_rename_back_respawns_in_the_recorded_workspace() {
  local out count
  lab_herdr tab create --workspace "$WS" --label spare --no-focus >/dev/null || fail "could not open a spare tab"
  lab_herdr tab close "$TAB" >/dev/null || fail "could not close the navigator tab"
  out=$(FM_HOME="$MAIN" PO_NAVIGATOR_SEND="$TMP_ROOT/send" "$ROOT/bin/po-navigator.sh" rename "$NEWID" "$OLDID" 2>&1) \
    || fail "the rename back failed: $out"
  assert_contains "$out" "respawned through the dead-navigator recovery path; nothing lost (verified)" "respawn outcome"
  assert_not_contains "$out" "not its recorded workspace" "no workspace warning"
  assert_equals "$WS" "$(meta "$OLDID" herdr_workspace_id)" "the respawn landed in the recorded workspace"
  assert_not_equals "$PANE" "$(meta "$OLDID" herdr_pane_id)" "the respawn has a fresh pane"
  assert_equals "$OLD_LABEL" "$(labels_of "$WS")" "the workspace carries the old name again"
  count=$(lab_herdr workspace list | jq -r '[.result.workspaces[]? | select(.label | test("-nav(old|new)[0-9]+$"))] | length')
  assert_equals "1" "$count" "still exactly one navigator workspace"
  assert_equals "2" "$(grep -c -- " -> " "$MAIN/data/navigator-aliases.md")" "both renames recorded"
  pass "real herdr: with its pane gone, a rename back respawns the navigator in its recorded workspace"
}

fm_test_run \
  test_lab_navigator_spawns \
  test_rename_restarts_it \
  test_restart_reused_the_recorded_workspace \
  test_rename_back_respawns_in_the_recorded_workspace
