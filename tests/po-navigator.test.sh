#!/usr/bin/env bash
# tests/po-navigator.test.sh - behavior tests for bin/po-navigator.sh (ADR-0042).
#
# Coverage:
#   - inventory counts open, in-flight, queued, held, and Done items, open
#     decisions, and past requests per home, reports drift, lists --repo and
#     --match candidates, prints the --json snapshot, and writes nothing
#   - move --dry-run prints the plan and writes nothing
#   - a navigator-to-main move carries a held item's decision (closed on the
#     navigator's channel, held natively in main), copies the report folders
#     the bodies name while keeping the originals, notes each body, journals and
#     verifies, and a rerun reports the items already in place
#   - a navigator-to-navigator move turns a navigator-raised decision into a
#     captain hold in the receiving home with the exact question and where it
#     came from, published on the receiver's channel
#   - a main-to-navigator move re-holds a captain-held item so its decision is
#     published, and a live receiver is told through the send hook; a failed
#     note leaves the verified move successful
#   - refusals change nothing: in flight, a stranded dependency, an
#     unregistered repo, a conflicting report folder, an unresolved past
#     request, a hold plus a separate decision, disagreeing identity records,
#     the away posture, and a run from a navigator home
#   - a move interrupted partway exits 3, keeps its journal, and resumes
#   - a move whose counts do not add up exits 3 and never reports success
#   - rename --dry-run prints the plan, warns on a repository the navigator
#     owns, and writes nothing
#   - a rename moves the status log byte-identical as the same file with an
#     equal decision fold, re-keys request records, the endpoint record, the
#     presentation-cursor row, and the harness and account pins, moves the
#     inbox, read positions, and charter folder, drops derived files, records
#     the alias, lists prose for a hand fix without rewriting it, stops and
#     restarts once, tells the navigator once, and a rerun reports it done
#   - a rename rewrites the absolute main-home channel paths (status log,
#     steering inbox) in the charter, its main-home brief, and launch brief,
#     and nothing else; a channel path it could not rewrite fails
#     verification, and a resume after the hand fix verifies
#   - a repository the navigator's own route registers warns and proceeds even
#     when main and another navigator also hold a copy; one only another home
#     registers refuses
#   - a navigator with no endpoint record is renamed without a stop or restart
#   - refused renames change nothing: the naming rule, a taken name, a
#     repository only another home registers, unread
#     messages, unanswered requests, work in flight, queued notifications, an
#     unsettled relaunch, disagreeing identity records, and the away posture
#   - an interrupted rename resumes where it stopped, including after a failed
#     restart, and a rename whose counts do not add up exits 3 before restarting
#   - an unfinished rename refuses any other rename or move naming either of
#     its names until it is resumed
#   - a harness pin written with a space before its colon moves with the rename
#   (tests/po-navigator-herdr-e2e.test.sh owns the real stop and restart.)
#
# Every home is a temporary lab home built here; no case reads or writes a
# live navigator home or the operator's main home.
set -u

# shellcheck source=tests/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

for tool in tasks-axi jq perl; do
  command -v "$tool" >/dev/null 2>&1 || { echo "skip: $tool not found (required by bin/po-navigator.sh)"; exit 0; }
done

PN="$ROOT/bin/po-navigator.sh"
HOLD="$ROOT/bin/fm-captain-hold.sh"
TMP_ROOT=$(fm_test_tmproot po-navigator-tests)
FM_TEST_CLEANUP_DIRS+=("$TMP_ROOT")
trap fm_test_cleanup EXIT
REAL_TASKS_AXI=$(command -v tasks-axi)

ax() {  # <backlog> <tasks-axi args...>
  local file=$1
  shift
  tasks-axi "$@" --file "$file" --backend markdown >/dev/null
}

# A lab task force under $TMP_ROOT/<name>: a main home and the navigators
# bridge and studio, each a seeded local route whose parent is that main home.
# bridge holds: dot-a (held for a decision forwarded to main's channel, with
# report folders data/dot-a/ and data/dot-audit/), dot-b, des-a, des-b (with a
# navigator-raised decision), br-fly (in flight), and br-dep (blocked by br-fly).
LAB=
lab() {  # <name>
  local name=$1 main abs
  LAB="$TMP_ROOT/$name"
  main="$LAB/main"
  mkdir -p "$main/data" "$main/state" "$main/bin"
  printf '# Firstmate\n' > "$main/AGENTS.md"
  abs=$(cd "$main" && pwd -P)
  nav() {
    local h="$LAB/$1"
    mkdir -p "$h/data" "$h/state" "$h/bin"
    printf '# Firstmate\n' > "$h/AGENTS.md"
    printf 'schema=fm-secondmate-parent.v1\nroute=local\nparent_home=%s\n' "$abs" > "$h/.fm-secondmate-parent"
    printf '%s\n' "$1" > "$h/.fm-secondmate-home"
    printf '## In flight\n\n## Queued\n\n## Done\n' > "$h/data/backlog.md"
  }
  nav bridge
  nav studio
  printf -- '- bridge - bridge work (home: %s; scope: bridge things; projects: dotfiles, design; added 2026-11-01)\n- studio - studio work (home: %s; scope: studio things; projects: design; added 2026-11-01)\n' \
    "$(cd "$LAB/bridge" && pwd -P)" "$(cd "$LAB/studio" && pwd -P)" > "$main/data/secondmates.md"
  printf -- '- operator [direct-PR]\n- dotfiles\n' > "$main/data/projects.md"
  printf -- '- dotfiles\n- design\n' > "$LAB/bridge/data/projects.md"
  printf -- '- design [no-mistakes +yolo]\n' > "$LAB/studio/data/projects.md"
  printf '## In flight\n\n## Queued\n- [ ] main-q - a main item (repo: operator)\n\n## Done\n- [x] main-old - finished (repo: operator)\n' > "$main/data/backlog.md"
  local b="$LAB/bridge/data/backlog.md"
  ax "$b" add dot-a "Dot audit calls" --repo dotfiles --body "Report: data/dot-audit/report.md"
  ax "$b" add dot-b "Brew tap trust" --repo dotfiles
  ax "$b" add des-a "Design notes" --repo design
  ax "$b" add des-b "Design token split" --repo design
  ax "$b" add br-fly "In flight work" --repo dotfiles
  ax "$b" start br-fly
  ax "$b" add br-dep "Blocked work" --repo dotfiles
  ax "$b" block br-dep --by br-fly
  mkdir -p "$LAB/bridge/data/dot-audit" "$LAB/bridge/data/dot-a"
  printf 'audit findings\n' > "$LAB/bridge/data/dot-audit/report.md"
  printf 'notes\n' > "$LAB/bridge/data/dot-a/notes.md"
  (cd "$LAB/bridge" && FM_HOME="$LAB/bridge" FM_ROOT_OVERRIDE="$ROOT" "$HOLD" hold dot-a --reason "Keep (a) or drop (b) the audit calls" >/dev/null) \
    || fail "lab: could not hold dot-a"
  printf 'needs-decision [key=des-b]: which token split? a) two files b) one\n' >> "$main/state/bridge.status"
  printf 'schema=fm-pending-reply.v1\ncorr_id=aaaa\ntask_id=bridge\nphase=resolved\n' > "$(mkdir -p "$main/state/pending-replies" && printf '%s' "$main/state/pending-replies/aaaa")"
}

pn() {  # <args...>: run the tool against the current lab's main home
  FM_HOME="$LAB/main" "$PN" "$@"
}

tree_digest() {  # <dir>: every path and byte under <dir>
  (cd "$1" && find . -print | LC_ALL=C sort | while IFS= read -r f; do
    printf '%s\n' "$f"; [ -f "$f" ] && cat "$f"; done) | cksum
}

test_inventory_counts_and_writes_nothing() {
  local out before json
  lab inventory
  before=$(tree_digest "$LAB")
  out=$(pn inventory) || fail "inventory failed: $out"
  assert_contains "$out" "main               1          0       1     0          0     1  -" "main row"
  assert_contains "$out" "bridge             6          1       5     1          2     0  1 (0 unresolved)" "bridge row"
  assert_contains "$out" "studio             0          0       0     0          0     0  0 (0 unresolved)" "studio row"
  assert_contains "$out" "drift: none" "a consistent lab has no drift"
  out=$(pn inventory --repo dotfiles --match brew) || fail "filtered inventory failed"
  assert_contains "$out" "candidates (1):" "one candidate"
  assert_contains "$out" "bridge  dot-b  queued  repo=dotfiles  Brew tap trust" "the brew candidate"
  json=$(pn inventory --json --home bridge) || fail "json inventory failed"
  assert_equals "po-navigator-inventory.v1" "$(jq -r .schema <<<"$json")" "snapshot schema"
  assert_equals "1" "$(jq '.homes | length' <<<"$json")" "--home limits the homes"
  assert_equals "captain-hold-dot-a-1 des-b" "$(jq -r '[.homes[0].decisions[].key] | sort | join(" ")' <<<"$json")" "bridge decisions"
  assert_equals "true" "$(jq -r '.homes[0].identity.agrees' <<<"$json")" "bridge identity agrees"
  assert_equals "$before" "$(tree_digest "$LAB")" "inventory wrote nothing"
  pass "inventory counts every home, filters candidates, and writes nothing"
}

test_inventory_reports_drift() {
  local out
  lab drift
  ax "$LAB/studio/data/backlog.md" add st-held "held without a decision" --repo design
  ax "$LAB/studio/data/backlog.md" hold st-held --reason "waiting" --kind captain
  printf 'needs-decision [key=captain-hold-gone-1]: captain hold gone: old question\n' >> "$LAB/main/state/studio.status"
  printf 'design\n' > "$LAB/studio/.fm-secondmate-home"
  ax "$LAB/main/data/backlog.md" add dot-b "duplicate" --repo dotfiles
  out=$(pn inventory) || fail "inventory failed: $out"
  assert_contains "$out" "studio: st-held is held for a decision with none open on the channel" "held without decision"
  assert_contains "$out" "studio: open decision captain-hold-gone-1 but gone is not held in this home" "decision without held item"
  assert_contains "$out" "studio: marker says design" "identity drift"
  assert_contains "$out" "main,bridge: dot-b is open in main and bridge" "duplicate open item"
  pass "inventory reports drift as already present"
}

test_dry_run_writes_nothing() {
  local out before
  lab dry
  before=$(tree_digest "$LAB")
  out=$(pn move bridge main dot-a dot-b --dry-run) || fail "dry run failed: $out"
  assert_contains "$out" "move 2 item(s) from bridge to main" "plan headline"
  assert_contains "$out" "items: dot-a (held for a decision), dot-b (queued)" "plan items"
  assert_contains "$out" "decisions closing on bridge: captain-hold-dot-a-1" "plan closes"
  assert_contains "$out" "data/dot-a/ (" "plan folder dot-a"
  assert_contains "$out" "data/dot-audit/ (" "plan folder dot-audit"
  assert_contains "$out" "dry run: nothing was changed" "dry-run footer"
  assert_equals "$before" "$(tree_digest "$LAB")" "dry run wrote nothing"
  pass "move --dry-run prints the plan and writes nothing"
}

test_move_navigator_to_main() {
  local out main="$TMP_ROOT/to-main/main" journal
  lab to-main
  out=$(pn move bridge main dot-a dot-b) || fail "move failed: $out"
  assert_contains "$out" "moved 2 item(s) from bridge to main: bridge now has 3 queued, main has 3; open decisions bridge 1, main 1; 2 report folder(s) copied; nothing lost (verified)" "outcome line"
  assert_grep "- [ ] dot-a - Dot audit calls" "$main/data/backlog.md" "dot-a reached main"
  assert_no_grep "dot-a" "$LAB/bridge/data/backlog.md" "dot-a left bridge"
  assert_equals "yes captain" "$(tasks-axi show dot-a --file "$main/data/backlog.md" --backend markdown | awk '/^  held:/ {h=$2} /^  hold_kind:/ {k=$2} END {print h, k}')" "dot-a stays held in main"
  assert_grep "Moved from bridge to main on " "$main/data/backlog.md" "body note"
  assert_grep "copied report folders: data/dot-a/, data/dot-audit/." "$main/data/backlog.md" "dot-a note names its folders"
  assert_grep "no report folders copied." "$main/data/backlog.md" "dot-b note names no folder"
  assert_equals "$(cat "$LAB/bridge/data/dot-audit/report.md")" "$(cat "$main/data/dot-audit/report.md")" "report folder copied"
  assert_present "$LAB/bridge/data/dot-audit/report.md" "source report folder kept"
  assert_grep "resolved [key=captain-hold-dot-a-1]" "$main/state/bridge.status" "forwarded decision closed on bridge's channel"
  assert_present "$main/state/.bridge.home-appends" "the close is recorded as this home's own bookkeeping"
  journal=$(ls "$main/state/po-navigator/"*.journal)
  assert_grep "complete" "$journal" "journal completed"
  assert_grep "passed" "$journal" "verification recorded"
  out=$(pn move bridge main dot-a dot-b) || fail "rerun failed: $out"
  assert_contains "$out" "already in place" "rerun is idempotent"
  pass "a navigator-to-main move carries decisions and report folders and verifies"
}

test_move_raised_decision_to_navigator() {
  local out main="$TMP_ROOT/to-nav/main" reason
  lab to-nav
  out=$(pn move bridge studio des-a des-b) || fail "move failed: $out"
  assert_contains "$out" "open decisions bridge 1, studio 1" "decision moved with its item"
  assert_contains "$out" "note: studio has no live endpoint record" "unwoken receiver is reported"
  assert_grep "resolved [key=des-b]" "$main/state/bridge.status" "raised decision closed on bridge"
  assert_grep "moved to studio with its item by po-navigator" "$main/state/bridge.status" "the close names where it went"
  assert_grep "needs-decision [key=captain-hold-des-b-1]" "$main/state/studio.status" "hold published on studio's channel"
  assert_grep "which token split? a) two files b) one (raised by bridge as decision des-b; moved to studio on " "$main/state/studio.status" "exact question and origin"
  reason=$(tasks-axi show des-b --file "$LAB/studio/data/backlog.md" --backend markdown | sed -n 's/^  hold_kind: //p')
  assert_equals "captain" "$reason" "raised decision became a captain hold"
  pass "a navigator-raised decision becomes a captain hold in the receiving navigator"
}

test_move_main_to_navigator_and_wake() {
  local out main="$TMP_ROOT/from-main/main" sendlog="$TMP_ROOT/from-main.send"
  lab from-main
  ax "$main/data/backlog.md" add main-h "main held item" --repo design
  (cd "$main" && FM_HOME="$main" FM_ROOT_OVERRIDE="$ROOT" "$HOLD" hold main-h --reason "Choose x or y" >/dev/null) || fail "could not hold main-h"
  printf -- '- design\n' >> "$main/data/projects.md"
  printf 'kind=secondmate\nendpoint_task_id=studio\n' > "$main/state/studio.meta"
  cat > "$TMP_ROOT/send-ok" <<EOF
#!/usr/bin/env bash
printf '%s|%s\n' "\$1" "\$2" >> "$sendlog"
EOF
  chmod +x "$TMP_ROOT/send-ok"
  out=$(PO_NAVIGATOR_SEND="$TMP_ROOT/send-ok" pn move main studio main-h) || fail "move failed: $out"
  assert_contains "$out" "open decisions main 0, studio 1" "decision left main and opened in studio"
  assert_grep "needs-decision [key=captain-hold-main-h-1]" "$main/state/studio.status" "re-held item published on studio's channel"
  assert_grep "Choose x or y" "$main/state/studio.status" "reason preserved"
  assert_grep "studio|Work moved into your backlog from main: main-h." "$sendlog" "receiver told once"
  printf '#!/usr/bin/env bash\nexit 1\n' > "$TMP_ROOT/send-bad"
  chmod +x "$TMP_ROOT/send-bad"
  out=$(PO_NAVIGATOR_SEND="$TMP_ROOT/send-bad" pn move studio main main-h 2>&1) || fail "move back failed: $out"
  out=$(PO_NAVIGATOR_SEND="$TMP_ROOT/send-bad" pn move main studio main-h 2>&1) || fail "a failed note must not fail a verified move: $out"
  assert_contains "$out" "the move is verified, but telling studio failed" "failed note reported"
  pass "a main-to-navigator move publishes the held decision and tells a live receiver"
}

expect_refusal() {  # <label> <needle> <args...>
  local label=$1 needle=$2 out rc=0 before
  shift 2
  before=$(tree_digest "$LAB")
  out=$(pn "$@" 2>&1) || rc=$?
  expect_code 1 "$rc" "$label"
  assert_contains "$out" "$needle" "$label"
  assert_equals "$before" "$(tree_digest "$LAB")" "$label changed nothing"
}

test_refusals_change_nothing() {
  lab refuse
  expect_refusal "in flight" "br-fly is in flight in bridge" move bridge main br-fly
  expect_refusal "stranded dependency" "would be stranded" move bridge main br-dep
  expect_refusal "unregistered repo" "studio has no dotfiles project for dot-b" move bridge studio dot-b
  expect_refusal "missing item" "not in bridge's backlog: nope" move bridge main nope
  mkdir -p "$LAB/main/data/dot-audit"
  printf 'different\n' > "$LAB/main/data/dot-audit/report.md"
  expect_refusal "folder conflict" "data/dot-audit already exists in main with different contents" move bridge main dot-a
  rm -rf "$LAB/main/data/dot-audit"
  printf 'schema=fm-pending-reply.v1\ncorr_id=bbbb\ntask_id=bridge\nphase=awaiting_report\n' > "$LAB/main/state/pending-replies/bbbb"
  expect_refusal "unresolved request" "bridge has 1 unresolved past request" move bridge main dot-b
  rm -f "$LAB/main/state/pending-replies/bbbb"
  printf 'needs-decision [key=dot-a]: a second question\n' >> "$LAB/main/state/bridge.status"
  expect_refusal "hold plus decision" "dot-a is held for a decision and also has a separate open decision" move bridge main dot-a
  printf 'resolved [key=dot-a]: withdrawn\n' >> "$LAB/main/state/bridge.status"
  printf 'studio\n' > "$LAB/bridge/.fm-secondmate-home"
  expect_refusal "identity" "bridge's identity records disagree: marker says studio" move bridge main dot-b
  printf 'bridge\n' > "$LAB/bridge/.fm-secondmate-home"
  : > "$LAB/main/state/.afk"
  expect_refusal "away posture" "the away or quiet posture is on" move bridge main dot-b
  rm -f "$LAB/main/state/.afk"
  local out rc=0
  out=$(FM_HOME="$LAB/bridge" "$PN" inventory 2>&1) || rc=$?
  expect_code 1 "$rc" "navigator home"
  assert_contains "$out" "is a navigator home; run this from the main home" "navigator home refused"
  pass "every refused move changes nothing"
}

# A tasks-axi stand-in that delegates to the real binary, except that while
# $FAIL_UPDATE exists every `update` fails, and while $LOSE_ON_MV exists a
# successful real `mv` also drops the unmoved des-a from the source, a loss the
# verification must catch.
fake_tasks_axi() {  # <dir>
  mkdir -p "$1"
  cat > "$1/tasks-axi" <<EOF
#!/usr/bin/env bash
if [ "\$1" = update ] && [ -e "$TMP_ROOT/FAIL_UPDATE" ]; then echo "injected update failure" >&2; exit 1; fi
if [ "\$1" = mv ] && [ -e "$TMP_ROOT/LOSE_ON_MV" ]; then
  "$REAL_TASKS_AXI" "\$@" || exit \$?
  from=''; prev=''
  for a in "\$@"; do [ "\$prev" = --file ] && from=\$a; prev=\$a; done
  case "\$from" in *rehearse*) exit 0 ;; esac
  exec "$REAL_TASKS_AXI" rm des-a --file "\$from" --backend markdown >/dev/null
fi
exec "$REAL_TASKS_AXI" "\$@"
EOF
  chmod +x "$1/tasks-axi"
}

test_interrupted_move_resumes() {
  local out rc=0 journal
  lab resume
  fake_tasks_axi "$TMP_ROOT/fakebin"
  : > "$TMP_ROOT/FAIL_UPDATE"
  out=$(PATH="$TMP_ROOT/fakebin:$PATH" pn move bridge main dot-a dot-b 2>&1) || rc=$?
  expect_code 3 "$rc" "interrupted move"
  assert_contains "$out" "stopped partway" "interruption reported"
  assert_not_contains "$out" "nothing lost" "no success claimed"
  journal=$(ls "$LAB/main/state/po-navigator/"*.journal)
  assert_grep "items-moved" "$journal" "the move step is journaled"
  assert_no_grep "complete" "$journal" "not complete"
  rm -f "$TMP_ROOT/FAIL_UPDATE"
  out=$(PATH="$TMP_ROOT/fakebin:$PATH" pn move bridge main dot-a dot-b 2>&1) || fail "resume failed: $out"
  assert_contains "$out" "resuming move-bridge-main-" "resumed from the journal"
  assert_contains "$out" "nothing lost (verified)" "resumed move verifies"
  assert_equals "1" "$(grep -c 'resolved \[key=captain-hold-dot-a-1\]' "$LAB/main/state/bridge.status")" "decision closed exactly once"
  pass "an interrupted move keeps its journal and resumes"
}

test_counts_that_do_not_add_up_fail() {
  local out rc=0
  lab lossy
  fake_tasks_axi "$TMP_ROOT/fakebin"
  : > "$TMP_ROOT/LOSE_ON_MV"
  out=$(PATH="$TMP_ROOT/fakebin:$PATH" pn move bridge main dot-a dot-b 2>&1) || rc=$?
  rm -f "$TMP_ROOT/LOSE_ON_MV"
  expect_code 3 "$rc" "lossy move"
  assert_contains "$out" "the counts do not add up" "verification failure reported"
  assert_contains "$out" "bridge open items are not exactly the before set minus the moved items" "the loss is named"
  assert_not_contains "$out" "nothing lost" "no success claimed"
  assert_grep "failed" "$(ls "$LAB/main/state/po-navigator/"*.journal)" "verification failure journaled"
  pass "a move whose counts do not add up never reports success"
}

# ---------------------------------------------------------------------------
# rename
# ---------------------------------------------------------------------------

# A rename lab: the move lab with bridge's in-flight item finished, plus the
# main-home records a launched navigator carries - an endpoint record, its
# steering inbox, read positions, a presentation-cursor row, request records,
# a harness pin with a comment, an account pin, a charter folder whose brief
# and the home's charter name the channel paths, derived files, and prose
# naming it. bridge also owns a lattice repository.
rename_lab() {  # <name>
  local m
  lab "$1"
  m="$LAB/main"
  ax "$LAB/bridge/data/backlog.md" "done" br-fly
  printf -- '- lattice\n' >> "$LAB/bridge/data/projects.md"
  sed -i 's/projects: dotfiles, design;/projects: dotfiles, design, lattice;/' "$m/data/secondmates.md"
  printf 'resolved [key=old-q]: answered\n' >> "$m/state/bridge.status"
  printf 'kind=secondmate\nendpoint_task_id=bridge\nwindow=fm-bridge\nhome=%s\nworktree=%s\nharness=codex\nmodel=gpt-6.2-sol\neffort=high\ntasktmp=/tmp/fm-bridge\n' \
    "$(cd "$LAB/bridge" && pwd -P)" "$(cd "$LAB/bridge" && pwd -P)" > "$m/state/bridge.meta"
  mkdir -p "$m/state/bridge.inbox/handled" "$m/state/bridge.git-hooks" "$m/data/bridge" "$m/config/secondmate-accounts/bridge"
  printf 'old steer\n' > "$m/state/bridge.inbox/handled/001.msg"
  printf 'hook\n' > "$m/state/bridge.git-hooks/pre-push"
  chmod a-w "$m/state/bridge.git-hooks"
  printf '{"hooks":"bridge"}\n' > "$m/state/bridge.claude-settings.json"
  printf 'version=9:secondmate\noffset=12\nident=strong:1:2:3\n' > "$m/state/.bridge.open-decisions-cursor"
  printf 'v2\tseen\n' > "$m/state/.seen-bridge_status"
  printf 'v2\tsurfaced\n' > "$m/state/.hb-surfaced-bridge"
  printf '1\tattempt\n' > "$m/state/.secondmate-relaunch-bridge"
  printf 'v1\nident=x\n' > "$m/state/.bridge.home-appends"
  printf 'fm-branch-outcome-index-v1\t1\t0\tx\n' > "$m/state/.bridge.branch-outcome-index"
  printf 'bridge\tstrong:1:2:3\t40\t12\nstudio\tstrong:4:5:6\t0\t0\n' > "$m/state/.status-presentation-cursor"
  printf 'schema=fm-pending-reply.v1\ncorr_id=aaaa\ntask_id=bridge\nparent_status=%s/state/bridge.status\nphase=resolved\n' \
    "$(cd "$m" && pwd -P)" > "$m/state/pending-replies/aaaa"
  printf 'schema=fm-pending-reply.v1\ncorr_id=cccc\ntask_id=studio\nparent_status=%s/state/studio.status\nphase=resolved\n' \
    "$(cd "$m" && pwd -P)" > "$m/state/pending-replies/cccc"
  printf '# Bridge trial on Codex; remove this line to revert\nmate bridge: codex gpt-6.2-sol high\nmate studio: claude\n' > "$m/config/secondmate-harness"
  printf 'acct\n' > "$m/config/secondmate-accounts/bridge/claude-account"
  charter_text "$(cd "$m" && pwd -P)" > "$m/data/bridge/brief.md"
  charter_text "$(cd "$m" && pwd -P)" > "$m/data/bridge/launch-brief.md"
  printf '# Captain\n- Bridge items go to the bridge navigator first.\n' > "$m/data/captain.md"
  { printf '# Charter\nYou are the bridge navigator.\n'; charter_text "$(cd "$m" && pwd -P)"; } > "$LAB/bridge/data/charter.md"
}

# Charter lines naming bridge's parent channel by absolute main-home path, the
# way bin/fm-brief.sh scaffolds them, beside lookalikes that must not change.
charter_text() {  # <main-abs>
  printf "Append to '%s/state/bridge.status' and read '%s/state/bridge.inbox'/NNN.msg.\n" "$1" "$1"
  printf "Acknowledge: mv '%s/state/bridge.inbox'/NNN.msg '%s/state/bridge.inbox'/handled/\n" "$1" "$1"
  printf 'Not the channel: %s/state/bridgework.status, state/bridge.status, /elsewhere%s/state/bridge.status.\n' "$1" "$1"
}

# The charter text as a rename to <new> must leave it.
charter_text_as() {  # <main-abs> <new>
  charter_text "$1" | sed "s#'$1/state/bridge\.#'$1/state/$2.#g"
}

# A lifecycle stand-in logging each call; "$TMP_ROOT/<lab>.restart-fails"
# makes restart fail, and "$TMP_ROOT/<lab>.on-stop" runs inside stop.
fake_lifecycle() {  # <lab-name> -> path of the hook
  local hook="$TMP_ROOT/$1.lifecycle"
  cat > "$hook" <<EOF
#!/usr/bin/env bash
printf '%s %s\n' "\$1" "\$2" >> "$TMP_ROOT/$1.lifecycle.log"
if [ "\$1" = stop ] && [ -f "$TMP_ROOT/$1.on-stop" ]; then bash "$TMP_ROOT/$1.on-stop" || exit 1; fi
if [ "\$1" = restart ] && [ -e "$TMP_ROOT/$1.restart-fails" ]; then echo "injected restart failure" >&2; exit 1; fi
echo "restarted in its recorded endpoint"
EOF
  chmod +x "$hook"
  printf '%s\n' "$hook"
}

fake_send() {  # <lab-name> -> path of the hook
  local hook="$TMP_ROOT/$1.send"
  # shellcheck disable=SC2016 # the hook expands its own arguments
  printf '#!/usr/bin/env bash\nprintf "%%s|%%s\\n" "$1" "$2" >> "%s"\n' "$TMP_ROOT/$1.send.log" > "$hook"
  chmod +x "$hook"
  printf '%s\n' "$hook"
}

pnr() {  # <lab-name> <args...>: run the tool with the lab's lifecycle and send stand-ins
  local name=$1
  shift
  PO_NAVIGATOR_LIFECYCLE="$TMP_ROOT/$name.lifecycle" PO_NAVIGATOR_SEND="$TMP_ROOT/$name.send" pn "$@"
}

test_rename_dry_run_writes_nothing() {
  local out before
  rename_lab rdry
  fake_lifecycle rdry >/dev/null; fake_send rdry >/dev/null
  before=$(tree_digest "$LAB")
  out=$(pnr rdry rename bridge lattice --dry-run 2>&1) || fail "rename dry run failed: $out"
  assert_contains "$out" "rename navigator bridge to lattice" "plan headline"
  assert_contains "$out" "open items 5 (held 1), open decisions 2, past requests 1 - all carry over" "plan counts"
  assert_contains "$out" "on codex gpt-6.2-sol high; its pinned setting moves with it: codex gpt-6.2-sol high" "plan names the pinned setting"
  assert_contains "$out" "warning: lattice matches the lattice repository bridge works on" "owned repository warns"
  assert_contains "$out" "channel paths rewritten to lattice" "plan lists the channel paths"
  assert_contains "$out" "$LAB/bridge/data/charter.md line 3: $(cd "$LAB/main" && pwd -P)/state/bridge.status" "plan names the charter's status path"
  assert_contains "$out" "data/bridge/launch-brief.md line 2: $(cd "$LAB/main" && pwd -P)/state/bridge.inbox" "plan names the launch brief's inbox path"
  assert_contains "$out" "dry run: nothing was changed" "dry-run footer"
  assert_equals "$before" "$(tree_digest "$LAB")" "rename dry run wrote nothing"
  [ ! -e "$TMP_ROOT/rdry.lifecycle.log" ] || fail "a dry run must not stop or restart anything"
  pass "rename --dry-run prints the plan, warns on an owned repository name, and writes nothing"
}

test_rename_carries_every_record() {
  local out m main_abs status_ident_before sha_before fold_before new_status
  rename_lab rfull
  m="$LAB/main"; main_abs=$(cd "$m" && pwd -P)
  fake_lifecycle rfull >/dev/null; fake_send rfull >/dev/null
  sha_before=$(sha256sum "$m/state/bridge.status" | cut -d' ' -f1)
  status_ident_before=$(stat -c '%d:%i' "$m/state/bridge.status")
  fold_before=$(bash -c '. "$1/bin/fm-classify-lib.sh"; status_open_decisions "$2" secondmate' _ "$ROOT" "$m/state/bridge.status")
  out=$(pnr rfull rename bridge lattice 2>&1) || fail "rename failed: $out"
  new_status="$m/state/lattice.status"
  assert_contains "$out" "lattice (was bridge): 5 open items, 1 held, 2 open decisions, 1 past requests carried; restarted in its recorded endpoint; nothing lost (verified)" "outcome line"
  assert_grep "channel-paths" "$(ls "$m/state/po-navigator/"rename-*.journal)" "channel-path rewrite journaled"
  assert_equals "$sha_before" "$(sha256sum "$new_status" | cut -d' ' -f1)" "status log byte-identical"
  assert_equals "$status_ident_before" "$(stat -c '%d:%i' "$new_status")" "status log moved as the same file"
  assert_equals "$fold_before" "$(bash -c '. "$1/bin/fm-classify-lib.sh"; status_open_decisions "$2" secondmate' _ "$ROOT" "$new_status")" "decision fold for lattice equals bridge's"
  assert_equals "stop bridge
restart lattice" "$(cat "$TMP_ROOT/rfull.lifecycle.log")" "stopped once under the old name and restarted once under the new"
  assert_grep "task_id=lattice" "$m/state/pending-replies/aaaa" "request record re-keyed"
  assert_grep "parent_status=$main_abs/state/lattice.status" "$m/state/pending-replies/aaaa" "request channel path re-keyed"
  assert_grep "task_id=studio" "$m/state/pending-replies/cccc" "another navigator's request untouched"
  assert_grep "endpoint_task_id=lattice" "$m/state/lattice.meta" "endpoint record re-keyed"
  assert_grep "tasktmp=/tmp/fm-lattice" "$m/state/lattice.meta" "task temp re-keyed"
  assert_grep "harness=codex" "$m/state/lattice.meta" "endpoint record keeps its harness"
  assert_equals "# Bridge trial on Codex; remove this line to revert
mate lattice: codex gpt-6.2-sol high
mate studio: claude" "$(cat "$m/config/secondmate-harness")" "harness pin re-keyed with its comment and other pins kept"
  assert_present "$m/config/secondmate-accounts/lattice/claude-account" "account pin moved"
  assert_present "$m/state/lattice.inbox/handled/001.msg" "steering inbox moved"
  assert_equals "version=9:secondmate
offset=12
ident=strong:1:2:3" "$(cat "$m/state/.lattice.open-decisions-cursor")" "decision read position carried"
  assert_present "$m/state/.seen-lattice_status" "watcher seen marker moved"
  assert_present "$m/state/.hb-surfaced-lattice" "heartbeat marker moved"
  assert_present "$m/state/.secondmate-relaunch-lattice" "relaunch ledger moved"
  assert_present "$m/state/.lattice.home-appends" "home-owned append ledger moved"
  assert_equals "lattice	strong:1:2:3	40	12
studio	strong:4:5:6	0	0" "$(cat "$m/state/.status-presentation-cursor")" "presentation-cursor row re-keyed"
  assert_present "$m/data/lattice/brief.md" "charter folder moved"
  assert_equals "$(charter_text_as "$main_abs" lattice)" "$(cat "$m/data/lattice/brief.md")" "main brief channel paths name lattice, lookalikes kept"
  assert_equals "$(charter_text_as "$main_abs" lattice)" "$(cat "$m/data/lattice/launch-brief.md")" "launch brief channel paths name lattice"
  assert_equals "$(printf '# Charter\nYou are the bridge navigator.\n'; charter_text_as "$main_abs" lattice)" "$(cat "$LAB/bridge/data/charter.md")" "charter channel paths name lattice, bare words kept"
  assert_absent "$m/state/bridge.claude-settings.json" "derived settings dropped"
  assert_absent "$m/state/bridge.git-hooks" "derived git hooks dropped"
  assert_absent "$m/state/lattice.git-hooks" "derived git hooks not carried"
  assert_absent "$m/state/.bridge.branch-outcome-index" "outcome index dropped"
  assert_grep "- lattice - bridge work (home: " "$m/data/secondmates.md" "route id changed, summary kept"
  assert_no_grep "- bridge - " "$m/data/secondmates.md" "old route gone"
  assert_equals "lattice" "$(cat "$LAB/bridge/.fm-secondmate-home")" "home marker changed"
  assert_equals "1" "$(grep -cxE -- '- bridge -> lattice \(renamed [0-9]{4}-[0-9]{2}-[0-9]{2}\)' "$m/data/navigator-aliases.md")" "alias row recorded"
  assert_equals "" "$(cd "$m" && find state data config -name '*bridge*' ! -path 'state/po-navigator/*' ! -name 'navigator-aliases.md' -print)" "nothing in main is still named bridge"
  assert_equals "1" "$(grep -c '^lattice|You were renamed from bridge to lattice on ' "$TMP_ROOT/rfull.send.log")" "told once that it was renamed"
  assert_contains "$out" "prose that still says bridge" "prose listing"
  assert_contains "$out" "data/captain.md:2:- Bridge items go to the bridge navigator first." "main prose listed with its line"
  assert_contains "$out" "data/charter.md:2:You are the bridge navigator." "charter prose listed"
  assert_grep "Bridge items go to the bridge navigator first." "$m/data/captain.md" "prose is never rewritten"
  assert_grep "passed" "$(ls "$m/state/po-navigator/"rename-*.journal)" "verification journaled"
  out=$(pn inventory) || fail "inventory after rename failed: $out"
  assert_contains "$out" "lattice            5" "inventory shows the new name"
  assert_contains "$out" "drift: none" "the renamed task force has no identity drift"
  out=$(pnr rfull rename bridge lattice 2>&1) || fail "rerun failed: $out"
  assert_contains "$out" "already renamed: bridge is now lattice" "rerun is idempotent"
  assert_equals "2" "$(wc -l < "$TMP_ROOT/rfull.lifecycle.log" | tr -d ' ')" "a rerun stops and restarts nothing"
  pass "a rename carries every record, keeps the status log and decisions, re-keys requests and pins, and restarts once"
}

test_rename_without_endpoint() {
  local out
  rename_lab rnoep
  rm -f "$LAB/main/state/bridge.meta"
  fake_lifecycle rnoep >/dev/null; fake_send rnoep >/dev/null
  out=$(pnr rnoep rename bridge venture 2>&1) || fail "rename failed: $out"
  assert_contains "$out" "not restarted (no recorded endpoint); nothing lost (verified)" "no endpoint, no restart"
  [ ! -e "$TMP_ROOT/rnoep.lifecycle.log" ] || fail "a navigator with no endpoint record must not be stopped or restarted"
  [ ! -e "$TMP_ROOT/rnoep.send.log" ] || fail "a navigator with no endpoint record is not messaged"
  assert_equals "venture" "$(cat "$LAB/bridge/.fm-secondmate-home")" "renamed"
  pass "a navigator with no endpoint record is renamed without a stop or restart"
}

expect_rename_refusal() {  # <label> <needle> <args...>
  local label=$1 needle=$2 out rc=0 before
  shift 2
  before=$(tree_digest "$LAB")
  out=$(pnr rrefuse "$@" 2>&1) || rc=$?
  expect_code 1 "$rc" "$label"
  assert_contains "$out" "$needle" "$label"
  assert_equals "$before" "$(tree_digest "$LAB")" "$label changed nothing"
}

test_rename_refusals_change_nothing() {
  local m
  rename_lab rrefuse
  m="$LAB/main"
  fake_lifecycle rrefuse >/dev/null; fake_send rrefuse >/dev/null
  expect_rename_refusal "two words" "Big-Bridge is not one lowercase word" rename bridge Big-Bridge
  expect_rename_refusal "hyphen" "new-name is not one lowercase word" rename bridge new-name
  expect_rename_refusal "reserved" "main is a reserved word" rename bridge main
  expect_rename_refusal "taken route" "studio is already a navigator route" rename bridge studio
  ax "$m/data/backlog.md" add mainq "a main item" --repo operator
  expect_rename_refusal "main item" "mainq is a work item id in the main home" rename bridge mainq
  expect_rename_refusal "other home's repository" "operator is a repository registered in main" rename bridge operator
  printf -- '- canvas\n' >> "$LAB/studio/data/projects.md"
  expect_rename_refusal "studio's repository" "canvas is a repository registered in studio" rename bridge canvas
  mkdir -p "$m/data/venture"
  expect_rename_refusal "taken in main" "venture is taken in the main home: data/venture" rename bridge venture
  rmdir "$m/data/venture"
  printf '# Navigator aliases\n\n- harbour -> venture (renamed 2026-11-01)\n' > "$m/data/navigator-aliases.md"
  expect_rename_refusal "recorded alias" "venture is already recorded in data/navigator-aliases.md" rename bridge venture
  rm -f "$m/data/navigator-aliases.md"
  printf 'steer\n' > "$m/state/bridge.inbox/002.msg"
  expect_rename_refusal "unread message" "bridge has 1 unread message(s) in its steering inbox" rename bridge venture
  rm -f "$m/state/bridge.inbox/002.msg"
  printf 'schema=fm-pending-reply.v1\ncorr_id=bbbb\ntask_id=bridge\nphase=awaiting_report\n' > "$m/state/pending-replies/bbbb"
  expect_rename_refusal "unanswered request" "bridge has 1 unanswered request(s)" rename bridge venture
  rm -f "$m/state/pending-replies/bbbb"
  printf 'kind=ship\n' > "$LAB/bridge/state/child.meta"
  expect_rename_refusal "worker in flight" "bridge has 1 worker record(s) in flight in its home" rename bridge venture
  rm -f "$LAB/bridge/state/child.meta"
  printf '1\t1\tsignal\tbridge\tpayload\n' > "$m/state/.wake-queue"
  expect_rename_refusal "queued notification" "notifications about bridge are still queued" rename bridge venture
  rm -f "$m/state/.wake-queue"
  printf 'v1\ntask=bridge\nphase=launching\n' > "$m/state/bridge.control-relaunch"
  expect_rename_refusal "unsettled relaunch" "the last relaunch of bridge did not settle" rename bridge venture
  rm -f "$m/state/bridge.control-relaunch"
  printf 'studio\n' > "$LAB/bridge/.fm-secondmate-home"
  expect_rename_refusal "identity" "bridge's identity records disagree: marker says studio" rename bridge venture
  printf 'bridge\n' > "$LAB/bridge/.fm-secondmate-home"
  expect_rename_refusal "not a route" "nope is not a navigator route" rename nope venture
  : > "$m/state/.afk"
  expect_rename_refusal "away posture" "the away or quiet posture is on" rename bridge venture
  rm -f "$m/state/.afk"
  ax "$LAB/bridge/data/backlog.md" start dot-b
  expect_rename_refusal "in flight" "bridge has 1 item(s) in flight in its backlog" rename bridge venture
  [ ! -e "$TMP_ROOT/rrefuse.lifecycle.log" ] || fail "a refused rename must not stop or restart anything"
  pass "every refused rename changes nothing and names its reason"
}

test_rename_interrupted_resumes() {
  local out rc=0 journal m
  rename_lab rresume
  m="$LAB/main"
  fake_lifecycle rresume >/dev/null; fake_send rresume >/dev/null
  # The stop leaves a record under each name, so the carry stops partway.
  printf 'printf "x\\n" > "%s/state/bridge.busy-gen"; printf "y\\n" > "%s/state/lattice.busy-gen"\n' "$m" "$m" > "$TMP_ROOT/rresume.on-stop"
  out=$(pnr rresume rename bridge lattice 2>&1) || rc=$?
  expect_code 3 "$rc" "interrupted rename"
  assert_contains "$out" "both state/bridge.busy-gen and state/lattice.busy-gen exist" "the conflict is named"
  assert_contains "$out" "stopped partway" "interruption reported"
  assert_not_contains "$out" "nothing lost" "no success claimed"
  journal=$(ls "$m/state/po-navigator/"rename-*.journal)
  assert_grep "stopped" "$journal" "the stop is journaled"
  assert_no_grep "complete" "$journal" "not complete"
  rm -f "$m/state/lattice.busy-gen" "$TMP_ROOT/rresume.on-stop"
  : > "$TMP_ROOT/rresume.restart-fails"
  rc=0
  out=$(pnr rresume rename bridge lattice 2>&1) || rc=$?
  expect_code 3 "$rc" "a failed restart"
  assert_contains "$out" "resuming rename-bridge-lattice-" "resumed from the journal"
  assert_contains "$out" "restarting lattice failed: injected restart failure" "the restart failure is named"
  assert_not_contains "$out" "nothing lost" "no success claimed before the restart"
  assert_grep "verify	passed" "$journal" "records verified before the restart"
  rm -f "$TMP_ROOT/rresume.restart-fails"
  out=$(pnr rresume rename bridge lattice 2>&1) || fail "second resume failed: $out"
  assert_contains "$out" "nothing lost (verified)" "resumed rename verifies"
  assert_equals "1" "$(grep -c '^stop ' "$TMP_ROOT/rresume.lifecycle.log")" "stopped exactly once"
  assert_equals "1" "$(grep -c '^lattice|' "$TMP_ROOT/rresume.send.log")" "told exactly once"
  assert_equals "1" "$(grep -c '^- bridge -> lattice ' "$m/data/navigator-aliases.md")" "one alias row"
  assert_grep "task_id=lattice" "$m/state/pending-replies/aaaa" "request re-keyed after resume"
  assert_equals "$(charter_text_as "$(cd "$m" && pwd -P)" lattice)" "$(cat "$m/data/lattice/brief.md")" "channel paths rewritten after resume"
  pass "an interrupted rename keeps its journal and resumes where it stopped"
}

test_rename_spaced_pin() {
  local out m resolved
  rename_lab rpin
  m="$LAB/main"
  fake_lifecycle rpin >/dev/null; fake_send rpin >/dev/null
  printf 'mate bridge : codex gpt-6.2-sol high\nmate studio: claude\n' > "$m/config/secondmate-harness"
  resolved=$(FM_HOME="$m" "$ROOT/bin/fm-harness.sh" secondmate bridge) || fail "fm-harness could not read the pin"
  out=$(pnr rpin rename bridge lattice 2>&1) || fail "rename failed: $out"
  assert_contains "$out" "its pinned setting moves with it: codex gpt-6.2-sol high" "the spaced pin is planned"
  assert_contains "$out" "nothing lost (verified)" "rename verifies"
  assert_equals "$resolved" "$(FM_HOME="$m" "$ROOT/bin/fm-harness.sh" secondmate lattice)" "fm-harness resolves the same pin for lattice"
  assert_no_grep "mate bridge" "$m/config/secondmate-harness" "no pin left under the old name"
  pass "a pin written with a space before its colon moves with the rename"
}

test_rename_channel_path_left_fails_then_resumes() {
  local out rc=0 m main_abs
  rename_lab rchan
  m="$LAB/main"; main_abs=$(cd "$m" && pwd -P)
  fake_lifecycle rchan >/dev/null; fake_send rchan >/dev/null
  # A symlinked charter is never rewritten in place, so its paths are left.
  mv "$LAB/bridge/data/charter.md" "$LAB/bridge/data/charter.real.md"
  ln -s charter.real.md "$LAB/bridge/data/charter.md"
  out=$(pnr rchan rename bridge lattice 2>&1) || rc=$?
  expect_code 3 "$rc" "a channel path left behind"
  assert_contains "$out" "still named bridge: $LAB/bridge/data/charter.md line 3: $main_abs/state/bridge.status" "the left path is named"
  assert_not_contains "$out" "nothing lost" "no success claimed"
  assert_no_grep "restart" "$TMP_ROOT/rchan.lifecycle.log" "nothing restarted"
  assert_equals "$(charter_text_as "$main_abs" lattice)" "$(cat "$m/data/lattice/brief.md")" "the brief was still rewritten"
  rm "$LAB/bridge/data/charter.md"
  charter_text_as "$main_abs" lattice > "$LAB/bridge/data/charter.md"
  out=$(pnr rchan rename bridge lattice 2>&1) || fail "resume after the hand fix failed: $out"
  assert_contains "$out" "nothing lost (verified)" "resume verifies"
  pass "a channel path the rename could not rewrite fails verification, and a resume after the hand fix verifies"
}

test_rename_shared_repository_warns() {
  local out m
  rename_lab rshared
  m="$LAB/main"
  fake_lifecycle rshared >/dev/null; fake_send rshared >/dev/null
  printf -- '- lattice\n' >> "$m/data/projects.md"
  printf -- '- lattice\n' >> "$LAB/studio/data/projects.md"
  sed -i 's/projects: design;/projects: design, lattice;/' "$m/data/secondmates.md"
  out=$(pnr rshared rename bridge lattice 2>&1) || fail "rename onto a shared repository name failed: $out"
  assert_contains "$out" "warning: lattice matches the lattice repository bridge works on; allowed (ADR-0042), but prose will mix the navigator and the repository (main, studio also hold a copy)" "warns, naming the other copies"
  assert_not_contains "$out" "is a repository registered in" "no refusal"
  assert_contains "$out" "nothing lost (verified)" "the rename proceeds and verifies"
  assert_equals "lattice" "$(cat "$LAB/bridge/.fm-secondmate-home")" "renamed"
  pass "a repository the navigator works on warns and proceeds even when main and another navigator hold copies"
}

test_unfinished_rename_guards_its_names() {
  local out rc=0 m before
  rename_lab rguard
  m="$LAB/main"
  fake_lifecycle rguard >/dev/null; fake_send rguard >/dev/null
  printf 'printf "x\\n" > "%s/state/bridge.busy-gen"; printf "y\\n" > "%s/state/lattice.busy-gen"\n' "$m" "$m" > "$TMP_ROOT/rguard.on-stop"
  out=$(pnr rguard rename bridge lattice 2>&1) || rc=$?
  expect_code 3 "$rc" "interrupted rename"
  rm -f "$m/state/lattice.busy-gen" "$TMP_ROOT/rguard.on-stop"
  for args in "rename bridge venture" "rename studio lattice" "move bridge studio dot-b" "move studio bridge des-a"; do
    rc=0; before=$(tree_digest "$LAB")
    # shellcheck disable=SC2086
    out=$(pnr rguard $args 2>&1) || rc=$?
    expect_code 1 "$rc" "$args"
    assert_contains "$out" "is named by the unfinished rename rename-bridge-lattice-" "$args names the unfinished rename"
    assert_contains "$out" "resume it first with: bin/po-navigator.sh rename bridge lattice" "$args says how to resume"
    assert_equals "$before" "$(tree_digest "$LAB")" "$args changed nothing"
  done
  out=$(pnr rguard rename bridge lattice 2>&1) || fail "resume failed: $out"
  assert_contains "$out" "resuming rename-bridge-lattice-" "the same rename still resumes"
  assert_contains "$out" "nothing lost (verified)" "resumed rename verifies"
  out=$(pnr rguard rename lattice venture --dry-run 2>&1) || fail "dry run after completion failed: $out"
  assert_not_contains "$out" "unfinished rename" "a completed rename no longer guards its names"
  pass "an unfinished rename refuses other renames and moves of its names until it is resumed"
}

# A tasks-axi stand-in that hides dot-b from any listing of a backlog whose
# home's marker says lattice: after the rename the counts no longer add up.
hiding_tasks_axi() {  # <dir>
  mkdir -p "$1"
  cat > "$1/tasks-axi" <<EOF
#!/usr/bin/env bash
from=''; prev=''
for a in "\$@"; do [ "\$prev" = --file ] && from=\$a; prev=\$a; done
if [ "\$1" = list ] && [ -n "\$from" ] && [ "\$(cat "\${from%/data/backlog.md}/.fm-secondmate-home" 2>/dev/null)" = lattice ]; then
  "$REAL_TASKS_AXI" "\$@" | grep -v ' dot-b,'
  exit 0
fi
exec "$REAL_TASKS_AXI" "\$@"
EOF
  chmod +x "$1/tasks-axi"
}

test_rename_counts_that_do_not_add_up_fail() {
  local out rc=0
  rename_lab rlossy
  fake_lifecycle rlossy >/dev/null; fake_send rlossy >/dev/null
  hiding_tasks_axi "$TMP_ROOT/hidebin"
  out=$(PATH="$TMP_ROOT/hidebin:$PATH" pnr rlossy rename bridge lattice 2>&1) || rc=$?
  expect_code 3 "$rc" "lossy rename"
  assert_contains "$out" "the counts do not add up, so lattice was not restarted" "verification failure reported"
  assert_contains "$out" "lattice's open, held, or Done items differ from bridge's" "the loss is named"
  assert_not_contains "$out" "nothing lost" "no success claimed"
  assert_no_grep "restart" "$TMP_ROOT/rlossy.lifecycle.log" "nothing restarted after a failed verification"
  assert_grep "failed" "$(ls "$LAB/main/state/po-navigator/"rename-*.journal)" "verification failure journaled"
  pass "a rename whose counts do not add up exits 3 without claiming success"
}

fm_test_run \
  test_inventory_counts_and_writes_nothing \
  test_inventory_reports_drift \
  test_dry_run_writes_nothing \
  test_move_navigator_to_main \
  test_move_raised_decision_to_navigator \
  test_move_main_to_navigator_and_wake \
  test_refusals_change_nothing \
  test_interrupted_move_resumes \
  test_counts_that_do_not_add_up_fail \
  test_rename_dry_run_writes_nothing \
  test_rename_carries_every_record \
  test_rename_without_endpoint \
  test_rename_refusals_change_nothing \
  test_rename_interrupted_resumes \
  test_rename_spaced_pin \
  test_rename_channel_path_left_fails_then_resumes \
  test_rename_shared_repository_warns \
  test_unfinished_rename_guards_its_names \
  test_rename_counts_that_do_not_add_up_fail
