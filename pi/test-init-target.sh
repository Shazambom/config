#!/usr/bin/env bash
set -euo pipefail
repo="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
work="$(mktemp -d "${TMPDIR:-/tmp}/pi-init-target.XXXXXX")"
trap 'rm -rf "$work"' EXIT
source "$repo/pi/runtime.sh"
source "$repo/pi/jq.sh"
ensure_pi_jq
mkdir -p "$work/repo/pi" "$work/repo/tmux" "$work/repo/iterm2" "$work/repo/rex" "$work/home" "$work/managed/agent" "$work/jqbin"
ln -s "$(command -v jq)" "$work/jqbin/jq"
cp "$repo/init.sh" "$work/repo/init.sh"
cp "$repo/pi/terminal-mux.sh" "$work/repo/pi/terminal-mux.sh"
printf 'ensure_pi_runtime() { :; }\n' > "$work/repo/pi/runtime.sh"
printf 'ensure_pi_jq() { :; }\n' > "$work/repo/pi/jq.sh"
for pair in pi/setup.sh:pi tmux/setup.sh:tmux iterm2/setup.sh:iterm2 iterm2/runtime.sh:iterm-runtime rex/setup.sh:rex; do
  printf 'printf "%%s\\n" %q >> %q\n' "${pair#*:}" "$work/calls" > "$work/repo/${pair%:*}"
done
HOME="$work/home" CONFIG_PI_HOME="$work/managed" bash "$work/repo/init.sh" --pi-no-terminal
printf 'pi\n' > "$work/expected"
cmp "$work/calls" "$work/expected"
: > "$work/calls"
printf '{"terminalMux":"tmux"}\n' > "$work/managed/agent/settings.json"
HOME="$work/home" CONFIG_PI_HOME="$work/managed" PATH="$work/jqbin:/usr/bin:/bin" bash "$work/repo/init.sh" --pi
printf 'pi\ntmux\niterm2\niterm-runtime\n' > "$work/expected"
cmp "$work/calls" "$work/expected"
: > "$work/calls"
printf '{"terminalMux":"auto"}\n' > "$work/managed/agent/settings.json"
env -u REX_BIN_DIR HOME="$work/home" CONFIG_PI_HOME="$work/managed" PATH="$work/jqbin:/usr/bin:/bin" bash "$work/repo/init.sh" --pi 2>"$work/auto.err"
printf 'pi\ntmux\niterm2\niterm-runtime\nrex\n' > "$work/expected"
cmp "$work/calls" "$work/expected"
grep -qi 'rex' "$work/auto.err" || { echo 'FAIL: auto without rex CLI omitted hint' >&2; exit 1; }
: > "$work/calls"
printf '{"terminalMux":"rex"}\n' > "$work/managed/agent/settings.json"
env -u REX_BIN_DIR HOME="$work/home" CONFIG_PI_HOME="$work/managed" PATH="$work/jqbin:/usr/bin:/bin" bash "$work/repo/init.sh" --pi 2>"$work/rex.err"
printf 'pi\nrex\n' > "$work/expected"
cmp "$work/calls" "$work/expected"
grep -qi 'rex' "$work/rex.err" || { echo 'FAIL: rex without rex CLI omitted hint' >&2; exit 1; }
: > "$work/calls"
if HOME="$work/home" bash "$work/repo/init.sh" --unknown; then exit 1; fi
[[ ! -s "$work/calls" ]]
echo 'PASS: Pi-only deployment skips terminal setup; --pi honors terminalMux (tmux/auto/rex); invalid options do nothing.'
