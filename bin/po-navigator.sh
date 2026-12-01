#!/usr/bin/env bash
# po-navigator.sh - PixelOven navigator (secondmate) reorganisation tool (ADR-0042).
#
# Reorganising which home owns which work is an ordinary, guarded operation
# here instead of a hand-stitched migration. Merge, split, and retire are later
# slices.
#
#   inventory  read-only: per home (main plus every route in the main home's
#              data/secondmates.md) the open, queued, held, in-flight, and kept
#              Done items, the open decisions, and the past requests, plus the
#              drift list. It writes nothing anywhere.
#   move       move queued items (held items allowed) from one home to another,
#              carrying their open decisions and the report folders they name,
#              and refuse to report success unless the before and after counts
#              add up.
#   rename     give a navigator a new name: every record that carries its name
#              changes together, with the navigator stopped, and it restarts
#              once under the new name.
#
# Run it only from the main (primary) home: FM_HOME, else FM_ROOT_OVERRIDE,
# else this script's code root. A secondmate home is refused. A move or rename
# is also refused while the away or quiet posture record exists (state/.afk or
# state/.afk-contract); inventory and --dry-run are read-only and always run.
# Every route must be local; a remote route is refused by move and rename and
# reported by inventory. Every backlog is addressed as <home>/data/backlog.md with the
# markdown backend pinned, exactly as bin/fm-backlog-handoff.sh does, so a
# .tasks.toml in the working directory cannot redirect a read or a move.
#
# What a home counts:
#   in flight / queued / held / done   tasks-axi's own states; held is a queued
#                                      item with an active hold of any kind
#   decisions   a navigator: the open-decision fold of the main home's
#               state/<id>.status (bin/fm-classify-lib.sh status_open_decisions),
#               forwarded holds and navigator-raised decisions alike;
#               main: its captain-held queued items, because main has no parent
#               channel and a hold there is the decision itself
#   past requests   the main home's state/pending-replies records for that id,
#               by phase
# The drift list names what was already inconsistent: an open forwarded
# decision whose item is no longer held in that home, a captain-held item with
# no open decision, an identity triple that disagrees (route, the home's
# .fm-secondmate-home marker, state/<id>.meta and its endpoint_task_id, and the
# home's parent binding), a route projects: list that differs from the home's
# own data/projects.md, and an open item id present in more than one home.
#
# move <from> <to> <item>...   (<from>, <to>: main | <navigator-id>)
#   Preconditions, each refused with a plain reason and nothing changed:
#   both ends local and their identity triple agreeing; every item queued in
#   <from> and absent from <to>, never in flight or Done; the moved set closed
#   under dependencies (tasks-axi mv is rehearsed on scratch copies first); each
#   item's repo registered in <to>'s data/projects.md; no unresolved past
#   request for a navigator <from>; Relay not enabled in the main home; item
#   bodies indented by two spaces; a report folder that already exists in <to>
#   with different contents; an item carrying both a hold and a separate open
#   decision of its own, or a non-captain hold plus an open decision; a
#   navigator end named by an unfinished rename (resume that rename first).
#   Steps, journaled one line each in state/po-navigator/<op>.journal of the
#   main home:
#     1. snapshot the whole task force to <op>.before.json and write the plan
#        to <op>.plan.json;
#     2. one atomic `tasks-axi mv` of the whole set;
#     3. copy each report folder: data/<item>/ plus every data/<x>/ that the
#        moved bodies name and that exists in <from>, never a navigator's own
#        charter folder; the copy is staged beside the target and renamed into
#        place, the source is never removed, and hold-pr-policy.json files are
#        not copied (a re-hold invalidates them, bin/fm-captain-hold.sh);
#     4. append one body line to each moved item naming where it came from and
#        which folders were copied;
#     5. open each moving decision in <to> with `bin/fm-captain-hold.sh hold`
#        run as <to>'s home, which is idempotent: a navigator <to> publishes
#        it on its channel, and main holds it in its own backlog. A forwarded
#        hold keeps its exact reason and until-date; a navigator-raised
#        decision becomes a captain hold on that item whose reason is the
#        decision's exact text plus where it came from. A captain-held item
#        leaving main is re-held in the navigator so its decision is published;
#     6. close each moved key on <from>'s channel with one
#        `resolved [key=K]: moved to <to>` line, written as this home's own
#        bookkeeping (fm_wake_status_append_self_announced), so it does not
#        wake the session that ran the move;
#     7. snapshot again to <op>.after.json and verify (below);
#     8. send the receiving navigator one note through bin/fm-send.sh when it
#        has a live endpoint record; a missing or failed note is reported and
#        does not change the verified result.
#   Opening before closing means an interruption can show a decision twice but
#   never lose it. Re-running the same command resumes an unfinished operation
#   from its journal; every step is idempotent. A move whose items are already
#   in <to> and absent from <from> reports that and changes nothing.
#   Routing text (a route's projects: list and scope) is the spotter's
#   judgment under the secondmate-provisioning skill; move only names the gap.
#
# Verification after a move (all must hold, or the run exits 3):
#   - <from> lost exactly the moved set and <to> gained exactly it, with
#     nothing else in either home's open or Done sets changed;
#   - every moved item appears exactly once across the task force;
#   - each moved item keeps its state, hold kind, hold reason, and until-date,
#     except an item that gains the planned captain hold;
#   - <from>'s open decisions lost exactly the closed keys and <to>'s gained
#     exactly one decision per planned hold, so the total moves with the items;
#   - every copied folder matches its source checksum;
#   - past-request counts and every identity triple are unchanged.
#   Another home whose items or decisions changed during the run (its own
#   agent at work) is reported as a note, never counted as a loss. Drift that
#   was present before the move is reported as already present, never fixed.
#
# rename <old> <new>   (<old>: a local navigator route id)
#   Preconditions, each refused with a plain reason and nothing changed:
#   <old> is a local route whose identity triple agrees; <new> is one
#   lowercase word (^[a-z][a-z0-9]*$), not a reserved word (main, firstmate,
#   spotter, default, secondmate, navigator), not another route, not already in
#   the alias table (its own planned row and a rename back excepted), not a
#   main work item, not a repository registered only by other homes, not the
#   owner or org of any project origin, and nothing in the main home is keyed
#   by it yet. A repository <old>'s own route or home registers is allowed
#   with a warning even when other homes also hold a copy, because a project
#   list is a clone list, not ownership (ADR-0042 decision 6). <old> has
#   nothing in flight (no worker records in its home, no in-flight backlog
#   item), no unanswered request, no unread
#   steering message, no pending handoff, nudge, or config re-read retry, no
#   queued notification naming it, no spawn, relaunch, check, reconcile, or
#   cleanup running, and an unsettled last relaunch is refused. A herdr
#   workspace that is live must carry one of <old>'s labels. Neither name
#   may be named by a different unfinished rename (resume that one first).
#   Steps, journaled in state/po-navigator/<op>.journal of the main home:
#     1. take the reorganisation, registry, handoff, liveness, and reconcile
#        locks for both names (the watcher skips a mate whose liveness lock is
#        held, so it cannot relaunch it mid-rename), then stop the agent with
#        `bin/fm-control.sh <old> exit` (already stopped is fine); a failed
#        stop refuses with nothing changed;
#     2. snapshot the task force to <op>.before.json, record the per-name facts
#        (status-log bytes and file identity, read positions, decision fold,
#        past requests, pin, backlog) to <op>.facts-before.json, and write the
#        record list to <op>.plan.json; take both names' control and spawn
#        locks;
#     3. move every main-home record keyed by <old> to <new>: state/<old>.*,
#        state/.<old>.*, the watcher and wake-stall markers, the relaunch
#        ledger, data/<old>/, and config/secondmate-accounts/<old>/; a move is a
#        rename, so the status log keeps its bytes and its file identity and
#        every read position stays valid. The derived files the restart
#        regenerates are dropped (<old>.claude-settings.json, <old>.git-hooks,
#        .<old>.branch-outcome-index, a leftover <old>.composer-dialog);
#     4. re-key what names the id inside: endpoint_task_id= and tasktmp= in
#        the endpoint record, task_id= and parent_status= in every request
#        record (resolved ones too), the presentation-cursor row, and the
#        `mate <old>:` pin line in config/secondmate-harness, a space before
#        the colon allowed as bin/fm-harness.sh does (comments stay); then
#        the parent channel paths in the charter: every absolute
#        <main>/state/<old>.<suffix> path (the status log, the steering inbox)
#        in the home's data/charter.md and main's data/<new>/brief.md and
#        launch-brief.md now names <new>, since the restarted navigator writes
#        to and reads from them; nothing else in those files is rewritten;
#     5. change the identity: the route line's id (summary and scope stay) and
#        the home's .fm-secondmate-home marker;
#     6. rename the recorded herdr workspace, by its recorded id, to the label
#        a spawn now computes for the home (navigator-<new> under the operator
#        theme), and its fm-<old> tab to fm-<new>;
#     7. record `- <old> -> <new> (renamed YYYY-MM-DD)` in the main home's
#        data/navigator-aliases.md (a planned row for the same names becomes it);
#        history files are never rewritten;
#     8. snapshot again to <op>.after.json and verify (below); a failure exits 3
#        before anything is restarted;
#     9. restart: an endpoint that still exists with no agent is relaunched in
#        place by `bin/fm-control.sh <new> relaunch` (same workspace, tab, and
#        pane; it re-resolves the mate's pin), and one that is gone goes
#        through the dead-navigator respawn (bin/fm-secondmate-liveness-lib.sh,
#        `bin/fm-spawn.sh <new> --secondmate`), which lands in the renamed
#        workspace; every lock but the reorganisation lock and the new name's
#        liveness lock is released to those owners first, and that liveness
#        lock is held until the restart settles;
#    10. tell the navigator once through bin/fm-send.sh that it was renamed, and
#        list every prose line that still says <old> (main data/*.md, the pin
#        file's comments, each navigator's charter and preferences) for a hand
#        fix; bare words are never rewritten, because the old names are also
#        repository, org, and product names.
#   A navigator with no endpoint record is renamed without a stop or restart.
#   Re-running the same command resumes an unfinished rename from its journal;
#   every step is idempotent. A rename already complete reports that.
#
# Verification after a rename (all must hold, or the run exits 3):
#   - the route count is unchanged, exactly <old> became <new>, and the
#     identity triple agrees for <new>;
#   - nothing in the main home's state/, data/, or config/ is still keyed by
#     <old> (locks and the alias table aside), and no charter file above
#     still names a <main>/state/<old>.<suffix> channel path;
#   - the status log has the same bytes and file identity, the open-decision
#     fold for <new> equals the fold for <old>, and the decision, watcher, and
#     presentation read positions carried over unchanged;
#   - past requests by phase for <new> equal those for <old>;
#   - the navigator's backlog file is byte-identical and its open, held, and
#     Done sets are the same; the pin is the same setting under the new name;
#   - every other route's past requests and identity are unchanged.
#
# Usage:
#   po-navigator.sh inventory [--json] [--home main|<id>] [--repo <r>] [--match <text>]
#   po-navigator.sh move <from> <to> <item>... [--dry-run]
#   po-navigator.sh rename <old> <new> [--dry-run]
#
# --repo and --match list candidate open items (repo equal to <r>; id or title
# containing <text>, case-insensitive); membership of a slice stays the
# spotter's judgment. --json prints the snapshot (schema
# po-navigator-inventory.v1) instead of the table. --dry-run prints the plan
# and changes nothing.
#
# Exit status: 0 success (a move or rename verified, or already in place); 1
# usage error, refusal, or failure before anything changed; 3 an operation that
# changed records but did not verify, or stopped partway - its journal is kept
# and re-running the same command resumes it.
# Requires bash, jq, perl, and a compatible tasks-axi on PATH.
# PO_NAVIGATOR_SEND replaces bin/fm-send.sh for the receiver and rename notes,
# and PO_NAVIGATOR_LIFECYCLE replaces the stop and restart (called as
# `<hook> stop <old>` and `<hook> restart <new>`); both are for tests only.
set -eu

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FM_ROOT="${FM_ROOT_OVERRIDE:-$(cd "$SCRIPT_DIR/.." && pwd)}"
FM_HOME="${FM_HOME:-${FM_ROOT_OVERRIDE:-$FM_ROOT}}"
# The main home's records are addressed from FM_HOME alone: a state or data
# override would split one home across two places, and every child command
# below is given its own home explicitly.
unset FM_STATE_OVERRIDE FM_DATA_OVERRIDE FM_CONFIG_OVERRIDE
STATE="$FM_HOME/state"
DATA="$FM_HOME/data"
REG="$DATA/secondmates.md"
OPDIR="$STATE/po-navigator"

# shellcheck source=bin/fm-wake-lib.sh
. "$SCRIPT_DIR/fm-wake-lib.sh"
# shellcheck source=bin/fm-classify-lib.sh
. "$SCRIPT_DIR/fm-classify-lib.sh"
# shellcheck source=bin/fm-secondmate-registry-lib.sh
. "$SCRIPT_DIR/fm-secondmate-registry-lib.sh"
# shellcheck source=bin/fm-secondmate-parent-lib.sh
. "$SCRIPT_DIR/fm-secondmate-parent-lib.sh"
# shellcheck source=bin/fm-hold-reason-lib.sh
. "$SCRIPT_DIR/fm-hold-reason-lib.sh"
# shellcheck source=bin/fm-public-followup-lib.sh
. "$SCRIPT_DIR/fm-public-followup-lib.sh"

die() { printf 'po-navigator: %s\n' "$*" >&2; exit 1; }
refuse() { printf 'po-navigator: refused: %s\n' "$*" >&2; exit 1; }
warn() { printf 'po-navigator: warning: %s\n' "$*" >&2; }

usage() {
  awk 'NR == 1 { next } /^#/ { sub(/^# ?/, ""); print; next } { exit }' "$0"
}

TMP=
HELD_LOCKS=()
release_locks() {
  local lock
  for lock in "${HELD_LOCKS[@]+"${HELD_LOCKS[@]}"}"; do
    fm_lock_release "$lock" 2>/dev/null || true
  done
  HELD_LOCKS=()
}
# Once a move starts changing records, any exit other than success or a
# reported verification failure is a stop partway: journal it and exit 3.
CHANGED=0
cleanup() {
  local rc=$?
  if [ "$rc" -ne 0 ] && [ "$rc" -ne 3 ] && [ "$CHANGED" = 1 ]; then
    printf '%s\t%s\t%s\n' "$(now_utc)" step stopped >> "$JOURNAL" 2>/dev/null || true
    printf 'po-navigator: %s stopped partway; its journal is %s and re-running the same command resumes it\n' "$OP" "$JOURNAL" >&2
    rc=3
  fi
  release_locks
  [ -z "$TMP" ] || rm -rf -- "$TMP"
  exit "$rc"
}
trap cleanup EXIT
fm_trap_exit 1 HUP INT TERM

need_tools() {
  local tool
  for tool in jq perl tasks-axi; do
    command -v "$tool" >/dev/null 2>&1 || die "$tool is required on PATH"
  done
}

sha256_stdin() {
  if command -v sha256sum >/dev/null 2>&1; then sha256sum | awk '{print $1}'; else shasum -a 256 | awk '{print $1}'; fi
}

now_utc() { date -u +%Y-%m-%dT%H:%M:%SZ; }

valid_id() {  # <id>
  case "$1" in ''|.*|*[!A-Za-z0-9._-]*) return 1 ;; esac
}

abs_dir() {  # <dir>
  (cd "$1" 2>/dev/null && pwd -P)
}

MAIN_ABS=
main_home_checks() {
  [ -d "$FM_HOME" ] || die "main home not found: $FM_HOME"
  MAIN_ABS=$(abs_dir "$FM_HOME")
  if [ -e "$FM_HOME/.fm-secondmate-home" ] || [ -L "$FM_HOME/.fm-secondmate-home" ]; then
    refuse "$FM_HOME is a navigator home; run this from the main home"
  fi
}

# ---------------------------------------------------------------------------
# Routes and homes
# ---------------------------------------------------------------------------

# Every route id in registry order, one per line. An unparsable route line is
# reported once on stderr and skipped.
route_ids() {
  local line
  [ -f "$REG" ] && [ ! -L "$REG" ] || return 0
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in '- '*) ;; *) continue ;; esac
    if secondmate_registry_parse_line "$line"; then
      printf '%s\n' "$SECONDMATE_REGISTRY_ID"
    else
      warn "unparsable route line in $REG: $line"
    fi
  done < "$REG"
}

is_route() {  # <id>
  valid_id "$1" || return 1
  secondmate_registry_line_for_id "$REG" "$1"
}

home_path() {  # <main|id> -> absolute home path
  if [ "$1" = main ]; then printf '%s\n' "$MAIN_ABS"; return 0; fi
  is_route "$1" || return 1
  abs_dir "$SECONDMATE_REGISTRY_HOME" || printf '%s\n' "$SECONDMATE_REGISTRY_HOME"
}

backlog_file() { printf '%s/data/backlog.md\n' "$1"; }

# One JSON object describing a navigator's identity triple and parent binding.
identity_json() {  # <id>
  local id=$1 home marker='' marker_ok=false meta="$STATE/$1.meta" meta_present=false eid='' kind=''
  local parent_ok=false route=local agrees=false problems=()
  is_route "$id" || { jq -nc '{route:"missing",agrees:false,problems:["no route"]}'; return 0; }
  [ "$SECONDMATE_REGISTRY_REMOTE" = 1 ] && route=remote
  home=$SECONDMATE_REGISTRY_HOME
  if [ "$route" = remote ]; then
    problems+=("remote route")
  elif [ ! -d "$home" ]; then
    problems+=("home missing")
  else
    home=$(abs_dir "$home")
    if [ -f "$home/.fm-secondmate-home" ] && [ ! -L "$home/.fm-secondmate-home" ]; then
      marker=$(cat "$home/.fm-secondmate-home" 2>/dev/null || true)
      [ "$marker" = "$id" ] && marker_ok=true || problems+=("marker says ${marker:-nothing}")
    else
      problems+=("no identity marker")
    fi
    if fm_secondmate_parent_record_parse "$home/.fm-secondmate-parent" \
      && [ "$FM_SECONDMATE_PARENT_ROUTE" = local ] \
      && [ "$(abs_dir "$FM_SECONDMATE_PARENT_HOME" || true)" = "$MAIN_ABS" ]; then
      parent_ok=true
    else
      problems+=("parent binding does not name this main home")
    fi
    [ "$home" != "$MAIN_ABS" ] || problems+=("home is the main home")
    { [ -f "$home/AGENTS.md" ] && [ -d "$home/bin" ]; } || problems+=("not a firstmate home")
  fi
  if [ -f "$meta" ] && [ ! -L "$meta" ]; then
    meta_present=true
    eid=$(sed -n 's/^endpoint_task_id=//p' "$meta" | tail -1)
    kind=$(sed -n 's/^kind=//p' "$meta" | tail -1)
    [ -z "$eid" ] || [ "$eid" = "$id" ] || problems+=("endpoint record names $eid")
    [ -z "$kind" ] || [ "$kind" = secondmate ] || problems+=("endpoint record kind is $kind")
  fi
  [ "${#problems[@]}" -eq 0 ] && agrees=true
  jq -nc --arg route "$route" --arg home "$home" --arg marker "$marker" \
    --argjson marker_ok "$marker_ok" --argjson parent_ok "$parent_ok" \
    --argjson meta "$meta_present" --arg eid "$eid" --argjson agrees "$agrees" \
    --args '{route:$route, home:$home, marker:$marker, marker_ok:$marker_ok,
      parent_ok:$parent_ok, endpoint_record:$meta, endpoint_task_id:$eid,
      agrees:$agrees, problems:$ARGS.positional}' "${problems[@]+"${problems[@]}"}"
}

# ---------------------------------------------------------------------------
# Readers
# ---------------------------------------------------------------------------

# A home's backlog as a JSON array of item objects. tasks-axi owns the format;
# its TOON listing is tokenized here (quoted fields are JSON strings) and each
# row becomes {id,state,kind,repo,title,held,hold_kind,hold_until,hold_reason}.
backlog_json() {  # <home>
  local file out
  file=$(backlog_file "$1")
  if [ ! -e "$file" ]; then printf '[]\n'; return 0; fi
  [ -f "$file" ] && [ ! -L "$file" ] || die "backlog is not a regular file: $file"
  out=$(tasks-axi list --file "$file" --backend markdown --limit 1000000 \
    --fields held,hold_kind,hold_until,hold_reason 2>&1) || die "cannot list $file: $out"
  printf '%s\n' "$out" | awk '
    function jesc(s) { gsub(/\\/, "\\\\", s); gsub(/"/, "\\\"", s); gsub(/\t/, "\\t", s); return "\"" s "\"" }
    /^tasks\[[0-9]+\]\{/ {
      h = $0; sub(/^tasks\[[0-9]+\]\{/, "", h); sub(/\}:.*$/, "", h)
      n = split(h, names, ","); rows = 1; next
    }
    rows && /^  [^ ]/ {
      line = substr($0, 3); L = length(line); i = 1; f = 0
      while (i <= L) {
        c = substr(line, i, 1)
        if (c == "\"") {
          j = i + 1
          while (j <= L) {
            d = substr(line, j, 1)
            if (d == "\\") { j += 2; continue }
            if (d == "\"") break
            j++
          }
          val = substr(line, i, j - i + 1); i = j + 1
        } else {
          rest = substr(line, i); k = index(rest, ",")
          if (k == 0) { val = jesc(rest); i = L + 1 } else { val = jesc(substr(rest, 1, k - 1)); i += k - 1 }
        }
        vals[++f] = val
        if (substr(line, i, 1) == ",") { i++; if (i > L) vals[++f] = "\"\"" }
      }
      if (f != n) { print "PO_NAV_PARSE_ERROR " $0; exit 2 }
      s = "{"
      for (x = 1; x <= n; x++) s = s (x > 1 ? "," : "") "\"" names[x] "\":" vals[x]
      print s "}"
      next
    }
    rows { rows = 0 }
  ' | jq -sc 'map(with_entries(.value |= (if . == "-" then "" else . end)))' \
    || die "cannot read the tasks-axi listing of $file"
}

# A navigator's open decisions on the main home's channel as a JSON array.
decisions_json() {  # <id>
  local f="$STATE/$1.status"
  status_open_decisions "$f" secondmate \
    | jq -Rsc 'split("\n") | map(select(length > 0) | split("\t")
        | {key: .[0], verb: .[1], note: (.[2:] | join("\t"))})'
}

# Past requests (pending-reply records) for every id, as {id: {phase: n}}.
pending_json() {
  local dir="$STATE/pending-replies"
  if [ ! -d "$dir" ]; then printf '{}\n'; return 0; fi
  find "$dir" -maxdepth 1 -type f ! -name '.*' -exec grep -H -E '^(task_id|phase)=' {} + 2>/dev/null \
    | awk '
        { file = $0; sub(/:[^:]*$/, "", file)
          kv = substr($0, length(file) + 2); key = kv; sub(/=.*/, "", key); val = substr(kv, length(key) + 2)
          if (key == "task_id") task[file] = val; else phase[file] = val }
        END { for (f in task) printf "%s\t%s\n", task[f], (f in phase ? phase[f] : "unknown") }' \
    | jq -Rsc 'split("\n") | map(select(length > 0) | split("\t"))
        | reduce .[] as $r ({}; .[$r[0]][$r[1]] += 1)'
}

projects_json() {  # <home>
  local reg="$1/data/projects.md"
  if [ ! -f "$reg" ]; then printf '[]\n'; return 0; fi
  sed -n 's/^- \([A-Za-z0-9._-][A-Za-z0-9._-]*\)\( .*\)\{0,1\}$/\1/p' "$reg" | jq -Rsc 'split("\n") | map(select(length > 0))'
}

file_sha() {  # <file>
  if [ -f "$1" ]; then sha256_stdin < "$1"; else printf ''; fi
}

file_bytes() {  # <file>
  if [ -f "$1" ]; then wc -c < "$1" | tr -d ' '; else printf '0'; fi
}

# The whole task force (or one home) as one snapshot JSON document.
snapshot_json() {  # [only-home]
  local only=${1:-} id home pending ids=() objs="$TMP/homes.jsonl" ident status
  pending=$(pending_json)
  : > "$objs"
  if [ -z "$only" ] || [ "$only" = main ]; then
    jq -nc --arg home "$MAIN_ABS" --argjson items "$(backlog_json "$MAIN_ABS")" \
      --argjson projects "$(projects_json "$MAIN_ABS")" \
      --arg sha "$(file_sha "$(backlog_file "$MAIN_ABS")")" \
      '{id:"main", home:$home, items:$items, projects:$projects, backlog_sha256:$sha,
        decisions: [$items[] | select(.state == "queued" and .held == "yes" and .hold_kind == "captain")
          | {key: .id, verb: "captain-hold", note: .hold_reason}]}' >> "$objs"
  fi
  while IFS= read -r id; do
    [ -n "$id" ] || continue
    [ -z "$only" ] || [ "$only" = "$id" ] || continue
    ids+=("$id")
    ident=$(identity_json "$id")
    home=$(jq -r .home <<<"$ident")
    status="$STATE/$id.status"
    if [ "$(jq -r .route <<<"$ident")" = local ] && [ -d "$home" ]; then
      jq -nc --arg id "$id" --arg home "$home" --argjson ident "$ident" \
        --argjson items "$(backlog_json "$home")" --argjson projects "$(projects_json "$home")" \
        --argjson decisions "$(decisions_json "$id")" --argjson pending "$pending" \
        --arg route_projects "$(secondmate_registry_field "$REG" "$id" projects 2>/dev/null || true)" \
        --arg sha "$(file_sha "$(backlog_file "$home")")" \
        --arg ssha "$(file_sha "$status")" --argjson sbytes "$(file_bytes "$status")" \
        '{id:$id, home:$home, identity:$ident, items:$items, projects:$projects,
          route_projects: ($route_projects | split(",") | map(gsub("^\\s+|\\s+$"; "")) | map(select(length > 0))),
          decisions:$decisions, past_requests: ($pending[$id] // {}), backlog_sha256:$sha,
          status_log: {sha256:$ssha, bytes:$sbytes}}' >> "$objs"
    else
      jq -nc --arg id "$id" --arg home "$home" --argjson ident "$ident" --argjson pending "$pending" \
        '{id:$id, home:$home, identity:$ident, items:[], projects:[], route_projects:[],
          decisions:[], past_requests: ($pending[$id] // {}), unreadable:true}' >> "$objs"
    fi
  done < <(route_ids)
  if [ -n "$only" ] && [ "$only" != main ] && [ "${#ids[@]}" -eq 0 ]; then
    die "no such home: $only (use main or a route id from $REG)"
  fi
  jq -sc --arg main "$MAIN_ABS" --arg at "$(now_utc)" '
    def openitems: [.items[] | select(.state != "done")];
    def drift_for:
      . as $h
      | ($h.items | map(select(.state != "done")) ) as $open
      | ($open | map(select(.held == "yes" and .hold_kind == "captain")) | map(.id)) as $held
      | ($h.decisions | map(.key)) as $keys
      | [ ($h.decisions[]
            | select(.key | test("^captain-hold-.+-[0-9]+$"))
            | (.key | sub("^captain-hold-"; "") | sub("-[0-9]+$"; "")) as $item
            | select(($held | index($item)) == null)
            | {home: $h.id, kind: "decision-without-held-item",
               detail: "open decision \(.key) but \($item) is not held in this home"}),
          ($held[] as $item
            | select(($keys | map(select(. == $item or test("^captain-hold-" + ($item | gsub("[.]"; "[.]")) + "-[0-9]+$"))) | length) == 0)
            | {home: $h.id, kind: "held-item-without-decision",
               detail: "\($item) is held for a decision with none open on the channel"}),
          (if ($h.identity == null) or ($h.identity.agrees == true) then empty
           else {home: $h.id, kind: "identity", detail: ($h.identity.problems | join("; "))} end),
          (($h.route_projects - $h.projects) as $miss | ($h.projects - $h.route_projects) as $extra
            | select(($miss | length) + ($extra | length) > 0)
            | {home: $h.id, kind: "projects",
               detail: "route lists \($miss | join(", ") | if . == "" then "nothing extra" else . end) not in the home registry; home registry has \($extra | join(", ") | if . == "" then "nothing extra" else . end) not on the route"})
        ];
    . as $homes
    | {schema: "po-navigator-inventory.v1", main_home: $main, taken_at: $at,
       homes: $homes,
       drift: (
         [ $homes[] | select(.id != "main") | drift_for[] ]
         + ( [ $homes[] | .id as $hid | openitems[] | {id, home: $hid} ]
             | group_by(.id) | map(select(length > 1))
             | map({home: (map(.home) | join(",")), kind: "duplicate-item",
                    detail: "\(.[0].id) is open in \(map(.home) | join(" and "))"}) ) ) }
  ' "$objs"
}

# ---------------------------------------------------------------------------
# inventory
# ---------------------------------------------------------------------------

render_inventory() {  # reads the snapshot (with .candidates) on stdin
  jq -r '
    def cnt(f): [.items[] | select(f)] | length;
    def pr: (.past_requests // {}) as $p
      | if .id == "main" then "-"
        else "\([$p[]] | add // 0) (\([$p | to_entries[] | select(.key != "resolved") | .value] | add // 0) unresolved)" end;
    def pad(n): tostring | (" " * ([n - length, 0] | max)) + .;
    def rpad(n): tostring | . + (" " * ([n - length, 0] | max));
    "task force inventory, main home \(.main_home), \(.taken_at)",
    ("home" | rpad(14)) + ("open" | pad(6)) + ("in-flight" | pad(11)) + ("queued" | pad(8))
      + ("held" | pad(6)) + ("decisions" | pad(11)) + ("done" | pad(6)) + "  past requests",
    (.homes[] |
      (.id | rpad(14))
      + (cnt(.state != "done") | pad(6)) + (cnt(.state == "in_flight") | pad(11))
      + (cnt(.state == "queued") | pad(8)) + (cnt(.state == "queued" and .held == "yes") | pad(6))
      + (.decisions | length | pad(11)) + (cnt(.state == "done") | pad(6)) + "  " + pr
      + (if .unreadable then "  (not readable: \(.identity.problems | join("; ")))" else "" end)),
    (if (.drift | length) == 0 then "drift: none"
     else "drift (already present):", (.drift[] | "  \(.home): \(.detail)") end),
    (if .candidates == null then empty
     elif (.candidates | length) == 0 then "candidates: none"
     else "candidates (\(.candidates | length)):",
       (.candidates[] | "  \(.home)  \(.id)  \(.state)\(if .held == "yes" then " held:" + .hold_kind else "" end)  repo=\(if .repo == "" then "-" else .repo end)  \(.title)")
     end)
  '
}

cmd_inventory() {
  local json=0 only='' repo='' match='' snap
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --json) json=1 ;;
      --home) shift; only=${1:-}; [ -n "$only" ] || die "--home needs main or a route id" ;;
      --repo) shift; repo=${1:-}; [ -n "$repo" ] || die "--repo needs a repository name" ;;
      --match) shift; match=${1:-}; [ -n "$match" ] || die "--match needs text" ;;
      -h|--help) usage; exit 0 ;;
      *) usage >&2; exit 1 ;;
    esac
    shift
  done
  [ "$only" = main ] || [ -z "$only" ] || valid_id "$only" || die "unsafe home id: $only"
  snapshot_json "$only" > "$TMP/snap.json"
  snap=$(cat "$TMP/snap.json")
  if [ -n "$repo" ] || [ -n "$match" ]; then
    snap=$(jq -c --arg repo "$repo" --arg match "$match" '
      .candidates = [ .homes[] | .id as $h | .items[] | select(.state != "done")
        | select($repo == "" or .repo == $repo)
        | select($match == "" or ((.id + " " + .title) | ascii_downcase | contains($match | ascii_downcase)))
        | . + {home: $h} ]' <<<"$snap")
  fi
  if [ "$json" = 1 ]; then jq . <<<"$snap"; else render_inventory <<<"$snap"; fi
}

# ---------------------------------------------------------------------------
# move
# ---------------------------------------------------------------------------

# Content checksum of a report folder: relative paths and bytes of every
# regular file except hold-pr-policy.json.
tree_sha() {  # <dir>
  (cd "$1" && find . -type f ! -name hold-pr-policy.json -print | LC_ALL=C sort | while IFS= read -r f; do
    printf '%s\n' "$f"; sha256_stdin < "$f"
  done) | sha256_stdin
}

tree_kb() { du -sk "$1" 2>/dev/null | awk '{print $1}'; }

# Lines of an item's body that tasks-axi would not treat as body (a single
# space or tab indent); the same guard bin/fm-backlog-handoff.sh applies.
noncanonical_body_lines() {  # <backlog> <id>
  awk -v key="$2" '
    /^- \[[ x]\] / {
      rest = $0; sub(/^- \[[ x]\] +/, "", rest); id = rest; sub(/[ \t].*/, "", id)
      if (capturing) exit
      if (id == key) capturing = 1
      next
    }
    capturing && /^##[[:space:]]+/ { exit }
    capturing && /^[[:space:]]/ && !/^  / && /[^[:space:]]/ { print }
  ' "$1"
}

show_body() {  # <backlog> <id> -> exact body text
  local out value
  out=$(tasks-axi show "$2" --full --file "$1" --backend markdown 2>&1) || die "cannot show $2 in $1: $out"
  value=$(printf '%s\n' "$out" | sed -n 's/^  body: //p' | head -1)
  case "$value" in
    \"*\") printf '%s' "$value" | jq -j . ;;
    -) ;;
    *) printf '%s' "$value" ;;
  esac
}

reason_decode() {  # <stored reason> -> the reason as bin/fm-captain-hold.sh was given it
  jq -nc --arg r "$1" '{records: [{hold_reason: $r}]}' | fm_hold_reason_decode_stream json | jq -j '.records[0].hold_reason'
}

journal() {  # <step> <detail>
  printf '%s\t%s\t%s\n' "$(now_utc)" "$1" "$2" >> "$JOURNAL" \
    || { printf 'po-navigator: cannot write the journal %s\n' "$JOURNAL" >&2; return 1; }
}

journal_has() {  # <step> <detail>
  [ -f "$JOURNAL" ] && awk -F '\t' -v s="$1" -v d="$2" '$2 == s && $3 == d { found = 1 } END { exit !found }' "$JOURNAL"
}

lock_take() {  # <lockdir>
  fm_lock_acquire_wait_max "$1" 30 >/dev/null 2>&1 || die "could not take lock $1 within 30s; another reorganisation, handoff, or cleanup may be running"
  HELD_LOCKS+=("$1")
}

FROM='' TO='' FROM_HOME='' TO_HOME='' OP='' JOURNAL='' PLAN='' BEFORE='' AFTER='' PLAN_STATE=''

end_checks() {  # <name> -> sets the home path in REPLY
  local name=$1 ident
  if [ "$name" = main ]; then REPLY=$MAIN_ABS; return 0; fi
  valid_id "$name" || refuse "unsafe navigator id: $name"
  unfinished_rename_guard "$name"
  is_route "$name" || refuse "$name is not main or a navigator route in $REG"
  ident=$(identity_json "$name")
  [ "$(jq -r .route <<<"$ident")" = local ] || refuse "$name is a remote navigator; this move handles local routes only (use bin/fm-backlog-handoff.sh for main to remote)"
  [ "$(jq -r .agrees <<<"$ident")" = true ] \
    || refuse "$name's identity records disagree: $(jq -r '.problems | join("; ")' <<<"$ident")"
  REPLY=$(jq -r .home <<<"$ident")
  local file
  file=$(backlog_file "$REPLY")
  if [ -L "$file" ] || { [ -e "$file" ] && [ ! -f "$file" ]; }; then refuse "$name's backlog is not a regular file: $file"; fi
}

# An unfinished rename (a journal with no complete row) owns both its names
# until it is resumed: refuse any other operation that names either one.
unfinished_rename_guard() {  # <name> [<journal to skip>]
  local j p
  for j in "$OPDIR"/rename-*.journal; do
    [ -f "$j" ] && [ "$j" != "${2:-}" ] || continue
    awk -F '\t' '$2 == "complete" { found = 1 } END { exit found }' "$j" || continue
    p="${j%.journal}.plan.json"
    { [ -f "$p" ] && jq -e --arg n "$1" '.old == $n or .new == $n' "$p" >/dev/null 2>&1; } || continue
    refuse "$1 is named by the unfinished rename $(basename "$j" .journal); resume it first with: bin/po-navigator.sh rename $(jq -r .old "$p") $(jq -r .new "$p")"
  done
}

items_key() {  # <item>... -> 8-hex digest of the sorted set
  printf '%s\n' "$@" | LC_ALL=C sort -u | sha256_stdin | cut -c1-8
}

# Compute the plan JSON from the before snapshot and live reads; refuse on any
# failed precondition. Writes nothing outside $TMP.
make_plan() {  # <before.json> <item>...
  local before=$1 item fb tb rehearse_from rehearse_to out body names name src dst ssha dsha
  shift
  fb=$(backlog_file "$FROM_HOME")
  tb=$(backlog_file "$TO_HOME")
  local from_items to_items
  from_items=$(jq -c --arg h "$FROM" '.homes[] | select(.id == $h) | .items' "$before")
  to_items=$(jq -c --arg h "$TO" '.homes[] | select(.id == $h) | .items' "$before")
  local problems=() in_to=() not_from=()
  for item in "$@"; do
    local st
    st=$(jq -r --arg i "$item" 'map(select(.id == $i)) | .[0].state // ""' <<<"$from_items")
    if jq -e --arg i "$item" 'any(.[]; .id == $i)' <<<"$to_items" >/dev/null; then in_to+=("$item"); fi
    case "$st" in
      queued) ;;
      in_flight) problems+=("$item is in flight in $FROM; only queued work moves") ;;
      done) problems+=("$item is Done in $FROM; Done records stay with their home") ;;
      '') not_from+=("$item") ;;
      *) problems+=("$item is $st in $FROM") ;;
    esac
  done
  if [ "${#not_from[@]}" -eq "$#" ] && [ "${#in_to[@]}" -eq "$#" ]; then
    PLAN_STATE=already-moved
    return 0
  fi
  [ "${#not_from[@]}" -eq 0 ] || problems+=("not in $FROM's backlog: ${not_from[*]}")
  [ "${#in_to[@]}" -eq 0 ] || problems+=("already in $TO's backlog: ${in_to[*]}")
  if [ "${#problems[@]}" -gt 0 ]; then
    printf '%s\n' "${problems[@]}" | sed 's/^/  - /' >&2
    refuse "nothing was moved"
  fi
  # Repos registered in <to>.
  local to_projects
  to_projects=$(jq -c --arg h "$TO" '.homes[] | select(.id == $h) | .projects' "$before")
  while IFS=$'\t' read -r item repo; do
    [ -n "$repo" ] || continue
    jq -e --arg r "$repo" 'index($r) != null' <<<"$to_projects" >/dev/null \
      || problems+=("$TO has no $repo project for $item yet; add it to $TO first (project-management skill)")
  done < <(jq -r --argjson ids "$(printf '%s\n' "$@" | jq -Rsc 'split("\n") | map(select(length > 0))')" \
    '.[] | select(.id as $i | $ids | index($i)) | [.id, .repo] | @tsv' <<<"$from_items")
  # Unresolved past requests on a navigator <from>.
  if [ "$FROM" != main ]; then
    local unresolved
    unresolved=$(jq -r --arg h "$FROM" '.homes[] | select(.id == $h) | .past_requests | to_entries | map(select(.key != "resolved") | .value) | add // 0' "$before")
    [ "$unresolved" = 0 ] || problems+=("$FROM has $unresolved unresolved past request(s); let them resolve first")
  fi
  # Body indentation.
  for item in "$@"; do
    out=$(noncanonical_body_lines "$fb" "$item")
    [ -z "$out" ] || problems+=("$item has a body line not indented by two spaces: $(printf '%s' "$out" | head -1)")
  done
  if [ "${#problems[@]}" -gt 0 ]; then
    printf '%s\n' "${problems[@]}" | sed 's/^/  - /' >&2
    refuse "nothing was moved"
  fi
  # Rehearse the atomic move on scratch copies; tasks-axi owns dependency closure.
  rehearse_from="$TMP/rehearse-from.md"
  rehearse_to="$TMP/rehearse-to.md"
  cp -p -- "$fb" "$rehearse_from"
  if [ -f "$tb" ]; then cp -p -- "$tb" "$rehearse_to"; else printf '## In flight\n\n## Queued\n\n## Done\n' > "$rehearse_to"; fi
  out=$(tasks-axi mv "$@" --file "$rehearse_from" --to "$rehearse_to" --backend markdown 2>&1) \
    || refuse "the backlog move would fail, nothing was moved: $(printf '%s' "$out" | tr '\n' ' ')"
  # Report folders.
  local folders='[]' route_list
  route_list=$(route_ids | jq -Rsc 'split("\n") | map(select(length > 0))')
  for item in "$@"; do
    body=$(show_body "$fb" "$item")
    names=$( { printf '%s\n' "$item"; printf '%s\n' "$body" | grep -oE 'data/[A-Za-z0-9._-]+/' | sed 's#^data/##; s#/$##'; } | LC_ALL=C sort -u)
    while IFS= read -r name; do
      [ -n "$name" ] || continue
      case "$name" in .*|handoff|po-navigator|navigators) continue ;; esac
      jq -e --arg n "$name" 'index($n) != null' <<<"$route_list" >/dev/null && continue
      if jq -e --arg n "$name" 'any(.[]; .name == $n)' <<<"$folders" >/dev/null; then
        folders=$(jq -c --arg n "$name" --arg i "$item" 'map(if .name == $n then .items += [$i] else . end)' <<<"$folders")
        continue
      fi
      src="$FROM_HOME/data/$name"
      [ -d "$src" ] && [ ! -L "$src" ] || continue
      if [ -n "$(find "$src" -type l -print | head -1)" ]; then
        refuse "report folder data/$name in $FROM contains a symbolic link; copy it by hand or remove the link"
      fi
      ssha=$(tree_sha "$src")
      dst="$TO_HOME/data/$name"
      dsha=''
      if [ -e "$dst" ] || [ -L "$dst" ]; then
        [ -d "$dst" ] && [ ! -L "$dst" ] || refuse "data/$name exists in $TO and is not a folder"
        dsha=$(tree_sha "$dst")
        [ "$dsha" = "$ssha" ] || refuse "data/$name already exists in $TO with different contents; nothing was moved"
      fi
      folders=$(jq -c --arg n "$name" --arg i "$item" --arg s "$ssha" --argjson kb "$(tree_kb "$src")" \
        --argjson present "$([ -n "$dsha" ] && echo true || echo false)" \
        '. + [{name:$n, items:[$i], sha256:$s, kb:$kb, already_present:$present}]' <<<"$folders")
    done <<<"$names"
  done
  # Decisions.
  local from_decisions holds='[]' closes='[]' rec held kind until stored raised fwd reason
  from_decisions=$(jq -c --arg h "$FROM" '.homes[] | select(.id == $h) | .decisions' "$before")
  for item in "$@"; do
    rec=$(jq -c --arg i "$item" 'map(select(.id == $i)) | .[0]' <<<"$from_items")
    held=$(jq -r .held <<<"$rec"); kind=$(jq -r .hold_kind <<<"$rec")
    until=$(jq -r .hold_until <<<"$rec"); stored=$(jq -r .hold_reason <<<"$rec")
    if [ "$FROM" = main ]; then
      if [ "$held" = yes ] && [ "$kind" = captain ] && [ "$TO" != main ]; then
        reason=$(reason_decode "$stored")
        holds=$(jq -c --arg i "$item" --arg r "$reason" --arg u "$until" \
          '. + [{item:$i, reason:$r, until:$u, why:"held in main"}]' <<<"$holds")
      fi
      continue
    fi
    fwd=$(jq -c --arg i "$item" '[.[] | select(.key | startswith("captain-hold-" + $i + "-")) | select(.key | ltrimstr("captain-hold-" + $i + "-") | test("^[0-9]+$"))]' <<<"$from_decisions")
    raised=$(jq -c --arg i "$item" '[.[] | select(.key == $i)]' <<<"$from_decisions")
    if [ "$(jq length <<<"$raised")" -gt 0 ]; then
      if [ "$held" = yes ] && [ "$kind" = captain ]; then
        refuse "$item is held for a decision and also has a separate open decision [key=$item] on $FROM's channel; answer or reconcile one first"
      fi
      if [ "$held" = yes ]; then
        refuse "$item is held as $kind and also has an open decision [key=$item] on $FROM's channel; settle one first"
      fi
      reason="$(jq -r '.[0].note' <<<"$raised") (raised by $FROM as decision $item; moved to $TO on $(date -u +%Y-%m-%d))"
      holds=$(jq -c --arg i "$item" --arg r "$reason" \
        '. + [{item:$i, reason:$r, until:"", why:"raised decision"}]' <<<"$holds")
      closes=$(jq -c --argjson r "$raised" --arg i "$item" '. + ($r | map({key, item:$i}))' <<<"$closes")
    fi
    if [ "$(jq length <<<"$fwd")" -gt 0 ]; then
      closes=$(jq -c --argjson r "$fwd" --arg i "$item" '. + ($r | map({key, item:$i}))' <<<"$closes")
      if [ "$TO" != main ] && [ "$held" = yes ] && [ "$kind" = captain ]; then
        reason=$(reason_decode "$stored")
        holds=$(jq -c --arg i "$item" --arg r "$reason" --arg u "$until" \
          '. + [{item:$i, reason:$r, until:$u, why:"forwarded hold"}]' <<<"$holds")
      fi
    fi
  done
  PLAN_STATE=planned
  jq -nc --arg op "$OP" --arg from "$FROM" --arg to "$TO" --arg fh "$FROM_HOME" --arg th "$TO_HOME" \
    --argjson folders "$folders" --argjson holds "$holds" --argjson closes "$closes" \
    --arg date "$(date -u +%Y-%m-%d)" --argjson items "$(printf '%s\n' "$@" | jq -Rsc 'split("\n") | map(select(length > 0))')" \
    '{schema:"po-navigator-move-plan.v1", op:$op, from:$from, to:$to, from_home:$fh, to_home:$th,
      date:$date, items:$items, folders:$folders, holds:$holds, closes:$closes}'
}

# Decisions that end up open in <to> because of the move: one per planned hold,
# plus (to main) each captain-held item that already carries its own hold.
render_plan() {  # <plan> <before>
  jq -r --slurpfile b "$2" '
    . as $p | ($b[0].homes[] | select(.id == $p.from) | .items) as $fi
    | def st($i): ($fi[] | select(.id == $i)) as $r
        | if $r.held == "yes" then "held" + (if $r.hold_kind == "captain" then " for a decision" else " (" + $r.hold_kind + ")" end)
            + (if $r.hold_until != "" then ", until " + $r.hold_until else "" end) else "queued" end;
    "plan \($p.op): move \($p.items | length) item(s) from \($p.from) to \($p.to)",
    "  items: \([$p.items[] | "\(.) (\(st(.)))"] | join(", "))",
    (if ($p.closes | length) == 0 then "  decisions closing on \($p.from): none"
     else "  decisions closing on \($p.from): \([$p.closes[].key] | join(", "))" end),
    (if ($p.holds | length) == 0 then "  decisions opening in \($p.to): none beyond holds that travel with their items"
     else "  decisions opening in \($p.to): \([$p.holds[] | "\(.item) (\(.why))"] | join(", "))" end),
    (if ($p.folders | length) == 0 then "  report folders: none"
     else "  report folders copied to \($p.to): \([$p.folders[] | "data/\(.name)/ (\(.kb)K\(if .already_present then ", already there" else "" end))"] | join(", "))" end),
    "  records written: \($p.from_home)/data/backlog.md, \($p.to_home)/data/backlog.md"
      + (if ($p.closes | length) > 0 then ", the main home state/\($p.from).status" else "" end)
      + (if ($p.holds | length) > 0 and $p.to != "main" then ", the main home state/\($p.to).status (through the hold)" else "" end)
      + ", state/po-navigator/\($p.op).{journal,plan.json,before.json,after.json}"
  ' "$1"
}

verify_move() {  # <plan> <before> <after> -> failures on stdout, notes on fd 3
  jq -r --slurpfile b "$2" --slurpfile a "$3" '
    . as $p | $b[0] as $B | $a[0] as $A
    | def home($s; $h): $s.homes[] | select(.id == $h);
      def openids($s; $h): [home($s; $h).items[] | select(.state != "done") | .id] | sort;
      def doneids($s; $h): [home($s; $h).items[] | select(.state == "done") | .id] | sort;
      def rec($s; $h; $i): home($s; $h).items[] | select(.id == $i);
      def keys($s; $h): [home($s; $h).decisions[].key] | sort;
      ($p.items | sort) as $M
    | ($p.holds | map(.item)) as $H
    | [
        (if openids($A; $p.from) != (openids($B; $p.from) - $M | sort) then
          "\($p.from) open items are not exactly the before set minus the moved items" else empty end),
        (if openids($A; $p.to) != ((openids($B; $p.to) + $M) | sort) then
          "\($p.to) open items are not exactly the before set plus the moved items" else empty end),
        (if doneids($A; $p.from) != doneids($B; $p.from) then "\($p.from) Done records changed" else empty end),
        (if doneids($A; $p.to) != doneids($B; $p.to) then "\($p.to) Done records changed" else empty end),
        ($M[] as $i
          | ([$A.homes[] | select(any(.items[]; .id == $i and .state != "done")) | .id]) as $where
          | if ($where | length) != 1 then "\($i) is open in \($where | length) homes after the move" else empty end),
        ($M[] as $i | rec($B; $p.from; $i) as $old | (rec($A; $p.to; $i) // null) as $new
          | if $new == null then "\($i) is missing from \($p.to)"
            elif $new.state != $old.state then "\($i) changed state \($old.state) -> \($new.state)"
            elif ($H | index($i)) != null and $old.held != "yes" then
              (if $new.held != "yes" or $new.hold_kind != "captain" then "\($i) did not gain its planned hold" else empty end)
            elif [$new.held, $new.hold_kind, $new.hold_until, $new.hold_reason] != [$old.held, $old.hold_kind, $old.hold_until, $old.hold_reason] then
              "\($i) hold changed in transit" else empty end),
        (if keys($A; $p.from) != (keys($B; $p.from) - (if $p.from == "main" then $M else [$p.closes[].key] end) | sort) then
          "\($p.from) open decisions are not exactly the before set minus the closed keys" else empty end),
        ( (keys($A; $p.to) - keys($B; $p.to)) as $gained | (keys($B; $p.to) - keys($A; $p.to)) as $lost
          | ( if $p.to == "main" then [ $M[] | select(rec($A; "main"; .) | .held == "yes" and .hold_kind == "captain") ] | sort
              else [ $H[] as $i | $gained[] | select(startswith("captain-hold-" + $i + "-") and (ltrimstr("captain-hold-" + $i + "-") | test("^[0-9]+$"))) ] | sort end ) as $expected
          | if ($lost | length) > 0 then "\($p.to) lost open decisions: \($lost | join(", "))"
            elif $gained != $expected then "\($p.to) gained decisions \($gained | join(", ") | if . == "" then "none" else . end); expected \($expected | join(", ") | if . == "" then "none" else . end)"
            elif $p.to != "main" and ($expected | length) != ($H | length) then "\($p.to) did not open one decision per planned hold"
            else empty end ),
        (if (home($B; $p.from).past_requests // {}) != (home($A; $p.from).past_requests // {}) then "\($p.from) past requests changed" else empty end),
        (if (home($B; $p.to).past_requests // {}) != (home($A; $p.to).past_requests // {}) then "\($p.to) past requests changed" else empty end),
        ($B.homes[] | select(.id != "main") | .id as $h | home($A; $h) as $x
          | if ($x.identity // {}) != (.identity // {}) then "\($h) identity records changed" else empty end)
      ] | .[]
  ' "$1"
}

move_notes() {  # <plan> <before> <after>: homes other than from/to that changed on their own
  jq -r --slurpfile b "$2" --slurpfile a "$3" '
    . as $p | $b[0].homes[] | select(.id != $p.from and .id != $p.to) as $h
    | ($a[0].homes[] | select(.id == $h.id)) as $x
    | if ($h.items != $x.items) or ($h.decisions != $x.decisions) then
        "note: \($h.id) changed during the move through its own work, not this operation" else empty end
  ' "$1"
}

move_outcome() {  # <plan> <after>
  jq -r --slurpfile a "$2" '
    . as $p | def h($i): $a[0].homes[] | select(.id == $i);
      def q($i): [h($i).items[] | select(.state == "queued")] | length;
    "moved \($p.items | length) item(s) from \($p.from) to \($p.to): \($p.from) now has \(q($p.from)) queued, \($p.to) has \(q($p.to)); "
    + "open decisions \($p.from) \(h($p.from).decisions | length), \($p.to) \(h($p.to).decisions | length); "
    + "\($p.folders | map(select(.already_present | not)) | length) report folder(s) copied; nothing lost (verified)"
  ' "$1"
}

append_body_note() {  # <backlog> <item> <note>
  local file=$1 item=$2 line=$3 body out
  body=$(show_body "$file" "$item")
  case "$body" in *"$line"*) return 0 ;; esac
  if [ -n "$body" ]; then
    printf '%s\n\n%s\n' "$body" "$line" > "$TMP/body"
  else
    printf '%s\n' "$line" > "$TMP/body"
  fi
  out=$(tasks-axi update "$item" --body-file "$TMP/body" --file "$file" --backend markdown 2>&1) \
    || { printf 'po-navigator: could not note %s: %s\n' "$item" "$out" >&2; return 1; }
}

run_hold() {  # <home> <item> <reason> <until>
  local home=$1 item=$2 reason=$3 until=$4 out
  local args=(hold "$item" --reason "$reason")
  [ -z "$until" ] || args+=(--until "$until")
  out=$(cd "$home" && env -u FM_STATE_OVERRIDE -u FM_DATA_OVERRIDE -u FM_CONFIG_OVERRIDE \
    FM_HOME="$home" FM_ROOT_OVERRIDE="$FM_ROOT" "$SCRIPT_DIR/fm-captain-hold.sh" "${args[@]}" 2>&1) \
    || { printf 'po-navigator: hold of %s in %s failed: %s\n' "$item" "$home" "$out" >&2; return 1; }
  case "$out" in *actionable:*) printf 'po-navigator: hold of %s in %s did not publish: %s\n' "$item" "$home" "$out" >&2; return 1 ;; esac
}

wake_receiver() {  # <plan>
  local to items meta out
  to=$(jq -r .to "$PLAN")
  [ "$to" != main ] || return 0
  items=$(jq -r '.items | join(", ")' "$PLAN")
  meta="$STATE/$to.meta"
  if [ ! -f "$meta" ] || [ -L "$meta" ] || [ "$(sed -n 's/^kind=//p' "$meta" | tail -1)" != secondmate ]; then
    printf 'note: %s has no live endpoint record, so it was not told; it sees the items at its next session start\n' "$to"
    return 0
  fi
  if journal_has wake sent; then return 0; fi
  if out=$(FM_HOME="$FM_HOME" FM_ROOT_OVERRIDE="$FM_ROOT" "${PO_NAVIGATOR_SEND:-$SCRIPT_DIR/fm-send.sh}" "$to" \
    "Work moved into your backlog from $(jq -r .from "$PLAN"): $items. Run bin/fm-session-start.sh now, then reconcile these items; held items stay held for their decision." 2>&1); then
    journal wake sent || true
    printf 'told %s about the moved items\n' "$to"
  else
    warn "the move is verified, but telling $to failed: $(printf '%s' "$out" | tail -1)"
  fi
}

execute_plan() {
  local fb tb from to item name src dst stage line rc
  from=$(jq -r .from "$PLAN"); to=$(jq -r .to "$PLAN")
  fb=$(backlog_file "$FROM_HOME"); tb=$(backlog_file "$TO_HOME")
  items=()
  while IFS= read -r item; do items+=("$item"); done < <(jq -r '.items[]' "$PLAN")
  # 2. the atomic backlog move.
  if ! journal_has step items-moved; then
    local n_from=0 n_to=0 out
    for item in "${items[@]}"; do
      tasks-axi show "$item" --file "$fb" --backend markdown >/dev/null 2>&1 && n_from=$((n_from + 1))
      [ -f "$tb" ] && tasks-axi show "$item" --file "$tb" --backend markdown >/dev/null 2>&1 && n_to=$((n_to + 1))
    done
    if [ "$n_from" -eq "${#items[@]}" ] && [ "$n_to" -eq 0 ]; then
      [ -f "$tb" ] || { mkdir -p "${tb%/*}" && printf '## In flight\n\n## Queued\n\n## Done\n' > "$tb"; } || return 1
      out=$(tasks-axi mv "${items[@]}" --file "$fb" --to "$tb" --backend markdown 2>&1) \
        || { printf 'po-navigator: backlog move failed, nothing moved: %s\n' "$out" >&2; return 1; }
    elif [ "$n_to" -ne "${#items[@]}" ] || [ "$n_from" -ne 0 ]; then
      printf 'po-navigator: the items are split between %s and %s; resolve that by hand before resuming\n' "$from" "$to" >&2
      return 1
    fi
    journal step items-moved || return 1
  fi
  # 3. report folders, staged beside the target and renamed into place.
  while IFS= read -r name; do
    [ -n "$name" ] || continue
    journal_has folder "$name" && continue
    src="$FROM_HOME/data/$name"; dst="$TO_HOME/data/$name"
    if [ -d "$dst" ]; then
      [ "$(tree_sha "$dst")" = "$(tree_sha "$src")" ] \
        || { printf 'po-navigator: data/%s in %s differs from the source\n' "$name" "$to" >&2; return 1; }
    else
      mkdir -p "$TO_HOME/data" || return 1
      stage=$(mktemp -d "$TO_HOME/data/.po-navigator-stage.XXXXXX") || return 1
      if ! (cd "$src" && find . -type f ! -name hold-pr-policy.json -print | while IFS= read -r f; do
          mkdir -p "$stage/${f%/*}" && cp -p -- "$src/$f" "$stage/$f" || exit 1
        done) || ! mv -- "$stage" "$dst"; then
        rm -rf -- "$stage"
        printf 'po-navigator: could not copy data/%s into %s\n' "$name" "$to" >&2
        return 1
      fi
    fi
    journal folder "$name" || return 1
  done < <(jq -r '.folders[].name' "$PLAN")
  # 4. body provenance notes.
  local folders_text
  for item in "${items[@]}"; do
    journal_has note "$item" && continue
    folders_text=$(jq -r --arg i "$item" '[.folders[] | select(.items | index($i)) | "data/" + .name + "/"]
      | if length == 0 then "no report folders copied" else "copied report folders: " + join(", ") end' "$PLAN")
    line="Moved from $from to $to on $(jq -r .date "$PLAN") (po-navigator $OP); $folders_text."
    append_body_note "$tb" "$item" "$line" || return 1
    journal note "$item" || return 1
  done
  # 5. open each moving decision in <to>.
  local n i
  n=$(jq '.holds | length' "$PLAN")
  for ((i = 0; i < n; i++)); do
    item=$(jq -r ".holds[$i].item" "$PLAN")
    journal_has hold "$item" && continue
    run_hold "$TO_HOME" "$item" "$(jq -r ".holds[$i].reason" "$PLAN")" "$(jq -r ".holds[$i].until" "$PLAN")" || return 1
    journal hold "$item" || return 1
  done
  # 6. close each moved key on <from>'s channel as this home's own bookkeeping.
  if ! journal_has step keys-closed; then
    local open lines=() key status="$STATE/$from.status"
    open=$(status_open_decisions "$status" secondmate | cut -f1)
    while IFS= read -r key; do
      [ -n "$key" ] || continue
      printf '%s\n' "$open" | grep -qxF -- "$key" || continue
      lines+=("resolved [key=$key]: moved to $to with its item by po-navigator $OP")
    done < <(jq -r '.closes[].key' "$PLAN")
    if [ "${#lines[@]}" -gt 0 ]; then
      rc=0
      fm_wake_status_append_self_announced "$STATE" "$status" "${lines[@]}" || rc=$?
      [ "$rc" -ne 2 ] || { printf 'po-navigator: could not close the moved decisions on %s\n' "$status" >&2; return 1; }
    fi
    journal step keys-closed || return 1
  fi
}

cmd_move() {
  local dry=0 args=() item
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --dry-run) dry=1 ;;
      -h|--help) usage; exit 0 ;;
      -*) usage >&2; exit 1 ;;
      *) args+=("$1") ;;
    esac
    shift
  done
  [ "${#args[@]}" -ge 3 ] || { usage >&2; exit 1; }
  FROM=${args[0]}; TO=${args[1]}
  local items=()
  while IFS= read -r item; do items+=("$item"); done < <(printf '%s\n' "${args[@]:2}" | awk '!seen[$0]++')
  for item in "${items[@]}"; do valid_id "$item" || refuse "unsafe item id: $item"; done
  [ "$FROM" != "$TO" ] || refuse "from and to are the same home: $FROM"
  if [ "$dry" = 0 ] && { [ -e "$STATE/.afk" ] || [ -e "$STATE/.afk-contract" ]; }; then
    refuse "the away or quiet posture is on; reorganise from an attended session"
  fi
  if fm_pf_relay_active "$MAIN_ABS"; then
    refuse "Relay is enabled in the main home; this move does not rebind public commitments yet"
  fi
  end_checks "$FROM"; FROM_HOME=$REPLY
  end_checks "$TO"; TO_HOME=$REPLY
  [ "$FROM_HOME" != "$TO_HOME" ] || refuse "$FROM and $TO resolve to the same home"
  [ -f "$(backlog_file "$FROM_HOME")" ] || refuse "$FROM has no backlog at $(backlog_file "$FROM_HOME")"

  local key base existing=''
  key=$(items_key "${items[@]}")
  base="move-$FROM-$TO"
  if [ "$dry" = 0 ]; then
    lock_take "$STATE/.po-navigator-move.lock"
    lock_take "$(secondmate_registry_lock_path "$STATE")"
    [ "$FROM" = main ] || lock_take "$STATE/.backlog-handoff-$FROM.lock"
    [ "$TO" = main ] || lock_take "$STATE/.backlog-handoff-$TO.lock"
  fi
  # An unfinished operation over the same ends and items resumes.
  local j
  for j in "$OPDIR/$base"-*-"$key".journal "$OPDIR/$base"-*-"$key"-[0-9]*.journal; do
    [ -f "$j" ] || continue
    awk -F '\t' '$2 == "complete" { found = 1 } END { exit found }' "$j" && existing=$j
  done
  if [ -n "$existing" ]; then
    OP=$(basename "$existing" .journal)
  else
    OP="$base-$(date -u +%Y%m%d)-$key"
    local n=2
    while [ -e "$OPDIR/$OP.journal" ]; do OP="$base-$(date -u +%Y%m%d)-$key-$n"; n=$((n + 1)); done
  fi
  JOURNAL="$OPDIR/$OP.journal"; PLAN="$OPDIR/$OP.plan.json"
  BEFORE="$OPDIR/$OP.before.json"; AFTER="$OPDIR/$OP.after.json"

  if [ -n "$existing" ] && [ "$dry" = 1 ]; then
    printf 'dry run: operation %s is unfinished; re-run without --dry-run to resume it\n' "$OP"
    exit 0
  fi
  if [ -n "$existing" ]; then
    [ -f "$PLAN" ] && [ -f "$BEFORE" ] || die "operation $OP has a journal but no plan or snapshot; inspect $OPDIR"
    printf 'resuming %s from its journal\n' "$OP"
  else
    local before_tmp="$TMP/before.json"
    snapshot_json > "$before_tmp"
    make_plan "$before_tmp" "${items[@]}" > "$TMP/plan.json"
    if [ "$PLAN_STATE" = already-moved ]; then
      printf 'already in place: %s are in %s and not in %s; nothing changed\n' "${items[*]}" "$TO" "$FROM"
      exit 0
    fi
    local drift
    drift=$(jq -r --arg f "$FROM" --arg t "$TO" '.drift[] | select(.home | split(",") | index($f) or index($t)) | "  \(.home): \(.detail)"' "$before_tmp")
    if [ "$dry" = 1 ]; then
      render_plan "$TMP/plan.json" "$before_tmp"
      [ -z "$drift" ] || printf 'already present before this operation (left as found):\n%s\n' "$drift"
      printf 'dry run: nothing was changed\n'
      exit 0
    fi
    mkdir -p "$OPDIR"
    cp -- "$before_tmp" "$BEFORE"
    cp -- "$TMP/plan.json" "$PLAN"
    journal step planned
    render_plan "$PLAN" "$BEFORE"
    [ -z "$drift" ] || printf 'already present before this operation (left as found):\n%s\n' "$drift"
  fi
  FROM_HOME=$(jq -r .from_home "$PLAN"); TO_HOME=$(jq -r .to_home "$PLAN")

  CHANGED=1
  execute_plan
  snapshot_json > "$AFTER"
  local failures
  if ! failures=$(verify_move "$PLAN" "$BEFORE" "$AFTER"); then
    journal verify error || true
    printf 'po-navigator: %s changed records but could not be verified; journal %s\n' "$OP" "$JOURNAL" >&2
    exit 3
  fi
  move_notes "$PLAN" "$BEFORE" "$AFTER"
  if [ -n "$failures" ]; then
    journal verify failed
    printf 'po-navigator: the move changed records but the counts do not add up:\n' >&2
    printf '%s\n' "$failures" | sed 's/^/  - /' >&2
    printf 'po-navigator: journal %s, snapshots %s and %s\n' "$JOURNAL" "$BEFORE" "$AFTER" >&2
    exit 3
  fi
  journal verify passed
  journal complete "$OP"
  CHANGED=0
  release_locks
  move_outcome "$PLAN" "$AFTER"
  wake_receiver
  jq -r --slurpfile a "$AFTER" '
    . as $p | ($a[0].homes[] | select(.id == $p.to)) as $t
    | if $p.to == "main" then empty else
        ([$t.items[] | select(.state != "done") | .repo | select(. != "")] | unique - $t.route_projects) as $gap
        | if ($gap | length) > 0 then "routing: \($p.to)'"'"'s route does not list \($gap | join(", ")); update its projects: and scope under the secondmate-provisioning skill" else empty end
      end' "$PLAN"
}

# ---------------------------------------------------------------------------
# rename
# ---------------------------------------------------------------------------

OLD='' NEW='' NAV_HOME=''
RESERVED_NAMES="main firstmate spotter default secondmate navigator"
ALIASES="$DATA/navigator-aliases.md"

# Lifecycle and theme helpers are loaded only by rename, so inventory and move
# keep their small dependency surface.
rename_libs() {
  # shellcheck source=bin/fm-secondmate-liveness-lib.sh
  . "$SCRIPT_DIR/fm-secondmate-liveness-lib.sh"
}

# Main-home state entries (top level) keyed by <id>, one basename per line:
# <id>.* and .<id>.*, plus the prefixed shapes upstream writes for a mate.
# Lock paths and their owner and steal companions are never listed; they are
# held, not carried.
state_keyed_entries() {  # <id>
  local id=$1 path base
  for path in "$STATE"/* "$STATE"/.[!.]*; do
    [ -e "$path" ] || [ -L "$path" ] || continue
    base=${path##*/}
    case "$base" in
      *.lock|*.lock.owner.*|*.lock.steal|*.lock.steal.*) continue ;;
      "$id".*|".$id".*|".seen-${id}_"*|".hb-surfaced-$id"|".secondmate-relaunch-$id"|".secondmate-relaunch-bound-$id"|\
      ".secondmate-wake-stall-$id"|".secondmate-wake-progress-$id"|".secondmate-wake-ring-$id"|".paused-overdue-$id"|\
      ".backlog-handoff-$id".*|".remote-inherit-$id".*|".remote-handoff-$id".*|".review-park-closed-$id")
        printf '%s\n' "$base" ;;
    esac
  done | LC_ALL=C sort
}

# Every main-home path that names <id> as a navigator: the keyed state
# entries, the nested per-mate entries, request records, the presentation
# cursor row, the charter folder, pins, a handoff outbox, and the route. One
# "<kind>\t<relative path or description>" line each; empty means nothing in
# main is named <id> (the alias table aside).
named_records() {  # <id>
  local id=$1 base f
  while IFS= read -r base; do
    [ -n "$base" ] && printf 'state\tstate/%s\n' "$base"
  done < <(state_keyed_entries "$id")
  for f in ".secondmate-wake-stall-receipts/$id" ".secondmate-nudge-pending/$id.pending" "remote-replies/$id.caught-up" \
    ".fm-inherited-config-reread-retry/$id"; do
    { [ -e "$STATE/$f" ] || [ -L "$STATE/$f" ]; } && printf 'state\tstate/%s\n' "$f"
  done
  if [ -d "$STATE/pending-replies" ]; then
    grep -lx -F -- "task_id=$id" "$STATE/pending-replies"/* 2>/dev/null | while IFS= read -r f; do
      printf 'request\tstate/pending-replies/%s\n' "${f##*/}"
    done
  fi
  [ -f "$STATE/.status-presentation-cursor" ] && awk -F '\t' -v id="$id" '$1 == id { f = 1 } END { exit !f }' "$STATE/.status-presentation-cursor" \
    && printf 'cursor-row\tstate/.status-presentation-cursor row %s\n' "$id"
  { [ -e "$DATA/$id" ] || [ -L "$DATA/$id" ]; } && printf 'data\tdata/%s\n' "$id"
  { [ -e "$DATA/handoff/$id.outbox.md" ] || [ -L "$DATA/handoff/$id.outbox.md" ]; } && printf 'outbox\tdata/handoff/%s.outbox.md\n' "$id"
  [ -f "$FM_HOME/config/secondmate-harness" ] && grep -qE "$(pin_ere "$id")" "$FM_HOME/config/secondmate-harness" \
    && printf 'pin\tconfig/secondmate-harness mate %s\n' "$id"
  { [ -e "$FM_HOME/config/secondmate-accounts/$id" ] || [ -L "$FM_HOME/config/secondmate-accounts/$id" ]; } \
    && printf 'pin\tconfig/secondmate-accounts/%s\n' "$id"
  is_route "$id" && printf 'route\tdata/secondmates.md route %s\n' "$id"
  return 0
}

# The records a rename carries from <old> to <new>, as JSON:
# [{action: move|drop, from, to}] with paths relative to the main home.
carry_plan_json() {  # <old> <new>
  local old=$1 new=$2 base rest dst action
  {
    while IFS= read -r base; do
      [ -n "$base" ] || continue
      case "$base" in
        "$old".claude-settings.json|"$old".git-hooks|".$old".branch-outcome-index|"$old".composer-dialog)
          action=drop dst='' ;;
        "$old".*) rest=${base#"$old"}; action=move dst="$new$rest" ;;
        ".$old".*) rest=${base#".$old"}; action=move dst=".$new$rest" ;;
        ".seen-${old}_"*) rest=${base#".seen-${old}_"}; action=move dst=".seen-${new}_$rest" ;;
        *) rest=${base%"$old"}; action=move dst="$rest$new" ;;
      esac
      printf '%s\tstate/%s\t%s\n' "$action" "$base" "${dst:+state/$dst}"
    done < <(state_keyed_entries "$old")
    [ ! -e "$STATE/.secondmate-wake-stall-receipts/$old" ] \
      || printf 'move\tstate/.secondmate-wake-stall-receipts/%s\tstate/.secondmate-wake-stall-receipts/%s\n' "$old" "$new"
    [ ! -e "$STATE/remote-replies/$old.caught-up" ] \
      || printf 'move\tstate/remote-replies/%s.caught-up\tstate/remote-replies/%s.caught-up\n' "$old" "$new"
    [ ! -d "$STATE/.fm-inherited-config-reread-retry/$old" ] \
      || printf 'move\tstate/.fm-inherited-config-reread-retry/%s\tstate/.fm-inherited-config-reread-retry/%s\n' "$old" "$new"
    [ ! -e "$DATA/$old" ] || printf 'move\tdata/%s\tdata/%s\n' "$old" "$new"
    [ ! -e "$FM_HOME/config/secondmate-accounts/$old" ] \
      || printf 'move\tconfig/secondmate-accounts/%s\tconfig/secondmate-accounts/%s\n' "$old" "$new"
  } | jq -Rsc 'split("\n") | map(select(length > 0) | split("\t") | {action: .[0], from: .[1], to: .[2]})'
}

# Origin owners of every clone under <home>/projects, one lowercase name per line.
origin_owners() {  # <home>
  local d url
  for d in "$1"/projects/*/; do
    [ -d "$d" ] || continue
    url=$(git -C "$d" config --get remote.origin.url 2>/dev/null || true)
    [ -n "$url" ] || continue
    printf '%s\n' "$url" | sed -E 's#^[a-z+]+://##; s#^[^@/]+@##; s#^[^:/]+[:/]##; s#/.*$##' | tr '[:upper:]' '[:lower:]'
  done
}

alias_rows() {  # -> "<old>\t<new>\t<renamed|planned|other>" per table row
  [ -f "$ALIASES" ] || return 0
  sed -n 's/^- \([A-Za-z0-9._-][A-Za-z0-9._-]*\) -> \([A-Za-z0-9._-][A-Za-z0-9._-]*\)\(.*\)$/\1\t\2\t\3/p' "$ALIASES" \
    | awk -F '\t' '{ k = "other"; if ($3 ~ /^ \(renamed /) k = "renamed"; else if ($3 ~ /^ \(planned/) k = "planned"; print $1 "\t" $2 "\t" k }'
}

# The naming rule (ADR-0042 decision 6). Prints refusals as "refuse\t<reason>"
# and warnings as "warn\t<text>".
name_findings() {  # <old> <new> <before.json>
  local old=$1 new=$2 before=$3 word id home owners line p
  if ! printf '%s' "$new" | grep -qE '^[a-z][a-z0-9]*$'; then
    printf 'refuse\t%s is not one lowercase word (letters and digits, starting with a letter)\n' "$new"
    return 0
  fi
  [ "$new" != "$old" ] || { printf 'refuse\tthe new name is the old name\n'; return 0; }
  for word in $RESERVED_NAMES; do
    [ "$new" != "$word" ] || printf 'refuse\t%s is a reserved word\n' "$new"
  done
  while IFS= read -r id; do
    [ "$id" != "$new" ] || printf 'refuse\t%s is already a navigator route\n' "$new"
  done < <(route_ids)
  # A name already in the alias table is refused, except this rename's own
  # planned row and renaming back to the name a navigator came from.
  if alias_rows | awk -F '\t' -v n="$new" -v o="$old" '
      ($1 == n || $2 == n) && !($1 == o && $2 == n && $3 == "planned") && !($1 == n && $2 == o) { f = 1 }
      END { exit !f }'; then
    printf 'refuse\t%s is already recorded in %s; only renaming back to an old name is allowed\n' "$new" "${ALIASES#"$FM_HOME"/}"
  fi
  while IFS=$'\t' read -r _ line; do
    [ -n "$line" ] && printf 'refuse\t%s is taken in the main home: %s\n' "$new" "$line"
  done < <(named_records "$new")
  if jq -e --arg n "$new" 'any(.homes[] | select(.id == "main") | .items[]; .id == $n)' "$before" >/dev/null; then
    printf 'refuse\t%s is a work item id in the main home\n' "$new"
  fi
  # Repositories: a home's or route's project list is a clone list, not
  # ownership. One that <old>'s own route or home registers warns, even when
  # other homes hold copies; one registered only elsewhere refuses.
  jq -r --arg n "$new" '
      [.homes[] | .id as $h | ((.projects // []) + (.route_projects // [])) | unique[]
        | select(ascii_downcase == $n) | {home: $h, repo: .}] | unique_by(.home)
      | if any(.[]; .home == $o) then
          (map(select(.home == $o))[0].repo) as $r
          | (map(select(.home != $o) | .home) | join(", ")) as $others
          | "warn\t\($n) matches the \($r) repository \($o) works on; allowed (ADR-0042), but prose will mix the navigator and the repository"
            + (if $others == "" then "" else " (\($others) also hold a copy)" end)
        else .[] | "refuse\t\($n) is a repository registered in \(.home)" end
      ' --arg o "$old" "$before"
  owners=$( { origin_owners "$MAIN_ABS"; while IFS= read -r id; do
      home=$(home_path "$id" 2>/dev/null) || continue
      [ -d "$home" ] && origin_owners "$home"
    done < <(route_ids); } | LC_ALL=C sort -u)
  if printf '%s\n' "$owners" | grep -qxF -- "$new"; then
    printf 'refuse\t%s is the owner or org of a project origin\n' "$new"
  fi
  return 0
}

lock_live() {  # <lockdir>: a live holder other than this run owns it now (read-only probe)
  local pid held
  [ -e "$1" ] || [ -L "$1" ] || return 1
  for held in "${HELD_LOCKS[@]+"${HELD_LOCKS[@]}"}"; do [ "$held" != "$1" ] || return 1; done
  pid=$(cat "$1/pid" 2>/dev/null || true)
  [ -n "$pid" ] && fm_lock_holder_alive "$1" "$pid"
}

meta_get() {  # <meta> <key>
  awk -F= -v k="$2" '$1 == k { v = substr($0, index($0, "=") + 1) } END { if (v != "") print v }' "$1" 2>/dev/null
}

herdr_call() {  # <session> <herdr args...>: the herdr adapter's session-scoped CLI
  # shellcheck disable=SC2016
  FM_HOME="$FM_HOME" bash -c '. "$1/fm-backend.sh" && fm_backend_source herdr || exit 1; shift; fm_backend_herdr_cli "$@"' _ "$SCRIPT_DIR" "$@"
}

# The workspace label a --secondmate spawn computes for <home> once its marker
# names <id> (bin/backends/herdr.sh fm_backend_herdr_workspace_label: the
# home's own theme gives the role word), and the labels the backend accepts as
# that home's for a canonical label.
home_workspace_label() {  # <home> <id>
  # shellcheck disable=SC2016
  env -u FM_CONFIG_OVERRIDE -u FM_DATA_OVERRIDE -u FM_STATE_OVERRIDE FM_HOME="$1" \
    bash -c '. "$1/po-theme-lib.sh"; po_home_label "2ndmate-$2"' _ "$SCRIPT_DIR" "$2"
}
home_label_accept() {  # <home> <canonical-label>
  # shellcheck disable=SC2016
  env -u FM_CONFIG_OVERRIDE -u FM_DATA_OVERRIDE -u FM_STATE_OVERRIDE FM_HOME="$1" \
    bash -c '. "$1/po-theme-lib.sh"; po_home_accept "$(po_home_label "$2")"' _ "$SCRIPT_DIR" "$2"
}

# The recorded endpoint as JSON, with the live workspace and tab labels when
# the backend is herdr and its session answers.
endpoint_json() {  # <id>
  local meta="$STATE/$1.meta" backend session ws tab list cur='' tabcur='' live=unknown
  if [ ! -f "$meta" ] || [ -L "$meta" ]; then jq -nc '{present:false}'; return 0; fi
  backend=$(meta_get "$meta" backend); [ -n "$backend" ] || backend=tmux
  session=$(meta_get "$meta" herdr_session); ws=$(meta_get "$meta" herdr_workspace_id); tab=$(meta_get "$meta" herdr_tab_id)
  if [ "$backend" = herdr ] && [ -n "$session" ] && [ -n "$ws" ]; then
    if list=$(herdr_call "$session" workspace list 2>/dev/null); then
      cur=$(printf '%s' "$list" | jq -r --arg id "$ws" '.result.workspaces[]? | select(.workspace_id == $id) | .label // empty' 2>/dev/null || true)
      if [ -n "$cur" ]; then live=yes; else live=no; fi
      if [ -n "$cur" ] && [ -n "$tab" ]; then
        tabcur=$(herdr_call "$session" tab list --workspace "$ws" 2>/dev/null \
          | jq -r --arg id "$tab" '.result.tabs[]? | select(.tab_id == $id) | .label // empty' 2>/dev/null || true)
      fi
    fi
  fi
  jq -nc --arg backend "$backend" --arg session "$session" --arg ws "$ws" --arg tab "$tab" \
    --arg cur "$cur" --arg tabcur "$tabcur" --arg live "$live" --arg harness "$(meta_get "$meta" harness)" \
    --arg model "$(meta_get "$meta" model)" --arg effort "$(meta_get "$meta" effort)" \
    '{present:true, backend:$backend, harness:$harness, model:$model, effort:$effort,
      herdr_session:$session, workspace_id:$ws, tab_id:$tab, workspace_live:$live,
      workspace_label:$cur, tab_label:$tabcur}'
}

# Per-id facts the rename proves unchanged, as JSON: the status log's bytes
# and file identity, the decision fold, the watcher read positions, past
# requests by phase, the harness pin, and the navigator's backlog.
rename_facts() {  # <id> <home>
  local id=$1 home=$2 status="$STATE/$1.status" cur="$STATE/.$1.open-decisions-cursor" row pin
  row=$(awk -F '\t' -v id="$id" '$1 == id { $1 = ""; sub(/^\t/, ""); print; exit }' OFS='\t' "$STATE/.status-presentation-cursor" 2>/dev/null || true)
  pin=$(pin_value "$id")
  jq -nc --arg ssha "$(file_sha "$status")" --argjson sbytes "$(file_bytes "$status")" \
    --arg sident "$( [ -f "$status" ] && _fm_open_decisions_file_ident "$status" 2>/dev/null || true)" \
    --argjson decisions "$(decisions_json "$id")" --arg csha "$(file_sha "$cur")" \
    --arg ctsha "$(file_sha "$cur.timed")" --arg seen "$(file_sha "$STATE/.seen-${id}_status")" \
    --arg row "$row" --argjson pending "$(pending_json)" --arg pin "$pin" \
    --arg bsha "$(file_sha "$(backlog_file "$home")")" --arg marker "$(cat "$home/.fm-secondmate-home" 2>/dev/null || true)" \
    --arg id "$id" \
    '{status_sha256:$ssha, status_bytes:$sbytes, status_ident:$sident, decisions:$decisions,
      cursor_sha256:$csha, cursor_timed_sha256:$ctsha, seen_sha256:$seen, presentation_row:$row,
      past_requests: ($pending[$id] // {}), harness_pin:$pin, backlog_sha256:$bsha, marker:$marker}'
}

# Preconditions that depend on live state; each failure is one line on stdout.
rename_blockers() {  # <old> <home>
  local old=$1 home=$2 n meta lock f
  n=$(find "$home/state" -maxdepth 1 -name '*.meta' -type f 2>/dev/null | wc -l | tr -d ' ')
  [ "$n" = 0 ] || printf '%s has %s worker record(s) in flight in its home; rename only when nothing is in flight\n' "$old" "$n"
  n=$(jq -r --arg h "$old" '[.homes[] | select(.id == $h) | .items[] | select(.state == "in_flight")] | length' "$TMP/before.json")
  [ "$n" = 0 ] || printf '%s has %s item(s) in flight in its backlog; rename only when nothing is in flight\n' "$old" "$n"
  n=$(jq -r --arg h "$old" '.homes[] | select(.id == $h) | .past_requests | to_entries | map(select(.key != "resolved") | .value) | add // 0' "$TMP/before.json")
  [ "$n" = 0 ] || printf '%s has %s unanswered request(s); let them resolve first\n' "$old" "$n"
  n=$(find "$STATE/$old.inbox" -maxdepth 1 -name '*.msg' -type f 2>/dev/null | wc -l | tr -d ' ')
  [ "$n" = 0 ] || printf '%s has %s unread message(s) in its steering inbox; let it read them first\n' "$old" "$n"
  for f in ".backlog-handoff-$old.wake-pending" ".backlog-handoff-$old.wake-retiring" ".secondmate-nudge-pending/$old.pending"; do
    { [ -e "$STATE/$f" ] || [ -L "$STATE/$f" ]; } && printf '%s has a pending handoff or nudge (state/%s); let it finish first\n' "$old" "$f"
  done
  [ ! -e "$DATA/handoff/$old.outbox.md" ] || printf '%s has a handoff outbox waiting (data/handoff/%s.outbox.md)\n' "$old" "$old"
  if [ -n "$(find "$STATE/.fm-inherited-config-reread-retry/$old" -maxdepth 1 -name '.fm-inherited-config-reread.*' ! -name '*.report' 2>/dev/null | head -1)" ]; then
    printf '%s has a config re-read retry waiting; let it deliver first\n' "$old"
  fi
  if [ -s "$STATE/.wake-queue" ] && awk -F '\t' -v id="$old" -v s="$STATE" '
      NF >= 4 && ($4 == id || index($4, id ".") == 1 || index($4, s "/" id ".") == 1 || index($4, s "/." id ".") == 1) { f = 1 }
      END { exit !f }' "$STATE/.wake-queue"; then
    printf 'notifications about %s are still queued; let the spotter handle them first\n' "$old"
  fi
  for lock in ".spawn-$old.lock" ".control-$old.lock" ".secondmate-liveness-$old.lock" ".$old.reconcile.lock" ".backlog-handoff-$old.lock" ".secondmate-relaunch.lock"; do
    lock_live "$STATE/$lock" && printf 'a spawn, relaunch, check, or cleanup of %s is running (state/%s)\n' "$old" "$lock"
  done
  meta="$STATE/$old.control-relaunch"
  if [ -f "$meta" ] && [ "$(meta_get "$meta" phase)" != complete ] && [ -n "$(meta_get "$meta" phase)" ]; then
    printf 'the last relaunch of %s did not settle (state/%s.control-relaunch phase %s)\n' "$old" "$old" "$(meta_get "$meta" phase)"
  fi
  for f in "$STATE/$old".*.meta "$STATE/$old".*.status; do
    [ -e "$f" ] && printf 'another task record shares the %s. prefix (%s); rename by hand\n' "$old" "${f#"$MAIN_ABS"/}"
  done
  meta="$STATE/$old.meta"
  if [ -f "$meta" ]; then
    [ -z "$(meta_get "$meta" remote_host)" ] || printf '%s runs on another machine; this rename handles local navigators only\n' "$old"
  fi
  return 0
}

# Prose that mentions <old> as a word: routing text, charters, preferences.
# Printed for a judgment pass, never rewritten.
prose_mentions() {  # <old>
  local old=$1 f id home
  {
    for f in "$DATA"/*.md "$FM_HOME/config/secondmate-harness"; do
      [ -f "$f" ] || continue
      [ "$f" != "$ALIASES" ] || continue
      printf '%s\n' "$f"
    done
    while IFS= read -r id; do
      home=$(home_path "$id" 2>/dev/null) || continue
      for f in "$home/data/charter.md" "$home/data/captain.md" "$home/data/captain-shared.md" "$home/data/learnings.md"; do
        [ -f "$f" ] && printf '%s\n' "$f"
      done
    done < <(route_ids)
  } | while IFS= read -r f; do
    grep -n -i -w -F -- "$old" "$f" 2>/dev/null | cut -c1-200 | sed "s#^#$f:#"
  done
}

render_rename_plan() {  # <plan>
  jq -r '
    . as $p
    | "plan \($p.op): rename navigator \($p.old) to \($p.new)",
      "  home: \($p.home) (unchanged)",
      "  open items \($p.counts.open) (held \($p.counts.held)), open decisions \($p.counts.decisions), past requests \($p.counts.past_requests) - all carry over",
      (if $p.endpoint.present then
         "  stops and restarts once" + (if $p.endpoint.harness != "" then " on \($p.endpoint.harness)\(if $p.endpoint.model != "" then " " + $p.endpoint.model else "" end)\(if $p.endpoint.effort != "" then " " + $p.endpoint.effort else "" end)" else "" end)
         + (if $p.pin != "" then "; its pinned setting moves with it: \($p.pin)" else "" end)
       else "  it has no recorded endpoint, so nothing is stopped or restarted; it starts under its new name at its next launch" end),
      (if $p.endpoint.present and $p.endpoint.backend == "herdr" then
         (if $p.endpoint.workspace_live == "yes" then "  workspace \($p.endpoint.workspace_id) is renamed \($p.endpoint.workspace_label) -> \($p.want_label)"
          else "  workspace \($p.endpoint.workspace_id) is not live; the restart stands up \($p.want_label)" end)
       else empty end),
      "  status log moves as one file, unchanged (sha256 \($p.status_sha256[0:12]))",
      (if ($p.channel_paths // []) == [] then empty
       else "  channel paths rewritten to \($p.new) (the charter and its copies; nothing else is rewritten):", ($p.channel_paths[] | "    " + .) end),
      "  records carried: \($p.records | map(select(.action == "move")) | length) moved, \($p.records | map(select(.action == "drop")) | length) dropped for the restart to regenerate, \($p.requests | length) request record(s) re-keyed",
      "  records written: data/secondmates.md route, \($p.home)/.fm-secondmate-home, state/\($p.new).meta, data/navigator-aliases.md"
        + (if $p.pin != "" then ", config/secondmate-harness" else "" end)
        + ", state/po-navigator/\($p.op).{journal,plan.json,before.json,after.json}",
      ($p.warnings[] | "  warning: " + .)
  ' "$1"
}

# Rewrite <file> through a temp file in its own directory: <command> <file>
# reads the old file and prints the new one.
rewrite_through() {  # <file> <command...>
  local file=$1 tmp
  shift
  tmp=$(mktemp "${file%/*}/.po-navigator.XXXXXX") || return 1
  if ! "$@" "$file" > "$tmp"; then rm -f "$tmp"; return 1; fi
  chmod --reference="$file" "$tmp" 2>/dev/null || chmod "$(stat -c %a "$file" 2>/dev/null || stat -f %Lp "$file")" "$tmp" 2>/dev/null || true
  mv -f -- "$tmp" "$file"
}

rewrite_file() {  # <file> <awk-program> [awk -v assignments...]
  local file=$1 prog=$2
  shift 2
  rewrite_through "$file" awk "$@" "$prog"
}

# The charter and its main-home copies name the parent channel by absolute
# main-home path (<main>/state/<id>.status, <id>.inbox, and any other
# <main>/state/<id>.<suffix> the charter scaffold writes); the restarted
# navigator writes to and reads from those paths, so a rename rewrites exactly
# them and nothing else. <dir> is data/<id> in the main home.
charter_files() {  # <dir>
  printf '%s\n' "$NAV_HOME/data/charter.md" "$MAIN_ABS/$1/brief.md" "$MAIN_ABS/$1/launch-brief.md"
}

# find prints "<line>\t<path>" for each channel path naming <old>; fix prints
# the file with those paths naming <new>. Both spellings of the main home's
# path (physical and as FM_HOME gives it) are matched; a bare word never is.
channel_paths() {  # find|fix <old> <new> <file>
  local logical
  logical=$(cd "$FM_HOME" 2>/dev/null && pwd -L) || logical=''
  PO_MODE=$1 PO_OLD=$2 PO_NEW=$3 PO_P1=$MAIN_ABS PO_P2=$logical perl -ne '
    BEGIN {
      my %seen; @p = grep { length && !$seen{$_}++ } @ENV{qw(PO_P1 PO_P2)};
      @re = map { [$_, qr{(?<![A-Za-z0-9._~/-])\Q$_\E/state/\Q$ENV{PO_OLD}\E(?=\.[A-Za-z0-9_-])}] } @p;
    }
    if ($ENV{PO_MODE} eq "fix") {
      for my $r (@re) { my ($p, $q) = @$r; s{$q}{$p/state/$ENV{PO_NEW}}g }
      print;
    } else {
      for my $r (@re) {
        my $q = $r->[1];
        while (/$q(\.[A-Za-z0-9._-]*)/g) { print "$.\t$r->[0]/state/$ENV{PO_OLD}$1\n" }
      }
    }' "$4"
}

# Rewrite the channel paths in every charter file that has one; idempotent.
charter_paths_rewrite() {  # <old> <new> <dir>
  local f
  while IFS= read -r f; do
    [ -f "$f" ] && [ ! -L "$f" ] || continue
    [ -n "$(channel_paths find "$1" "$2" "$f")" ] || continue
    rewrite_through "$f" channel_paths fix "$1" "$2" || { printf 'po-navigator: could not rewrite the channel paths in %s\n' "$f" >&2; return 1; }
  done < <(charter_files "$3")
}

# Channel paths still naming <old>, one "<file> line <n>: <path>" per hit.
charter_paths_left() {  # <old> <dir>
  local f
  while IFS= read -r f; do
    [ -f "$f" ] || continue
    channel_paths find "$1" "$1" "$f" | while IFS=$'\t' read -r n p; do
      printf '%s line %s: %s\n' "$f" "$n" "$p"
    done
  done < <(charter_files "$2")
}

carry_one() {  # <action> <from-rel> <to-rel>
  local action=$1 from="$MAIN_ABS/$2" to="$MAIN_ABS/${3:-}"
  if [ "$action" = drop ]; then
    if [ -e "$from" ] || [ -L "$from" ]; then
      [ ! -d "$from" ] || chmod -R u+w "$from" 2>/dev/null || true
      rm -rf -- "$from" || return 1
    fi
    return 0
  fi
  if [ -e "$from" ] || [ -L "$from" ]; then
    if [ -e "$to" ] || [ -L "$to" ]; then
      printf 'po-navigator: both %s and %s exist; resolve that by hand before resuming\n' "$2" "$3" >&2
      return 1
    fi
    mkdir -p "${to%/*}" && mv -- "$from" "$to"
  fi
}

registry_rename_line() {  # <old> <new>
  local n_old n_new
  n_old=$(grep -c -E "^- $(printf '%s' "$1" | sed 's/[.]/[.]/g') - " "$REG" || true)
  n_new=$(grep -c -E "^- $(printf '%s' "$2" | sed 's/[.]/[.]/g') - " "$REG" || true)
  if [ "$n_old" = 0 ] && [ "$n_new" = 1 ]; then return 0; fi
  [ "$n_old" = 1 ] && [ "$n_new" = 0 ] || { printf 'po-navigator: the route for %s is not exactly one line\n' "$1" >&2; return 1; }
  # shellcheck disable=SC2016
  rewrite_file "$REG" 'index($0, "- " o " - ") == 1 { $0 = "- " n " - " substr($0, length(o) + 6) } { print }' -v o="$1" -v n="$2"
}

marker_write() {  # <home> <new>
  local f="$1/.fm-secondmate-home" tmp
  [ "$(cat "$f" 2>/dev/null || true)" != "$2" ] || return 0
  tmp=$(mktemp "$1/.fm-secondmate-home.XXXXXX") || return 1
  printf '%s\n' "$2" > "$tmp" && chmod 0644 "$tmp" && mv -f -- "$tmp" "$f"
}

meta_rekey() {  # <meta> <old> <new>
  [ -f "$1" ] || return 0
  # shellcheck disable=SC2016
  rewrite_file "$1" '
    $0 == "endpoint_task_id=" o { $0 = "endpoint_task_id=" n }
    $0 == "tasktmp=/tmp/fm-" o { $0 = "tasktmp=/tmp/fm-" n }
    { print }' -v o="$2" -v n="$3"
}

requests_rekey() {  # <old> <new>
  local f
  [ -d "$STATE/pending-replies" ] || return 0
  grep -lx -F -- "task_id=$1" "$STATE/pending-replies"/* 2>/dev/null | while IFS= read -r f; do
    # shellcheck disable=SC2016
    rewrite_file "$f" '
      $0 == "task_id=" o { $0 = "task_id=" n }
      $0 == "parent_status=" s "/" o ".status" { $0 = "parent_status=" s "/" n ".status" }
      { print }' -v o="$1" -v n="$2" -v s="$STATE" || exit 1
  done
}

cursor_row_rekey() {  # <old> <new>
  local f="$STATE/.status-presentation-cursor"
  [ -f "$f" ] || return 0
  # shellcheck disable=SC2016
  rewrite_file "$f" 'BEGIN { FS = OFS = "\t" } $1 == o { $1 = n } { print }' -v o="$1" -v n="$2"
}

# A mate's pin line in config/secondmate-harness, in bin/fm-harness.sh's
# override grammar: `mate <id>` then optional space and a colon.
pin_ere() {  # <id>
  printf '^[[:space:]]*mate[[:space:]]+%s[[:space:]]*:' "$(printf '%s' "$1" | sed 's/[.]/[.]/g')"
}

pin_value() {  # <id>
  sed -nE "s/$(pin_ere "$1")[[:space:]]*//p" "$FM_HOME/config/secondmate-harness" 2>/dev/null | tail -1
}

pin_rekey() {  # <old> <new>: the mate's line in config/secondmate-harness; comments stay as written
  local f="$FM_HOME/config/secondmate-harness"
  [ -f "$f" ] || return 0
  # shellcheck disable=SC2016
  rewrite_file "$f" '
    match($0, /^[[:space:]]*mate[[:space:]]+/) {
      p = RLENGTH; r = substr($0, p + 1)
      if (index(r, o) == 1 && substr(r, length(o) + 1) ~ /^[[:space:]]*:/) $0 = substr($0, 1, p) n substr(r, length(o) + 1)
    }
    { print }' -v o="$1" -v n="$2"
}

# One row per rename: a planned row for the same names becomes the renamed
# row in place; otherwise the row is appended.
alias_append() {  # <old> <new> <date>
  local row="- $1 -> $2 (renamed $3)"
  if [ -f "$ALIASES" ] && grep -qxF -- "$row" "$ALIASES"; then return 0; fi
  if [ ! -f "$ALIASES" ]; then
    # shellcheck disable=SC2016 # the backticks are Markdown, not a command
    printf '# Navigator aliases\n\nOld navigator names and the name each became.\nHistory written under an old name (status logs, outcome rows, reports) keeps that name; this table makes it readable.\n`bin/po-navigator.sh rename` writes a row; history is never edited to match.\n\n' > "$ALIASES" || return 1
  fi
  if grep -q -F -- "- $1 -> $2 (planned" "$ALIASES"; then
    # shellcheck disable=SC2016
    rewrite_file "$ALIASES" 'index($0, p) == 1 && !done { $0 = r; done = 1 } { print }' -v p="- $1 -> $2 (planned" -v r="$row"
  else
    printf '%s\n' "$row" >> "$ALIASES"
  fi
}

workspace_rename() {  # <plan>
  local session ws tab want cur tabcur accept list
  [ "$(jq -r '.endpoint.present and .endpoint.backend == "herdr"' "$1")" = true ] || return 0
  session=$(jq -r .endpoint.herdr_session "$1"); ws=$(jq -r .endpoint.workspace_id "$1"); tab=$(jq -r .endpoint.tab_id "$1")
  want=$(jq -r .want_label "$1")
  [ -n "$session" ] && [ -n "$ws" ] || return 0
  list=$(herdr_call "$session" workspace list) || { printf 'po-navigator: could not list herdr workspaces in session %s\n' "$session" >&2; return 1; }
  cur=$(printf '%s' "$list" | jq -r --arg id "$ws" '.result.workspaces[]? | select(.workspace_id == $id) | .label // empty')
  if [ -n "$cur" ] && [ "$cur" != "$want" ]; then
    accept=$(jq -r '.old_labels[]' "$1")
    printf '%s\n' "$accept" | grep -qxF -- "$cur" \
      || { printf 'po-navigator: workspace %s is labeled %s, not one of %s'"'"'s labels; left as found\n' "$ws" "$cur" "$OLD" >&2; return 1; }
    herdr_call "$session" workspace rename "$ws" "$want" >/dev/null || { printf 'po-navigator: herdr refused to rename workspace %s\n' "$ws" >&2; return 1; }
  fi
  if [ -n "$cur" ] && [ -n "$tab" ]; then
    tabcur=$(herdr_call "$session" tab list --workspace "$ws" 2>/dev/null | jq -r --arg id "$tab" '.result.tabs[]? | select(.tab_id == $id) | .label // empty' 2>/dev/null || true)
    if [ "$tabcur" = "fm-$OLD" ]; then
      herdr_call "$session" tab rename "$tab" "fm-$NEW" >/dev/null || warn "herdr refused to rename tab $tab; it is cosmetic"
    fi
  fi
}

# Stop the navigator through the control plane. Already stopped is success.
lifecycle_stop() {  # <id>
  local out
  if [ -n "${PO_NAVIGATOR_LIFECYCLE:-}" ]; then
    out=$("$PO_NAVIGATOR_LIFECYCLE" stop "$1" 2>&1) || { printf 'po-navigator: stopping %s failed: %s\n' "$1" "$out" >&2; return 1; }
    return 0
  fi
  out=$(FM_HOME="$FM_HOME" FM_ROOT_OVERRIDE="$FM_ROOT" "$SCRIPT_DIR/fm-control.sh" "$1" exit 2>&1) \
    || { printf 'po-navigator: stopping %s failed: %s\n' "$1" "$(printf '%s' "$out" | tail -3)" >&2; return 1; }
  printf '%s\n' "$out" | tail -1
}

# Restart under the new name through the existing recovery owners: a recorded
# endpoint that still exists with no agent is relaunched in place by the
# control plane (same workspace, tab, and pane, re-resolving the mate's pin);
# one that is gone is respawned by the dead-navigator recovery path, which
# stands the renamed workspace back up. Runs in this shell (never a command
# substitution), because it hands over the liveness lock this process holds.
# Leaves the outcome in RESTART_RESULT.
RESTART_RESULT=''
lifecycle_restart() {  # <id>
  local meta="$STATE/$1.meta" out rc=0
  if [ -n "${PO_NAVIGATOR_LIFECYCLE:-}" ]; then
    out=$("$PO_NAVIGATOR_LIFECYCLE" restart "$1" 2>&1) || { printf 'po-navigator: restarting %s failed: %s\n' "$1" "$out" >&2; return 1; }
    RESTART_RESULT=$(printf '%s\n' "$out" | tail -1)
    return 0
  fi
  rename_libs
  fm_secondmate_liveness_probe "$meta" "$1" poll
  case "$FM_SM_LIVE_STATE" in
    alive) RESTART_RESULT='already running'; return 0 ;;
    dead)
      # The control plane takes this mate's liveness and control locks itself.
      fm_secondmate_liveness_unlock "$1"
      out=$(FM_HOME="$FM_HOME" FM_ROOT_OVERRIDE="$FM_ROOT" FM_CONTROL_LIVENESS_WAIT="${FM_CONTROL_LIVENESS_WAIT:-120}" \
        "$SCRIPT_DIR/fm-control.sh" "$1" relaunch 2>&1) || rc=$?
      [ "$rc" -eq 0 ] || { printf 'po-navigator: relaunching %s failed: %s\n' "$1" "$(printf '%s' "$out" | tail -3)" >&2; return 1; }
      RESTART_RESULT='restarted in its recorded endpoint'
      ;;
    missing)
      fm_secondmate_liveness_relaunch "$meta" "$1" || rc=$?
      [ "$rc" -eq 0 ] || { printf 'po-navigator: respawning %s failed: %s\n' "$1" "$(printf '%s' "${FM_SM_LIVE_OUT:-$FM_SM_LIVE_REASON}" | tail -3)" >&2; return 1; }
      RESTART_RESULT='respawned through the dead-navigator recovery path'
      ;;
    *)
      printf 'po-navigator: %s endpoint reads %s (%s); not restarted\n' "$1" "$FM_SM_LIVE_STATE" "${FM_SM_LIVE_REASON:-no reason given}" >&2
      return 1
      ;;
  esac
}

tell_renamed() {  # <plan>
  local out
  [ "$(jq -r .endpoint.present "$1")" = true ] || return 0
  journal_has step told && return 0
  if out=$(FM_HOME="$FM_HOME" FM_ROOT_OVERRIDE="$FM_ROOT" "${PO_NAVIGATOR_SEND:-$SCRIPT_DIR/fm-send.sh}" "$NEW" \
    "You were renamed from $OLD to $NEW on $(jq -r .date "$1"). Your backlog, decisions, and past requests carried over unchanged; history written before today stays under $OLD, and data/navigator-aliases.md in the main home maps the names. Run bin/fm-session-start.sh now so you pick up your new name." 2>&1); then
    journal step told || true
    printf 'told %s once that it was renamed\n' "$NEW"
  else
    warn "the rename is verified, but telling $NEW failed: $(printf '%s' "$out" | tail -1)"
  fi
}

verify_rename() {  # <plan> <before> <after> <facts-before> <facts-after> <residual-file>
  jq -r --slurpfile b "$2" --slurpfile a "$3" --slurpfile fb "$4" --slurpfile fa "$5" --rawfile res "$6" '
    . as $p | $b[0] as $B | $a[0] as $A | $fb[0] as $F | $fa[0] as $G
    | def home($s; $h): [$s.homes[] | select(.id == $h)][0];
      def ids($s): [$s.homes[] | select(.id != "main") | .id];
      def sets($h): [($h.items // [])[] | {id, state, held, hold_kind, hold_until, hold_reason}] | sort_by(.id);
      home($B; $p.old) as $o | home($A; $p.new) as $n
    | [
        (if (ids($A) | length) != (ids($B) | length) then "the number of navigator routes changed" else empty end),
        (if ((ids($B) - [$p.old]) | sort) != ((ids($A) - [$p.new]) | sort) then "routes other than \($p.old) changed" else empty end),
        (if home($A; $p.old) != null then "a route named \($p.old) is still present" else empty end),
        (if $n == null then "no route named \($p.new) after the rename"
         else
           (if ($n.identity.agrees // false) != true then "\($p.new)'"'"'s identity records disagree: \($n.identity.problems | join("; "))" else empty end),
           (if sets($n) != sets($o) then "\($p.new)'"'"'s open, held, or Done items differ from \($p.old)'"'"'s" else empty end),
           (if $n.backlog_sha256 != $o.backlog_sha256 then "\($p.new)'"'"'s backlog file changed" else empty end),
           (if ($n.decisions | map(.key + "\t" + .verb + "\t" + .note) | sort) != ($o.decisions | map(.key + "\t" + .verb + "\t" + .note) | sort)
            then "the open decisions for \($p.new) differ from those for \($p.old)" else empty end),
           (if ($n.past_requests // {}) != ($o.past_requests // {}) then "past requests for \($p.new) \($n.past_requests // {} | tostring) differ from \($p.old)'"'"'s \($o.past_requests // {} | tostring)" else empty end)
         end),
        (if $G.status_sha256 != $F.status_sha256 then "the status log bytes changed" else empty end),
        (if $F.status_ident != "" and $G.status_ident != $F.status_ident then "the status log is not the same file (\($F.status_ident) -> \($G.status_ident))" else empty end),
        (if $G.cursor_sha256 != $F.cursor_sha256 or $G.cursor_timed_sha256 != $F.cursor_timed_sha256 then "the decision read position did not carry over" else empty end),
        (if $G.seen_sha256 != $F.seen_sha256 then "the watcher read position did not carry over" else empty end),
        (if $G.presentation_row != $F.presentation_row then "the presentation read position did not carry over" else empty end),
        (if $G.harness_pin != $F.harness_pin then "the pinned setting changed (\($F.harness_pin) -> \($G.harness_pin))" else empty end),
        (if $G.marker != $p.new then "the home marker says \($G.marker)" else empty end),
        (if ($G.decisions | length) != ($F.decisions | length) then "the open decision count changed" else empty end),
        ($res | split("\n") | map(select(length > 0))[] | "still named \($p.old): " + .),
        ($B.homes[] | select(.id != $p.old) | .id as $h | home($A; $h) as $x
          | if $x == null then "\($h) is missing after the rename"
            elif ($x.past_requests // {}) != (.past_requests // {}) then "\($h) past requests changed"
            elif ($x.identity // {}) != (.identity // {}) then "\($h) identity records changed"
            else empty end)
      ] | .[]
  ' "$1"
}

rename_outcome() {  # <plan> <after> <restart-result>
  jq -r --slurpfile a "$2" --arg restart "$3" '
    . as $p | ($a[0].homes[] | select(.id == $p.new)) as $n
    | def total: [.[]] | add // 0;
    "\($p.new) (was \($p.old)): \([$n.items[] | select(.state != "done")] | length) open items, \([$n.items[] | select(.state == "queued" and .held == "yes")] | length) held, \($n.decisions | length) open decisions, \($n.past_requests | total) past requests carried; "
    + (if $restart == "" then "not restarted (no recorded endpoint)" else $restart end)
    + "; nothing lost (verified)"
  ' "$1"
}

# Preflight shared by a dry run and a real run: every refusal, the warnings,
# and the endpoint, from a fresh snapshot in $TMP/before.json. Refuses (exit 1)
# with every reason at once; on success leaves REPLY as the endpoint JSON and
# RENAME_WARNINGS, RENAME_WANT, and RENAME_ACCEPT set.
RENAME_WARNINGS='' RENAME_WANT='' RENAME_ACCEPT=''
rename_preflight() {
  local findings blockers refusals endpoint cur live
  snapshot_json > "$TMP/before.json"
  findings=$(name_findings "$OLD" "$NEW" "$TMP/before.json")
  blockers=$(rename_blockers "$OLD" "$NAV_HOME")
  refusals=$( { printf '%s\n' "$findings" | sed -n 's/^refuse\t//p'; printf '%s\n' "$blockers"; } | sed '/^$/d')
  RENAME_WARNINGS=$(printf '%s\n' "$findings" | sed -n 's/^warn\t//p')
  endpoint=$(endpoint_json "$OLD")
  RENAME_WANT=$(home_workspace_label "$NAV_HOME" "$NEW")
  RENAME_ACCEPT=''
  if [ "$(jq -r '.present and .backend == "herdr"' <<<"$endpoint")" = true ]; then
    RENAME_ACCEPT=$(home_label_accept "$NAV_HOME" "2ndmate-$OLD")
    cur=$(jq -r .workspace_label <<<"$endpoint")
    live=$(jq -r .workspace_live <<<"$endpoint")
    if [ "$live" = unknown ]; then
      refusals=$(printf '%s\n%s' "$refusals" "the workspace backend could not be read, so $OLD's workspace label cannot be checked")
    elif [ "$live" = yes ] && [ "$cur" != "$RENAME_WANT" ] && ! printf '%s\n' "$RENAME_ACCEPT" | grep -qxF -- "$cur"; then
      refusals=$(printf '%s\n%s' "$refusals" "workspace $(jq -r .workspace_id <<<"$endpoint") is labeled $cur, not one of $OLD's labels; relabel it first")
    fi
  fi
  refusals=$(printf '%s\n' "$refusals" | sed '/^$/d')
  if [ -n "$refusals" ]; then
    printf '%s\n' "$refusals" | sed 's/^/  - /' >&2
    refuse "nothing was renamed"
  fi
  REPLY=$endpoint
}

rename_plan_json() {  # <endpoint-json> <before.json>
  local records requests pin
  records=$(carry_plan_json "$OLD" "$NEW")
  requests=$(named_records "$OLD" | awk -F '\t' '$1 == "request" { sub(/^state\/pending-replies\//, "", $2); print $2 }' \
    | jq -Rsc 'split("\n") | map(select(length > 0))')
  pin=$(pin_value "$OLD")
  jq -nc --arg op "$OP" --arg old "$OLD" --arg new "$NEW" --arg home "$NAV_HOME" --arg date "$(date -u +%Y-%m-%d)" \
    --argjson endpoint "$1" --arg want "$RENAME_WANT" \
    --argjson old_labels "$(printf '%s\n' "$RENAME_ACCEPT" | jq -Rsc 'split("\n") | map(select(length > 0))')" \
    --argjson records "$records" --argjson requests "$requests" --arg pin "$pin" \
    --argjson channel_paths "$(charter_paths_left "$OLD" "data/$OLD" | jq -Rsc 'split("\n") | map(select(length > 0))')" \
    --argjson warnings "$(printf '%s\n' "$RENAME_WARNINGS" | jq -Rsc 'split("\n") | map(select(length > 0))')" \
    --slurpfile b "$2" \
    '($b[0].homes[] | select(.id == $old)) as $h
     | {schema:"po-navigator-rename-plan.v1", op:$op, old:$old, new:$new, home:$home, date:$date,
        endpoint:$endpoint, want_label:$want, old_labels:$old_labels, pin:$pin,
        records:$records, requests:$requests, channel_paths:$channel_paths, warnings:$warnings,
        status_sha256: ($h.status_log.sha256 // ""),
        counts: {open: [$h.items[] | select(.state != "done")] | length,
                 held: [$h.items[] | select(.state == "queued" and .held == "yes")] | length,
                 decisions: ($h.decisions | length),
                 past_requests: ([$h.past_requests[]] | add // 0)}}'
}

cmd_rename() {
  local dry=0 args=()
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --dry-run) dry=1 ;;
      -h|--help) usage; exit 0 ;;
      -*) usage >&2; exit 1 ;;
      *) args+=("$1") ;;
    esac
    shift
  done
  [ "${#args[@]}" -eq 2 ] || { usage >&2; exit 1; }
  OLD=${args[0]}; NEW=${args[1]}
  valid_id "$OLD" || refuse "unsafe navigator id: $OLD"
  valid_id "$NEW" || refuse "$NEW is not one lowercase word (letters and digits, starting with a letter)"
  if [ "$dry" = 0 ] && { [ -e "$STATE/.afk" ] || [ -e "$STATE/.afk-contract" ]; }; then
    refuse "the away or quiet posture is on; rename from an attended session"
  fi
  if fm_pf_relay_active "$MAIN_ABS"; then
    refuse "Relay is enabled in the main home; this rename does not rebind public commitments yet"
  fi

  local base existing='' j
  base="rename-$OLD-$NEW"
  for j in "$OPDIR/$base"-[0-9]*.journal; do
    [ -f "$j" ] || continue
    awk -F '\t' '$2 == "complete" { found = 1 } END { exit found }' "$j" && existing=$j
  done
  unfinished_rename_guard "$OLD" "$existing"
  unfinished_rename_guard "$NEW" "$existing"
  if [ -z "$existing" ] && ! is_route "$OLD" && is_route "$NEW" \
      && alias_rows | awk -F '\t' -v o="$OLD" -v n="$NEW" '$1 == o && $2 == n && $3 == "renamed" { f = 1 } END { exit !f }'; then
    printf 'already renamed: %s is now %s; nothing changed\n' "$OLD" "$NEW"
    exit 0
  fi
  if [ -n "$existing" ] && [ "$dry" = 1 ]; then
    printf 'dry run: operation %s is unfinished; re-run without --dry-run to resume it\n' "$(basename "$existing" .journal)"
    exit 0
  fi
  if [ -z "$existing" ]; then
    is_route "$OLD" || refuse "$OLD is not a navigator route in $REG"
    local ident
    ident=$(identity_json "$OLD")
    [ "$(jq -r .route <<<"$ident")" = local ] || refuse "$OLD runs on another machine; this rename handles local navigators only"
    [ "$(jq -r .agrees <<<"$ident")" = true ] || refuse "$OLD's identity records disagree: $(jq -r '.problems | join("; ")' <<<"$ident")"
    NAV_HOME=$(jq -r .home <<<"$ident")
  fi

  if [ "$dry" = 1 ]; then
    rename_preflight
    OP="$base-$(date -u +%Y%m%d)"
    rename_plan_json "$REPLY" "$TMP/before.json" > "$TMP/plan.json"
    render_rename_plan "$TMP/plan.json"
    jq -r --arg o "$OLD" '.drift[] | select(.home | split(",") | index($o)) | "  \(.home): \(.detail)"' "$TMP/before.json" \
      | { d=$(cat); [ -z "$d" ] || printf 'already present before this operation (left as found):\n%s\n' "$d"; }
    printf 'dry run: nothing was changed\n'
    exit 0
  fi

  # Hold every lock that keeps another actor off either name: reorganisation,
  # the registry, handoffs, the watcher's liveness check (it skips a locked
  # mate, so it cannot relaunch one mid-rename), and reconcile.
  lock_take "$STATE/.po-navigator-move.lock"
  lock_take "$(secondmate_registry_lock_path "$STATE")"
  lock_take "$STATE/.backlog-handoff-$OLD.lock"
  lock_take "$STATE/.backlog-handoff-$NEW.lock"
  rename_libs
  local id
  for id in "$OLD" "$NEW"; do
    fm_secondmate_liveness_lock_wait "$id" 30 || die "could not take $id's liveness lock within 30s; a liveness check or relaunch is running"
    HELD_LOCKS+=("$STATE/.secondmate-liveness-$id.lock")
    fm_lock_try_acquire "$STATE/.$id.reconcile.lock" || die "a reconcile of $id is running"
    HELD_LOCKS+=("$STATE/.$id.reconcile.lock")
  done

  local FACTS_BEFORE
  if [ -n "$existing" ]; then
    OP=$(basename "$existing" .journal)
    JOURNAL="$OPDIR/$OP.journal"; PLAN="$OPDIR/$OP.plan.json"
    BEFORE="$OPDIR/$OP.before.json"; AFTER="$OPDIR/$OP.after.json"; FACTS_BEFORE="$OPDIR/$OP.facts-before.json"
    [ -f "$PLAN" ] && [ -f "$BEFORE" ] && [ -f "$FACTS_BEFORE" ] || die "operation $OP has a journal but no plan or snapshot; inspect $OPDIR"
    NAV_HOME=$(jq -r .home "$PLAN")
    printf 'resuming %s from its journal\n' "$OP"
  else
    rename_preflight
    local endpoint=$REPLY
    OP="$base-$(date -u +%Y%m%d)"
    local n=2
    while [ -e "$OPDIR/$OP.journal" ]; do OP="$base-$(date -u +%Y%m%d)-$n"; n=$((n + 1)); done
    JOURNAL="$OPDIR/$OP.journal"; PLAN="$OPDIR/$OP.plan.json"
    BEFORE="$OPDIR/$OP.before.json"; AFTER="$OPDIR/$OP.after.json"; FACTS_BEFORE="$OPDIR/$OP.facts-before.json"
    # Stop first, so the snapshot and the record list are taken from a home
    # whose agent can no longer write; a failed stop changes nothing.
    if [ "$(jq -r .present <<<"$endpoint")" = true ]; then
      lifecycle_stop "$OLD" >/dev/null || refuse "nothing was renamed; $OLD is still as it was"
    fi
    snapshot_json > "$TMP/before.json"
    rename_plan_json "$endpoint" "$TMP/before.json" > "$TMP/plan.json"
    mkdir -p "$OPDIR"
    rename_facts "$OLD" "$NAV_HOME" > "$FACTS_BEFORE"
    cp -- "$TMP/before.json" "$BEFORE"
    cp -- "$TMP/plan.json" "$PLAN"
    journal step planned
    [ "$(jq -r .present <<<"$endpoint")" != true ] || journal step stopped
    render_rename_plan "$PLAN"
    jq -r --arg o "$OLD" '.drift[] | select(.home | split(",") | index($o)) | "  \(.home): \(.detail)"' "$BEFORE" \
      | { d=$(cat); [ -z "$d" ] || printf 'already present before this operation (left as found):\n%s\n' "$d"; }
  fi

  CHANGED=1
  if [ "$(jq -r .endpoint.present "$PLAN")" = true ] && ! journal_has step stopped; then
    if [ -f "$STATE/$OLD.meta" ]; then lifecycle_stop "$OLD" >/dev/null || exit 1; fi
    journal step stopped
  fi
  # Nothing may spawn or control either name while its records move.
  for id in "$OLD" "$NEW"; do
    fm_lock_try_acquire "$STATE/.control-$id.lock" || die "another lifecycle action started for $id"
    HELD_LOCKS+=("$STATE/.control-$id.lock")
    fm_lock_try_acquire "$STATE/.spawn-$id.lock" || die "a spawn of $id started"
    HELD_LOCKS+=("$STATE/.spawn-$id.lock")
  done
  # Carry every keyed record, then re-key the ones that name the id inside.
  local count i action from to
  count=$(jq '.records | length' "$PLAN")
  for ((i = 0; i < count; i++)); do
    action=$(jq -r ".records[$i].action" "$PLAN"); from=$(jq -r ".records[$i].from" "$PLAN"); to=$(jq -r ".records[$i].to // empty" "$PLAN")
    journal_has record "$from" && continue
    carry_one "$action" "$from" "$to" || exit 1
    journal record "$from"
  done
  if ! journal_has step rekeyed; then
    meta_rekey "$STATE/$NEW.meta" "$OLD" "$NEW" || exit 1
    requests_rekey "$OLD" "$NEW" || exit 1
    cursor_row_rekey "$OLD" "$NEW" || exit 1
    pin_rekey "$OLD" "$NEW" || exit 1
    journal step rekeyed
  fi
  if ! journal_has step channel-paths; then
    charter_paths_rewrite "$OLD" "$NEW" "data/$NEW" || exit 1
    journal step channel-paths
  fi
  if ! journal_has step identity; then
    registry_rename_line "$OLD" "$NEW" || exit 1
    marker_write "$NAV_HOME" "$NEW" || exit 1
    journal step identity
  fi
  if ! journal_has step workspace; then
    workspace_rename "$PLAN" || exit 1
    journal step workspace
  fi
  if ! journal_has step alias; then
    alias_append "$OLD" "$NEW" "$(jq -r .date "$PLAN")" || exit 1
    journal step alias
  fi
  # Verify the records before anything is restarted.
  local failures
  { named_records "$OLD" | cut -f2; charter_paths_left "$OLD" "data/$NEW"; } > "$TMP/residual"
  rename_facts "$NEW" "$NAV_HOME" > "$TMP/facts-after.json"
  snapshot_json > "$AFTER"
  if ! failures=$(verify_rename "$PLAN" "$BEFORE" "$AFTER" "$FACTS_BEFORE" "$TMP/facts-after.json" "$TMP/residual"); then
    journal verify error || true
    printf 'po-navigator: %s changed records but could not be verified; journal %s\n' "$OP" "$JOURNAL" >&2
    exit 3
  fi
  if [ -n "$failures" ]; then
    journal verify failed
    printf 'po-navigator: the rename changed records but the counts do not add up, so %s was not restarted:\n' "$NEW" >&2
    printf '%s\n' "$failures" | sed 's/^/  - /' >&2
    printf 'po-navigator: journal %s, snapshots %s and %s\n' "$JOURNAL" "$BEFORE" "$AFTER" >&2
    exit 3
  fi
  journal verify passed
  # Restart under the new name. The records are verified, so every lock is
  # released for the lifecycle owners, which take the registry, spawn, and
  # control locks themselves, except the reorganisation lock and the new
  # name's liveness lock, held until the restart settles.
  local restart='' lock keep=()
  if [ "$(jq -r .endpoint.present "$PLAN")" = true ]; then
    for lock in "${HELD_LOCKS[@]}"; do
      case "$lock" in
        "$STATE/.po-navigator-move.lock"|"$STATE/.secondmate-liveness-$NEW.lock") keep+=("$lock") ;;
        *) fm_lock_release "$lock" || true ;;
      esac
    done
    HELD_LOCKS=("${keep[@]}")
    if journal_has step restarted; then
      restart="restarted"
    else
      lifecycle_restart "$NEW" || exit 1
      restart=$RESTART_RESULT
      journal step restarted
    fi
    restart_checks
  fi
  journal complete "$OP"
  CHANGED=0
  release_locks
  rename_outcome "$PLAN" "$AFTER" "$restart"
  tell_renamed "$PLAN"
  local prose
  prose=$(prose_mentions "$OLD")
  if [ -n "$prose" ]; then
    printf 'prose that still says %s, for a hand fix where it means the navigator (%s may also be a repository, org, or product name):\n' "$OLD" "$OLD"
    printf '%s\n' "$prose" | sed "s#^$MAIN_ABS/##; s#^#  #"
  fi
}

# After a restart: the record names the new id, and a herdr workspace that was
# live is still the one the record names (no second workspace was minted).
restart_checks() {
  local meta="$STATE/$NEW.meta" ws_before ws_after
  [ "$(meta_get "$meta" endpoint_task_id)" = "$NEW" ] || warn "$NEW restarted, but its endpoint record names $(meta_get "$meta" endpoint_task_id)"
  [ "$(jq -r '.endpoint.backend == "herdr" and .endpoint.workspace_live == "yes"' "$PLAN")" = true ] || return 0
  ws_before=$(jq -r .endpoint.workspace_id "$PLAN"); ws_after=$(meta_get "$meta" herdr_workspace_id)
  [ "$ws_before" = "$ws_after" ] || warn "$NEW restarted in workspace $ws_after, not its recorded workspace $ws_before"
}

main() {
  local cmd=${1:-}
  case "$cmd" in
    ''|-h|--help|help) usage; [ -n "$cmd" ] || exit 1; exit 0 ;;
  esac
  shift
  need_tools
  main_home_checks
  TMP=$(mktemp -d "${TMPDIR:-/tmp}/po-navigator.XXXXXX")
  case "$cmd" in
    inventory) cmd_inventory "$@" ;;
    move) cmd_move "$@" ;;
    rename) cmd_rename "$@" ;;
    *) usage >&2; exit 1 ;;
  esac
}

main "$@"
