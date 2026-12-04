#!/usr/bin/env bash
# Rex config deployment and the Cmd+C decision, against a private Rex server.
set -euo pipefail
repo="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
source "$repo/pi/runtime.sh"
ensure_pi_runtime
source "$repo/pi/jq.sh"
ensure_pi_jq
source "$repo/pi/command-path.sh"
source "$repo/pi/tests/rex/lab.sh"
fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }

test_dir="$(mktemp -d "${TMPDIR:-/tmp}/portable-rex.XXXXXX")"
trap 'rex_lab_stop; rm -rf "$test_dir"' EXIT
rex_lab_start

# Deployment keeps the user's own bindings, is idempotent, and loads cleanly.
home="$test_dir/home with 'quote \$dollar"
user_line='rex.bind("shift+enter", "pane.send_key", { key = "ctrl+j" })'
mkdir -p "$home/.config/rex"
printf '%s\n' "$user_line" > "$home/.config/rex/init.lua"
deploy() { env -u CONFIG_PI_HOME -u XDG_CONFIG_HOME HOME="$home" "$@" bash "$repo/rex/setup.sh"; }
deploy
cp "$home/.config/rex/init.lua" "$test_dir/first.lua"
deploy
cmp "$home/.config/rex/init.lua" "$test_dir/first.lua" || fail 'setup is not idempotent'
grep -Fqx -- "$user_line" "$home/.config/rex/init.lua" || fail 'setup dropped an existing binding'
cmp "$repo/rex/rex.lua" "$home/.config/portable-pi/rex.lua" || fail 'repo bindings were not deployed'
check="$("$REX_LAB_BIN" config check "$home/.config/rex/init.lua" --json)"
jq -e '.diagnostics == [] and .bindings == 2 and (.actions | map(.name) == ["copy_selection"])' <<< "$check" >/dev/null \
  || fail "deployed config did not load cleanly: $check"
isolated="$test_dir/isolated-home"
mkdir -p "$isolated"
HOME="$isolated" CONFIG_PI_HOME="$test_dir/isolated" bash "$repo/rex/setup.sh"
[[ ! -e "$isolated/.config" ]] || fail 'isolated setup wrote user configuration'

# Cmd+C reaches Pi as the key it listens for only while Pi reports itself in the block;
# otherwise Rex copies natively.
cp "$repo/rex/rex.lua" "$REX_LAB_DIR/init.lua"
rex_lab_cli config reload >/dev/null
rex_lab_new_session 'copy'
block="$REX_LAB_BLOCK_ID"
# No app client is attached, so a native copy cannot be delivered; only the decision is read.
decision() { rex_lab_cli do copy_selection -b "$block" --json 2>/dev/null | jq -r . || true; }
# One Enter only: a second newline would be the program's first input.
type_line() {
  printf '%s' "$1" | rex_lab_cli send -b "$block"
  rex_lab_cli send-key -b "$block" enter
}
# Reports itself with the given program status, then records the next seven input bytes as hex.
cat > "$REX_LAB_DIR/program.sh" <<'EOF'
printf '\033]7501;%s\033\\' "$1"
: > "$2.ready"
IFS= read -rsn7 -t 8 key
printf '%s' "$key" | od -An -tx1 | tr -d ' \n' > "$2"
printf '\033]7501;state=clear\033\\'
EOF
wait_for() { local i; for i in $(seq 1 60); do [[ -e "$1" ]] && return 0; sleep 0.1; done; return 1; }
[[ "$(decision)" == native ]] || fail 'a plain shell did not get native copy'
type_line "bash $(printf '%q' "$REX_LAB_DIR/program.sh") state=idle:app=pi $(printf '%q' "$REX_LAB_DIR/pi.keys")"
wait_for "$REX_LAB_DIR/pi.keys.ready" || fail 'the Pi-like program did not start'
sleep 0.3
[[ "$(decision)" == forward ]] || fail 'Cmd+C was not forwarded while Pi reported itself'
wait_for "$REX_LAB_DIR/pi.keys" || fail 'the Pi-like program received nothing'
[[ "$(< "$REX_LAB_DIR/pi.keys")" == 1b5b39393b3975 ]] || fail "Pi did not receive Super+C (CSI 99;9u): $(< "$REX_LAB_DIR/pi.keys")"
sleep 0.5
[[ "$(decision)" == native ]] || fail 'Cmd+C was still forwarded after Pi cleared its status'
type_line "bash $(printf '%q' "$REX_LAB_DIR/program.sh") state=working:app=other $(printf '%q' "$REX_LAB_DIR/other.keys")"
wait_for "$REX_LAB_DIR/other.keys.ready" || fail 'the other program did not start'
sleep 0.3
[[ "$(decision)" == native ]] || fail 'another program got Cmd+C forwarded'
[[ ! -s "$REX_LAB_DIR/other.keys" ]] || fail 'another program received a key'

echo 'PASS: Rex config deployment (existing bindings, idempotence, isolation) and Super+C written to Pi only.'
