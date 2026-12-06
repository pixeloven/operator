#!/usr/bin/env bash
# tests/po-theme-labels.test.sh - behavior tests for the ADR-0020 workspace
# label and display-string hooks (bin/po-theme-lib.sh), `bin/po-theme.sh
# refresh`, `label`, `relabel`, and `registry`, and the A11
# architectural-invariance gate.
#
# Coverage:
#   - nautical: every label, accept-set, and herdr and Paseo matcher answers
#     exactly what upstream's own adapters answer at the pin, and nothing is
#     written to the home
#   - operator: the primary labels `spotter` and `spotter-afk-daemon`, and a
#     secondmate home inheriting the block labels itself `navigator-<id>`
#   - provisioning: a new navigator home receives the primary's block through
#     the spawn-time inheritance propagation and creates its workspace as
#     `navigator-<id>`, also from an older apply's block lacking newer keys
#     (verify then names them); an unthemed primary provisions `2ndmate-<id>`
#   - accept-set: an operator home adopts a live `2ndmate-gfm` workspace without
#     creating one, resolves a live `2ndmate-gfm` or `firstmate` workspace as
#     the projection parent of a worker spawned with no launcher pane, and
#     keeps a legacy `firstmate/` child grouped under a relabeled `spotter`
#     parent
#   - switching themes and back never mints a duplicate home workspace
#   - relabel renames only this home's recorded workspaces in a named
#     non-default Herdr lab session and retires unused history (real Herdr;
#     capability-skipped when herdr or jq is absent), never renames an
#     unrecorded `firstmate` workspace, renames a primary home's second mate
#     record to that second mate's own label (skipping a label foreign to that
#     second mate, or one its own home or its home's own checkout does not
#     resolve yet, or whose home is
#     remote or unreadable; a record without home= falls back to the registry;
#     planning only under --dry-run), and keeps a history label a Paseo
#     workspace or another recorded herdr session still uses, or any it
#     cannot list (fake clients)
#   - relabel --hc renames only this home's Herdr app spaces that carry the
#     app's automatic name or one of the label's words, a second mate record's
#     under its own label, keeps a name a person chose, plans only under
#     --dry-run, and skips a closed window (fake hc and herdr-app)
#   - the validator refuses bad labels
#   - display strings: nautical gives upstream's herdr group state
#     `needs-captain` and wedge-alarm title, operator gives `needs-operator` and
#     `operator: away-mode escalations WEDGED` (plan output, and the real
#     osascript and herdr argv against recording fakes, the macOS title as argv
#     item 2), an S1-era values cache is rebuilt, absent keys derive from the
#     role words (the digest call section from the address word), and the
#     validator refuses bad strings, including digest section names
#   - supervision notes and Calm text (stage S3), through the Calm mod's values
#     reader over a cache `refresh` wrote: nautical gives upstream's glyphs and
#     menu descriptions, operator its own glyphs and product-word descriptions,
#     a note stored with upstream's glyph renders with the theme's, an
#     inheriting secondmate follows its block, and a cache left by another
#     selection or format reads as nautical; the validator refuses a glyph off
#     the allow-list, shared or swapped note glyphs, and an over-long menu
#     description
#   - a cache in the current format that lacks a key the bundled schema
#     derives is rebuilt by the bash consumer and read as nautical by the Calm
#     and Pi reader
#   - the registry check refuses an unregistered changed line, and anchors fail
#     when a registered hook line is lost
#   - A11: routing names, hometags, session names, and the worker role contract
#     without its vocabulary line are byte-identical under every bundled theme
#
# `bash tests/po-theme-labels.test.sh a11` runs only the A11 case (gate A11).
set -u

# shellcheck source=tests/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

PT="$ROOT/bin/po-theme.sh"
PIN=$(tr -d '[:space:]' < "$ROOT/docs/pixeloven/upstream-pin" 2>/dev/null || true)
TMP_ROOT=$(fm_test_tmproot po-theme-labels-tests)
FM_TEST_CLEANUP_DIRS+=("$TMP_ROOT")
HERDR_LAB_HELPER="$ROOT/bin/fm-herdr-lab.sh"
HERDR_LAB_SESSION=''
labels_cleanup() {
  if [ -n "$HERDR_LAB_SESSION" ]; then
    "$HERDR_LAB_HELPER" teardown "$HERDR_LAB_SESSION" >/dev/null 2>&1 \
      || printf 'not ok - herdr lab teardown failed for %s\n' "$HERDR_LAB_SESSION" >&2
    HERDR_LAB_SESSION=''
  fi
  fm_test_cleanup
}
trap labels_cleanup EXIT
fm_git_identity fmtest fmtest@example.invalid
unset HERDR_ENV HERDR_PANE_ID HERDR_TAB_ID HERDR_WORKSPACE_ID HERDR_SOCKET_PATH HERDR_SESSION

new_home() {  # <name> [<theme>]: a primary home, optionally selecting <theme>
  local home="$TMP_ROOT/$1"
  mkdir -p "$home/config" "$home/data" "$home/state"
  [ -z "${2:-}" ] || printf '%s\n' "$2" > "$home/config/po-theme"
  printf '%s\n' "$home"
}

# new_mate <name> <id> [<theme>]: a secondmate home inheriting <theme>'s block,
# whose own checkout is this tree's code as a local secondmate home's is.
new_mate() {
  local home="$TMP_ROOT/$1"
  mkdir -p "$home/config" "$home/data" "$home/state"
  ln -s "$ROOT/bin" "$home/bin"
  ln -s "$ROOT/.agents" "$home/.agents"
  printf '%s\n' "$2" > "$home/.fm-secondmate-home"
  [ -z "${3:-}" ] || "$PT" persona "$3" > "$home/data/captain-shared.md"
  printf '%s\n' "$home"
}

lib() {  # <home> <shell>: run <shell> with the label library sourced
  FM_HOME="$1" bash -c '. "$0/bin/po-theme-lib.sh"; eval "$1"' "$ROOT" "$2"
}

# adapter <bin-dir> <home> <list-json> <shell>: run <shell> with that bin's herdr
# and Paseo adapters sourced and both CLIs answering <list-json> to every read;
# calls are logged one per line to $TMP_ROOT/calls.
adapter() {
  : > "$TMP_ROOT/calls"
  CALLS="$TMP_ROOT/calls" LIST="$3" PLIST="${PLIST:-[]}" FM_HOME="$2" FM_ROOT_OVERRIDE="$2" bash -c '
    . "$0/backends/herdr.sh"; . "$0/backends/paseo.sh"
    fm_backend_herdr_cli() { shift; printf "%s\n" "$*" >> "$CALLS"; case "$1 ${2:-}" in "workspace create") printf "{\"result\":{\"workspace\":{\"workspace_id\":\"wNEW\"},\"tab\":{\"tab_id\":\"tNEW\"}}}" ;; *) printf "%s" "$LIST" ;; esac; }
    fm_backend_paseo_cli() { printf "%s\n" "$*" >> "$CALLS"; printf "%s" "$PLIST"; }
    fm_backend_paseo_cli_json() { printf "%s\n" "$*" >> "$CALLS"; printf "{\"workspaceId\":\"wNEW\"}"; }
    fm_backend_herdr_projection_focus_snapshot() { printf "w0\tw0:t0"; }
    fm_backend_herdr_projection_focus_restore() { return 0; }
    eval "$1"' "$1" "$4" 2>&1
}

# ws <label>...: a herdr workspace list with ids w1, w2, ... in order.
ws() {
  local i=0 l out=''
  for l in "$@"; do
    i=$((i + 1))
    out="$out${out:+,}$(jq -cn --arg id "w$i" --arg l "$l" '{workspace_id: $id, label: $l}')"
  done
  printf '{"result":{"workspaces":[%s]}}' "$out"
}

# upstream_bin: this tree's bin/ with the hooked adapters at the upstream pin.
# Echoes nothing when the pin is not in this clone.
upstream_bin() {
  local dir="$TMP_ROOT/upstream/bin" f
  [ -d "$dir" ] && { printf '%s\n' "$dir"; return 0; }
  [ -n "$PIN" ] && git -C "$ROOT" cat-file -e "$PIN^{commit}" 2>/dev/null || return 0
  mkdir -p "$TMP_ROOT/upstream"
  cp -R "$ROOT/bin" "$dir"
  for f in $("$PT" registry files); do
    git -C "$ROOT" show "$PIN:$f" > "$dir/${f#bin/}"
  done
  printf '%s\n' "$dir"
}

TOKEN=AbCdEfGhIjKlMnOpQrStUv

test_nautical_matches_upstream() {
  local up home mate probe list a b
  home=$(new_home nautical-primary)
  mate=$(new_mate nautical-mate gfm)
  # shellcheck disable=SC2016  # the label calls run in lib's shell.
  assert_equals "firstmate 2ndmate firstmate-afk-daemon" \
    "$(lib "$home" 'echo $(po_label primary) $(po_label submate) $(po_label afk)')" "nautical labels are not upstream's literals"
  assert_equals "firstmate-afk-daemon" "$(FM_HOME="$home" "$PT" label afk)" "the away-daemon label is not upstream's literal"
  # shellcheck disable=SC2016  # the probe is evaluated by adapter's shell.
  probe='fm_backend_herdr_workspace_label; echo; fm_backend_paseo_workspace_label; echo
    fm_backend_herdr_projection_workspace_label firstmate/t1 '"$TOKEN"'; echo
    fm_backend_herdr_projection_workspace_label 2ndmate-gfm/t2 '"$TOKEN"'; echo
    fm_backend_herdr_workspace_find_all fmtest; echo "ensure=$(fm_backend_herdr_workspace_ensure fmtest /tmp none; echo " rc=$?")"
    echo "parent=[$(fm_backend_herdr_projection_parent_workspace_exact fmtest "$(fm_backend_herdr_workspace_label)")]"
    fm_backend_herdr_projection_order_best_effort fmtest w4 "$(fm_backend_herdr_workspace_label)" "" ""; echo "order=$?"'
  list=$(ws firstmate "firstmate/old · p:$TOKEN" 2ndmate-gfm "└ new · p:$TOKEN" spotter navigator-gfm)
  up=$(upstream_bin)
  for h in "$home" "$mate"; do
    a=$(adapter "$ROOT/bin" "$h" "$list" "$probe")
    if [ -n "$up" ]; then
      b=$(adapter "$up" "$h" "$list" "$probe")
      assert_equals "$b" "$a" "nautical herdr and Paseo answers differ from upstream's adapters in $(basename "$h")"
    fi
  done
  assert_contains "$(adapter "$ROOT/bin" "$home" "$list" "$probe")" "ensure=w1 rc=0" "a nautical primary did not adopt its firstmate workspace"
  assert_contains "$(adapter "$ROOT/bin" "$mate" "$list" "$probe")" "ensure=w3 rc=0" "a nautical secondmate did not adopt its 2ndmate workspace"
  assert_contains "$(adapter "$ROOT/bin" "$home" "$list" "$probe")" "parent=[w1]" "a nautical primary did not resolve its firstmate projection parent"
  assert_contains "$(adapter "$ROOT/bin" "$mate" "$list" "$probe")" "parent=[w3]" "a nautical secondmate did not resolve its 2ndmate projection parent"
  [ -n "$up" ] || printf 'note: upstream pin %s is not in this clone; nautical answers checked only against literals\n' "${PIN:-?}"
  assert_absent "$home/state/po-theme" "a nautical home wrote theme state"
  assert_absent "$mate/state/po-theme" "a nautical secondmate home wrote theme state"
  pass "nautical labels and every herdr and Paseo matcher answer exactly as upstream's adapters do"
}

test_operator_labels() {
  local home mate out
  home=$(new_home op-primary operator)
  mate=$(new_mate op-mate gfm operator)
  # shellcheck disable=SC2016  # the label calls run in lib's shell.
  assert_equals "spotter spotter-afk-daemon" "$(lib "$home" 'echo $(po_label primary) $(po_label afk)')" "the operator primary labels are wrong"
  assert_equals "spotter-afk-daemon" "$(FM_HOME="$home" "$PT" label afk)" "the away-daemon label is not themed"
  out=$(adapter "$ROOT/bin" "$home" "$(ws)" 'fm_backend_herdr_workspace_label; echo; fm_backend_paseo_workspace_label')
  assert_equals $'spotter\nspotter' "$out" "the operator primary herdr or Paseo label is wrong"
  out=$(adapter "$ROOT/bin" "$mate" "$(ws)" 'fm_backend_herdr_workspace_label; echo; fm_backend_paseo_workspace_label')
  assert_equals $'navigator-gfm\nnavigator-gfm' "$out" "the inheriting secondmate's herdr or Paseo label is wrong"
  out=$(adapter "$ROOT/bin" "$home" "$(ws)" 'fm_backend_herdr_workspace_ensure fmtest /tmp none')
  assert_equals "wNEW" "$out" "an operator home with no workspace did not create one"
  assert_contains "$(cat "$TMP_ROOT/calls")" "workspace create --cwd /tmp --label spotter --no-focus" "the operator home workspace was not created as spotter"
  out=$(PLIST='[]' adapter "$ROOT/bin" "$mate" "$(ws)" 'fm_backend_paseo_workspace_ensure /tmp')
  assert_contains "$(cat "$TMP_ROOT/calls")" "--title navigator-gfm" "the Paseo workspace was not titled navigator-gfm"
  assert_equals "primary	spotter" "$(grep '^primary' "$home/state/po-theme/history")" "the primary label was not recorded in history"
  pass "operator gives spotter and spotter-afk-daemon, and an inheriting secondmate names itself navigator-gfm"
}

# provision <primary> <id> <home-name>: a fresh secondmate home that received
# the primary's inherited local material through the same propagation a
# --secondmate spawn runs before it ensures the home's workspace.
provision() {
  local mate
  mate=$(new_mate "$3" "$2")
  FM_CONFIG_INHERIT_REPORT="$TMP_ROOT/$3.report" bash -c '. "$0/bin/fm-config-inherit-lib.sh"; propagate_secondmate_inheritance "$1" "$2"' \
    "$ROOT" "$1" "$mate" >/dev/null 2>&1 || fail "inheritance propagation into $3 failed"
  printf '%s\n' "$mate"
}

# shared_file <home> [<theme>]: the primary's data/captain-shared.md as apply
# leaves it, with <theme>'s Persona block when one is given.
shared_file() {
  {
    printf '# Shared captain preferences\n\nThis file is main-authoritative in the main firstmate home.\n'
    printf 'It is read-only in secondmate homes and must not be edited there.\n'
    printf 'Route new captain-preference discoveries to the main firstmate through marked status or a document pointer.\n\n'
    [ -z "${2:-}" ] || "$PT" persona "$2"
  } > "$1/data/captain-shared.md"
}

test_new_navigator_inherits_theme() {
  local home mate out probe
  # shellcheck disable=SC2016  # the probe is evaluated by adapter's shell.
  probe='fm_backend_herdr_workspace_label; echo; fm_backend_herdr_workspace_ensure fmtest /tmp other-home'
  home=$(new_home nav-primary operator)
  shared_file "$home" operator
  mate=$(provision "$home" strategy nav-mate)
  assert_contains "$(cat "$mate/data/captain-shared.md")" 'name="operator"' "a new navigator home did not receive the operator Persona block"
  out=$(adapter "$ROOT/bin" "$mate" "$(ws spotter)" "$probe")
  assert_equals $'navigator-strategy\nwNEW' "$out" "a new navigator home's workspace label is not themed"
  assert_contains "$(cat "$TMP_ROOT/calls")" "workspace create --cwd /tmp --label navigator-strategy --no-focus" "a new navigator workspace was not created as navigator-strategy"
  # A block an older apply wrote lacks keys this checkout added since; the
  # navigator still resolves the theme and verify asks for a fresh apply.
  home=$(new_home nav-stale-primary operator)
  shared_file "$home" operator
  sed 's/ alias\.lavish-url="[^"]*"//' "$home/data/captain-shared.md" > "$home/data/captain-shared.md.new"
  mv "$home/data/captain-shared.md.new" "$home/data/captain-shared.md"
  assert_not_contains "$(cat "$home/data/captain-shared.md")" 'alias.lavish-url=' "the stale block still carries the newer key"
  mate=$(provision "$home" strategy nav-stale-mate)
  out=$(adapter "$ROOT/bin" "$mate" "$(ws)" "$probe")
  assert_equals $'navigator-strategy\nwNEW' "$out" "a navigator inheriting an older apply's block fell back to the nautical label"
  out=$(FM_HOME="$mate" "$PT" verify 2>&1) && fail "verify passed on an inherited block that predates this checkout's keys"
  assert_contains "$out" "persona drift: inherited block predates this checkout's theme keys (alias.lavish-url); rerun apply in the primary home" "verify did not name the missing key"
  assert_contains "$(FM_HOME="$mate" "$PT" headline 2>&1)" 'say operator for captain' "the navigator headline lost the inherited persona"
  # A primary with no theme provisions exactly today's nautical navigator.
  home=$(new_home nav-nautical-primary)
  shared_file "$home"
  mate=$(provision "$home" strategy nav-nautical-mate)
  out=$(adapter "$ROOT/bin" "$mate" "$(ws firstmate)" "$probe")
  assert_equals $'2ndmate-strategy\nwNEW' "$out" "a navigator of an unthemed primary is not labeled 2ndmate-<id>"
  assert_contains "$(cat "$TMP_ROOT/calls")" "workspace create --cwd /tmp --label 2ndmate-strategy --no-focus" "a nautical navigator workspace was not created as 2ndmate-strategy"
  [ -z "$(upstream_bin)" ] || assert_equals "$(adapter "$(upstream_bin)" "$mate" "$(ws firstmate)" "$probe")" "$out" "a nautical navigator's label differs from upstream's adapter"
  assert_absent "$mate/state/po-theme" "a nautical navigator home wrote theme state"
  pass "a new navigator home inherits the primary's theme and labels its workspace navigator-<id>, even from an older apply's block"
}

test_accept_set_adopts_and_groups() {
  local mate home out
  mate=$(new_mate accept-mate gfm operator)
  out=$(adapter "$ROOT/bin" "$mate" "$(ws firstmate 2ndmate-gfm)" 'fm_backend_herdr_workspace_ensure fmtest /tmp none; echo " rc=$?"')
  assert_equals "w2 rc=0" "$out" "an operator secondmate did not adopt its live 2ndmate-gfm workspace"
  assert_not_contains "$(cat "$TMP_ROOT/calls")" "workspace create" "adopting 2ndmate-gfm still created a workspace"
  out=$(PLIST='[{"workspaceId":"p1","name":"2ndmate-gfm","cwd":"/tmp"}]' adapter "$ROOT/bin" "$mate" "$(ws)" 'fm_backend_paseo_workspace_ensure /tmp')
  assert_equals "p1" "$out" "an operator secondmate did not adopt its live 2ndmate-gfm Paseo workspace"
  home=$(new_home accept-primary operator)
  out=$(adapter "$ROOT/bin" "$home" "$(ws spotter "firstmate/old · p:$TOKEN" "└ new · p:$TOKEN")" \
    'fm_backend_herdr_projection_order_best_effort fmtest w3 spotter w1 ""; echo "rc=$?"')
  assert_equals "rc=0" "$out" "a legacy firstmate/ child under a relabeled spotter parent was not grouped"
  out=$(adapter "$ROOT/bin" "$(new_home accept-nautical)" "$(ws spotter "firstmate/old · p:$TOKEN" "└ new · p:$TOKEN")" \
    'fm_backend_herdr_projection_order_best_effort fmtest w3 spotter w1 ""; echo "rc=$?"')
  assert_contains "$out" "ambiguous workspace layout" "the grouping case is vacuous: a home that never applied a theme also grouped it"
  pass "the accept-set adopts a live 2ndmate-gfm and keeps legacy children grouped under a renamed parent"
}

# A worker spawned with no herdr launcher pane finds its projection parent by
# label; a themed home whose live workspace still carries the canonical label
# (the window before relabel) must resolve it rather than fall back to flat tabs.
test_accept_set_resolves_projection_parent() {
  local mate home probe
  # shellcheck disable=SC2016  # the probe is evaluated by adapter's shell.
  probe='echo "parent=[$(fm_backend_herdr_projection_parent_workspace_exact fmtest "$(fm_backend_herdr_workspace_label)")]"'
  mate=$(new_mate parent-mate gfm operator)
  assert_equals "parent=[w2]" "$(adapter "$ROOT/bin" "$mate" "$(ws firstmate 2ndmate-gfm)" "$probe")" \
    "an operator secondmate did not resolve its live 2ndmate-gfm projection parent"
  assert_equals "parent=[w2]" "$(adapter "$ROOT/bin" "$mate" "$(ws firstmate navigator-gfm)" "$probe")" \
    "an operator secondmate did not resolve its relabeled navigator-gfm projection parent"
  assert_equals "parent=[]" "$(adapter "$ROOT/bin" "$mate" "$(ws 2ndmate-gfm navigator-gfm)" "$probe")" \
    "two live workspaces for one secondmate home were not left ambiguous"
  home=$(new_home parent-primary operator)
  assert_equals "parent=[w1]" "$(adapter "$ROOT/bin" "$home" "$(ws firstmate 2ndmate-gfm)" "$probe")" \
    "an operator primary did not resolve its live firstmate projection parent"
  # shellcheck disable=SC2016  # the probe is evaluated by adapter's shell.
  assert_equals "parent=[]" "$(adapter "$ROOT/bin" "$(new_home parent-nautical)" "$(ws firstmate)" \
    'echo "parent=[$(fm_backend_herdr_projection_parent_workspace_exact fmtest spotter)]"')" \
    "the parent case is vacuous: a home that never applied a theme also resolved spotter to firstmate"
  pass "the accept-set resolves a projection parent that still carries its canonical or relabeled label"
}

test_switch_and_back_never_duplicates() {
  local home out
  home=$(new_home switch)
  out=$(adapter "$ROOT/bin" "$home" "$(ws firstmate)" 'fm_backend_herdr_workspace_ensure fmtest /tmp none')
  assert_equals "w1" "$out" "nautical did not adopt its firstmate workspace"
  printf 'operator\n' > "$home/config/po-theme"
  FM_HOME="$home" "$PT" refresh >/dev/null || fail "refresh failed under operator"
  out=$(adapter "$ROOT/bin" "$home" "$(ws firstmate)" 'fm_backend_herdr_workspace_ensure fmtest /tmp none')
  assert_equals "w1" "$out" "switching to operator did not adopt the live firstmate workspace"
  out=$(adapter "$ROOT/bin" "$home" "$(ws spotter)" 'fm_backend_herdr_workspace_ensure fmtest /tmp none')
  assert_equals "w1" "$out" "operator did not adopt its relabeled spotter workspace"
  printf 'nautical\n' > "$home/config/po-theme"
  FM_HOME="$home" "$PT" refresh >/dev/null || fail "refresh failed under nautical"
  out=$(adapter "$ROOT/bin" "$home" "$(ws spotter)" 'fm_backend_herdr_workspace_ensure fmtest /tmp none')
  assert_equals "w1" "$out" "switching back to nautical orphaned the live spotter workspace"
  out=$(adapter "$ROOT/bin" "$home" "$(ws spotter firstmate)" 'fm_backend_herdr_workspace_ensure fmtest /tmp none; echo " rc=$?"')
  assert_contains "$out" "2 herdr workspaces in session 'fmtest' are labeled 'firstmate' (w1 w2)" "two live workspaces for one home were not refused by the duplicate check"
  assert_not_contains "$(cat "$TMP_ROOT/calls")" "workspace create" "the duplicate check still created a workspace"
  out=$(adapter "$ROOT/bin" "$home" "$(ws spotter)" 'po_label_same spotter firstmate && echo same')
  assert_equals "same" "$out" "reclaim does not treat the historical parent label as the same home"
  pass "switching themes and back adopts the live workspace and never mints a duplicate"
}

test_relabel_in_lab() {
  local home out list wa wb wc wd
  if ! command -v herdr >/dev/null 2>&1 || ! command -v jq >/dev/null 2>&1; then
    echo "skip: relabel lab case needs herdr and jq"
    return 0
  fi
  HERDR_LAB_SESSION=$("$HERDR_LAB_HELPER" name po-relabel) || fail "could not name a herdr lab session"
  case "$HERDR_LAB_SESSION" in default|'') fail "refusing herdr lab session '$HERDR_LAB_SESSION'" ;; esac
  "$HERDR_LAB_HELPER" provision "$HERDR_LAB_SESSION" >/dev/null || fail "herdr lab provision failed"
  mklabel() { "$HERDR_LAB_HELPER" run "$HERDR_LAB_SESSION" workspace create --cwd "$TMP_ROOT" --label "$1" --no-focus | jq -r '.result.workspace.workspace_id'; }
  wa=$(mklabel firstmate); wb=$(mklabel firstmate); wc=$(mklabel 2ndmate-gfm); wd=$(mklabel 2ndmate-gfm)
  [ -n "$wa" ] && [ -n "$wb" ] && [ -n "$wc" ] && [ -n "$wd" ] || fail "could not create lab workspaces"
  home=$(new_home relabel operator)
  printf 'herdr_session=%s\nherdr_workspace_id=%s\n' "$HERDR_LAB_SESSION" "$wa" > "$home/state/t1.meta"
  printf 'herdr_session=%s\nherdr_workspace_id=%s\n' "$HERDR_LAB_SESSION" "$wc" > "$home/state/t2.meta"
  printf 'herdr_session=other\nherdr_workspace_id=%s\n' "$wb" > "$home/state/t3.meta"
  printf 'kind=secondmate\nherdr_session=%s\nherdr_workspace_id=%s\nhome=%s\n' "$HERDR_LAB_SESSION" "$wd" "$(new_mate relabel-mate gfm operator)" > "$home/state/gfm.meta"
  FM_HOME="$home" "$PT" refresh >/dev/null || fail "refresh failed"
  label_of() { "$HERDR_LAB_HELPER" run "$HERDR_LAB_SESSION" workspace list | jq -r --arg id "$1" '.result.workspaces[] | select(.workspace_id == $id) | .label'; }

  out=$(FM_HOME="$home" "$PT" relabel --session "$HERDR_LAB_SESSION" --dry-run 2>&1) || fail "relabel --dry-run failed: $out"
  assert_contains "$out" "$wa 'firstmate' -> 'spotter'" "the dry run did not plan the recorded workspace rename"
  assert_contains "$out" "$wd '2ndmate-gfm' -> 'navigator-gfm'" "the dry run did not plan the secondmate workspace rename"
  assert_equals "firstmate" "$(label_of "$wa")" "the dry run renamed a workspace"
  assert_equals "2ndmate-gfm" "$(label_of "$wd")" "the dry run renamed the secondmate workspace"

  out=$(FM_HOME="$home" "$PT" relabel --session "$HERDR_LAB_SESSION" 2>&1) || fail "relabel failed: $out"
  assert_equals "spotter" "$(label_of "$wa")" "relabel did not rename the recorded workspace"
  assert_equals "firstmate" "$(label_of "$wb")" "relabel renamed a workspace this home did not record in that session"
  assert_equals "2ndmate-gfm" "$(label_of "$wc")" "relabel renamed a workspace outside this home's accept-set"
  assert_contains "$out" "is labeled '2ndmate-gfm', not one of this home's labels" "relabel did not report the foreign label"
  assert_equals "navigator-gfm" "$(label_of "$wd")" "relabel did not rename the secondmate's own workspace to its label"

  printf 'nautical\n' > "$home/config/po-theme"
  FM_HOME="$home" "$PT" refresh >/dev/null || fail "refresh failed under nautical"
  rm "$home/state/t3.meta"
  out=$(FM_HOME="$home" "$PT" relabel --session "$HERDR_LAB_SESSION" 2>&1) || fail "relabel back failed: $out"
  assert_equals "firstmate" "$(label_of "$wa")" "relabel did not rename the workspace back"
  assert_equals "2ndmate-gfm" "$(label_of "$wd")" "relabel did not rename the secondmate workspace back"
  assert_contains "$out" "history retired primary 'spotter'" "relabel did not retire the unused primary label"
  assert_contains "$out" "history retired submate 'navigator'" "relabel did not retire the unused secondmate label"
  assert_equals "" "$(cat "$home/state/po-theme/history")" "retired history entries were kept"
  out=$(FM_HOME="$home" "$PT" relabel 2>&1) && fail "relabel ran without a named session"
  assert_contains "$out" "needs --session" "relabel refused for the wrong reason"
  "$HERDR_LAB_HELPER" teardown "$HERDR_LAB_SESSION" >/dev/null || fail "herdr lab teardown failed"
  HERDR_LAB_SESSION=''
  pass "relabel renames only recorded workspaces in a named lab session and retires unused history"
}

# fake_clis <dir>: fake herdr and paseo clients in <dir>. herdr answers
# `workspace list --session S` from <dir>/herdr-S.json (failing when absent) and
# logs every rename to <dir>/calls; paseo answers `workspace ls --json` from
# <dir>/paseo.json (failing when absent).
fake_clis() {
  mkdir -p "$1"
  cat > "$1/herdr" <<'SH'
#!/usr/bin/env bash
d=$(dirname "$0")
case "$1 $2" in
  "workspace list") cat "$d/herdr-${*: -1}.json" 2>/dev/null ;;
  "workspace rename") printf '%s\n' "$*" >> "$d/calls" ;;
  *) exit 1 ;;
esac
SH
  cat > "$1/paseo" <<'SH'
#!/usr/bin/env bash
[ "$*" = "workspace ls --json" ] && cat "$(dirname "$0")/paseo.json" 2>/dev/null
SH
  chmod +x "$1/herdr" "$1/paseo"
}

test_relabel_keeps_history_other_containers_use() {
  local home fake out
  command -v jq >/dev/null 2>&1 || { echo "skip: relabel history case needs jq"; return 0; }
  fake="$TMP_ROOT/fakecli"
  fake_clis "$fake"
  home=$(new_home relabel-history operator)
  printf 'herdr_session=lab\nherdr_workspace_id=w1\n' > "$home/state/t1.meta"
  printf 'herdr_session=side\nherdr_workspace_id=s1\n' > "$home/state/t2.meta"
  FM_HOME="$home" "$PT" refresh >/dev/null || fail "refresh failed"
  ws firstmate firstmate > "$fake/herdr-lab.json"
  ws navigator-gfm > "$fake/herdr-side.json"
  printf '[]' > "$fake/paseo.json"
  out=$(PATH="$fake:$PATH" FM_HOME="$home" "$PT" relabel --session lab 2>&1) || fail "relabel failed: $out"
  assert_equals "workspace rename w1 spotter --session lab" "$(cat "$fake/calls")" "relabel did not rename only the recorded workspace"
  assert_contains "$out" "relabel: w1 'firstmate' -> 'spotter'" "relabel did not report the recorded rename"

  printf 'nautical\n' > "$home/config/po-theme"
  FM_HOME="$home" "$PT" refresh >/dev/null || fail "refresh failed under nautical"
  jq -cn --arg o "$TMP_ROOT/secondmate-home" '[{workspaceId: "p1", name: "spotter", cwd: $o}]' > "$fake/paseo.json"
  out=$(PATH="$fake:$PATH" FM_HOME="$home" "$PT" relabel --session lab 2>&1) || fail "relabel failed: $out"
  assert_not_contains "$out" "history retired" "relabel retired a label a Paseo workspace outside projects/ or another session still uses"
  assert_equals "primary	spotter
submate	navigator" "$(cat "$home/state/po-theme/history")" "the history lost a label a live container uses"

  printf '[]' > "$fake/paseo.json"
  rm "$fake/herdr-side.json"
  out=$(PATH="$fake:$PATH" FM_HOME="$home" "$PT" relabel --session lab 2>&1) || fail "relabel failed: $out"
  assert_contains "$out" "history kept" "relabel did not keep the history when a recorded session could not be listed"
  assert_equals "primary	spotter
submate	navigator" "$(cat "$home/state/po-theme/history")" "an unlistable session did not keep the history"

  ws navigator-gfm > "$fake/herdr-side.json"
  out=$(PATH="$fake:$PATH" FM_HOME="$home" "$PT" relabel --session lab 2>&1) || fail "relabel failed: $out"
  assert_contains "$out" "history retired primary 'spotter'" "relabel did not retire a label no container uses"
  assert_equals "submate	navigator" "$(cat "$home/state/po-theme/history")" "relabel retired the label another session still uses"
  assert_equals "workspace rename w1 spotter --session lab" "$(cat "$fake/calls")" "relabel renamed an unrecorded workspace"
  out=$(PATH="$fake:$PATH" FM_HOME="$home" "$PT" relabel --session lab --workspace w2 2>&1) && fail "relabel accepted a caller-supplied workspace id"
  assert_contains "$out" "unknown argument: --workspace" "relabel refused --workspace for the wrong reason"
  pass "relabel renames only recorded workspaces and keeps history labels any listed container uses"
}

test_relabel_secondmate_records() {
  local home fake out mate
  command -v jq >/dev/null 2>&1 || { echo "skip: relabel secondmate case needs jq"; return 0; }
  fake="$TMP_ROOT/fakecli-mate"
  fake_clis "$fake"
  home=$(new_home relabel-mates operator)
  printf 'herdr_session=lab\nherdr_workspace_id=w1\n' > "$home/state/t1.meta"
  printf 'kind=secondmate\nherdr_session=lab\nherdr_workspace_id=w2\nhome=%s\n' "$(new_mate mate-gfm gfm operator)" > "$home/state/gfm.meta"
  printf 'kind=secondmate\nherdr_session=lab\nherdr_workspace_id=w3\nhome=%s\n' "$(new_mate mate-pixeloven pixeloven operator)" > "$home/state/pixeloven.meta"
  printf 'kind=secondmate\nherdr_session=lab\nherdr_workspace_id=w4\nhome=%s\n' "$(new_mate mate-odd odd operator)" > "$home/state/odd.meta"
  printf 'kind=secondmate\nherdr_session=lab\nherdr_workspace_id=w6\nhome=%s\n' "$(new_mate mate-stale stale)" > "$home/state/stale.meta"
  printf 'kind=secondmate\nherdr_session=lab\nherdr_workspace_id=w7\nhome=%s\n' "$TMP_ROOT/mate-missing" > "$home/state/missing.meta"
  printf 'kind=secondmate\nherdr_session=lab\nherdr_workspace_id=w8\n' > "$home/state/legacy.meta"
  printf -- '- legacy - Legacy mate (home: %s; scope: legacy work; projects: none; added 2026-10-01)\n' "$(new_mate mate-legacy legacy operator)" > "$home/data/secondmates.md"
  printf 'kind=secondmate\nherdr_session=lab\nherdr_workspace_id=w9\nhome=%s\nremote_host=box\n' "$(new_mate mate-remote remote operator)" > "$home/state/remote.meta"
  printf 'kind=secondmate\nherdr_session=lab\nherdr_workspace_id=w10\nhome=box:%s\n' "$(new_mate mate-hostpath hostpath operator)" > "$home/state/hostpath.meta"
  # The block reached this second mate, but its own checkout predates the
  # label library, so its workers still look for 2ndmate-oldcode.
  mate=$(new_mate mate-oldcode oldcode operator)
  rm "$mate/bin" && mkdir "$mate/bin"
  printf 'kind=secondmate\nherdr_session=lab\nherdr_workspace_id=w11\nhome=%s\n' "$mate" > "$home/state/oldcode.meta"
  FM_HOME="$home" "$PT" refresh >/dev/null || fail "refresh failed"
  ws firstmate 2ndmate-gfm 2ndmate-pixeloven 2ndmate-gfm operator 2ndmate-stale 2ndmate-missing 2ndmate-legacy 2ndmate-remote 2ndmate-hostpath 2ndmate-oldcode > "$fake/herdr-lab.json"
  printf '[]' > "$fake/paseo.json"

  out=$(PATH="$fake:$PATH" FM_HOME="$home" "$PT" relabel --session lab --dry-run 2>&1) || fail "relabel --dry-run failed: $out"
  assert_contains "$out" "relabel: w2 '2ndmate-gfm' -> 'navigator-gfm'" "the dry run did not plan the secondmate rename"
  assert_contains "$out" "relabel: w3 '2ndmate-pixeloven' -> 'navigator-pixeloven'" "the dry run did not plan the second secondmate rename"
  assert_equals "" "$(cat "$fake/calls" 2>/dev/null)" "the dry run renamed a workspace"

  out=$(PATH="$fake:$PATH" FM_HOME="$home" "$PT" relabel --session lab 2>&1) || fail "relabel failed: $out"
  assert_equals "workspace rename w1 spotter --session lab
workspace rename w2 navigator-gfm --session lab
workspace rename w3 navigator-pixeloven --session lab
workspace rename w8 navigator-legacy --session lab" "$(sort "$fake/calls")" "relabel did not rename exactly the recorded worker and secondmate workspaces"
  assert_contains "$out" "relabel: w4 is labeled '2ndmate-gfm', not one of second mate odd's labels; skipped" "relabel renamed a secondmate record whose label belongs to another secondmate"
  assert_contains "$out" "relabel: w6 skipped: second mate stale does not resolve the current theme in its own checkout yet; rerun after the theme and code propagate" "relabel renamed a secondmate workspace before that secondmate resolves the new label"
  assert_contains "$out" "relabel: w11 skipped: second mate oldcode does not resolve the current theme in its own checkout yet; rerun after the theme and code propagate" "relabel renamed a secondmate workspace its own pre-theme checkout would no longer find"
  assert_contains "$out" "relabel: w7 skipped: second mate missing's home cannot be read locally" "relabel renamed a secondmate workspace whose home it could not read"
  assert_contains "$out" "relabel: w9 skipped: second mate remote's home cannot be read locally" "relabel read a remote secondmate's home as a local one"
  assert_contains "$out" "relabel: w10 skipped: second mate hostpath's home cannot be read locally" "relabel read a HOST:path secondmate home as a local one"
  assert_not_contains "$out" "w5" "relabel touched the operator's unrecorded workspace"

  : > "$fake/calls"
  printf 'nautical\n' > "$home/config/po-theme"
  FM_HOME="$home" "$PT" refresh >/dev/null || fail "refresh failed under nautical"
  ws spotter navigator-gfm navigator-pixeloven 2ndmate-gfm operator 2ndmate-stale 2ndmate-missing navigator-legacy 2ndmate-remote 2ndmate-hostpath 2ndmate-oldcode > "$fake/herdr-lab.json"
  out=$(PATH="$fake:$PATH" FM_HOME="$home" "$PT" relabel --session lab 2>&1) || fail "relabel back failed: $out"
  assert_equals "workspace rename w1 firstmate --session lab
workspace rename w2 2ndmate-gfm --session lab
workspace rename w3 2ndmate-pixeloven --session lab
workspace rename w8 2ndmate-legacy --session lab" "$(sort "$fake/calls")" "relabel did not rename the secondmate workspaces back"
  assert_contains "$(cat "$home/state/po-theme/history")" "submate	navigator" "relabel retired the secondmate label a live secondmate workspace still uses"
  pass "relabel renames a primary home's secondmate workspaces to their own labels and skips a foreign or unpropagated one"
}

test_label_validation() {
  local home rc out name edit want
  home=$(new_home validation)
  mkdir -p "$home/config/po-themes"
  while IFS='|' read -r name edit want; do
    { sed "s/^name = .*/name = \"$name\"/" "$ROOT/.agents/skills/po-theme/themes/operator.theme"; printf '%s\n' "$edit"; } \
      > "$home/config/po-themes/$name.theme"
    rc=0
    out=$(FM_HOME="$home" "$PT" validate "$name" 2>&1) || rc=$?
    [ "$rc" -ne 0 ] || fail "validate accepted the $name labels: $out"
    assert_contains "$out" "$want" "the $name labels were refused for the wrong reason"
  done <<'EOF'
slash|label.primary = "spot/ter"|label.primary: 'spot/ter' must be 2-24
fmprefix|label.primary = "fm-spotter"|must not start with fm-
upper|label.submate = "Navigator"|label.submate: 'Navigator' must be 2-24
long|label.primary = "abcdefghijklmnopqrstuvwxy"|must be 2-24
overlap|label.submate = "spotter-x"|overlap as prefixes
same|label.submate = "spotter"|label.primary equals label.submate
canonprimary|label.submate = "firstmate"|label.submate equals the canonical primary label
canonsub|label.primary = "2ndmate"|label.primary equals the canonical secondmate label
canonprefix|label.primary = "2ndmate-x"|overlap as prefixes
afkhome|label.afk = "spotter"|label.afk: 'spotter' equals a home label
afksub|label.afk = "navigator-afk"|would read as a secondmate label
EOF
  sed -e 's/^name = .*/name = "oldschema"/' -e 's#^schema = .*#schema = "po-theme/1"#' -e '/^str\./d' -e '/^glyph\./d' "$ROOT/.agents/skills/po-theme/themes/operator.theme" > "$home/config/po-themes/oldschema.theme"
  FM_HOME="$home" "$PT" validate oldschema >/dev/null 2>&1 || fail "a po-theme/1 theme without label keys was refused"
  printf 'label.primary = "spotter"\n' >> "$home/config/po-themes/oldschema.theme"
  out=$(FM_HOME="$home" "$PT" validate oldschema 2>&1) && fail "a po-theme/1 theme accepted a label key"
  assert_contains "$out" "needs schema po-theme/2" "a label key under po-theme/1 was refused for the wrong reason"
  sed -e 's/^name = .*/name = "derived"/' -e 's/^self = .*/self = "fm boss"/' "$ROOT/.agents/skills/po-theme/themes/operator.theme" > "$home/config/po-themes/derived.theme"
  out=$(FM_HOME="$home" "$PT" validate derived 2>&1) && fail "a derived fm- label was accepted"
  assert_contains "$out" "label.primary: 'fm-boss' must not start with fm-" "a derived label was refused for the wrong reason"
  pass "the validator refuses bad, overlapping, colliding, and misplaced labels"
}

# groups_plan <home>: `fm-herdr-groups.sh plan` for one herdr task with an
# open decision in <home>; no Herdr call is made.
groups_plan() {
  printf 'on\n' > "$1/config/herdr-project-groups"
  printf 'window=s1:w2:p2\nproject=/p/storefront\nkind=ship\nbackend=herdr\nherdr_session=s1\nherdr_workspace_id=w2\nherdr_tab_id=w2:t2\nherdr_pane_id=w2:p2\n' > "$1/state/web-ask.meta"
  printf 'needs-decision [key=pick]: which one\n' > "$1/state/web-ask.status"
  env FM_ROOT_OVERRIDE='' FM_HOME="$1" FM_STATE_OVERRIDE="$1/state" FM_CONFIG_OVERRIDE="$1/config" \
    "$ROOT/bin/fm-herdr-groups.sh" plan 2>&1 | cut -f 1-3
}

# wedge_argv <home>: the argv the daemon's osascript and herdr wedge notifiers
# hand to recording fakes, one notifier per line, items joined by "|". The
# fakes must be the commands resolved, so no real notification is ever posted.
wedge_argv() {
  local fake="$TMP_ROOT/wedge-fakes" c
  mkdir -p "$fake"
  for c in osascript herdr; do
    # shellcheck disable=SC2016  # expanded by the fake at run time.
    printf '#!/usr/bin/env bash\n{ printf %%s %s; printf "|%%s" "$@"; printf "\\n"; } >> "$WEDGE_ARGV_LOG"\n' "$c" > "$fake/$c"
    chmod +x "$fake/$c"
  done
  : > "$TMP_ROOT/wedge-argv"
  # shellcheck disable=SC2016  # expanded by the child shell.
  WEDGE_ARGV_LOG="$TMP_ROOT/wedge-argv" FM_HOME="$1" PATH="$fake:$PATH" bash -c '
    . "$0/bin/fm-supervise-daemon.sh"
    [ "$(command -v osascript)" = "$1/osascript" ] && [ "$(command -v herdr)" = "$1/herdr" ] || exit 99
    FM_WEDGE_ALARM_EXEC=
    wedge_alarm_via_osascript "escalations stuck 900s"
    wedge_alarm_via_herdr "escalations stuck 900s"
  ' "$ROOT" "$fake" >/dev/null 2>&1 || fail "the wedge notifiers did not reach the recording fakes"
  cat "$TMP_ROOT/wedge-argv"
}

test_display_strings() {
  local home op mate out
  home=$(new_home strings-nautical)
  op=$(new_home strings-operator operator)
  mate=$(new_mate strings-mate gfm operator)
  # shellcheck disable=SC2016  # the string calls run in lib's shell.
  assert_equals "needs-captain|firstmate: away-mode escalations WEDGED" \
    "$(lib "$home" 'echo "$(po_str sidebar.needs)|$(po_str alert.wedge_title)"')" "nautical strings are not upstream's literals"
  assert_equals $'web-ask\tstorefront\tneeds-captain' "$(groups_plan "$home")" "the nautical group state is not upstream's"
  out=$(wedge_argv "$home")
  assert_equals "osascript|-e|on run argv|-e|display notification (item 1 of argv) with title (item -1 of argv) sound name (item 2 of argv)|-e|end run|escalations stuck 900s|Basso|firstmate: away-mode escalations WEDGED
herdr|notification|show|firstmate: away-mode escalations WEDGED|--body|escalations stuck 900s|--sound|request" "$out" "the nautical wedge notifiers' argv"
  assert_absent "$home/state/po-theme" "a nautical home wrote theme state"
  # shellcheck disable=SC2016  # the string calls run in lib's shell.
  assert_equals "needs-operator|operator: away-mode escalations WEDGED" \
    "$(lib "$op" 'echo "$(po_str sidebar.needs)|$(po_str alert.wedge_title)"')" "the operator strings are wrong"
  assert_equals $'web-ask\tstorefront\tneeds-operator' "$(groups_plan "$op")" "the operator group state is wrong"
  out=$(wedge_argv "$op")
  assert_contains "$out" "|end run|escalations stuck 900s|Basso|operator: away-mode escalations WEDGED" "the macOS title did not travel as the last argv item"
  assert_contains "$out" "herdr|notification|show|operator: away-mode escalations WEDGED|--body" "the herdr notification title is not themed"
  assert_equals "needs-operator" "$(lib "$mate" 'po_str sidebar.needs')" "an inheriting secondmate's group state is wrong"
  # An S1-era cache has labels but no strings and no cache format line.
  grep -v '^cache\|^str\.' "$op/state/po-theme/values" > "$op/state/po-theme/values.old"
  mv "$op/state/po-theme/values.old" "$op/state/po-theme/values"
  assert_equals "needs-operator" "$(lib "$op" 'po_str sidebar.needs')" "an S1-era values cache was not rebuilt"
  lib "$op" 'po_str sidebar.unknown' >/dev/null 2>&1 && fail "po_str accepted an unregistered key"
  pass "nautical keeps needs-captain and the firstmate wedge title; operator gives needs-operator and the operator title as macOS argv item 2"
}

test_string_validation() {
  local home rc out name edit want
  home=$(new_home str-validation)
  mkdir -p "$home/config/po-themes"
  while IFS='|' read -r name edit want; do
    { sed -e "s/^name = .*/name = \"$name\"/" -e '/^str\./d' -e '/^glyph\./d' "$ROOT/.agents/skills/po-theme/themes/operator.theme"; printf '%s\n' "$edit"; } \
      > "$home/config/po-themes/$name.theme"
    rc=0
    out=$(FM_HOME="$home" "$PT" validate "$name" 2>&1) || rc=$?
    [ "$rc" -ne 0 ] || fail "validate accepted the $name strings: $out"
    assert_contains "$out" "$want" "the $name strings were refused for the wrong reason"
  done <<'EOF'
state|str.sidebar.needs = "Needs Op"|str.sidebar.needs: 'Needs Op' must be 2-24
running|str.sidebar.needs = "running"|equals another herdr group state
verb|str.sidebar.needs = "needs-decision"|contains the status verb needs-decision
fmtoken|str.alert.wedge_title = "fm-alert WEDGED"|contains an architectural token
long|str.alert.wedge_title = "operator: away-mode escalations WEDGED and still undelivered after many retries in a row"|longer than 80 characters
unknown|str.alert.other = "x"|unknown key: str.alert.other
digestshape|str.digest.call = "Ops: Call"|str.digest.call: 'Ops: Call' must be a heading of at most 32
digestlong|str.digest.charted = "Charted Next and Everything After"|str.digest.charted: 'Charted Next and Everything After' must be a heading
digestdupe|str.digest.landed = "underway"|str.digest.landed and str.digest.underway share the section name 'underway'
digestverb|str.digest.landed = "Recently done"|contains the status verb done
menulong|str.calm.command = "Toggle the Calm transcript presentation and working animation, which hides tool rows and operational input in the transcript"|str.calm.command: longer than 120 characters
glyphoff|glyph.ship = "x"|glyph.ship: 'x' is not one glyph from the allow-list
glyphpair|glyph.ship = "▸ ▹"|glyph.ship: '▸ ▹' is not one glyph from the allow-list
glyphsame|glyph.anchor = "⛵"|glyph.ship and glyph.anchor share the glyph
EOF
  sed -e 's/^name = .*/name = "derived"/' -e '/^str\./d' -e 's/^user = .*/user = "field boss"/' -e 's/^product = .*/product = "ops"/' \
    "$ROOT/.agents/skills/po-theme/themes/operator.theme" > "$home/config/po-themes/derived.theme"
  printf 'derived\n' > "$home/config/po-theme"
  assert_equals "needs-field-boss" "$(lib "$home" 'po_str sidebar.needs')" "an absent sidebar state did not derive from the user word"
  assert_equals "ops: away-mode escalations WEDGED" "$(lib "$home" 'po_str alert.wedge_title')" "an absent wedge title did not derive from the product word"
  assert_contains "$(FM_HOME="$home" "$PT" persona derived)" "| Captain's Call (the /bearings section) | Operator's Call |" "an absent digest call did not derive from the address word"
  { sed -e 's/^name = .*/name = "swapped"/' -e '/^glyph\./d' "$ROOT/.agents/skills/po-theme/themes/operator.theme"; printf 'glyph.ship = "\342\232\223"\nglyph.anchor = "\342\233\265"\n'; } \
    > "$home/config/po-themes/swapped.theme"
  out=$(FM_HOME="$home" "$PT" validate swapped 2>&1) && fail "validate accepted swapped note glyphs"
  assert_contains "$out" "must not swap upstream's note glyphs" "swapped note glyphs were refused for the wrong reason"
  sed -e 's/^name = .*/name = "oldstr"/' -e 's#^schema = .*#schema = "po-theme/1"#' "$ROOT/.agents/skills/po-theme/themes/operator.theme" > "$home/config/po-themes/oldstr.theme"
  out=$(FM_HOME="$home" "$PT" validate oldstr 2>&1) && fail "a po-theme/1 theme accepted a str key"
  assert_contains "$out" "str.sidebar.needs: needs schema po-theme/2" "a str key under po-theme/1 was refused for the wrong reason"
  pass "absent strings derive from the role words and the address word, and the validator refuses bad or misplaced strings"
}

# reader <home>: the Calm mod's theme values reader, loaded the way the Pi
# extensions load it, printing the note glyphs, the registered descriptions
# with upstream's literals as fallbacks, and a stored upstream note as shown.
reader() {
  FM_HOME="$1" node --input-type=module - "$ROOT/.pi/extensions/lib/po-theme-values.ts" "$ROOT" 2>&1 <<'JS'
import { readFileSync } from "node:fs";
import { pathToFileURL } from "node:url";
const [values, root] = process.argv.slice(2);
const po = await import(pathToFileURL(values).href);
const theme = po.poThemeLoadSync((path) => readFileSync(path, "utf8"), process.env, root);
console.log([
  po.poThemeGlyph(theme, "ship"),
  po.poThemeGlyph(theme, "anchor"),
  po.poThemeNoteLine(theme, "\u26f5 fm-a: stored before"),
  po.poThemeStr(theme, "calm.name", "Firstmate Calm"),
  po.poThemeStr(theme, "calm.command", "Toggle Firstmate's Calm transcript presentation and working ship."),
  po.poThemeStr(theme, "calm.pi_command", "Toggle Firstmate's supported conversation-only transcript presentation."),
  po.poThemeStr(theme, "branch.model_command", "Pick the model and reasoning effort Firstmate's Pi supervision branch uses, or follow main's."),
  po.poThemeStr(theme, "watch.arm_command", "Arm firstmate watcher supervision through the Pi extension instead of foreground bash."),
].join("\n"));
JS
}

test_supervision_notes_and_calm() {
  local home op mate out ship anchor
  if ! command -v node >/dev/null 2>&1; then
    echo "skip: node not found for the theme values reader"
    return 0
  fi
  ship=$(printf '\342\233\265') anchor=$(printf '\342\232\223')
  home=$(new_home notes-nautical)
  assert_equals "$ship
$anchor
$ship fm-a: stored before
Firstmate Calm
Toggle Firstmate's Calm transcript presentation and working ship.
Toggle Firstmate's supported conversation-only transcript presentation.
Pick the model and reasoning effort Firstmate's Pi supervision branch uses, or follow main's.
Arm firstmate watcher supervision through the Pi extension instead of foreground bash." "$(reader "$home")" "a nautical home's notes and descriptions are not upstream's"
  assert_absent "$home/state/po-theme" "a nautical home wrote theme state"
  op=$(new_home notes-operator operator)
  FM_HOME="$op" "$PT" refresh >/dev/null || fail "refresh failed under operator"
  out=$(reader "$op")
  assert_equals "▸
⚑
▸ fm-a: stored before
Operator Calm
Toggle Operator's Calm transcript presentation and working animation.
Toggle Operator's supported conversation-only transcript presentation.
Pick the model and reasoning effort Operator's Pi supervision branch uses, or follow main's.
Arm operator watcher supervision through the Pi extension instead of foreground bash." "$out" "the operator notes and descriptions are wrong"
  mate=$(new_mate notes-mate gfm operator)
  lib "$mate" 'po_str sidebar.needs' >/dev/null
  assert_equals "▸" "$(reader "$mate" | head -n 1)" "an inheriting secondmate does not use its block's glyph"
  # The primary went back to nautical: the pushed block is gone, so the bash
  # readers never rebuild the secondmate's cache, and the reader must not trust it.
  "$PT" persona nautical > "$mate/data/captain-shared.md"
  assert_equals "$ship" "$(reader "$mate" | head -n 1)" "a secondmate without an inherited block trusted its stale cache"
  # A cache the bash readers would rebuild, or one left by another selection,
  # is never trusted.
  sed 's#^cache\tpo-theme-values/3#cache\tpo-theme-values/2#' "$op/state/po-theme/values" > "$op/state/po-theme/values.old"
  mv "$op/state/po-theme/values.old" "$op/state/po-theme/values"
  assert_equals "$ship" "$(reader "$op" | head -n 1)" "a cache in an older format was trusted"
  FM_HOME="$op" "$PT" refresh >/dev/null || fail "refresh failed under operator"
  printf 'nautical\n' > "$op/config/po-theme"
  assert_equals "$ship" "$(reader "$op" | head -n 1)" "a cache left by the operator selection was trusted under nautical"
  pass "supervision notes and Calm text: nautical keeps upstream's, operator themes glyphs and descriptions, and stored upstream notes render with the theme's glyph"
}

# A cache written in the current format by a checkout that predated a key -
# the S3/S4 cache an update to S5 left behind, still tagged po-theme-values/3 -
# is stale to both readers: the bash consumer rebuilds it rather than falling
# back to nautical for the missing key, and the Calm and Pi reader, which never
# rebuilds it, reads it as nautical until something does.
test_cache_missing_a_key_is_stale() {
  local op ship want
  if ! command -v node >/dev/null 2>&1; then
    echo "skip: node not found for the theme values reader"
    return 0
  fi
  ship=$(printf '\342\233\265')
  op=$(new_home missing-key operator)
  FM_HOME="$op" "$PT" refresh >/dev/null || fail "refresh failed under operator"
  want=$(awk -F '\t' '$1 == "str.fleet.title" { print $2 }' "$op/state/po-theme/values")
  [ -n "$want" ] || fail "a fresh operator cache has no str.fleet.title"
  assert_equals "▸" "$(reader "$op" | head -n 1)" "the reader did not trust a fresh operator cache"
  grep -v '^str\.\(board\|fleet\|inbox\|doctor\)\.' "$op/state/po-theme/values" > "$op/state/po-theme/values.old"
  mv "$op/state/po-theme/values.old" "$op/state/po-theme/values"
  grep -q $'^cache\tpo-theme-values/3$' "$op/state/po-theme/values" || fail "the stripped cache lost its format line"
  assert_equals "$ship" "$(reader "$op" | head -n 1)" "the reader trusted a cache missing a current key"
  assert_equals "$want" "$(lib "$op" 'po_str fleet.title')" "the bash consumer fell back to nautical instead of rebuilding a cache missing a current key"
  grep -q '^str\.fleet\.title	' "$op/state/po-theme/values" || fail "the bash consumer did not rebuild the cache"
  assert_equals "▸" "$(reader "$op" | head -n 1)" "the reader did not trust the rebuilt cache"
  pass "a cache missing a key the schema derives is rebuilt by the bash consumer and read as nautical by the Calm and Pi reader"
}

# fixture_repo <name>: a throwaway repository whose first commit carries the
# registered upstream files at the pin and whose working tree carries this
# tree's hooks, so `registry check-diff HEAD` sees exactly the theme hunks.
fixture_repo() {
  local repo="$TMP_ROOT/$1" f
  mkdir -p "$repo/bin/backends" "$repo/.agents/skills" "$repo/docs/pixeloven"
  cp -R "$ROOT/.agents/skills/po-theme" "$repo/.agents/skills/"
  cp "$PT" "$ROOT/bin/po-design-lib.sh" "$ROOT/bin/po-theme-lib.sh" "$repo/bin/"
  printf '%s\n' "$PIN" > "$repo/docs/pixeloven/upstream-pin"
  git init -q -b main "$repo"
  for f in $("$PT" registry files); do mkdir -p "$repo/$(dirname "$f")"; git -C "$ROOT" show "$PIN:$f" > "$repo/$f"; done
  git -C "$repo" add -A
  git -C "$repo" commit -q -m upstream
  for f in $("$PT" registry files); do cp "$ROOT/$f" "$repo/$f"; done
  printf '%s\n' "$repo"
}

test_registry_gates() {
  local repo out
  if [ -z "$PIN" ] || ! git -C "$ROOT" cat-file -e "$PIN^{commit}" 2>/dev/null; then
    printf 'note: upstream pin %s is not in this clone; registry gates not exercised\n' "${PIN:-?}"
    return 0
  fi
  out=$("$PT" registry check-diff "$PIN" 2>&1) || fail "the registry check failed on this tree: $out"
  repo=$(fixture_repo registry)
  out=$("$repo/bin/po-theme.sh" registry check-diff HEAD 2>&1) || fail "the registry check failed on the fixture: $out"
  printf '# extra\n' >> "$repo/bin/backends/paseo.sh"
  out=$("$repo/bin/po-theme.sh" registry check-diff HEAD 2>&1) && fail "the registry check accepted an unregistered line"
  assert_contains "$out" "A9: bin/backends/paseo.sh: unregistered changed line: # extra" "the registry check did not name the unregistered line"
  cp "$ROOT/bin/backends/paseo.sh" "$repo/bin/backends/paseo.sh"
  grep -v '^FM_AFK_LAUNCH_LOCK=' "$ROOT/bin/fm-afk-launch.sh" > "$repo/bin/fm-afk-launch.sh"
  out=$("$repo/bin/po-theme.sh" registry check-diff HEAD 2>&1) && fail "the registry check accepted a deleted upstream line"
  assert_contains "$out" "A9: bin/fm-afk-launch.sh: unregistered removed line: FM_AFK_LAUNCH_LOCK=" "the registry check did not name the deleted line"
  pass "the registry check refuses an unregistered added or removed line"
}

test_anchors_name_a_lost_hook() {
  local code out s
  code="$TMP_ROOT/anchors/code"
  mkdir -p "$code/bin/backends" "$code/.agents/skills" "$code/docs/pixeloven" "$code/.pi/extensions/lib"
  cp "$PT" "$ROOT/bin/po-design-lib.sh" "$ROOT/bin/po-theme-lib.sh" "$ROOT/bin/fm-dod-lib.sh" "$ROOT/bin/fm-afk-launch.sh" \
    "$ROOT/bin/fm-herdr-groups.sh" "$ROOT/bin/fm-supervise-daemon.sh" "$ROOT/bin/fm-session-start.sh" "$code/bin/"
  cp "$ROOT/bin/backends/herdr.sh" "$ROOT/bin/backends/paseo.sh" "$code/bin/backends/"
  cp "$ROOT/.pi/extensions/lib/fm-branch-dispatch.ts" "$code/.pi/extensions/lib/"
  for s in $("$PT" registry files); do mkdir -p "$code/$(dirname "$s")"; cp "$ROOT/$s" "$code/$s"; done
  mkdir -p "$code/.claude/mods/firstmate-calm/lib"
  cp "$ROOT/.claude/mods/firstmate-calm/lib/fm-branch-notes.ts" "$code/.claude/mods/firstmate-calm/lib/"
  cp -R "$ROOT/.agents/skills/po-theme" "$code/.agents/skills/"
  cp "$ROOT/AGENTS.md" "$ROOT/VISION.md" "$code/"
  for s in afk ahoy bearings lavish-url quiet stow updatefirstmate; do
    mkdir -p "$code/.agents/skills/$s"
    printf -- '---\nname: %s\nuser-invocable: true\n---\n' "$s" > "$code/.agents/skills/$s/SKILL.md"
  done
  cp "$ROOT/.agents/skills/bearings/SKILL.md" "$code/.agents/skills/bearings/SKILL.md"
  # The surface canary scans tracked files, so the fixture is a work tree.
  git init -q -b main "$code"
  git -C "$code" add -A
  out=$(FM_HOME="$TMP_ROOT/anchors" "$code/bin/po-theme.sh" anchors 2>&1) || fail "anchors failed on an intact fixture: $out"
  sed -i.bak 's/^  po_home_label firstmate$/  printf '"'"'firstmate'"'"'/' "$code/bin/backends/herdr.sh"
  out=$(FM_HOME="$TMP_ROOT/anchors" "$code/bin/po-theme.sh" anchors 2>&1) && fail "anchors passed without a registered hook line"
  assert_contains "$out" "anchor missing: hook label.primary not found in bin/backends/herdr.sh: po_home_label firstmate" "anchors did not name the lost hook"
  pass "anchors fail when a registered hook line is lost in a merge"
}

# routing_names <home>: the architectural outputs A11 holds constant.
routing_names() {
  FM_HOME="$1" FM_ROOT_OVERRIDE="$1" bash -c '
    . "$0/bin/backends/cmux.sh" 2>/dev/null; . "$0/bin/backends/zellij.sh" 2>/dev/null
    . "$0/bin/backends/paseo.sh"; . "$0/bin/backends/herdr.sh"; . "$0/bin/fm-dod-lib.sh"
    echo "hometag=$(fm_backend_hometag)"
    echo "cmux=$(fm_backend_cmux_scoped_title fm-t1)"
    echo "zellij=$(fm_backend_zellij_scoped_title fm-t1) session=$(fm_backend_zellij_session)"
    echo "paseo=$(fm_backend_paseo_scoped_name fm-t1)"
    echo "herdr-session=$(fm_backend_herdr_session)"
    fm_brief_worker_role /state task-1 /code | grep -v "^Vocabulary for prose"
    fm_dod_block no-mistakes task-1 fm/task-1
  ' "$ROOT" 2>&1 | sed "s#$1#<home>#g"
}

test_a11_architectural_invariance() {
  local t base out kind home
  for kind in primary mate; do
    base=''
    home="$TMP_ROOT/a11-$kind"
    mkdir -p "$home/config" "$home/data" "$home/state"
    [ "$kind" = primary ] || printf 'gfm\n' > "$home/.fm-secondmate-home"
    for t in "$ROOT"/.agents/skills/po-theme/themes/*.theme; do
      t=$(basename "$t" .theme)
      if [ "$kind" = primary ]; then
        printf '%s\n' "$t" > "$home/config/po-theme"
      else
        "$PT" persona "$t" > "$home/data/captain-shared.md"
      fi
      out=$(routing_names "$home")
      assert_contains "$out" "cmux=fm-" "A11 produced no routing names under $t"
      assert_contains "$out" "Delivery contract: mode=no-mistakes" "A11 produced no brief sections under $t"
      if [ -z "$base" ]; then base=$out; else
        assert_equals "$base" "$out" "A11: architectural output differs under theme $t ($kind home)"
      fi
    done
  done
  pass "A11: routing names, session names, and the worker role contract are identical under every bundled theme"
}

# relabel --hc renames this home's Herdr app spaces: the space each hc record's
# terminal shows in, under the home's label or a second mate record's own, but
# only while the space carries the app's automatic name or one of the label's
# words. A name a person chose is kept, a stale record whose address now names
# another home's terminal or another task of this home is skipped, and --dry-run only plans.
test_relabel_hc_spaces() {
  local home fake out tag t a sp task hometag
  command -v jq >/dev/null 2>&1 || { echo "skip: relabel hc case needs jq"; return 0; }
  fake="$TMP_ROOT/fakehc"
  mkdir -p "$fake"
  cat > "$fake/hc" <<'SH'
#!/usr/bin/env bash
d=$(dirname "$0")
case "$1" in
  --version) echo "hc 0.1.21" ;;
  get) for a in "$@"; do last=$a; done; cat "$d/term-$last.json" 2>/dev/null || exit 3 ;;
  *) exit 1 ;;
esac
SH
  cat > "$fake/herdr-app" <<'SH'
#!/usr/bin/env bash
d=$(dirname "$0")
case "$1" in
  ls) cat "$d/app-ls.json" 2>/dev/null || exit 1 ;;
  do) printf '%s\n' "$*" >> "$d/app-calls"; printf '{}\n' ;;
  *) : > "$d/app-window-opened"; exit 1 ;;
esac
SH
  chmod +x "$fake/hc" "$fake/herdr-app"
  home=$(new_home relabel-hc operator)
  # shellcheck disable=SC2016 # expands in the child shell.
  tag=$(FM_HOME="$home" bash -c '. "$1/bin/fm-backend.sh" && fm_backend_source hc && fm_backend_hometag' _ "$ROOT") || fail "could not derive the home tag"
  for t in t1:fm-home:fm-t1:"$tag" t2:fm-mate:fm-gfm:"$tag" t3:spc-person:fm-t3:"$tag" t4:spc-other:fm-t4:2ndmate-other-00000000 t5:spc-sibling:fm-t1:"$tag"; do
    IFS=: read -r a sp task hometag <<<"$t"
    jq -cn --arg a "$a" --arg sp "$sp" --arg task "$task" --arg h "$hometag" \
      '{address: $a, state: "live", labels: {"herdr.space": $sp, "firstmate.task": $task, "firstmate.home": $h}}' > "$fake/term-$a.json"
  done
  printf 'backend=hc\nkind=ship\nhc_session=lab\nhc_terminal=t1\n' > "$home/state/t1.meta"
  printf 'backend=hc\nkind=secondmate\nhc_session=lab\nhc_terminal=t2\n' > "$home/state/gfm.meta"
  printf 'backend=hc\nkind=ship\nhc_session=lab\nhc_terminal=t3\n' > "$home/state/t3.meta"
  printf 'backend=hc\nkind=ship\nhc_session=lab\nhc_terminal=t4\n' > "$home/state/t4.meta"
  printf 'backend=hc\nkind=secondmate\nhc_session=lab\nhc_terminal=t5\n' > "$home/state/old.meta"
  FM_HOME="$home" "$PT" refresh >/dev/null || fail "refresh failed"
  cat > "$fake/app-ls.json" <<'JSON'
{"spaces":[
  {"id":"fm-home","name":"operator","folder":"/srv/slots/1/operator"},
  {"id":"fm-mate","name":"2ndmate-gfm","folder":"/srv/mates/gfm"},
  {"id":"spc-person","name":"My space","folder":"/srv/x"},
  {"id":"spc-other","name":"operator","folder":"/srv/slots/2/operator"},
  {"id":"spc-sibling","name":"operator","folder":"/srv/slots/3/operator"}]}
JSON
  # shellcheck disable=SC2016 # expands in the child shell.
  run_relabel() { env -u HC_TERMINAL_ID -u HC_TERMINAL_SOCKET FM_HC_BIN="$fake/hc" FM_HERDR_APP_BIN="$fake/herdr-app" FM_HOME="$home" "$PT" relabel "$@" 2>&1; }
  out=$(run_relabel --hc --dry-run) || fail "relabel --hc --dry-run failed: $out"
  assert_contains "$out" "relabel: Herdr app space fm-home 'operator' -> 'spotter'" "relabel did not plan the home's automatically named space"
  assert_contains "$out" "relabel: Herdr app space fm-mate '2ndmate-gfm' -> 'navigator-gfm'" "relabel did not plan the second mate's space under its own label"
  assert_contains "$out" "named 'My space' by a person" "relabel did not report the name a person chose"
  case "$out" in *spc-other*) fail "relabel planned a space whose terminal now belongs to another home: $out" ;; esac
  case "$out" in *spc-sibling*) fail "relabel planned a space whose terminal now holds another task of this home: $out" ;; esac
  assert_absent "$fake/app-calls" "--dry-run sent a rename"
  out=$(run_relabel --hc) || fail "relabel --hc failed: $out"
  assert_equals "do space.rename {\"id\":\"fm-home\",\"name\":\"spotter\"}
do space.rename {\"id\":\"fm-mate\",\"name\":\"navigator-gfm\"}" "$(sort "$fake/app-calls")" "relabel --hc renamed the wrong spaces"
  assert_absent "$fake/app-window-opened" "relabel --hc ran a bare herdr-app, which opens the window"
  rm -f "$fake/app-ls.json"
  out=$(run_relabel --hc) || fail "relabel --hc with no window failed: $out"
  assert_contains "$out" "no open Herdr app window answered" "relabel --hc did not report the closed window"
  out=$(run_relabel 2>&1) && fail "relabel ran with neither --session nor --hc"
  assert_contains "$out" "needs --session" "relabel refused for the wrong reason"
  pass "relabel --hc renames only this home's automatically or self-named Herdr app spaces"
}

if [ "${1:-}" = a11 ]; then
  test_a11_architectural_invariance
  exit 0
fi
test_nautical_matches_upstream
test_operator_labels
test_new_navigator_inherits_theme
test_accept_set_adopts_and_groups
test_accept_set_resolves_projection_parent
test_switch_and_back_never_duplicates
test_label_validation
test_display_strings
test_string_validation
test_supervision_notes_and_calm
test_cache_missing_a_key_is_stale
test_registry_gates
test_anchors_name_a_lost_hook
test_a11_architectural_invariance
test_relabel_keeps_history_other_containers_use
test_relabel_secondmate_records
test_relabel_hc_spaces
test_relabel_in_lab

echo "all po-theme-labels tests passed"
