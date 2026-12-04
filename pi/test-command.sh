#!/usr/bin/env bash
set -euo pipefail
repo="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
test_dir="$(mktemp -d "${TMPDIR:-/tmp}/pi command.XXXXXX")"
test_dir="$(cd -- "$test_dir" && pwd -P)"
trap 'rm -rf -- "$test_dir"' EXIT
fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
source "$repo/pi/runtime.sh"
source "$repo/pi/jq.sh"
ensure_pi_jq
export HOME="$test_dir/home" PATH="$test_dir/bin:$PATH"
unset CONFIG_PI_HOME TMUX REX_BLOCK REX_BIN_DIR REX_SERVER
mkdir -p "$HOME" "$test_dir/bin" "$test_dir/package/dist/bundle" "$test_dir/repo quote's/pi" "$test_dir/repo quote's/tmux" "$test_dir/repo quote's/iterm2" "$test_dir/repo quote's/rex"
fixture="$test_dir/repo quote's"
cp "$repo/pi.sh" "$fixture/pi.sh"
cp "$repo/pi/command-path.sh" "$repo/pi/install-command.sh" "$repo/pi/launch-args.sh" "$fixture/pi/"
[[ ! -f "$repo/pi/terminal-mux.sh" ]] || cp "$repo/pi/terminal-mux.sh" "$fixture/pi/"
cp "$repo/iterm2/launch.sh" "$fixture/iterm2/"
export PI_TEST_TERM_SETUP_LOG="$test_dir/term-setup"
for target in tmux/setup.sh iterm2/setup.sh iterm2/runtime.sh rex/setup.sh; do
  printf '#!/usr/bin/env bash\nprintf "%%s\\n" %q >> "$PI_TEST_TERM_SETUP_LOG"\n' "$target" > "$fixture/$target"
  chmod +x "$fixture/$target"
done
export PI_TEST_INIT_LOG="$test_dir/init-args"
printf '%s\n' '#!/usr/bin/env bash' 'printf "%s\\n" "$@" > "$PI_TEST_INIT_LOG"' > "$fixture/init.sh"
chmod +x "$fixture/init.sh"
: > "$fixture/pi/runtime.sh"
: > "$fixture/pi/jq.sh"
export PI_TEST_LOG="$test_dir/result" PI_TEST_ENTRY="$test_dir/bin/pi" PI_TEST_REAL="$test_dir/package/dist/bundle/cli.js"
export PI_TEST_READY_LOG="$test_dir/readiness"
printf '%s\n' '#!/usr/bin/env bash' 'printf "%s\\n" "$@" > "$PI_TEST_READY_LOG"' 'exit "${PI_TEST_READY_STATUS:-0}"' > "$fixture/pi/rpc-readiness.sh"
printf '%s\n' '#!/usr/bin/env bash' \
  '{ printf "cli\\n"; printf "%s\\n" "$PWD" "$@"; } > "$PI_TEST_LOG"' \
  'if [[ "${1:-}" == update ]]; then rm "$PI_TEST_ENTRY"; ln -s "$PI_TEST_REAL" "$PI_TEST_ENTRY"; fi' \
  'exit "${PI_TEST_EXIT:-0}"' > "$PI_TEST_REAL"
printf '%s\n' '#!/usr/bin/env bash' \
  '{ printf "tmux\\n"; printf "%s\\n" "$PWD" "$@"; } > "$PI_TEST_LOG"' > "$test_dir/bin/tmux"
chmod +x "$PI_TEST_REAL" "$test_dir/bin/tmux"
ln -s ../package/dist/bundle/cli.js "$PI_TEST_ENTRY"
bash "$fixture/pi/install-command.sh" "$PI_TEST_ENTRY"
cp "$PI_TEST_ENTRY" "$test_dir/expected-wrapper"
bash "$fixture/pi/install-command.sh" "$PI_TEST_ENTRY"
cmp "$PI_TEST_ENTRY" "$test_dir/expected-wrapper" || fail 'Non-idempotent wrapper'
source "$fixture/pi/command-path.sh"
[[ "$(pi_real_command "$PI_TEST_ENTRY")" == "$PI_TEST_REAL" ]] || fail 'Underlying CLI resolution'
cd "$fixture"
: > "$PI_TEST_TERM_SETUP_LOG"
pi -p 'two words' '--literal' </dev/null
printf 'cli\n%s\n-p\ntwo words\n--literal\n' "$PWD" > "$test_dir/expected"
cmp "$PI_TEST_LOG" "$test_dir/expected" || fail 'Headless argument/cwd routing'
grep -qx -- '--pi-no-terminal' "$PI_TEST_INIT_LOG" || fail 'Headless launch configured terminal integration'
[[ ! -s "$PI_TEST_TERM_SETUP_LOG" ]] || fail 'Headless launch ran terminal setup'
# T3 is explicit. Its normal launches must verify the selected runtime first.
: > "$PI_TEST_TERM_SETUP_LOG"
pi --mode rpc --team --t3 </dev/null
[[ ! -s "$PI_TEST_TERM_SETUP_LOG" ]] || fail 'T3 RPC launch ran terminal setup'
printf 'cli\n%s\n--mode\nrpc\n--team\n--t3\n' "$PWD" > "$test_dir/expected"
cmp "$PI_TEST_LOG" "$test_dir/expected" || fail 'T3 arguments changed'
printf '%s\n--check\n' "$test_dir/package" > "$test_dir/expected-ready"
cmp "$PI_TEST_READY_LOG" "$test_dir/expected-ready" || fail 'T3 skipped runtime verification'
cp "$PI_TEST_LOG" "$test_dir/before-refusal"
if PI_TEST_READY_STATUS=1 pi --mode rpc --t3 </dev/null; then fail 'Unverified T3 runtime launched'; fi
cmp "$PI_TEST_LOG" "$test_dir/before-refusal" || fail 'CLI executed after readiness refusal'
# The native offline fork helper disables extensions, so extension-only flags
# must not make copying history fail. Normal launches keep those flags.
pi --mode rpc --team --t3 --offline --no-extensions --no-tools --fork 'saved history.jsonl' </dev/null
printf 'cli\n%s\n--mode\nrpc\n--offline\n--no-extensions\n--no-tools\n--fork\nsaved history.jsonl\n' "$PWD" > "$test_dir/expected"
cmp "$PI_TEST_LOG" "$test_dir/expected" || fail 'Offline fork retained extension-only flags'
pi --mode rpc --team --t3 --no-session --offline </dev/null
printf 'cli\n%s\n--mode\nrpc\n--team\n--t3\n--no-session\n--offline\n' "$PWD" > "$test_dir/expected"
cmp "$PI_TEST_LOG" "$test_dir/expected" || fail 'Discovery lost adapter flags'
pi -p -- '--t3' </dev/null
printf 'cli\n%s\n-p\n--\n--t3\n' "$PWD" > "$test_dir/expected"
cmp "$PI_TEST_LOG" "$test_dir/expected" || fail 'Prompt text interpreted as an adapter flag'
if PI_TEST_EXIT=17 pi --version </dev/null; then fail 'Lost failure exit code'; else [[ $? == 17 ]] || fail 'Wrong failure exit code'; fi
pi update </dev/null
pi_is_launcher "$PI_TEST_ENTRY" || fail 'Update did not restore wrapper'
[[ "$(pi_real_command "$PI_TEST_ENTRY")" == "$PI_TEST_REAL" ]] || fail 'Update lost CLI'

run_tty() {
  printf '#!/usr/bin/env bash\n%s\nrc=$?\nprintf "%%s\\n" "$rc" > %q\nexit "$rc"\n' "$1" "$test_dir/tty.rc" > "$test_dir/tty.sh"
  rm -f "$test_dir/tty.rc"
  case "$(uname -s)" in
    Darwin) script -q /dev/null bash "$test_dir/tty.sh" >/dev/null || true ;;
    *) printf -v tty_command 'bash %q' "$test_dir/tty.sh"; script -q -e -c "$tty_command" /dev/null >/dev/null || true ;;
  esac
  [[ -f "$test_dir/tty.rc" ]] || return 1
  return "$(< "$test_dir/tty.rc")"
}
for terminal in iTerm.app Apple_Terminal vscode ''; do
  run_tty "TERM_PROGRAM='$terminal' pi 'two words'"
  grep -qx tmux "$PI_TEST_LOG" || fail 'Interactive launch did not use tmux'
  grep -Fxq "$PI_TEST_REAL" "$PI_TEST_LOG" || fail 'tmux launched wrapper recursively'
  grep -Fxq 'two words' "$PI_TEST_LOG" || fail 'tmux lost arguments'
  if [[ "$terminal" == iTerm.app ]]; then
    awk 'NR == 3 { if ($0 != "-CC") exit 1 } NR == 4 { if ($0 != "new-session") exit 1 }' "$PI_TEST_LOG" || fail 'iTerm2 did not use native integration'
  else
    if grep -Fxq -- '-CC' "$PI_TEST_LOG"; then fail "Control mode used in $terminal"; fi
  fi
  run_tty "TERM_PROGRAM='$terminal' TMUX=fixture pi 'inside tmux'"
  grep -qx cli "$PI_TEST_LOG" || fail 'Nested tmux launch'
done
run_tty 'unset TERM_PROGRAM; pi "no terminal identification"'
if grep -Fxq -- '-CC' "$PI_TEST_LOG"; then fail 'Control mode used without terminal identification'; fi
: > "$PI_TEST_TERM_SETUP_LOG"
TERM_PROGRAM=iTerm.app pi 'noninteractive input' </dev/null
grep -qx cli "$PI_TEST_LOG" || fail 'tmux used without a TTY'
[[ ! -s "$PI_TEST_TERM_SETUP_LOG" ]] || fail 'Non-TTY launch ran terminal setup'
for args in '--help' '--version' '-p prompt' '--mode rpc' '--mode=json' '--list-models'; do
  : > "$PI_TEST_TERM_SETUP_LOG"
  run_tty "TERM_PROGRAM=iTerm.app pi $args"
  grep -qx cli "$PI_TEST_LOG" || fail "tmux used for $args"
  [[ ! -s "$PI_TEST_TERM_SETUP_LOG" ]] || fail "Headless/non-interactive flag ($args) ran terminal setup"
done
rm "$PI_TEST_ENTRY"
cp "$PI_TEST_REAL" "$PI_TEST_ENTRY"
if bash "$fixture/pi/install-command.sh" "$PI_TEST_ENTRY" 2>/dev/null; then fail 'Overwrote unmanaged executable'; fi
cmp "$PI_TEST_ENTRY" "$PI_TEST_REAL" || fail 'Unmanaged executable changed'

# Restore managed wrapper for terminalMux routing matrix (tmux / auto / rex).
ln -sf ../package/dist/bundle/cli.js "$PI_TEST_ENTRY"
bash "$fixture/pi/install-command.sh" "$PI_TEST_ENTRY"
export PI_TEST_REX_LOG="$test_dir/rex-calls"
cat > "$test_dir/bin/rex" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$PI_TEST_REX_LOG"
if [[ -n "${PI_TEST_REX_SLEEP:-}" ]]; then sleep "$PI_TEST_REX_SLEEP"; fi
if [[ "${PI_TEST_REX_EXIT:-0}" != 0 ]]; then exit "$PI_TEST_REX_EXIT"; fi
if [[ -n "${PI_TEST_REX_OUT:-}" ]]; then printf '%s\n' "$PI_TEST_REX_OUT"; exit 0; fi
printf '{"child":{"pid":%s}}\n' "${PI_TEST_REX_PID:-$PPID}"
EOF
chmod +x "$test_dir/bin/rex"

valid_block='block:11111111-2222-3333-4444-555555555555'
mkdir -p "$HOME/.pi/agent"
sleep 30 &
foreign_pid=$!
trap 'kill "$foreign_pid" 2>/dev/null || true; wait "$foreign_pid" 2>/dev/null || true; rm -rf -- "$test_dir"' EXIT

write_mux_setting() {
  if [[ "$1" == absent ]]; then
    rm -f "$HOME/.pi/agent/settings.json"
  else
    printf '{"terminalMux":%s}\n' "$1" > "$HOME/.pi/agent/settings.json"
  fi
}

# 1. tmux (or absent) + live owned REX_BLOCK -> tmux as today, zero rex calls.
for val in absent '"tmux"'; do
  write_mux_setting "$val"
  : > "$PI_TEST_REX_LOG"
  : > "$PI_TEST_TERM_SETUP_LOG"
  run_tty "REX_BLOCK='$valid_block' PI_TEST_REX_PID=\$\$ TERM_PROGRAM=iTerm.app pi 'tmux-mode'"
  grep -qx tmux "$PI_TEST_LOG" || fail "terminalMux=$val did not use tmux"
  [[ ! -s "$PI_TEST_REX_LOG" ]] || fail "terminalMux=$val invoked rex"
  grep -qx 'tmux/setup.sh' "$PI_TEST_TERM_SETUP_LOG" || fail "terminalMux=$val skipped terminal setup"
  if grep -qx 'rex/setup.sh' "$PI_TEST_TERM_SETUP_LOG"; then fail "terminalMux=$val ran Rex setup"; fi
done

# 2. auto + verified owned REX_BLOCK -> direct CLI exec, skips tmux & terminal setup even if TERM_PROGRAM=iTerm.app.
write_mux_setting '"auto"'
: > "$PI_TEST_REX_LOG"
: > "$PI_TEST_TERM_SETUP_LOG"
run_tty "REX_BLOCK='$valid_block' PI_TEST_REX_PID=\$\$ TERM_PROGRAM=iTerm.app pi 'auto-rex'"
grep -qx cli "$PI_TEST_LOG" || fail 'auto + owned Rex block did not exec CLI directly'
grep -Fxq 'auto-rex' "$PI_TEST_LOG" || fail 'auto + owned Rex block lost arguments'
[[ "$(< "$PI_TEST_TERM_SETUP_LOG")" == rex/setup.sh ]] || fail 'auto + owned Rex block must run Rex setup only'
grep -q -- '--autostart=false' "$PI_TEST_REX_LOG" || fail 'rex verification omitted --autostart=false'

# 3. auto + unowned/missing/failed/foreign/TMUX -> falls back to tmux cleanly.
for case_env in \
  '' \
  "REX_BLOCK='$valid_block' PI_TEST_REX_EXIT=3" \
  "REX_BLOCK='$valid_block' PI_TEST_REX_EXIT=4" \
  "REX_BLOCK='$valid_block' PI_TEST_REX_PID=$foreign_pid" \
  "REX_BLOCK='$valid_block' PI_TEST_REX_OUT='not-json'" \
  "REX_BLOCK='not-a-uuid' PI_TEST_REX_PID=\$\$"; do
  : > "$PI_TEST_TERM_SETUP_LOG"
  run_tty "$case_env TERM_PROGRAM=Apple_Terminal pi 'auto-fallback'"
  grep -qx tmux "$PI_TEST_LOG" || fail "auto fallback failed for: $case_env"
  grep -qx 'tmux/setup.sh' "$PI_TEST_TERM_SETUP_LOG" || fail "auto fallback skipped terminal setup for: $case_env"
done
: > "$PI_TEST_REX_LOG"
run_tty "TMUX=fixture REX_BLOCK='$valid_block' PI_TEST_REX_PID=\$\$ pi 'auto-in-tmux'"
grep -qx cli "$PI_TEST_LOG" || fail 'auto inside TMUX did not exec CLI directly'
[[ ! -s "$PI_TEST_REX_LOG" ]] || fail 'auto inside TMUX probed rex'

# 4. rex + owned block -> direct CLI exec, skips terminal setup.
write_mux_setting '"rex"'
: > "$PI_TEST_TERM_SETUP_LOG"
run_tty "REX_BLOCK='$valid_block' PI_TEST_REX_PID=\$\$ pi 'rex-owned'"
grep -qx cli "$PI_TEST_LOG" || fail 'rex + owned block did not exec CLI directly'
[[ "$(< "$PI_TEST_TERM_SETUP_LOG")" == rex/setup.sh ]] || fail 'rex + owned block must run Rex setup only'

# 5. rex outside verified block or inside TMUX -> fail-closed exit 1 with hint, zero tmux/CLI launch.
for case_env in \
  '' \
  "REX_BLOCK='$valid_block' PI_TEST_REX_EXIT=3" \
  "REX_BLOCK='$valid_block' PI_TEST_REX_PID=$foreign_pid" \
  "TMUX=fixture REX_BLOCK='$valid_block' PI_TEST_REX_PID=\$\$"; do
  : > "$PI_TEST_LOG"
  : > "$PI_TEST_TERM_SETUP_LOG"
  if run_tty "$case_env pi 'rex-refuse' 2>'$test_dir/refuse.out'"; then
    fail "rex unexpectedly succeeded for: $case_env"
  fi
  [[ ! -s "$PI_TEST_LOG" ]] || fail "rex launched CLI or tmux after refusal for: $case_env"
  [[ ! -s "$PI_TEST_TERM_SETUP_LOG" ]] || fail "rex ran terminal setup on refusal for: $case_env"
  grep -qi 'Rex' "$test_dir/refuse.out" || fail "rex refusal omitted actionable hint for: $case_env"
done

# 5b. rex with no Rex CLI anywhere names the missing CLI, not only the block.
mkdir -p "$test_dir/jqbin"
ln -s "$(command -v jq)" "$test_dir/jqbin/jq"
if (
  PATH="$test_dir/jqbin:/usr/bin:/bin"
  source "$fixture/pi/terminal-mux.sh"
  REX_BLOCK="$valid_block" pi_resolve_terminal_mux "$HOME/.pi/agent/settings.json"
) 2>"$test_dir/missing.out"; then
  fail 'rex without a Rex CLI unexpectedly resolved'
fi
grep -q 'Rex CLI not found' "$test_dir/missing.out" || fail 'rex without a Rex CLI omitted the missing-CLI hint'

# 6. Headless / --mode rpc --t3 / non-TTY under rex -> zero rex calls, CLI exec'd directly.
for args in '-p prompt' '--mode rpc --t3' '--help' '--version' '--list-models'; do
  : > "$PI_TEST_REX_LOG"
  run_tty "REX_BLOCK='$valid_block' PI_TEST_REX_PID=\$\$ pi $args"
  grep -qx cli "$PI_TEST_LOG" || fail "rex broke headless args: $args"
  [[ ! -s "$PI_TEST_REX_LOG" ]] || fail "rex probed during headless args: $args"
done
: > "$PI_TEST_REX_LOG"
REX_BLOCK="$valid_block" pi 'non-tty' </dev/null
grep -qx cli "$PI_TEST_LOG" || fail 'rex broke non-TTY launch'
[[ ! -s "$PI_TEST_REX_LOG" ]] || fail 'rex probed on non-TTY launch'

# 7. Invalid terminalMux value interactive -> exit 1 naming allowed values.
write_mux_setting '"Rex"'
: > "$PI_TEST_LOG"
if run_tty "pi 'bad-mux' 2>'$test_dir/bad.out'"; then
  fail 'Invalid terminalMux unexpectedly succeeded'
fi
[[ ! -s "$PI_TEST_LOG" ]] || fail 'Invalid terminalMux launched CLI or tmux'
grep -q 'tmux' "$test_dir/bad.out" && grep -q 'rex' "$test_dir/bad.out" && grep -q 'auto' "$test_dir/bad.out" \
  || fail 'Invalid terminalMux error omitted allowed values'

printf '%s\n' 'PASS: executable wrapper, idempotence, CLI resolution, arguments/cwd, exit status, update repair, real TTY iTerm2/native and standard tmux/Rex routing, headless bypass and unmanaged-file protection.'
