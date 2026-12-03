#!/usr/bin/env bash
# Repo-owned Pi 1.8.0 RPC readiness patch. Setup integration is explicit: this
# helper never discovers or modifies an installation unless given its directory.
set -euo pipefail
repo="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
mode="${2:---apply}"
[[ "$mode" == --apply || "$mode" == --check || "$mode" == --check-json ]] || { echo "Unknown RPC readiness operation: $mode" >&2; exit 1; }
state=unknown reason=observation_error version='' manifest_id='' assets='[]'
package="${1:?Usage: rpc-readiness.sh PACKAGE_DIRECTORY [--check | --check-json]}"
hash() {
  if command -v sha256sum >/dev/null; then sha256sum "$1"; else shasum -a 256 "$1"; fi | awk '{print $1}'
}
if [[ "$mode" == --check-json ]]; then
  checker_id="$(hash "${BASH_SOURCE[0]}")"
  exec 3>&1 1>&2
  report() {
    status=$?
    trap - EXIT
    jq -n --arg state "$state" --arg reason "$reason" --arg package "$package" \
      --arg version "$version" --arg checker "$checker_id" --arg manifest "$manifest_id" \
      --argjson assets "$assets" \
      '{schema:1,state:$state,reason:$reason,package:$package,version:$version,
        checker_sha256:$checker,manifest_sha256:$manifest,assets:$assets}' >&3 || exit 2
    exit "$status"
  }
  trap report EXIT
fi
refuse() { state=failed; reason="$1"; shift; echo "$*" >&2; exit 1; }
[[ -d "$package" ]] || refuse missing_package 'Pi package directory is absent.'
package="$(cd -- "$package" && pwd -P)"
core_prefix=node_modules/@earendil-works/pi-agent-core
core="$package/$core_prefix"
asset_path() {
  case "$1" in
    "$core_prefix"/*) printf '%s/%s\n' "$core" "${1#"$core_prefix"/}" ;;
    *) printf '%s/%s\n' "$package" "$1" ;;
  esac
}
safe_asset() {
  local file="$1" part current="$package"
  if [[ "$core" != "$package/$core_prefix" && "$file" == "$core_prefix/"* ]]; then
    current="$(dirname "$package")"
    file="pi-agent-core/${file#"$core_prefix"/}"
  fi
  local pieces=()
  [[ -n "$file" && "$file" != /* ]] || refuse unsafe_path "Unsafe RPC patch path: $file"
  IFS=/ read -r -a pieces <<< "$file"
  for part in "${pieces[@]}"; do
    [[ -n "$part" && "$part" != . && "$part" != .. ]] || refuse unsafe_path "Unsafe RPC patch path: $file"
    current="$current/$part"
    [[ ! -L "$current" ]] || refuse symlink "Refusing RPC patch asset through symlink: $current"
  done
}
safe_asset package.json
[[ -f "$package/package.json" ]] || refuse missing_identity 'Pi package identity is absent.'
[[ -r "$package/package.json" ]] || exit 2
# A mismatch is data from a successful observation, never a jq exit status.
identity_matches="$(jq -r 'type == "object" and .name == "@earendil-works/pi-coding-agent"' "$package/package.json")" || exit 2
case "$identity_matches" in
  true) ;;
  false) refuse invalid_identity 'Invalid Pi package identity.' ;;
  *) exit 2 ;;
esac
version="$(jq -r '.version // empty' "$package/package.json")" || exit 2
[[ "$version" == 1.8.0 ]] || refuse unsupported_version "Unsupported Pi runtime $version: RPC readiness was NOT installed."
# Accept npm's nested or adjacent scoped dependency layout, never a symlink
# fallback: an existing but invalid nested dependency must still refuse.
safe_asset "$core_prefix/package.json"
if [[ ! -e "$core" && ! -L "$core" && "$(basename "$(dirname "$package")")" == @earendil-works && "$(basename "$(dirname "$(dirname "$package")")")" == node_modules ]]; then
  core="$(dirname "$package")/pi-agent-core"
fi
safe_asset "$core_prefix/package.json"
[[ -e "$core/package.json" ]] || refuse missing_identity 'Pi core package identity is absent.'
[[ -r "$core/package.json" ]] || exit 2
identity_matches="$(jq -r 'type == "object" and .name == "@earendil-works/pi-agent-core" and .version == "1.8.0"' "$core/package.json")" || exit 2
case "$identity_matches" in
  true) ;;
  false) refuse unsupported_core 'Unsupported pi-agent-core identity/version; RPC readiness was NOT installed.' ;;
  *) exit 2 ;;
esac
# Code constants, not configuration. Every asset must be one complete known state.
manifest='dist/modes/rpc/rpc-mode.js ac22c3fc51f351427a575a703706bc72a191271d736fdd213c55a7e4ca50e20e 03c37c6b15bd88230e4c7926b45fd34f249479db92115d50c8955a9859ee140e
dist/core/extensions/runner.js 814277a2f35bb22bb950a5b73a61958936f790a2d6c2ad51cf94b6f73252649b 6bddd42fbb35f2f8d0eb6f8c764101d9f3fd8926fb71316155cc4f0c57309789
dist/core/extensions/types.d.ts 908b62844bfbd85d7426d8db5880c69374b42d8bd5e6ab81266a97db9acca4d4 9f1427a79b924c7426e5b64adf069fea33cb8707e08e8bcfb50f880a3d90bbce
dist/core/extensions/runner.d.ts 70d49293940ade7d2f4372279fd9844a069eab0c4bc95461a88e57068f82fef9 ce88b482cd720530b42cd0ca551f8a38b77b1bc6460678b307b56b98c392d5c9
dist/core/extensions/index.d.ts f1e18c18e519e219abb69394635ae96775b2bbcb47f994a757fb68f8a9bb3ca9 21b8b0fc348c541e09a5dd8c9139eded4787fdceb765aad4fb0ff537c49a276c
dist/index.d.ts ebef43c124cfd873a2b8b085eb77d257fec61098835e55cebc5f9d65f2f5cc49 1a279cd32e370794f3bda76bf399c1d9888ca258bd41fa67cafbce5ba8251c83
dist/core/agent-session.js 6ded6b225eaf0d9e4c33b8df2e7828f62cee45e13f6dee2ea370ef77fee64584 e954e47507e52c5eb7ba92e36ee04f2c8f920f8fa3e804aa89e9c662e8c08e4b
dist/core/agent-session.d.ts 20a47452a4c8bc691d5ebf63ab882c7a48fb3551d2f0a1bcf89d1aa4ae71809e be9cb65aa5e78c75335fe223745c9f3bee89eeeebcbc6ec6b4177f89400163a0
dist/core/nested-tool-calls.js 62a69500b63b1967e350305aa5f6762345ceb397fe5c5e7f6e6ca6c8fc16c034 bb51fcd46aef8261dbf6676f9032646ef7ecff2a79b8f6a4db359b56f21f585b
dist/core/nested-tool-calls.d.ts aa9a74c4458655d30a6533d97785ddd62baf865bb6f8f89f9efb7008d5d4bb7c edd3b8463aa23e32dcf94dca4e89130d289f749b85d20d4e29b9ba47f36a296a
node_modules/@earendil-works/pi-agent-core/dist/agent-loop.d.ts e89ed03d3127d58b8f49b65c4bba0fa5ec3e0a89b67b144f0c70a34e669c97f2 5020829c9d5f79ccf96e8393e9e4f1d4e0cc2d8d7ff224399ca6863ac2ba888a
node_modules/@earendil-works/pi-agent-core/dist/types.d.ts dbdda5a3f7d873b07c9aa0502ab165672d898c9114767a95c28e987daab0075d 65ce8379e785b3d226c3fe0e8b12fcf3d6171046b5204f1a6697100d0509fdd3
dist/bundle/chunks/chunk-F5RK6SS3.js 4120cb71e00fc51c29cadc41933984f8db9b524c87e21954d5d27c9d01f494b0 ee34da15191d4f32935e8fa903dddd64ab0fb3da7eb11381cf2a92f87da0951d'
if [[ "$mode" == --check-json ]]; then
  if command -v sha256sum >/dev/null; then
    manifest_id="$(printf '%s\n' "$manifest" | sha256sum | awk '{print $1}')"
  else
    manifest_id="$(printf '%s\n' "$manifest" | shasum -a 256 | awk '{print $1}')"
  fi
fi
original_count=0
patched_count=0
while read -r file original patched; do
  safe_asset "$file"
  [[ -f "$(asset_path "$file")" ]] || refuse missing_asset "Missing Pi asset: $file"
  actual="$(hash "$(asset_path "$file")")"
  if [[ "$mode" == --check-json ]]; then
    assets="$(jq -cn --argjson assets "$assets" --arg path "$file" --arg sha256 "$actual" '$assets + [{path:$path,sha256:$sha256}]')"
  fi
  case "$actual" in
    "$original") original_count=$((original_count+1)) ;;
    "$patched") patched_count=$((patched_count+1)) ;;
    *) refuse unrecognized_asset "Unrecognized Pi asset: $file. RPC readiness was NOT installed." ;;
  esac
done <<< "$manifest"
if [[ "$original_count" == 0 ]]; then state=passed; reason=verified_patched; echo 'Pi RPC readiness already installed.'; exit 0; fi
[[ "$patched_count" == 0 ]] || refuse mixed_assets 'Mixed Pi RPC readiness assets; refusing a partial installation.'
[[ "$mode" == --apply ]] || refuse unpatched_assets 'Pi RPC readiness is absent; refusing guarded RPC launch.'
stage="$(mktemp -d "$package/.rpc-readiness.XXXXXX")"
committing=false
cleanup() {
  status=$?
  if [[ "$status" != 0 && "$committing" == true ]]; then
    while read -r file original patched; do cp -p "$stage/original/$file" "$(asset_path "$file")" || status=2; done <<< "$manifest"
    echo 'RPC readiness installation failed; original assets restored where possible.' >&2
  fi
  rm -rf -- "$stage"
  exit "$status"
}
trap cleanup EXIT
while read -r file original patched; do
  mkdir -p "$stage/original/$(dirname "$file")" "$stage/candidate/$(dirname "$file")"
  cp -p "$(asset_path "$file")" "$stage/original/$file"
  cp -p "$(asset_path "$file")" "$stage/candidate/$file"
done <<< "$manifest"
# Prevent a surrounding repository or inherited Git context from redirecting
# relative patch paths away from this verified staging directory.
(cd "$stage/candidate"; env -u GIT_DIR -u GIT_WORK_TREE -u GIT_COMMON_DIR -u GIT_INDEX_FILE -u GIT_PREFIX \
  GIT_CEILING_DIRECTORIES="$stage" git apply "$repo/pi/patches/rpc-readiness.patch")
chunk=dist/bundle/chunks/chunk-F5RK6SS3.js
jq -jn --rawfile code "$stage/original/$chunk" --slurpfile edits "$repo/pi/patches/rpc-readiness-bundle.json" '
  reduce $edits[0][] as $edit ($code;
    split($edit.old) as $parts |
    if ($parts | length) != 2 then error("Expected exactly one RPC bundle match")
    else $parts | join($edit.new) end)
' > "$stage/candidate/$chunk"
while read -r file original patched; do
  [[ "$(hash "$stage/candidate/$file")" == "$patched" ]] || { echo "RPC readiness output hash mismatch: $file" >&2; exit 1; }
  [[ "$(hash "$(asset_path "$file")")" == "$original" ]] || { echo "Pi asset changed during staging: $file" >&2; exit 1; }
done <<< "$manifest"
committing=true
while read -r file original patched; do mv "$stage/candidate/$file" "$(asset_path "$file")"; done <<< "$manifest"
committing=false
printf 'Installed verified Pi RPC readiness: %s\n' "$package"
