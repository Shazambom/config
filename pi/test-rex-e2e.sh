#!/usr/bin/env bash
# End-to-end TDD test for Rex native Pi launch, subagent split/completion,
# OSC 7501 status, tagged root and worker leases, conflict navigation through
# Pi's own menu, and <5s app-client detach.
set -euo pipefail

repo="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
source "$repo/pi/runtime.sh"
ensure_pi_runtime
source "$repo/pi/jq.sh"
ensure_pi_jq
source "$repo/pi/command-path.sh"
source "$repo/pi/tests/rex/lab.sh"

provider_pid=''
events_pid=''
cleanup() {
  local status=$?
  trap - EXIT
  if (( status != 0 )) && [[ -n "${REX_LAB_DIR:-}" ]]; then
    for log in "$REX_LAB_DIR"/logs/*.err "$REX_LAB_DIR"/logs/*.out "$REX_LAB_DIR"/pi.log; do
      [[ -f "$log" ]] || continue
      printf '=== %s ===\n' "$log" >&2
      tail -n 40 "$log" >&2 || true
    done
  fi
  [[ -z "$events_pid" ]] || kill "$events_pid" 2>/dev/null || true
  [[ -z "$provider_pid" ]] || kill "$provider_pid" 2>/dev/null || true
  wait "$events_pid" "$provider_pid" 2>/dev/null || true
  rex_lab_stop
  exit "$status"
}
trap cleanup EXIT

rex_lab_start
rex_lab_new_session 'rex-e2e'
root_session="$REX_LAB_SESSION_ID"
root_block="$REX_LAB_BLOCK_ID"
rex_lab_attach_app "$root_session"
app_pid="$REX_LAB_LAST_APP_PID"

# Locate the active Pi CLI and patched pi-interactive-subagents package.
rex_lab_resolve_pi
pi_cli_real="$REX_LAB_PI_CLI"
subagents_pkg="$REX_LAB_SUBAGENTS_PKG"

# Start scripted loopback provider: root spawns child-1 -> child replies -> root completes.
cat > "$REX_LAB_DIR/provider.mjs" <<'EOF'
import { createServer } from 'node:http';
import { appendFileSync, writeFileSync } from 'node:fs';

const dir = process.argv[2];
let rootTurn = 0;

function messageText(m) {
  if (typeof m?.content === 'string') return m.content;
  if (Array.isArray(m?.content)) {
    return m.content.filter(p => p?.type === 'text').map(p => p.text).join('\n');
  }
  return '';
}

function sendSse(res, delta, finishReason) {
  res.writeHead(200, { 'Content-Type': 'text/event-stream' });
  res.write(`data: ${JSON.stringify({ id: 'rex-e2e', object: 'chat.completion.chunk', created: 0, model: 'test', choices: [{ index: 0, delta, finish_reason: null }] })}\n\n`);
  res.write(`data: ${JSON.stringify({ id: 'rex-e2e', object: 'chat.completion.chunk', created: 0, model: 'test', choices: [{ index: 0, delta: {}, finish_reason: finishReason }] })}\n\n`);
  res.end('data: [DONE]\n\n');
}

const server = createServer((req, res) => {
  if (req.url !== '/v1/chat/completions') { res.writeHead(404); res.end(); return; }
  let raw = '';
  req.on('data', c => { raw += c; });
  req.on('end', () => {
    const body = JSON.parse(raw);
    const texts = (body.messages ?? []).map(messageText);
    const joined = texts.join('\n');
    appendFileSync(`${dir}/requests.jsonl`, JSON.stringify({ time: Date.now(), joined }) + '\n');

    if (joined.includes('CHILD_E2E_TASK') && !joined.includes('RUN_REX_E2E')) {
      // Hold briefly so the test can observe the child split and working event.
      setTimeout(() => sendSse(res, { role: 'assistant', content: 'CHILD_E2E_RESULT_42' }, 'stop'), 1500);
      return;
    }
    if (joined.includes('CHILD_E2E_RESULT_42')) {
      writeFileSync(`${dir}/parent-got-child-result`, 'ok\n');
      sendSse(res, { role: 'assistant', content: 'ROOT_E2E_DONE' }, 'stop');
      return;
    }
    if (joined.includes('RUN_REX_E2E') && rootTurn === 0) {
      rootTurn++;
      sendSse(res, {
        role: 'assistant',
        tool_calls: [{
          index: 0,
          id: 'call-subagent-1',
          type: 'function',
          function: {
            name: 'subagent',
            arguments: JSON.stringify({
              agent: 'fixture',
              name: 'child-1',
              task: 'CHILD_E2E_TASK',
            }),
          },
        }],
      }, 'tool_calls');
      return;
    }
    sendSse(res, { role: 'assistant', content: 'WAITING_FOR_CHILD' }, 'stop');
  });
});

server.listen(0, '127.0.0.1', () => {
  writeFileSync(`${dir}/provider.port`, String(server.address().port));
});
EOF

node "$REX_LAB_DIR/provider.mjs" "$REX_LAB_DIR" 2>"$REX_LAB_DIR/logs/provider.err" &
provider_pid=$!
for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
  [[ -s "$REX_LAB_DIR/provider.port" ]] && break
  sleep 0.1
done
[[ -s "$REX_LAB_DIR/provider.port" ]] || { echo 'FAIL: provider did not bind' >&2; exit 1; }
port="$(< "$REX_LAB_DIR/provider.port")"

# Build fixture repo & private agent dir with terminalMux = "rex".
fixture="$REX_LAB_DIR/fixture-repo"
agent_home="$REX_LAB_DIR/pi-home"
agent_dir="$agent_home/agent"
session_file="$REX_LAB_DIR/root-session.jsonl"
mkdir -p "$fixture/pi" "$fixture/iterm2" "$fixture/rex" "$agent_dir/agents" "$agent_dir/lifecycle" "$REX_LAB_DIR/fakebin"
cp "$repo/pi.sh" "$fixture/pi.sh"
cp "$repo/pi/command-path.sh" "$repo/pi/launch-args.sh" "$fixture/pi/"
cp "$repo/iterm2/launch.sh" "$fixture/iterm2/"
cp "$repo/rex/setup.sh" "$fixture/rex/"
[[ ! -f "$repo/pi/terminal-mux.sh" ]] || cp "$repo/pi/terminal-mux.sh" "$fixture/pi/"
printf '#!/usr/bin/env bash\nexit 0\n' > "$fixture/init.sh"
chmod +x "$fixture/init.sh" "$fixture/pi.sh"
: > "$fixture/pi/runtime.sh"
: > "$fixture/pi/jq.sh"
ln -s "$repo/pi/node_modules" "$fixture/pi/node_modules"
# Put a recording tmux stub first on PATH to prove tmux is never invoked.
printf '#!/usr/bin/env bash\nprintf "TMUX_INVOKED %%s\\n" "$*" > %q\nexit 99\n' "$REX_LAB_DIR/tmux-invoked" > "$REX_LAB_DIR/fakebin/tmux"
chmod +x "$REX_LAB_DIR/fakebin/tmux"
ln -s "$pi_cli_real" "$REX_LAB_DIR/fakebin/pi"

cp "$repo/pi/agent/lifecycle/"* "$agent_dir/lifecycle/"
cat > "$agent_dir/models.json" <<EOF
{
  "providers": {
    "rexlab": {
      "baseUrl": "http://127.0.0.1:${port}/v1",
      "api": "openai-completions",
      "apiKey": "synthetic-only",
      "models": [{
        "id": "test",
        "name": "test",
        "reasoning": false,
        "input": ["text"],
        "contextWindow": 128000,
        "maxTokens": 1000,
        "cost": { "input": 0, "output": 0, "cacheRead": 0, "cacheWrite": 0 }
      }]
    }
  }
}
EOF
jq -n --arg pkg "$subagents_pkg" '{
  terminalMux: "rex",
  defaultProvider: "rexlab",
  defaultModel: "test",
  retry: { enabled: false },
  compaction: { enabled: false },
  extensions: ["./lifecycle/session-lifecycle.ts"],
  packages: [{ source: $pkg, skills: [], prompts: [], themes: [] }]
}' > "$agent_dir/settings.json"
cat > "$agent_dir/agents/fixture.md" <<'EOF'
---
name: fixture
description: Rex E2E child fixture
auto-exit: true
---
Reply concisely.
EOF

# Record Rex session events to observe child split and OSC 7501 working status.
rex_lab_cli events -s "$root_session" --json > "$REX_LAB_DIR/events.jsonl" 2>"$REX_LAB_DIR/logs/events.err" &
events_pid=$!

# Launch real pi.sh inside the Rex lab block.
launch_script="$REX_LAB_DIR/launch.sh"
cat > "$launch_script" <<EOF
#!/usr/bin/env bash
export PATH="$REX_LAB_DIR/fakebin:$(dirname -- "$REX_LAB_BIN"):$PATH"
export CONFIG_PI_HOME="$agent_home"
export PI_OFFLINE=1
export PI_SUBAGENT_SHELL_READY_DELAY_MS=400
unset TMUX TMUX_PANE
exec bash "$fixture/pi.sh" --session "$session_file" "RUN_REX_E2E"
EOF
chmod +x "$launch_script"
printf 'bash %q\n' "$launch_script" | rex_lab_cli send -b "$root_block"
rex_lab_cli send-key -b "$root_block" enter

# Prints the active owner record whose Rex block is (root) or is not (worker) the root block.
owner_record() {
  local want="$1" candidate
  while IFS= read -r candidate; do
    if jq -e --arg block "$root_block" --arg want "$want" '
      .status == "active" and .location.mux == "rex" and (.location.block | startswith("block:")) and
      ((.location.block == $block) == ($want == "root"))
    ' "$candidate" >/dev/null 2>&1; then
      printf '%s\n' "$candidate"
      return 0
    fi
  done < <(find "$REX_LAB_DIR" -name '*.owner.json' 2>/dev/null)
  return 1
}

# Wait for parent to receive child result (or fail early if tmux was invoked).
saw_split=0
owner_file=''
saw_worker=0
parent_done=0
for _ in $(seq 1 200); do
  if [[ -f "$REX_LAB_DIR/tmux-invoked" ]]; then
    printf 'FAIL: pi.sh invoked tmux instead of Rex native mode: %s\n' "$(< "$REX_LAB_DIR/tmux-invoked")" >&2
    exit 1
  fi
  if (( saw_split == 0 )); then
    view="$(rex_lab_cli --timeout 2s api call -s "$root_block" session.view '{}' 2>/dev/null || true)"
    if jq -e --arg parent "$root_block" '
      .windows[0].focused_block_id == $parent and
      (.windows[0].layers[0].layout.split.direction == "horizontal") and
      (.windows[0].layers[0].layout.split.before.block_id == $parent) and
      (.windows[0].layers[0].layout.split.after.block_id != null)
    ' <<< "${view:-null}" >/dev/null 2>&1; then
      saw_split=1
    fi
  fi
  [[ -n "$owner_file" ]] || owner_file="$(owner_record root || true)"
  if (( saw_worker == 0 )) && owner_record worker >/dev/null; then
    saw_worker=1
  fi
  if [[ -f "$REX_LAB_DIR/parent-got-child-result" ]]; then
    parent_done=1
    break
  fi
  sleep 0.1
done

(( parent_done == 1 )) || { echo 'FAIL: parent never received child result' >&2; exit 1; }
(( saw_split == 1 )) || { echo 'FAIL: never observed right-half child split with parent focus retained' >&2; exit 1; }
[[ -n "$owner_file" ]] || { echo 'FAIL: .owner.json did not record tagged Rex location' >&2; exit 1; }
(( saw_worker == 1 )) || { echo 'FAIL: managed worker .owner.json did not record its own Rex block' >&2; exit 1; }

# Confirm child block closed and OSC 7501 working event was observed.
child_closed=0
for _ in $(seq 1 50); do
  blocks="$(rex_lab_cli block ls -s "$root_session" --json)"
  if jq -e '.blocks | length == 1' <<< "$blocks" >/dev/null; then
    child_closed=1
    break
  fi
  sleep 0.1
done
(( child_closed == 1 )) || { echo 'FAIL: child block remained open after completion' >&2; exit 1; }
grep -q '"working"' "$REX_LAB_DIR/events.jsonl" || { echo 'FAIL: no OSC 7501 working status event observed' >&2; exit 1; }

owner_pid="$(jq -er '.pid' "$owner_file")"
owner_generation="$(jq -er '.generation' "$owner_file")"
owner_intact() {
  kill -0 "$owner_pid" 2>/dev/null &&
    jq -e --arg generation "$owner_generation" '.status == "active" and .generation == $generation' "$owner_file" >/dev/null
}

# Conflict navigation through Pi's own menu: a second Pi opening the root's
# saved session picks "Go to existing session", the menu's second entry.
launch_contender() {
  local block="$1" name="$2"
  cat > "$REX_LAB_DIR/$name.sh" <<EOF
#!/usr/bin/env bash
export PATH="$REX_LAB_DIR/fakebin:$(dirname -- "$REX_LAB_BIN"):$PATH"
export CONFIG_PI_HOME="$agent_home"
export PI_OFFLINE=1
unset TMUX TMUX_PANE
bash "$fixture/pi.sh" --session "$session_file"
printf '%s\n' "\$?" > "$REX_LAB_DIR/$name.rc"
EOF
  chmod +x "$REX_LAB_DIR/$name.sh"
  printf 'bash %q\n' "$REX_LAB_DIR/$name.sh" | rex_lab_cli send -b "$block"
  rex_lab_cli send-key -b "$block" enter
}
wait_screen() {
  local block="$1" text="$2" screen=''
  for _ in $(seq 1 150); do
    screen="$(rex_lab_cli --timeout 2s capture -b "$block" --trim 2>/dev/null || true)"
    case "$(tr '\n' ' ' <<< "$screen")" in *"$text"*) return 0 ;; esac
    sleep 0.1
  done
  printf 'FAIL: block %s never showed "%s". Last screen:\n%s\n' "$block" "$text" "$screen" >&2
  return 1
}
wait_file() {
  for _ in $(seq 1 100); do
    [[ -s "$1" ]] && return 0
    sleep 0.1
  done
  return 1
}

# Another Rex session cannot be focused from here: the contender stays blocked
# until it cancels, and the owner is untouched.
rex_lab_new_session 'rex-e2e-other'
other_block="$REX_LAB_BLOCK_ID"
launch_contender "$other_block" cross
wait_screen "$other_block" 'Session already owned'
rex_lab_cli send-key -b "$other_block" down enter
wait_screen "$other_block" 'cannot switch there'
[[ ! -e "$REX_LAB_DIR/cross.rc" ]] || { echo 'FAIL: cross-session contender exited instead of staying blocked' >&2; exit 1; }
owner_intact || { echo 'FAIL: cross-session navigation disturbed the owner' >&2; exit 1; }
sleep 0.3
rex_lab_cli send-key -b "$other_block" down down enter
wait_file "$REX_LAB_DIR/cross.rc" || { echo 'FAIL: cross-session contender did not exit on Cancel' >&2; exit 1; }
owner_intact || { echo 'FAIL: cancelling the cross-session contender disturbed the owner' >&2; exit 1; }

# The same Rex session focuses the owner's block, then the contender exits.
split_json="$(rex_lab_cli api call -s "$root_block" session.new_split "$(jq -nc --arg a "$root_block" --arg cwd "$REX_LAB_DIR/home" '{anchor_id:$a,direction:"horizontal",side:"after",ratio:0.5,focus:true,layout:{block:{flavor:"com.superlogical.terminal.shell",label:"contender",options:{cwd:$cwd}}}}')")"
same_block="$(jq -er '.block_ids[0]' <<< "$split_json")"
launch_contender "$same_block" same
wait_screen "$same_block" 'Session already owned'
focused="$(rex_lab_cli session inspect "$root_block" --json | jq -er '.windows[0].focused_block_id')"
[[ "$focused" == "$same_block" ]] || { printf 'FAIL: expected the contender block focused before navigation, got %s\n' "$focused" >&2; exit 1; }
rex_lab_cli send-key -b "$same_block" down enter
wait_file "$REX_LAB_DIR/same.rc" || { echo 'FAIL: same-session contender did not exit after navigation' >&2; exit 1; }
focused="$(rex_lab_cli session inspect "$root_block" --json | jq -er '.windows[0].focused_block_id')"
[[ "$focused" == "$root_block" ]] || { printf 'FAIL: expected focus on the owner block %s, got %s\n' "$root_block" "$focused" >&2; exit 1; }
owner_intact || { echo 'FAIL: same-session navigation disturbed the owner' >&2; exit 1; }
rex_lab_cli block close "$same_block"

# Detach last app client and assert root Pi stops within 5s with valid saved history.
start_ms="$(rex_lab_now_ms)"
rex_lab_detach_app "$app_pid"
stopped=0
for _ in $(seq 1 50); do
  if ! kill -0 "$owner_pid" 2>/dev/null; then
    stopped=1
    break
  fi
  sleep 0.1
done
end_ms="$(rex_lab_now_ms)"
elapsed_ms=$(( end_ms - start_ms ))
(( stopped == 1 )) || { printf 'FAIL: root Pi pid %s still alive >5s after last app detach\n' "$owner_pid" >&2; exit 1; }
(( elapsed_ms < 5000 )) || { printf 'FAIL: detach shutdown took %dms (>=5000ms)\n' "$elapsed_ms" >&2; exit 1; }
jq -e '.' "$session_file" >/dev/null || { echo 'FAIL: saved session history is not valid JSONL' >&2; exit 1; }
jq -e '.status != "active"' "$owner_file" >/dev/null || { echo 'FAIL: .owner.json still active after root stopped' >&2; exit 1; }

printf 'PASS: Rex E2E (launch, split, focus, OSC 7501, tagged root and worker leases, conflict navigation, detach stop in %dms).\n' "$elapsed_ms"
