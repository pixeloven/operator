#!/usr/bin/env bash
# Drive bin/fm-captain-hold.sh end to end in a disposable lab home.
# usage: captain-hold-drive.sh <repo-root> <lab-home> <hold-script>
set -u
ROOT=$1 H=$2 SCRIPT=$3
export FM_HOME=$H TMUX_TMPDIR=$H/tmux
unset TMUX FM_STATE_OVERRIDE FM_DATA_OVERRIDE FM_CONFIG_OVERRIDE FM_ROOT_OVERRIDE FM_PROJECTS_OVERRIDE
mkdir -p "$H/data" "$H/state" "$H/config" "$H/projects/sample"
printf 'backend = "markdown"\n\n[markdown]\npath = "data/backlog.md"\ndone_keep = 10\n' > "$H/.tasks.toml"
printf '## In flight\n\n## Queued\n\n## Done\n' > "$H/data/backlog.md"
touch "$H/config/hold-answer-words"
id=sample-review
run() { echo "\$ $*"; "$@"; echo "[exit=$?]"; }
(cd "$H" && run tasks-axi add $id "Review a sample change" --kind scout --repo sample --start)
printf 'window=firstmate:fm-%s\nworktree=%s/projects/missing\nproject=%s/projects/sample\nharness=codex\nkind=scout\nmode=scout\nspawn_gen=lab-1\n' $id "$H" "$H" > "$H/state/$id.meta"
printf 'done: report complete\n' > "$H/state/$id.status"
run "$SCRIPT" hold sample-call --title "Which change first" --reason "captain choice pending" --repo sample
printf 'Ship the smaller change first.\n' > "$H/decision.txt"
run "$SCRIPT" answer sample-call --decision-file "$H/decision.txt"
(cd "$H" && run tasks-axi prune --state done --keep 0)
echo "--- archived record (data/done-archive.md) ---"; cat "$H/data/done-archive.md"
[ -n "${TAMPER:-}" ] && { sed -i "s/smaller change/larger change/g" "$H/data/done-archive.md"; echo "--- tampered archive ---"; grep -A3 "Captain decision" "$H/data/done-archive.md"; }
run "$SCRIPT" complete $id sample-call
