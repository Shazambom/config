#!/usr/bin/env bash
# Terminal multiplexer selection, Rex block ownership verification, and tmux/iTerm2
# setup helper (Bash 3.2 + jq). Sourced by pi/setup.sh, init.sh, and pi.sh.

pi_terminal_mux_setting() {
  local settings="${1:-}"
  if [[ -z "$settings" || ! -f "$settings" ]]; then
    printf '%s\n' 'tmux'
    return 0
  fi
  local value
  if ! value="$(jq -er '
    if (has("terminalMux") | not) or (.terminalMux == null) then "tmux"
    elif (.terminalMux | type) == "string" and (.terminalMux == "tmux" or .terminalMux == "rex" or .terminalMux == "auto") then .terminalMux
    else error("invalid")
    end
  ' "$settings" 2>/dev/null)"; then
    printf 'Invalid terminalMux in %s; allowed values are "tmux", "rex", or "auto".\n' "$settings" >&2
    return 1
  fi
  printf '%s\n' "$value"
}

pi_rex_command() {
  if [[ -n "${REX_BIN_DIR:-}" && -f "${REX_BIN_DIR}/rex" && -x "${REX_BIN_DIR}/rex" ]]; then
    printf '%s\n' "${REX_BIN_DIR}/rex"
    return 0
  fi
  if type -P rex >/dev/null 2>&1; then
    type -P rex
    return 0
  fi
  local app_rex="${HOME}/Library/Application Support/com.superlogical.rex/RexServer/Versions/Current/Rex Server.app/Contents/MacOS/rex"
  if [[ -f "$app_rex" && -x "$app_rex" ]]; then
    printf '%s\n' "$app_rex"
    return 0
  fi
  return 1
}

pi_rex_missing_hint() {
  printf '%s\n' 'Rex CLI not found. Install Rex (or add rex to PATH) to use terminalMux "rex" or "auto".' >&2
}

pi_rex_owned_block() {
  [[ -z "${TMUX:-}" ]] || return 1
  local block="${REX_BLOCK:-}"
  [[ "$block" =~ ^block:[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$ ]] || return 1
  local rex_bin
  rex_bin="$(pi_rex_command)" || return 1
  local reply child_pid
  reply="$("$rex_bin" --autostart=false --timeout 2s block call -b "$block" process 2>/dev/null)" || return 1
  child_pid="$(jq -er '
    if (.child.pid | type) == "number" and .child.pid > 0 and (.child.pid | floor) == .child.pid
    then .child.pid else empty end
  ' <<< "$reply" 2>/dev/null)" || return 1
  # 0-fork fast path: block root shell is this process or direct parent.
  if [[ "$$" == "$child_pid" || "$PPID" == "$child_pid" ]]; then
    return 0
  fi
  # 1-fork fallback: walk ppid chain up to 32 hops in memory.
  ps -eo pid=,ppid= 2>/dev/null | awk -v cur="$$" -v target="$child_pid" '
    { ppid[$1] = $2 }
    END {
      for (i = 0; i < 32 && cur > 1; i++) {
        if (cur == target) exit 0
        if (!(cur in ppid) || ppid[cur] == cur) exit 1
        cur = ppid[cur]
      }
      exit (cur == target ? 0 : 1)
    }
  '
}

pi_resolve_terminal_mux() {
  local settings="${1:-}"
  local mode
  mode="$(pi_terminal_mux_setting "$settings")" || return 1
  case "$mode" in
    tmux)
      pi_terminal_mux='tmux'
      return 0
      ;;
    auto)
      if pi_rex_owned_block; then
        pi_terminal_mux='rex'
      else
        pi_terminal_mux='tmux'
      fi
      return 0
      ;;
    rex)
      if pi_rex_owned_block; then
        pi_terminal_mux='rex'
        return 0
      fi
      printf '%s\n' 'terminalMux is set to "rex", but pi is not running inside a verified Rex terminal block (outside tmux). Start pi inside Rex, or set "terminalMux" to "auto" or "tmux" in pi/agent/settings.json.' >&2
      pi_rex_command >/dev/null 2>&1 || pi_rex_missing_hint
      return 1
      ;;
  esac
}

pi_setup_tmux_terminal() {
  local repo_dir="$1"
  bash "$repo_dir/tmux/setup.sh"
  bash "$repo_dir/iterm2/setup.sh"
  if ! bash "$repo_dir/iterm2/runtime.sh"; then
    printf '%s\n' 'iTerm2 tab helper setup failed; Pi can still launch without repositioning.' >&2
  elif [[ -z "${CONFIG_PI_HOME:-}" && "$(uname -s)" == Darwin &&
          "$(defaults read com.googlecode.iterm2 LoadPrefsFromCustomFolder 2>/dev/null || true)" != 1 ]] && pgrep -x iTerm2 >/dev/null; then
    if ! "$HOME/.config/portable-pi/iterm2-venv/bin/python3" "$repo_dir/iterm2/reorder.py" --native-selection; then
      printf '%s\n' 'iTerm2 native copy/paste setup failed; existing terminal preferences were not fully updated.' >&2
    fi
  fi
}
