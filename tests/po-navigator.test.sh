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

fm_test_run \
  test_inventory_counts_and_writes_nothing \
  test_inventory_reports_drift \
  test_dry_run_writes_nothing \
  test_move_navigator_to_main \
  test_move_raised_decision_to_navigator \
  test_move_main_to_navigator_and_wake \
  test_refusals_change_nothing \
  test_interrupted_move_resumes \
  test_counts_that_do_not_add_up_fail
