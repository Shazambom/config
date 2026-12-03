#!/usr/bin/env bash
# Repo-owned Pi 1.7.0 RPC readiness patch. Setup integration is explicit: this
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
safe_asset() {
  local file="$1" part current="$package"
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
[[ "$version" == 1.7.0 ]] || refuse unsupported_version "Unsupported Pi runtime $version: RPC readiness was NOT installed."
safe_asset node_modules/@earendil-works/pi-agent-core/package.json
[[ -e "$package/node_modules/@earendil-works/pi-agent-core/package.json" ]] || refuse missing_identity 'Pi core package identity is absent.'
[[ -r "$package/node_modules/@earendil-works/pi-agent-core/package.json" ]] || exit 2
identity_matches="$(jq -r 'type == "object" and .name == "@earendil-works/pi-agent-core" and .version == "1.7.0"' "$package/node_modules/@earendil-works/pi-agent-core/package.json")" || exit 2
case "$identity_matches" in
  true) ;;
  false) refuse unsupported_core 'Unsupported pi-agent-core identity/version; RPC readiness was NOT installed.' ;;
  *) exit 2 ;;
esac
# Code constants, not configuration. Every asset must be one complete known state.
manifest='dist/modes/rpc/rpc-mode.js ac22c3fc51f351427a575a703706bc72a191271d736fdd213c55a7e4ca50e20e 03c37c6b15bd88230e4c7926b45fd34f249479db92115d50c8955a9859ee140e
dist/core/extensions/runner.js f69b040c5144987a467176ccc4bc219423005e93149a569400c95ec6c69164a4 06233585da69da7e4ed70120f55042d70b44472273f99126ccca79de24c0e4fd
dist/core/extensions/types.d.ts d519fff2a095a6f1691cb1556d7fe0427b64eb18d4761076e4146b992af1fb3c b1281a18a35aab8a8be03292bed1412adac6bb3b77d1e8ab92294638bf3d05c1
dist/core/extensions/runner.d.ts 70d49293940ade7d2f4372279fd9844a069eab0c4bc95461a88e57068f82fef9 ce88b482cd720530b42cd0ca551f8a38b77b1bc6460678b307b56b98c392d5c9
dist/core/extensions/index.d.ts 1aed390dcb148f451088d1aae9ba0d6dc515a915db234a99eacba92e97d73f21 7d1f687fd21b99f530cebe9e9473cacfeece095bdd9ea8ad29699c5449a90773
dist/index.d.ts b896b72effa2ee729087181a294cf93c45abc323daad2aadbda5f449acafa54a 4e5ec3719fcb9e0edd3d6bf9cf1d1d2b2a0ae254174e1fbed6dc49034887f21a
dist/core/agent-session.js 3b3fd8453952e6c892d80f1e04f38462736c4758681a38ca1a865bf73ccb844f 9bf19fdce1935a8c5efc51832392ad1a61275e3dafcd970c52bae8966a995f56
dist/core/agent-session.d.ts 9aac1437bb0b1929e59df01f4f7eeacc9b8f3245563feb9f9fed966885537d3d 040a49d51db6b94611e4d3559a63d6279dd80e9074245663200c6a81671554b2
dist/core/nested-tool-calls.js 62a69500b63b1967e350305aa5f6762345ceb397fe5c5e7f6e6ca6c8fc16c034 bb51fcd46aef8261dbf6676f9032646ef7ecff2a79b8f6a4db359b56f21f585b
dist/core/nested-tool-calls.d.ts aa9a74c4458655d30a6533d97785ddd62baf865bb6f8f89f9efb7008d5d4bb7c edd3b8463aa23e32dcf94dca4e89130d289f749b85d20d4e29b9ba47f36a296a
node_modules/@earendil-works/pi-agent-core/dist/agent-loop.d.ts e89ed03d3127d58b8f49b65c4bba0fa5ec3e0a89b67b144f0c70a34e669c97f2 5020829c9d5f79ccf96e8393e9e4f1d4e0cc2d8d7ff224399ca6863ac2ba888a
node_modules/@earendil-works/pi-agent-core/dist/types.d.ts dbdda5a3f7d873b07c9aa0502ab165672d898c9114767a95c28e987daab0075d 65ce8379e785b3d226c3fe0e8b12fcf3d6171046b5204f1a6697100d0509fdd3
dist/bundle/chunks/chunk-Q6QBNASS.js d4a719850db037494812e37ee19f73e61fd141a67d7e7e5149a4bf137a24a00e 6f9dfd277e064f0a90e38344be9b2e4b7d3ac0145b044bf4e50d6242357d24e1'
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
  [[ -f "$package/$file" ]] || refuse missing_asset "Missing Pi asset: $file"
  actual="$(hash "$package/$file")"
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
    while read -r file original patched; do cp -p "$stage/original/$file" "$package/$file" || status=2; done <<< "$manifest"
    echo 'RPC readiness installation failed; original assets restored where possible.' >&2
  fi
  rm -rf -- "$stage"
  exit "$status"
}
trap cleanup EXIT
while read -r file original patched; do
  mkdir -p "$stage/original/$(dirname "$file")" "$stage/candidate/$(dirname "$file")"
  cp -p "$package/$file" "$stage/original/$file"
  cp -p "$package/$file" "$stage/candidate/$file"
done <<< "$manifest"
# Prevent a surrounding repository or inherited Git context from redirecting
# relative patch paths away from this verified staging directory.
(cd "$stage/candidate"; env -u GIT_DIR -u GIT_WORK_TREE -u GIT_COMMON_DIR -u GIT_INDEX_FILE -u GIT_PREFIX \
  GIT_CEILING_DIRECTORIES="$stage" git apply "$repo/pi/patches/rpc-readiness.patch")
chunk=dist/bundle/chunks/chunk-Q6QBNASS.js
jq -jn --rawfile code "$stage/original/$chunk" --slurpfile edits "$repo/pi/patches/rpc-readiness-bundle.json" '
  reduce $edits[0][] as $edit ($code;
    split($edit.old) as $parts |
    if ($parts | length) != 2 then error("Expected exactly one RPC bundle match")
    else $parts | join($edit.new) end)
' > "$stage/candidate/$chunk"
while read -r file original patched; do
  [[ "$(hash "$stage/candidate/$file")" == "$patched" ]] || { echo "RPC readiness output hash mismatch: $file" >&2; exit 1; }
  [[ "$(hash "$package/$file")" == "$original" ]] || { echo "Pi asset changed during staging: $file" >&2; exit 1; }
done <<< "$manifest"
committing=true
while read -r file original patched; do mv "$stage/candidate/$file" "$package/$file"; done <<< "$manifest"
committing=false
printf 'Installed verified Pi RPC readiness: %s\n' "$package"
