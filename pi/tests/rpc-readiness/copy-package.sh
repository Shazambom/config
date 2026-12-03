#!/usr/bin/env bash
# A private runnable package with private type assets for the shared tool pipeline.
# Never patch through a dependency symlink into the installed runtime.
set -euo pipefail
original="$(cd -- "${1:?source package}" && pwd)"
candidate="${2:?new private package directory}"
[[ ! -e "$candidate" ]] || { echo 'Candidate directory already exists' >&2; exit 1; }
mkdir -p "$candidate/node_modules/@earendil-works"
cp -R "$original/dist" "$original/package.json" "$candidate/"
# npm may hoist dependencies beside the source package. Prefer nested copies,
# then fill missing dependencies from that standard node_modules layout.
shopt -s nullglob
for modules in "$original/node_modules" "$(dirname "$(dirname "$original")")"; do
  [[ "$(basename "$modules")" == node_modules ]] || continue
  for dependency in "$modules"/*; do
    name="$(basename "$dependency")"
    [[ "$name" != @earendil-works ]] || continue
    [[ ! -e "$candidate/node_modules/$name" ]] || continue
    ln -s "$dependency" "$candidate/node_modules/$name"
  done
  for dependency in "$modules"/@earendil-works/*; do
    name="$(basename "$dependency")"
    [[ ! -e "$candidate/node_modules/@earendil-works/$name" ]] || continue
    if [[ "$name" == pi-agent-core ]]; then
      # Resolve a source symlink before copying; destination must be a real tree.
      source_dir="$(cd -- "$dependency" && pwd -P)"
      cp -R "$source_dir" "$candidate/node_modules/@earendil-works/$name"
    else
      ln -s "$dependency" "$candidate/node_modules/@earendil-works/$name"
    fi
  done
done
[[ -f "$candidate/node_modules/@earendil-works/pi-agent-core/package.json" ]]
[[ ! -L "$candidate/node_modules/@earendil-works/pi-agent-core" ]]
