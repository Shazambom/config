#!/usr/bin/env bash
set -euo pipefail
repo="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../../.." && pwd)"
source "$repo/pi/command-path.sh"
source "$repo/pi/path-completion.sh"
source "$repo/pi/render-width.sh"
cli="$(pi_real_command "${1:-$(command -v pi)}")"
original="${cli%/dist/bundle/cli.js}"
[[ "$original" != "$cli" ]] || { echo 'Expected active bundled Pi CLI' >&2; exit 1; }
work="$(mktemp -d "${TMPDIR:-/tmp}/pi-rpc-readiness-deployment.XXXXXX")"
chmod 700 "$work"
printf 'Deployment evidence retained: %s\n' "$work"
package="$work/package"
files=(dist/modes/rpc/rpc-mode.js dist/core/extensions/runner.js dist/core/extensions/types.d.ts dist/core/extensions/runner.d.ts dist/core/extensions/index.d.ts dist/index.d.ts dist/core/agent-session.js dist/core/agent-session.d.ts dist/core/nested-tool-calls.js dist/core/nested-tool-calls.d.ts node_modules/@earendil-works/pi-agent-core/dist/agent-loop.d.ts node_modules/@earendil-works/pi-agent-core/dist/types.d.ts dist/bundle/chunks/chunk-F5RK6SS3.js)
mkdir -p "$package"
cp "$original/package.json" "$package/package.json"
mkdir -p "$package/node_modules/@earendil-works/pi-agent-core"
cp "$original/node_modules/@earendil-works/pi-agent-core/package.json" "$package/node_modules/@earendil-works/pi-agent-core/package.json"
for file in "${files[@]}" dist/bundle/chunks/chunk-WXHIGTRT.js; do
  mkdir -p "$package/$(dirname "$file")"
  cp -p "$original/$file" "$package/$file"
done
tui_source="$(pi_completion_package "$original")"
cp -R "$tui_source" "$package/node_modules/@earendil-works/pi-tui"
fingerprint() { for file in "${files[@]}"; do printf '%s %s\n' "$(pi_completion_hash "$package/$file")" "$package/$file"; done; }
fingerprint > "$work/original.hashes"
# npm's ordinary fallback install hoists core next to the coding-agent package.
hoisted="$work/hoisted/node_modules/@earendil-works"
mkdir -p "$hoisted"
cp -R "$package" "$hoisted/pi-coding-agent"
mv "$hoisted/pi-coding-agent/node_modules/@earendil-works/pi-agent-core" "$hoisted/pi-agent-core"
bash "$repo/pi/rpc-readiness.sh" "$hoisted/pi-coding-agent" > "$work/hoisted-apply.log"
bash "$repo/pi/rpc-readiness.sh" "$hoisted/pi-coding-agent" --check >> "$work/hoisted-apply.log"
# Existing nested identity wins, even when the adjacent dependency is valid.
nested="$hoisted/pi-coding-agent/node_modules/@earendil-works/pi-agent-core"
mkdir -p "$nested"
printf '{"name":"untrusted-core","version":"1.8.0"}\n' > "$nested/package.json"
if bash "$repo/pi/rpc-readiness.sh" "$hoisted/pi-coding-agent" --apply > "$work/hoisted-shadow.log" 2>&1; then exit 1; fi
grep -q 'Unsupported pi-agent-core' "$work/hoisted-shadow.log"
rm -r "$nested"
ln -s "$hoisted/pi-agent-core" "$nested"
if bash "$repo/pi/rpc-readiness.sh" "$hoisted/pi-coding-agent" --apply > "$work/hoisted-nested-symlink.log" 2>&1; then exit 1; fi
grep -q 'through symlink' "$work/hoisted-nested-symlink.log"
rm "$nested"
mv "$hoisted/pi-agent-core" "$work/outside-hoisted-core"
ln -s "$work/outside-hoisted-core" "$hoisted/pi-agent-core"
if bash "$repo/pi/rpc-readiness.sh" "$hoisted/pi-coding-agent" --apply > "$work/hoisted-symlink.log" 2>&1; then exit 1; fi
grep -q 'through symlink' "$work/hoisted-symlink.log"
rm "$hoisted/pi-agent-core"
mv "$work/outside-hoisted-core" "$hoisted/pi-agent-core"
bash "$repo/pi/rpc-readiness.sh" "$hoisted/pi-coding-agent" --check >> "$work/hoisted-apply.log"
# Installations can live below an unrelated Git root, including a tracked HOME.
# git apply must patch the staging directory rather than skip its relative paths.
git init -q "$work"
# Hide shasum completely, rather than merely shadowing it with a failing shim.
sha256sum_bin="$(command -v sha256sum || true)"
bash_bin="$(command -v bash)"
if [[ -n "$sha256sum_bin" ]]; then
  minimal_path="$work/sha256sum-only"
  mkdir "$minimal_path"
  for tool in dirname jq awk sha256sum; do ln -s "$(command -v "$tool")" "$minimal_path/$tool"; done
  PATH="$minimal_path" "$bash_bin" -c 'if command -v shasum; then exit 1; fi; command -v sha256sum' > "$work/sha256sum-only-tools.log"
  if PATH="$minimal_path" "$bash_bin" "$repo/pi/rpc-readiness.sh" "$package" --check > "$work/sha256sum-only-refusal.log" 2>&1; then
    echo 'Unpatched runtime passed sha256sum-only check' >&2; exit 1
  fi
  grep -q 'readiness is absent' "$work/sha256sum-only-refusal.log"
else
  echo 'SKIP sha256sum-only PATH fixture: no sha256sum executable installed'
fi
expect_refusal() {
  if bash "$repo/pi/rpc-readiness.sh" "$package" "$1" > "$work/$2.log" 2>&1; then echo "Unexpected success: $2" >&2; exit 1; fi
}
expect_refusal --check unpatched
# The supported launcher must refuse BEFORE exec, not trust unknown event names.
if bash "$repo/pi/rpc-readiness.sh" "$package" --check > "$work/launch-refusal.log" 2>&1; then touch "$work/launched"; fi
[[ ! -e "$work/launched" ]]
fingerprint > "$work/after-check.hashes"
cmp "$work/original.hashes" "$work/after-check.hashes"
sibling_before="$(pi_completion_hash "$package/dist/bundle/chunks/chunk-WXHIGTRT.js")"
bash "$repo/pi/rpc-readiness.sh" "$package" > "$work/apply.log"
fingerprint > "$work/patched.hashes"
bash "$repo/pi/rpc-readiness.sh" "$package" --check > "$work/check.log"
if [[ -n "$sha256sum_bin" ]]; then
  PATH="$minimal_path" "$bash_bin" "$repo/pi/rpc-readiness.sh" "$package" --check > "$work/sha256sum-only-check.log"
  echo 'PASS sha256sum-only PATH: shasum unavailable; unpatched refusal and patched check'
fi
bash "$repo/pi/rpc-readiness.sh" "$package" > "$work/idempotent.log"
fingerprint > "$work/repeated.hashes"
cmp "$work/patched.hashes" "$work/repeated.hashes"
[[ "$sibling_before" == "$(pi_completion_hash "$package/dist/bundle/chunks/chunk-WXHIGTRT.js")" ]]
# The independently guarded UI chunk must coexist with readiness on this release.
pi_patch_completion_bundle "$package" global "$repo/pi/patches/path-completion-bundle.json" > "$work/composition.log" 2>&1
tui="$(pi_completion_package "$package")"
[[ "$tui" == "$(cd "$package/node_modules/@earendil-works/pi-tui" && pwd -P)" ]]
pi_patch_completion "$tui" global "$repo/pi/patches/path-completion.patch" >> "$work/composition.log" 2>&1
pi_patch_render_width_bundle "$package" "$repo/pi/patches/render-width-bundle.json" >> "$work/composition.log" 2>&1
pi_verify_native_render_width "$tui" >> "$work/composition.log" 2>&1
[[ "$sibling_before" != "$(pi_completion_hash "$package/dist/bundle/chunks/chunk-WXHIGTRT.js")" ]]
bash "$repo/pi/rpc-readiness.sh" "$package" --check >> "$work/composition.log"
fingerprint > "$work/composed.hashes"
cmp "$work/patched.hashes" "$work/composed.hashes"
cp "$package/dist/core/extensions/runner.js" "$work/patched-runner.js"
printf '\n// unknown local modification\n' >> "$package/dist/core/extensions/runner.js"
fingerprint > "$work/unknown-before.hashes"
expect_refusal --check unknown-check
expect_refusal --apply unknown-apply
fingerprint > "$work/unknown-after.hashes"
cmp "$work/unknown-before.hashes" "$work/unknown-after.hashes"
cp "$original/dist/core/extensions/runner.js" "$package/dist/core/extensions/runner.js"
fingerprint > "$work/mixed-before.hashes"
expect_refusal --check mixed-check
expect_refusal --apply mixed-apply
fingerprint > "$work/mixed-after.hashes"
cmp "$work/mixed-before.hashes" "$work/mixed-after.hashes"
cp "$work/patched-runner.js" "$package/dist/core/extensions/runner.js"
core=node_modules/@earendil-works/pi-agent-core
mv "$package/$core" "$work/private-core"
cp -R "$work/private-core" "$work/outside-core"
for file in agent-loop.d.ts types.d.ts; do pi_completion_hash "$work/outside-core/dist/$file"; done > "$work/symlink-before.hashes"
ln -s "$work/outside-core" "$package/$core"
expect_refusal --check symlink-check
expect_refusal --apply symlink-apply
for file in agent-loop.d.ts types.d.ts; do pi_completion_hash "$work/outside-core/dist/$file"; done > "$work/symlink-after.hashes"
cmp "$work/symlink-before.hashes" "$work/symlink-after.hashes"
rm "$package/$core"
mv "$work/private-core" "$package/$core"
cp "$package/$core/package.json" "$work/core-package.json"
jq '.name="untrusted-core"' "$package/$core/package.json" > "$work/wrong-core.json"
mv "$work/wrong-core.json" "$package/$core/package.json"
expect_refusal --check dependency-identity
cp "$work/core-package.json" "$package/$core/package.json"
jq '.version="0.85.1"' "$package/package.json" > "$work/unsupported.json"
mv "$work/unsupported.json" "$package/package.json"
expect_refusal --check unsupported-check
expect_refusal --apply unsupported-apply
fingerprint > "$work/unsupported-after.hashes"
cmp "$work/patched.hashes" "$work/unsupported-after.hashes"
echo 'PASS read-only --check, launch refusal, apply/idempotence, completion/render-width coexistence, unknown/mixed/version refusal without mutation'
