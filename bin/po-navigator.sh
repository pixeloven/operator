#!/usr/bin/env bash
# po-navigator.sh - PixelOven navigator (secondmate) reorganisation tool (ADR-0042).
#
# Reorganising which home owns which work is an ordinary, guarded operation
# here instead of a hand-stitched migration. This first slice carries two
# subcommands; rename, merge, split, and retire are later slices.
#
#   inventory  read-only: per home (main plus every route in the main home's
#              data/secondmates.md) the open, queued, held, in-flight, and kept
#              Done items, the open decisions, and the past requests, plus the
#              drift list. It writes nothing anywhere.
#   move       move queued items (held items allowed) from one home to another,
#              carrying their open decisions and the report folders they name,
#              and refuse to report success unless the before and after counts
#              add up.
#
# Run it only from the main (primary) home: FM_HOME, else FM_ROOT_OVERRIDE,
# else this script's code root. A secondmate home is refused. A move is also
# refused while the away or quiet posture record exists (state/.afk or
# state/.afk-contract); inventory and --dry-run are read-only and always run.
# Every route must be local; a remote route is refused by move and reported by
# inventory. Every backlog is addressed as <home>/data/backlog.md with the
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
#   decision of its own, or a non-captain hold plus an open decision.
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
# Usage:
#   po-navigator.sh inventory [--json] [--home main|<id>] [--repo <r>] [--match <text>]
#   po-navigator.sh move <from> <to> <item>... [--dry-run]
#
# --repo and --match list candidate open items (repo equal to <r>; id or title
# containing <text>, case-insensitive); membership of a slice stays the
# spotter's judgment. --json prints the snapshot (schema
# po-navigator-inventory.v1) instead of the table.
#
# Exit status: 0 success (a move verified, or already in place); 1 usage
# error, refusal, or failure before anything changed; 3 a move that changed
# records but did not verify, or stopped partway - its journal is kept and
# re-running the same command resumes it.
# Requires bash, jq, perl, and a compatible tasks-axi on PATH.
# PO_NAVIGATOR_SEND replaces bin/fm-send.sh for the receiver note (tests only).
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
    *) usage >&2; exit 1 ;;
  esac
}

main "$@"
