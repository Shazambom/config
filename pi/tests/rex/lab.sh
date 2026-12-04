#!/usr/bin/env bash
# Shared private Rex 1.0.1 lab harness (Bash 3.2 + jq).
# Source from pi/test-rex-*.sh or run directly as: bash pi/tests/rex/lab.sh self-test
set -euo pipefail

_rex_lab_repo="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../../.." && pwd)"
REX_LAB_APP_CLIENT="$_rex_lab_repo/pi/tests/rex/app-client.mjs"
REX_LAB_BIN=''
REX_LAB_SOCK_DIR=''
REX_LAB_SOCK=''
REX_LAB_DIR=''
REX_LAB_SERVER_PID=''
REX_LAB_CLIENT_PIDS=()

source "$_rex_lab_repo/pi/terminal-mux.sh"

rex_lab_find_bin() {
  pi_rex_command
}

rex_lab_cli() {
  "$REX_LAB_BIN" --autostart=false -S "unix://$REX_LAB_SOCK" "$@"
}

rex_lab_now_ms() {
  jq -n 'now * 1000 | floor'
}

# Resolves the active Pi CLI and patched pi-interactive-subagents package into
# REX_LAB_PI_CLI and REX_LAB_SUBAGENTS_PKG.
rex_lab_resolve_pi() {
  local pi_cli_bin="$_rex_lab_repo/pi/node_modules/.bin/pi"
  if [[ -x "$pi_cli_bin" ]]; then
    REX_LAB_PI_CLI="$(pi_real_command "$pi_cli_bin")"
  else
    REX_LAB_PI_CLI="$(pi_real_command "$(command -v pi)")"
  fi
  local subagents_ref
  subagents_ref="$(jq -er '.[] | select(.name == "pi-interactive-subagents") | .ref' "$_rex_lab_repo/pi/upstream.json")"
  REX_LAB_SUBAGENTS_PKG="$_rex_lab_repo/pi/upstream/pi-interactive-subagents-$subagents_ref"
  [[ -d "$REX_LAB_SUBAGENTS_PKG" ]] || {
    echo "FAIL: missing $REX_LAB_SUBAGENTS_PKG; run init.sh --pi-no-terminal first" >&2
    return 1
  }
}

rex_lab_start() {
  REX_LAB_BIN="$(rex_lab_find_bin || true)"
  if [[ -z "$REX_LAB_BIN" ]]; then
    printf '%s\n' 'BLOCKED: rex CLI not found' >&2
    return 2
  fi
  local tmp_base="${TMPDIR:-/tmp}"
  tmp_base="${tmp_base%/}"
  # macOS sun_path is 104 bytes; also stay outside $HOME so Pi 1.8.0 does not
  # discover ~/.pi as an untrusted ancestor project directory in lab cwds.
  if (( ${#tmp_base} > 60 )) || [[ "$tmp_base" == "${HOME%/}"/* ]]; then
    tmp_base='/tmp'
  fi
  REX_LAB_SOCK_DIR="$(mktemp -d "${tmp_base}/rx.XXXXXX")"
  REX_LAB_SOCK="$REX_LAB_SOCK_DIR/s.sock"
  if (( ${#REX_LAB_SOCK} >= 100 )); then
    printf 'FAIL: Rex socket path too long (%d bytes): %s\n' "${#REX_LAB_SOCK}" "$REX_LAB_SOCK" >&2
    return 1
  fi
  REX_LAB_DIR="$(mktemp -d "${tmp_base}/pi-rex-lab.XXXXXX")"
  mkdir -p "$REX_LAB_DIR/home" "$REX_LAB_DIR/state" "$REX_LAB_DIR/zdot" "$REX_LAB_DIR/logs"
  : > "$REX_LAB_DIR/init.lua"
  # macOS login -flp resets HOME; re-export private HOME in ZDOTDIR/.zshenv so
  # lab shells never source the developer's ~/.zshrc or touch real ~/.pi.
  printf 'export HOME=%q\nexport PI_REX_LAB_ZSHENV=1\n' "$REX_LAB_DIR/home" > "$REX_LAB_DIR/zdot/.zshenv"
  : > "$REX_LAB_DIR/zdot/.zshrc"

  local server_path rex_shell
  server_path="$(dirname -- "$REX_LAB_BIN"):$PATH"
  rex_shell="$(type -P zsh || type -P bash || echo /bin/sh)"
  (
    exec env -i \
      PATH="$server_path" \
      HOME="$REX_LAB_DIR/home" \
      USER="${USER:-$(id -un)}" \
      SHELL="$rex_shell" \
      TERM='xterm-256color' \
      ZDOTDIR="$REX_LAB_DIR/zdot" \
      REX_SERVER="unix://$REX_LAB_SOCK" \
      "$REX_LAB_BIN" server run \
        --listen "unix://$REX_LAB_SOCK" \
        --state-dir "$REX_LAB_DIR/state" \
        --config "$REX_LAB_DIR/init.lua" \
        --restore=false \
        "$@" \
        >"$REX_LAB_DIR/logs/server.out" 2>"$REX_LAB_DIR/logs/server.err"
  ) &
  REX_LAB_SERVER_PID=$!

  local i
  for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 27 28 29 30 31 32 33 34 35 36 37 38 39 40; do
    if ! kill -0 "$REX_LAB_SERVER_PID" 2>/dev/null; then
      printf 'FAIL: Rex lab server exited early\n' >&2
      cat "$REX_LAB_DIR/logs/server.err" >&2 || true
      return 1
    fi
    if [[ -S "$REX_LAB_SOCK" ]] && rex_lab_cli --timeout 1s session ls --json >/dev/null 2>&1; then
      return 0
    fi
    sleep 0.1
  done
  printf 'FAIL: Rex lab server did not become ready at %s\n' "$REX_LAB_SOCK" >&2
  cat "$REX_LAB_DIR/logs/server.err" >&2 || true
  return 1
}

# Creates a new session and sets REX_LAB_SESSION_ID and REX_LAB_BLOCK_ID.
rex_lab_new_session() {
  local label="${1:-lab}"
  local cwd="${2:-$REX_LAB_DIR/home}"
  local json
  json="$(rex_lab_cli --timeout 5s new "$label" --cwd "$cwd" --json)"
  REX_LAB_SESSION_ID="$(jq -er '.session_id' <<< "$json")"
  REX_LAB_BLOCK_ID="$(jq -er '.initial_windows[0].block_ids[0]' <<< "$json")"
}

# Attaches a real rex.control.v1 app client to session_id.
# Sets REX_LAB_LAST_APP_PID and REX_LAB_LAST_APP_CLIENT_ID.
rex_lab_attach_app() {
  local session_id="$1"
  local idx="${#REX_LAB_CLIENT_PIDS[@]}"
  local out="$REX_LAB_DIR/logs/app-${idx}.out"
  local err="$REX_LAB_DIR/logs/app-${idx}.err"
  node "$REX_LAB_APP_CLIENT" "$REX_LAB_SOCK" "$session_id" >"$out" 2>"$err" &
  local pid=$!
  REX_LAB_CLIENT_PIDS+=("$pid")
  REX_LAB_LAST_APP_PID="$pid"
  local i
  for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 27 28 29 30; do
    if grep -q '^ATTACHED ' "$out" 2>/dev/null; then
      REX_LAB_LAST_APP_CLIENT_ID="$(awk '/^ATTACHED / { print $2; exit }' "$out")"
      return 0
    fi
    if ! kill -0 "$pid" 2>/dev/null; then
      printf 'FAIL: app-client exited before attaching\n' >&2
      cat "$err" >&2 || true
      return 1
    fi
    sleep 0.1
  done
  printf 'FAIL: app-client timed out waiting to attach\n' >&2
  cat "$err" >&2 || true
  return 1
}

rex_lab_detach_app() {
  local pid="$1"
  kill -USR1 "$pid" 2>/dev/null || true
  local i
  for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
    if ! kill -0 "$pid" 2>/dev/null; then
      wait "$pid" 2>/dev/null || true
      return 0
    fi
    sleep 0.1
  done
  kill -KILL "$pid" 2>/dev/null || true
  wait "$pid" 2>/dev/null || true
}

rex_lab_drop_app() {
  local pid="$1"
  kill -KILL "$pid" 2>/dev/null || true
  wait "$pid" 2>/dev/null || true
}

rex_lab_stop() {
  local pid i
  if (( ${#REX_LAB_CLIENT_PIDS[@]} > 0 )); then
    for pid in "${REX_LAB_CLIENT_PIDS[@]}"; do
      if kill -0 "$pid" 2>/dev/null; then
        kill -USR1 "$pid" 2>/dev/null || true
      fi
    done
    sleep 0.1
    for pid in "${REX_LAB_CLIENT_PIDS[@]}"; do
      if kill -0 "$pid" 2>/dev/null; then
        kill -KILL "$pid" 2>/dev/null || true
      fi
      wait "$pid" 2>/dev/null || true
    done
    REX_LAB_CLIENT_PIDS=()
  fi
  if [[ -n "${REX_LAB_SERVER_PID:-}" ]]; then
    if kill -0 "$REX_LAB_SERVER_PID" 2>/dev/null; then
      kill -TERM "$REX_LAB_SERVER_PID" 2>/dev/null || true
      for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
        kill -0 "$REX_LAB_SERVER_PID" 2>/dev/null || break
        sleep 0.1
      done
      if kill -0 "$REX_LAB_SERVER_PID" 2>/dev/null; then
        kill -KILL "$REX_LAB_SERVER_PID" 2>/dev/null || true
      fi
    fi
    wait "$REX_LAB_SERVER_PID" 2>/dev/null || true
    REX_LAB_SERVER_PID=''
  fi
  [[ -z "${REX_LAB_SOCK_DIR:-}" ]] || rm -rf -- "$REX_LAB_SOCK_DIR"
  [[ -z "${REX_LAB_DIR:-}" ]] || rm -rf -- "$REX_LAB_DIR"
  REX_LAB_SOCK_DIR=''
  REX_LAB_SOCK=''
  REX_LAB_DIR=''
}

if [[ "${BASH_SOURCE[0]}" == "$0" && "${1:-}" == 'self-test' ]]; then
  source "$_rex_lab_repo/pi/runtime.sh"
  ensure_pi_runtime
  source "$_rex_lab_repo/pi/jq.sh"
  ensure_pi_jq
  trap 'rex_lab_stop' EXIT

  rex_lab_start
  (( ${#REX_LAB_SOCK} < 100 )) || { echo 'FAIL: socket path >= 100 bytes' >&2; exit 1; }
  rex_lab_new_session 'self-test'

  # Verify shell isolation: private HOME + ZDOTDIR active, no developer ~/.zshrc pollution.
  probe_file="$REX_LAB_DIR/shell-probe"
  printf 'printf "%%s\\n%%s\\n%%s\\n" "$HOME" "${PI_REX_LAB_ZSHENV:-0}" "$REX_BLOCK" > %q\n' "$probe_file" \
    | rex_lab_cli send -b "$REX_LAB_BLOCK_ID"
  rex_lab_cli send-key -b "$REX_LAB_BLOCK_ID" enter
  for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 27 28 29 30; do
    [[ -s "$probe_file" ]] && break
    sleep 0.1
  done
  [[ -s "$probe_file" ]] || { echo 'FAIL: shell probe file not written' >&2; exit 1; }
  { IFS= read -r got_home; IFS= read -r got_zdot; IFS= read -r got_block; } < "$probe_file"
  [[ "$got_home" == "$REX_LAB_DIR/home" ]] || { printf 'FAIL: lab shell HOME drifted: %s\n' "$got_home" >&2; exit 1; }
  [[ "$got_zdot" == '1' ]] || { echo 'FAIL: lab ZDOTDIR .zshenv not sourced' >&2; exit 1; }
  [[ "$got_block" == "$REX_LAB_BLOCK_ID" ]] || { printf 'FAIL: REX_BLOCK mismatch: %s\n' "$got_block" >&2; exit 1; }

  # Verify app-client attach -> connected -> clean detach -> empty.
  rex_lab_attach_app "$REX_LAB_SESSION_ID"
  app1="$REX_LAB_LAST_APP_PID"
  clients="$(rex_lab_cli client ls -s "$REX_LAB_BLOCK_ID" --json)"
  jq -e '.clients | length == 1 and .[0].info.kind == "app" and .[0].connection_state == "connected"' <<< "$clients" >/dev/null \
    || { printf 'FAIL: expected 1 connected app client, got: %s\n' "$clients" >&2; exit 1; }
  rex_lab_detach_app "$app1"
  clients="$(rex_lab_cli client ls -s "$REX_LAB_BLOCK_ID" --json)"
  jq -e '.clients | length == 0' <<< "$clients" >/dev/null \
    || { printf 'FAIL: expected 0 clients after clean detach, got: %s\n' "$clients" >&2; exit 1; }

  # Verify abrupt drop -> connection_state == "lost" within 2s.
  rex_lab_attach_app "$REX_LAB_SESSION_ID"
  app2="$REX_LAB_LAST_APP_PID"
  rex_lab_drop_app "$app2"
  saw_lost=0
  for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
    clients="$(rex_lab_cli client ls -s "$REX_LAB_BLOCK_ID" --json)"
    if jq -e '.clients | length == 0 or (length == 1 and .[0].connection_state == "lost")' <<< "$clients" >/dev/null; then
      saw_lost=1
      break
    fi
    sleep 0.1
  done
  (( saw_lost == 1 )) || { printf 'FAIL: dropped app stayed connected: %s\n' "$clients" >&2; exit 1; }

  # Verify clean server shutdown and cleanup.
  saved_pid="$REX_LAB_SERVER_PID"
  saved_dir="$REX_LAB_DIR"
  saved_sock_dir="$REX_LAB_SOCK_DIR"
  trap - EXIT
  rex_lab_stop
  if kill -0 "$saved_pid" 2>/dev/null; then
    echo 'FAIL: Rex lab server PID still alive after rex_lab_stop' >&2
    exit 1
  fi
  [[ ! -e "$saved_dir" && ! -e "$saved_sock_dir" ]] || { echo 'FAIL: lab directories leaked' >&2; exit 1; }
  echo 'PASS: Rex private lab self-test (isolation, app-client attach/detach/drop, clean shutdown).'
fi
