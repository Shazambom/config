#!/usr/bin/env bash
set -euo pipefail
source "$(dirname -- "${BASH_SOURCE[0]}")/tests/common.sh"
[[ $# == 0 ]] || fail 'Usage: pi/test-extensions.sh'
for name in $(compgen -e); do
  case "$name" in
    *API_KEY*|*TOKEN*|*SECRET*|GOOGLE_CSE_ID|GOOGLE_CUSTOM_SEARCH_ENGINE_ID|PI_SUBAGENT*|PI_CODING_AGENT_DIR|TMUX*) unset "$name" ;;
  esac
done
export PI_CODING_AGENT_DIR="$CONFIG_PI_HOME/agent" PI_OFFLINE=1
export PI_BROWSER_PROFILE="$test_dir/browser-profile"
export PATH="$repo/pi/node_modules/.bin:$PATH"
export PI_SUBAGENT_SHELL_READY_DELAY_MS=1000
printf '%s\n' PORTABLE_PI_CHILD_EVIDENCE > evidence.txt
jq -e --slurpfile source "$repo/pi/agent/settings.json" '
  .["observational-memory"].models == $source[0].["observational-memory"].models
' "$PI_CODING_AGENT_DIR/settings.json" >/dev/null || fail 'Memory worker models differ from repository configuration'
mkfifo "$test_dir/model-status"
exec 3<> "$test_dir/model-status"
node "$repo/pi/tests/model-fixture.mjs" > "$test_dir/model-status" 2> "$test_dir/model.log" &
IFS= read -r -t 30 port <&3 || fail 'Model fixture startup timed out'
case "$port" in ''|*[!0-9]*) fail "Invalid fixture port: $port" ;; esac
export PI_TEST_URL="http://127.0.0.1:$port"
jq -n --arg url "$PI_TEST_URL" '{providers: {
  smoke: {
    baseUrl: ($url + "/v1"), api: "openai-completions", apiKey: "local-test-only",
    models: [{id: "smoke", contextWindow: 128000, maxTokens: 1024}]
  },
  authfail: {
    baseUrl: ($url + "/auth/v1"), api: "openai-completions", apiKey: "local-invalid-test-key",
    models: [{id: "smoke", contextWindow: 128000, maxTokens: 1024}]
  }
}}' > "$PI_CODING_AGENT_DIR/models.json"
jq '.terminalMux = "tmux" | .defaultProvider = "smoke" | .defaultModel = "smoke" | .defaultThinkingLevel = "off" | .retry.enabled = false | .defaultProjectTrust = "yes"' \
  "$PI_CODING_AGENT_DIR/settings.json" > "$test_dir/settings.json"
mv "$test_dir/settings.json" "$PI_CODING_AGENT_DIR/settings.json"
tmux_socket="$test_dir/tmux.sock"
export TMUX_PANE="$(tmux -S "$tmux_socket" -f /dev/null new-session -d -s fixture -x 220 -y 60 -P -F '#{pane_id}' '/bin/bash --noprofile --norc')"
tmux -S "$tmux_socket" set-option -g default-shell /bin/bash
tmux -S "$tmux_socket" set-option -g default-command '/bin/bash --noprofile --norc'
# Attach a private PTY client so session-lifecycle observes a live terminal.
env -u TMUX -u TMUX_PANE TERM=xterm-256color python3 -c '
import fcntl, os, pty, select, struct, subprocess, sys, termios
m, s = pty.openpty()
fcntl.ioctl(s, termios.TIOCSWINSZ, struct.pack("HHHH", 60, 220, 0, 0))
def terminal():
    os.setsid()
    fcntl.ioctl(0, termios.TIOCSCTTY, 0)
p = subprocess.Popen(["tmux", "-S", sys.argv[1], "attach-session", "-t", "fixture"], stdin=s, stdout=s, stderr=s, preexec_fn=terminal)
os.close(s)
try:
    while p.poll() is None:
        if select.select([m], [], [], 0.2)[0]:
            try:
                if not os.read(m, 65536): break
            except OSError:
                break
finally:
    os.close(m)
' "$tmux_socket" >/dev/null 2>&1 &
for ((i = 0; i < 50; i++)); do
  [[ "$(tmux -S "$tmux_socket" display-message -p -t fixture '#{session_attached}' 2>/dev/null || echo 0)" -ge 1 ]] && break
  sleep 0.1
done
[[ "$(tmux -S "$tmux_socket" display-message -p -t fixture '#{session_attached}' 2>/dev/null || echo 0)" -ge 1 ]] || fail 'Private tmux client failed to attach'
export TMUX="$(tmux -S "$tmux_socket" display-message -p '#{socket_path},#{pid},0')"
node "$repo/pi/tests/extension-fixture.mjs" > "$test_dir/extensions.log" 2>&1 &
fixture_pid=$!
start_deadline "$fixture_pid" 150
if ! wait "$fixture_pid"; then
  tail -80 "$test_dir/extensions.log" >&2
  tmux -S "$tmux_socket" list-panes -a -F '#{pane_id}' > "$test_dir/panes"
  while IFS= read -r pane; do tmux -S "$tmux_socket" capture-pane -p -t "$pane" -S -80 >&2; done < "$test_dir/panes"
  fail 'Extension fixture failed or timed out'
fi
stop_deadline
[[ ! -s "$test_dir/model.log" ]] || fail 'Model fixture assertions failed'
grep '^PASS:' "$test_dir/extensions.log" || fail 'Missing fixture completion'
