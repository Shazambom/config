#!/usr/bin/env bash
set -euo pipefail
[[ -z "${CONFIG_PI_HOME:-}" ]] || exit 0
repo="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
config_dir="$HOME/.config/portable-pi"
config="$config_dir/rex.lua"
rc_dir="${XDG_CONFIG_HOME:-$HOME/.config}/rex"
rc="$rc_dir/init.lua"
mkdir -p "$config_dir" "$rc_dir"
if [[ -L "$config" || ( -e "$config" && ! -f "$config" ) ]]; then
  printf 'Refusing to replace non-regular Rex bindings: %s\n' "$config" >&2
  exit 1
fi
cp "$repo/rex/rex.lua" "$config"
escaped=${config//\\/\\\\}
escaped=${escaped//\"/\\\"}
load_line="dofile(\"$escaped\")"
if [[ -e "$rc" && ! -f "$rc" ]] || [[ -L "$rc" && ! -e "$rc" ]]; then
  printf 'Cannot append Rex bindings to: %s\n' "$rc" >&2
  exit 1
fi
if [[ ! -f "$rc" ]] || ! grep -Fqx -- "$load_line" "$rc"; then
  printf '\n%s\n' "$load_line" >> "$rc"
fi
# A running server keeps its old bindings until it reads the file again.
source "$repo/pi/terminal-mux.sh"
if rex_bin="$(pi_rex_command)"; then
  "$rex_bin" --autostart=false --timeout 2s config reload >/dev/null 2>&1 || true
fi
