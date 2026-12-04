#!/usr/bin/env bash
# Boundary and real-CLI tests for the Rex subagent backend (layout, 9-child
# burst, capacity 409, ownership, completion, steering, ask_question + OSC 7501).
set -euo pipefail

repo="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
source "$repo/pi/runtime.sh"
ensure_pi_runtime
source "$repo/pi/jq.sh"
ensure_pi_jq
source "$repo/pi/command-path.sh"
source "$repo/pi/tests/rex/lab.sh"

rex_lab_resolve_pi
pi_cli_real="$REX_LAB_PI_CLI"
subagents_pkg="$REX_LAB_SUBAGENTS_PKG"

run_in_block() {
  local mode="$1"
  shift
  rex_lab_start "$@"
  rex_lab_new_session "subagents-$mode"
  local parent_block="$REX_LAB_BLOCK_ID"
  local foreign_block=''
  if [[ "$mode" == main ]]; then
    rex_lab_new_session 'foreign-session'
    foreign_block="$REX_LAB_BLOCK_ID"
  fi

  local agent_dir="$REX_LAB_DIR/agent"
  mkdir -p "$agent_dir"
  printf '{"terminalMux":"rex"}\n' > "$agent_dir/settings.json"
  local rc_file="$REX_LAB_DIR/run.rc"
  local log_file="$REX_LAB_DIR/run.log"
  local runner="$REX_LAB_DIR/run.sh"
  cat > "$runner" <<EOF
#!/usr/bin/env bash
export PATH="$(dirname -- "$REX_LAB_BIN"):$(dirname -- "$(command -v node)"):$PATH"
export PI_CODING_AGENT_DIR="$agent_dir"
export PI_OFFLINE=1
export REX_LAB_BIN="$REX_LAB_BIN"
export REX_LAB_SERVER_PID="$REX_LAB_SERVER_PID"
export REX_TEST_CLI="$pi_cli_real"
export REX_FOREIGN_BLOCK="$foreign_block"
export REX_LOG_FILE="$log_file"
unset TMUX TMUX_PANE CONFIG_PI_HOME
node "$repo/pi/tests/rex/subagents.mjs" "$subagents_pkg" "$REX_LAB_DIR" "$mode" 2>"$log_file.err"
rc=\$?
printf '%s\n' "\$rc" > "$rc_file"
EOF
  chmod +x "$runner"
  # Run directly inside the block TTY (keep stdout as TTY so isTTY check passes).
  printf 'bash %q\n' "$runner" | rex_lab_cli send -b "$parent_block"
  rex_lab_cli send-key -b "$parent_block" enter

  local waited=0
  while (( waited < 600 )); do
    [[ -s "$rc_file" ]] && break
    sleep 0.1
    waited=$(( waited + 1 ))
  done
  [[ ! -f "$log_file" ]] || cat "$log_file" >&2
  [[ ! -s "$log_file.err" ]] || cat "$log_file.err" >&2
  local rc=1
  if [[ -s "$rc_file" ]]; then
    rc="$(< "$rc_file")"
  else
    echo "FAIL: subagents.mjs ($mode) timed out" >&2
  fi
  rex_lab_stop
  return "$rc"
}

trap 'rex_lab_stop' EXIT
run_in_block main
run_in_block capacity --max-panes 5
trap - EXIT
echo 'PASS: Rex subagents suite (layout, bursts, capacity, ownership, completion, steering, OSC 7501).'
