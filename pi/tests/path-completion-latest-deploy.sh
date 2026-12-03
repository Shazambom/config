#!/usr/bin/env bash
# Sourced by path-completion-deploy.sh for the current editor layout.
core="${PI_PATH_PACKAGE:-$repo/pi/node_modules/@earendil-works/pi-coding-agent}"
native="$(pi_completion_package "$core")"
bundle_patch="$repo/pi/patches/path-completion-bundle-1.8.0.json"
native_patch="$repo/pi/patches/path-completion-1.8.0.json"
cp -R "$core" "$work/core"
# A hoisted source must not leave its native TUI outside the private candidate.
mkdir -p "$work/core/node_modules/@earendil-works"
rm -rf "$work/core/node_modules/@earendil-works/pi-tui"
cp -R "$native" "$work/core/node_modules/@earendil-works/pi-tui"
core="$work/core"
native="$core/node_modules/@earendil-works/pi-tui"
source "$repo/pi/render-width.sh"
for kind in bundle native; do
  if [[ "$kind" == bundle ]]; then
    file="$core/dist/bundle/chunks/chunk-WXHIGTRT.js"
    edits="$bundle_patch"
    patched=4ae347f557eb07918183220c1c1d7cac7a1660cf9742437f60aa3dec1a18d484
  else
    file="$native/dist/components/editor.js"
    edits="$native_patch"
    patched=415551475ab3571021b9c1c12279e22fc34f118e7140c4f41e97a5473cf8f3c1
  fi
  if [[ "$(pi_completion_hash "$file")" == "$patched" ]]; then
    jq -jn --rawfile code "$file" --slurpfile edits "$edits" '
      reduce ($edits[0]|reverse)[] as $edit ($code;
        split($edit.new) as $parts |
        if ($parts|length)!=2 then error("Expected reverse match") else $parts|join($edit.old) end)
    ' > "$work/original.js"
    cp "$work/original.js" "$file"
  fi
  chmod 644 "$file"
  cp "$file" "$work/$kind-original.js"
  # Full input-to-output mutation, idempotence and exact output under umask 077.
  for policy in global pinned; do
    if [[ "$kind" == bundle ]]; then
      pi_patch_completion_bundle "$core" "$policy" "$bundle_patch"
    else
      pi_patch_completion "$native" "$policy" "$native_patch"
    fi
    [[ "$(pi_completion_hash "$file")" == "$patched" ]]
    [[ "$(LC_ALL=C ls -ld "$file")" == '-rw-r--r--'* ]]
  done
  printf '\n// unknown edit\n' >> "$file"
  cp "$file" "$work/$kind-unknown.js"
  if [[ "$kind" == bundle ]]; then
    if pi_patch_completion_bundle "$core" global "$bundle_patch"; then exit 1; fi
  else
    if pi_patch_completion "$native" global "$native_patch"; then exit 1; fi
  fi
  cmp "$file" "$work/$kind-unknown.js"
  cp "$work/$kind-original.js" "$file"
  # Failed transformations cannot replace originals.
  mkdir -p "$work/bad"
  printf '[]\n' > "$work/bad/$(basename -- "$edits")"
  if [[ "$kind" == bundle ]]; then
    if pi_patch_completion_bundle "$core" global "$work/bad/placeholder.json"; then exit 1; fi
    cmp "$file" "$work/$kind-original.js"
    pi_patch_completion_bundle "$core" global "$bundle_patch"
  else
    if pi_patch_completion "$native" global "$work/bad/placeholder.json"; then exit 1; fi
    cmp "$file" "$work/$kind-original.js"
    pi_patch_completion "$native" global "$native_patch"
  fi
  [[ "$(pi_completion_hash "$file")" == "$patched" ]]
done
pi_patch_render_width_bundle "$core" "$repo/pi/patches/render-width-bundle.json"
pi_verify_native_render_width "$native"
pi_patch_completion_bundle "$core" pinned "$bundle_patch"
pi_patch_completion "$native" pinned "$native_patch"
[[ -z "$(find "$core" -name '.portable-autocomplete.*' -print)" ]]
# Exercise setup resolution from both the repository and CLI entry, not only
# direct helpers. Every link points at this test's private candidate.
mkdir -p "$work/repo/pi/node_modules/@earendil-works" "$work/repo/pi/patches"
ln -s "$core" "$work/repo/pi/node_modules/@earendil-works/pi-coding-agent"
ln -s "$native" "$work/repo/pi/node_modules/@earendil-works/pi-tui"
cp "$repo/pi/patches/"path-completion* "$work/repo/pi/patches/"
cp "$repo/pi/command-path.sh" "$work/repo/pi/"
CONFIG_PI_HOME="$work/isolated" pi_setup_completion "$work/repo" 2> "$work/setup-isolated.log"
[[ ! -s "$work/setup-isolated.log" ]]
CONFIG_PI_HOME='' CONFIG_PI_COMMAND_PATH="$core/dist/bundle/cli.js" pi_setup_completion "$work/repo" 2> "$work/setup-global.log"
[[ ! -s "$work/setup-global.log" ]]
CONFIG_PI_HOME='' CONFIG_PI_COMMAND_PATH="$core/dist/bundle/cli.js" pi_setup_render_width "$work/repo" 2> "$work/setup-width.log"
[[ ! -s "$work/setup-width.log" ]]
# Version guards apply even when known bytes are present.
for package in "$core" "$native"; do
  jq '.version="99.0.0"' "$package/package.json" > "$work/unknown-package.json"
  cp "$work/unknown-package.json" "$package/package.json"
done
if pi_patch_completion_bundle "$core" global "$bundle_patch"; then exit 1; fi
if pi_patch_completion "$native" global "$native_patch"; then exit 1; fi
echo 'PASS: 1.8 bundle/native original-to-patched, pinned/global, mode, atomic failure, idempotence, unknown hashes/versions, width composition.'
