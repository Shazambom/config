#!/usr/bin/env bash
# Real-server Rex session-lifecycle tests: supervisor.mjs app-client detach
# (<5s clean + abrupt lost, CLI-only/other-session stop, SIGSTOP warning/recovery,
# block close SIGKILL on hung root) and the rex.mjs helpers behind pre-claim
# tagging and conflict navigation. pi/test-rex-e2e.sh drives the same navigation
# through a real Pi's conflict menu.
set -euo pipefail

repo="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
source "$repo/pi/runtime.sh"
ensure_pi_runtime
source "$repo/pi/jq.sh"
ensure_pi_jq
source "$repo/pi/command-path.sh"
source "$repo/pi/tests/rex/lab.sh"

trap 'rex_lab_stop' EXIT
rex_lab_start

# Helper: start a disposable root claiming a session inside a real Rex block.
# Writes events to $out_dir/events.jsonl and root PID to $out_dir/root.pid.
cat > "$REX_LAB_DIR/disposable-root.mjs" <<'EOF'
import { fork } from 'node:child_process';
import { appendFileSync, writeFileSync } from 'node:fs';

const [supervisor, sessionFile, outDir, ignoreSignals] = process.argv.slice(2);
writeFileSync(`${outDir}/root.pid`, String(process.pid));
if (ignoreSignals === '1') {
  process.on('SIGHUP', () => {});
  process.on('SIGTERM', () => {});
}
const child = fork(supervisor, [], { stdio: ['ignore', 'ignore', 'ignore', 'ipc'] });
child.on('message', msg => {
  appendFileSync(`${outDir}/events.jsonl`, JSON.stringify({ time: Date.now(), ...msg }) + '\n');
  if (msg.type === 'stop' && ignoreSignals !== '1') {
    child.send({ type: 'release' }, () => {});
    setTimeout(() => process.exit(0), 50);
  }
});
child.send({
  type: 'claim',
  file: sessionFile,
  pid: process.pid,
  terminal: { mux: 'rex', block: process.env.REX_BLOCK },
});
setInterval(() => {}, 60000);
EOF

start_root_in_block() {
  local block="$1"
  local case_dir="$2"
  local ignore_sig="${3:-0}"
  mkdir -p "$case_dir"
  local runner="$case_dir/start.sh"
  cat > "$runner" <<EOF
#!/usr/bin/env bash
export PATH="$(dirname -- "$REX_LAB_BIN"):$(dirname -- "$(command -v node)"):$PATH"
unset TMUX TMUX_PANE
exec node "$REX_LAB_DIR/disposable-root.mjs" "$repo/pi/agent/lifecycle/supervisor.mjs" "$case_dir/session.jsonl" "$case_dir" "$ignore_sig"
EOF
  chmod +x "$runner"
  printf 'bash %q\n' "$runner" | rex_lab_cli send -b "$block"
  rex_lab_cli send-key -b "$block" enter
  for _ in $(seq 1 50); do
    if [[ -s "$case_dir/events.jsonl" ]] && grep -q '"type":"owned"' "$case_dir/events.jsonl"; then
      return 0
    fi
    sleep 0.1
  done
  echo "FAIL: disposable root in $case_dir never reached owned" >&2
  cat "$case_dir/events.jsonl" >&2 2>/dev/null || true
  return 1
}

wait_pid_dead() {
  local pid="$1"
  local max_ms="${2:-5000}"
  local start_ms now_ms
  start_ms="$(rex_lab_now_ms)"
  while kill -0 "$pid" 2>/dev/null; do
    now_ms="$(rex_lab_now_ms)"
    if (( now_ms - start_ms >= max_ms )); then
      return 1
    fi
    sleep 0.1
  done
  now_ms="$(rex_lab_now_ms)"
  LAST_ELAPSED_MS=$(( now_ms - start_ms ))
  return 0
}

# ── R1, R2, R3: 1 app alive -> 2 apps, detach 1 alive -> detach last stops < 5s ──
rex_lab_new_session 'r1-r3'
s1="$REX_LAB_SESSION_ID"; b1="$REX_LAB_BLOCK_ID"
rex_lab_attach_app "$s1"; app1="$REX_LAB_LAST_APP_PID"
rex_lab_attach_app "$s1"; app2="$REX_LAB_LAST_APP_PID"
start_root_in_block "$b1" "$REX_LAB_DIR/r1"
r1_pid="$(< "$REX_LAB_DIR/r1/root.pid")"
sleep 1.5
kill -0 "$r1_pid" 2>/dev/null || { echo 'FAIL: R1 root died with 2 apps attached' >&2; exit 1; }
rex_lab_detach_app "$app1"
sleep 1.5
kill -0 "$r1_pid" 2>/dev/null || { echo 'FAIL: R2 root died with 1 app still attached' >&2; exit 1; }
rex_lab_detach_app "$app2"
wait_pid_dead "$r1_pid" 5000 || { echo 'FAIL: R3 root survived >5s after last app detach' >&2; exit 1; }
grep -q '"type":"stop"' "$REX_LAB_DIR/r1/events.jsonl" || { echo 'FAIL: R3 missing stop event' >&2; exit 1; }
printf 'PASS: R1-R3 (2->1 alive, 1->0 clean detach stopped root in %dms)\n' "$LAST_ELAPSED_MS"

# ── R4: abrupt SIGKILL ("lost") stops root < 5s ──
rex_lab_new_session 'r4'
s4="$REX_LAB_SESSION_ID"; b4="$REX_LAB_BLOCK_ID"
rex_lab_attach_app "$s4"; app4="$REX_LAB_LAST_APP_PID"
start_root_in_block "$b4" "$REX_LAB_DIR/r4"
r4_pid="$(< "$REX_LAB_DIR/r4/root.pid")"
rex_lab_drop_app "$app4"
wait_pid_dead "$r4_pid" 5000 || { echo 'FAIL: R4 root survived >5s after abrupt app drop (lost)' >&2; exit 1; }
printf 'PASS: R4 (abrupt app SIGKILL / lost stopped root in %dms)\n' "$LAST_ELAPSED_MS"

# ── R5: CLI-only + other-session app must NOT keep root alive ──
rex_lab_new_session 'r5-other'
s5_other="$REX_LAB_SESSION_ID"
rex_lab_attach_app "$s5_other"; app5_other="$REX_LAB_LAST_APP_PID"
rex_lab_new_session 'r5-target'
s5="$REX_LAB_SESSION_ID"; b5="$REX_LAB_BLOCK_ID"
rex_lab_cli events -s "$s5" --json >/dev/null 2>&1 &
cli_ev_pid=$!
start_root_in_block "$b5" "$REX_LAB_DIR/r5"
r5_pid="$(< "$REX_LAB_DIR/r5/root.pid")"
wait_pid_dead "$r5_pid" 5000 || { kill "$cli_ev_pid" 2>/dev/null || true; echo 'FAIL: R5 CLI or other-session app kept root alive' >&2; exit 1; }
kill "$cli_ev_pid" 2>/dev/null || true
wait "$cli_ev_pid" 2>/dev/null || true
rex_lab_detach_app "$app5_other"
printf 'PASS: R5 (CLI-only + other-session app stopped root in %dms)\n' "$LAST_ELAPSED_MS"

# ── R6: SIGSTOP server outage -> warning after 3 failures, root stays alive, SIGCONT recovers ──
rex_lab_new_session 'r6'
s6="$REX_LAB_SESSION_ID"; b6="$REX_LAB_BLOCK_ID"
rex_lab_attach_app "$s6"; app6="$REX_LAB_LAST_APP_PID"
start_root_in_block "$b6" "$REX_LAB_DIR/r6"
r6_pid="$(< "$REX_LAB_DIR/r6/root.pid")"
kill -STOP "$REX_LAB_SERVER_PID"
warned=0
for _ in $(seq 1 65); do
  if grep -q '"type":"terminal-monitor","available":false' "$REX_LAB_DIR/r6/events.jsonl"; then
    warned=1
    break
  fi
  sleep 0.1
done
kill -CONT "$REX_LAB_SERVER_PID"
(( warned == 1 )) || { echo 'FAIL: R6 no terminal-monitor warning during SIGSTOP outage' >&2; exit 1; }
kill -0 "$r6_pid" 2>/dev/null || { echo 'FAIL: R6 root was stopped during server outage' >&2; exit 1; }
recovered=0
for _ in $(seq 1 40); do
  if grep -q '"type":"terminal-monitor","available":true' "$REX_LAB_DIR/r6/events.jsonl"; then
    recovered=1
    break
  fi
  sleep 0.1
done
(( recovered == 1 )) || { echo 'FAIL: R6 monitor did not recover after SIGCONT' >&2; exit 1; }
kill -0 "$r6_pid" 2>/dev/null || { echo 'FAIL: R6 root died on recovery' >&2; exit 1; }
rex_lab_detach_app "$app6"
wait_pid_dead "$r6_pid" 5000 || { echo 'FAIL: R6 root did not stop after post-recovery detach' >&2; exit 1; }
echo 'PASS: R6 (SIGSTOP outage warns without stopping, recovers on SIGCONT, detaches cleanly)'

# ── R7: Hung root ignoring HUP/TERM + block closed -> confirmed absence -> SIGKILL ──
rex_lab_new_session 'r7'
s7="$REX_LAB_SESSION_ID"; b7="$REX_LAB_BLOCK_ID"
rex_lab_attach_app "$s7"; app7="$REX_LAB_LAST_APP_PID"
start_root_in_block "$b7" "$REX_LAB_DIR/r7" 1
r7_pid="$(< "$REX_LAB_DIR/r7/root.pid")"
rex_lab_cli block close "$b7"
wait_pid_dead "$r7_pid" 5000 || { echo 'FAIL: R7 hung root survived >5s after block close' >&2; exit 1; }
rex_lab_detach_app "$app7"
printf 'PASS: R7 (block close on hung root confirmed absent and SIGKILLed in %dms)\n' "$LAST_ELAPSED_MS"

# ── L1-L3: rex.mjs cohesive lifecycle helpers (resolveRexTerminal, focusRexOwner) ──
rex_lab_new_session 'nav-a'
sa="$REX_LAB_SESSION_ID"; ba1="$REX_LAB_BLOCK_ID"
split_json="$(rex_lab_cli api call -s "$ba1" session.new_split "$(jq -nc --arg a "$ba1" --arg cwd "$REX_LAB_DIR/home" '{anchor_id:$a,direction:"horizontal",side:"after",ratio:0.5,focus:true,layout:{block:{flavor:"com.superlogical.terminal.shell",label:"contender",options:{cwd:$cwd}}}}')")"
ba2="$(jq -er '.block_ids[0]' <<< "$split_json")"
rex_lab_new_session 'nav-b'
sb="$REX_LAB_SESSION_ID"; bb1="$REX_LAB_BLOCK_ID"

nav_rc="$REX_LAB_DIR/nav.rc"
nav_log="$REX_LAB_DIR/nav.log"
cat > "$REX_LAB_DIR/nav-test.mjs" <<'EOF'
import assert from 'node:assert/strict';
import { resolveRexTerminal, focusRexOwner } from './rex.mjs';

const [ownBlock, sameSessionTarget, crossSessionTarget] = process.argv.slice(2);
// Verified own block -> tagged { mux: 'rex', block }.
const resolved = await resolveRexTerminal();
assert.deepEqual(resolved, { mux: 'rex', block: ownBlock });

// Foreign live REX_BLOCK -> undefined (never poisons .owner.json).
process.env.REX_BLOCK = crossSessionTarget;
assert.equal(await resolveRexTerminal(), undefined);
process.env.REX_BLOCK = ownBlock;

// Cross-session focus must refuse safely with REX_NAVIGATION_UNSUPPORTED.
await assert.rejects(
  () => focusRexOwner(ownBlock, crossSessionTarget),
  err => err?.code === 'REX_NAVIGATION_UNSUPPORTED',
);

// Same-session focus must switch focus to owner block and pass read-back verification.
await focusRexOwner(ownBlock, sameSessionTarget);
console.log('PASS: L1-L3 (pre-claim ancestry verification, cross-session safe refusal, same-session focus read-back)');
EOF
cat > "$REX_LAB_DIR/run-nav.sh" <<EOF
#!/usr/bin/env bash
export PATH="$(dirname -- "$REX_LAB_BIN"):$(dirname -- "$(command -v node)"):$PATH"
unset TMUX TMUX_PANE
cp "$repo/pi/agent/lifecycle/rex.mjs" "$REX_LAB_DIR/rex.mjs"
node "$REX_LAB_DIR/nav-test.mjs" "$ba2" "$ba1" "$bb1" >"$nav_log" 2>&1
printf '%s\n' "\$?" > "$nav_rc"
EOF
chmod +x "$REX_LAB_DIR/run-nav.sh"
printf 'bash %q\n' "$REX_LAB_DIR/run-nav.sh" | rex_lab_cli send -b "$ba2"
rex_lab_cli send-key -b "$ba2" enter
for _ in $(seq 1 100); do
  [[ -s "$nav_rc" ]] && break
  sleep 0.1
done
cat "$nav_log" >&2 || true
[[ -s "$nav_rc" && "$(< "$nav_rc")" == 0 ]] || { echo 'FAIL: L1-L3 nav-test failed' >&2; exit 1; }
focused_after="$(rex_lab_cli session inspect "$ba1" --json | jq -er '.windows[0].focused_block_id')"
[[ "$focused_after" == "$ba1" ]] || { printf 'FAIL: expected focus on %s, got %s\n' "$ba1" "$focused_after" >&2; exit 1; }

echo 'PASS: Rex lifecycle suite (R1-R7 + L1-L3).'
