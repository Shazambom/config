#!/usr/bin/env bash
# Temporary native Editor fix for the stale autocomplete menu race.
# Invoked by setup; sourceable so deployment checks can use private fixtures.
pi_completion_hash() {
  local result
  if command -v sha256sum >/dev/null; then result="$(sha256sum "$1")" || return 1; else result="$(shasum -a 256 "$1")" || return 1; fi
  printf '%s\n' "${result%% *}"
}

pi_apply_completion_edit() {
  local stage="$1" patch_file="$2"
  case "$patch_file" in
    *.json)
      cp -p "$stage/editor.js" "$stage/before.js" || return 1
      jq -jn --rawfile code "$stage/before.js" --slurpfile edits "$patch_file" '
        reduce $edits[0][] as $edit ($code;
          split($edit.old) as $parts |
          if ($parts | length) != 2 then error("Expected exactly one bundle match")
          else $parts | join($edit.new) end)
      ' > "$stage/editor.js" || return 1 ;;
    *) (cd "$stage"; git apply "$patch_file") || return 1 ;;
  esac
}

pi_patch_completion_file() (
  set -euo pipefail
  local file="$1" original="$2" previous="$3" deferred="$4" patched="$5" patch_file="$6" accept_patch="$7" focus_patch="$8" hash stage mode
  hash="$(pi_completion_hash "$file")" || return 1
  [[ "$hash" != "$patched" ]] || return 0
  if [[ "$hash" != "$original" && "$hash" != "$previous" && "$hash" != "$deferred" ]]; then
    echo "Unrecognized Pi editor hash; autocomplete patch not applied: $file" >&2; return 1
  fi
  stage="$(mktemp -d "$(dirname -- "$file")/.portable-autocomplete.XXXXXX")" || return 1
  trap 'rm -rf -- "$stage"' EXIT
  # git apply may recreate the staged file; restore its original mode before mv.
  mode="$(stat -f '%Lp' "$file" 2>/dev/null)" || mode="$(stat -c '%a' "$file")" || return 1
  cp -p "$file" "$stage/editor.js" || return 1
  # Upgrade only known original/v1/v2 assets through verified patch stages.
  # Unknown edits never enter this path.
  if [[ "$hash" == "$original" ]]; then
    pi_apply_completion_edit "$stage" "$patch_file" || return 1
    # New layouts use a single transformation, historical versions migrate stages.
    if [[ "$previous" == skip ]]; then
      [[ "$(pi_completion_hash "$stage/editor.js")" == "$patched" ]] || {
        echo 'Autocomplete patch output hash mismatch; leaving installed editor untouched.' >&2; return 1;
      }
      chmod "$mode" "$stage/editor.js" || return 1
      mv "$stage/editor.js" "$file" || return 1
      printf 'Patched Pi autocomplete acceptance: %s\n' "$file" >&2
      return 0
    fi
    [[ "$(pi_completion_hash "$stage/editor.js")" == "$previous" ]] || {
      echo 'Autocomplete v1 patch hash mismatch; leaving installed editor untouched.' >&2; return 1;
    }
    hash="$previous"
  fi
  if [[ "$hash" == "$previous" ]]; then
    pi_apply_completion_edit "$stage" "$accept_patch" || return 1
    [[ "$(pi_completion_hash "$stage/editor.js")" == "$deferred" ]] || {
      echo 'Autocomplete v2 patch hash mismatch; leaving installed editor untouched.' >&2; return 1;
    }
  fi
  pi_apply_completion_edit "$stage" "$focus_patch" || return 1
  [[ "$(pi_completion_hash "$stage/editor.js")" == "$patched" ]] || {
    echo 'Autocomplete patch output hash mismatch; leaving installed editor untouched.' >&2; return 1;
  }
  chmod "$mode" "$stage/editor.js" || return 1
  mv "$stage/editor.js" "$file" || return 1
  printf 'Patched Pi autocomplete acceptance: %s\n' "$file" >&2
)

# One authoritative fallback version; older globals retain exact hash support.
pi_completion_pinned_version() {
  jq -er '.dependencies["@earendil-works/pi-coding-agent"]' "$(dirname -- "${BASH_SOURCE[0]}")/package.json"
}

pi_patch_completion() {
  local package="$1" policy="$2" patch_file="$3" version original previous deferred patched
  version="$(jq -er 'select(.name == "@earendil-works/pi-tui") | .version' "$package/package.json")" || {
    echo "Cannot identify pi-tui at $package" >&2; return 1;
  }
  case "$version" in
    0.85.1)
      original=9c0d4a853d30a77040319e245d474e02afebebde960161d3bc27b6081620db27
      previous=7c1edffe5e5086034bcc26001530f039d6006e0269d108a74358bc92bef742a6
      deferred=f0f944b4739421f4be678adf582dda73ab13f7c62e83fef3410e57a7f0abf65f
      patched=f1187657e350912ace0e4a3279d405b5b93624ac35e62a028521baf7065cfc79 ;;
    0.87.0)
      original=e6efdddb40ccf924616d1e61666c394ccd36d1db49e3a0fb11d555d81cf972a8
      previous=01f5961df23a0caf5b26fd7f03072f1fb2cb9d5c3ab5587ed88e9a73d9506690
      deferred=f8a3fb47a56130b62b0c2ca0be6290276ca833a2c6ab1e8f6aa575fbdf1cac75
      patched=692bac8865aff28b246a7f91c064be13ccee2d90a9ac1e8faff481554cc7b927 ;;
    1.0.4)
      original=fde684babdeae2c1def1b3f7bb31ba8f7fcc7e4a0e038fd146b63f8f5be274b7
      previous=7f1876c9931b3063bc1c1d0afe762db6c9b3d0bee2926c05e6015d8541937a25
      deferred=1eef2f12363e3137eaa358307ec8943b333dd48b196a77cc1338b7348a40141b
      patched=407110f0f1cf216832f494200b5ae9ad295e582ef7f8f0a1b89f1dc5bf124f8e ;;
    1.8.0)
      original=f53dbde3af597d2a071f1c9b4da8e3f9019b1a5da42a5b063d3ec1356ed30d49
      patched=415551475ab3571021b9c1c12279e22fc34f118e7140c4f41e97a5473cf8f3c1 ;;
    *) echo "Unrecognized pi-tui $version; autocomplete patch not applied: $package" >&2; return 1 ;;
  esac
  if [[ "$policy" == pinned && "$version" != "$(pi_completion_pinned_version)" ]]; then
    echo "Pinned pi-tui version changed; review autocomplete patch: $package" >&2; return 1
  fi
  if [[ "$version" == 1.8.0 ]]; then
    pi_patch_completion_file "$package/dist/components/editor.js" "$original" skip skip "$patched" \
      "$(dirname -- "$patch_file")/path-completion-1.8.0.json" /dev/null /dev/null
    return $?
  fi
  pi_patch_completion_file "$package/dist/components/editor.js" "$original" "$previous" "$deferred" "$patched" "$patch_file" \
    "$(dirname -- "$patch_file")/path-completion-accept.patch" "$(dirname -- "$patch_file")/path-completion-focus.patch"
}

pi_patch_completion_bundle() {
  local package="$1" policy="$2" patch_file="$3" version chunk original previous deferred patched with_width
  version="$(jq -er 'select(.name == "@earendil-works/pi-coding-agent") | .version' "$package/package.json")" || {
    echo "Cannot identify Pi bundle at $package" >&2; return 1;
  }
  case "$version" in
    0.85.1)
      chunk=chunk-JVUZSMYM.js
      original=3d8b2dec97ff9fe4cabef1c69899b00cb8257c625fb0f66c52f4d9914a6b4232
      previous=d0b3a89c146f56473281c547a18860c88f8c30c441bbb519d8f0fd965ff2c06b
      deferred=03c79f7d6762c0e9d05d253350655d03d2157df39d7a5ee0bde7fa370aeaa72b
      patched=656d3db6f8080d6906694c8371ea59c69a371826813400e3ff3516d2deec8e06
      with_width=15c6274dd69a868d4b55ab47e63b70f7f0c3cf60124ad92a60d627efbee08e96 ;;
    0.87.0)
      chunk=chunk-4DKZACXI.js
      original=2b60c86e356ef338ab1cea32b63f8f01e8d8d3bb7f14342fcc876a8d9a8b5505
      previous=79024e5dadb6103025c4962c5d858425f0634893bdf2200ebe388f9591488ddd
      deferred=a556403f07e83482e6ec7b6edd4b7b1b881c7e2de7a6b1649618302a495b3726
      patched=1ba7ad08cbad8e2dc597fc2b9dc6263dd2a4d18761b0176bf214bdfd7e52b848
      with_width=11474157714a8ac77e2cfc4ea3b77f3c05d37cf3406936dd6137b7d733c829fc ;;
    1.0.4)
      chunk=chunk-64GOPQSC.js
      original=377fe53ebc07e7fd61b1ad3f61680db761b6141ce4eb7879eca8a3f0e928f6e3
      previous=d0713a5130329acf48a2bba05f8ad66e7642013684678a425854df340fb710f4
      deferred=add402ba4a738ea22f60a84fc02063ea3c72b66579ddc124895ad9a948bfb053
      patched=37acc8508d5daf27dd5f934cf7996383dc9a58d09ab89d93c81cc89c74c291de
      with_width='' ;;
    1.8.0)
      chunk=chunk-WXHIGTRT.js
      original=7a2c3a553846f17f0ad0f2577a0d3657d7a46e1c49ccc16bc78b82f9e4902f34
      patched=4ae347f557eb07918183220c1c1d7cac7a1660cf9742437f60aa3dec1a18d484 ;;
    *) echo "Unrecognized Pi bundle $version; autocomplete patch not applied: $package" >&2; return 1 ;;
  esac
  if [[ "$policy" == pinned && "$version" != "$(pi_completion_pinned_version)" ]]; then
    echo "Pinned Pi version changed; review autocomplete patch: $package" >&2; return 1
  fi
  if [[ "$version" == 1.8.0 ]]; then
    pi_patch_completion_file "$package/dist/bundle/chunks/$chunk" "$original" skip skip "$patched" \
      "$(dirname -- "$patch_file")/path-completion-bundle-1.8.0.json" /dev/null /dev/null
    return $?
  fi
  # This exact later bundle already contains all autocomplete stages.
  [[ "$(pi_completion_hash "$package/dist/bundle/chunks/$chunk")" != "$with_width" ]] || return 0
  pi_patch_completion_file "$package/dist/bundle/chunks/$chunk" "$original" "$previous" "$deferred" "$patched" "$patch_file" \
    "$(dirname -- "$patch_file")/path-completion-bundle-accept.json" "$(dirname -- "$patch_file")/path-completion-bundle-focus.json"
}

pi_completion_package() {
  local entry
  # Use Node's own resolver: the CLI and extensions may resolve different TUI copies.
  entry="$(node -p 'require.resolve("@earendil-works/pi-tui", {paths: [process.argv[1]]})' "$1")" || return 1
  (cd -- "$(dirname -- "$entry")/.." && pwd -P)
}

pi_completion_cli_package() {
  case "$1" in
    */dist/bundle/cli.js) printf '%s\n' "${1%/dist/bundle/cli.js}" ;;
    */dist/cli.js) printf '%s\n' "${1%/dist/cli.js}" ;;
    *) echo "Unrecognized Pi CLI layout: $1" >&2; return 1 ;;
  esac
}

pi_setup_completion() {
  local repo="$1" package cli root
  pi_patch_completion_bundle "$repo/pi/node_modules/@earendil-works/pi-coding-agent" pinned "$repo/pi/patches/path-completion-bundle.json" || return 1
  for root in "$repo/pi" "$repo/pi/node_modules/@earendil-works/pi-coding-agent"; do
    package="$(pi_completion_package "$root")" || return 1
    pi_patch_completion "$package" pinned "$repo/pi/patches/path-completion.patch" || return 1
  done
  # Respect isolated deployments and the CLI captured before bootstrap changes PATH.
  if [[ -z "${CONFIG_PI_HOME:-}" && -n "${CONFIG_PI_COMMAND_PATH:-}" ]]; then
    source "$repo/pi/command-path.sh"
    if cli="$(pi_real_command "$CONFIG_PI_COMMAND_PATH" 2>/dev/null)" &&
       root="$(pi_completion_cli_package "$cli")" &&
       pi_patch_completion_bundle "$root" global "$repo/pi/patches/path-completion-bundle.json" &&
       package="$(pi_completion_package "$(dirname -- "$cli")" 2>/dev/null)" &&
       pi_patch_completion "$package" global "$repo/pi/patches/path-completion.patch"; then
      :
    else
      echo 'Warning: active global Pi autocomplete fix is incomplete; unrecognized assets left untouched. Review the version/hash before adding support.' >&2
    fi
  fi
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  set -euo pipefail
  pi_setup_completion "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
fi
