#!/usr/bin/env bash
# Real setup must qualify the fallback even when the selected CLI is global.
set -euo pipefail
work="${1:?private delivery evidence}"
repo="${2:?repository}"
private="$work/repo"
bash "$repo/pi/tests/rpc-readiness/copy-package.sh" "$work/package" "$work/global-good"
# Model npm ci restoring pristine fallback assets while global Pi stays patched.
(cd "$work/package"; GIT_CEILING_DIRECTORIES="$work" git apply -R "$repo/pi/patches/rpc-readiness.patch")
chunk=dist/bundle/chunks/chunk-F5RK6SS3.js
jq -jn --rawfile code "$work/package/$chunk" --slurpfile edits "$repo/pi/patches/rpc-readiness-bundle.json" '
  reduce $edits[0][] as $edit ($code; split($edit.new) as $parts |
    if ($parts|length) != 2 then error("reverse match") else $parts|join($edit.old) end)
' > "$work/fallback-pristine.js"
mv "$work/fallback-pristine.js" "$work/package/$chunk"
if bash "$repo/pi/rpc-readiness.sh" "$work/package" --check > "$work/fallback-before.log" 2>&1; then exit 1; fi
grep -q 'readiness is absent' "$work/fallback-before.log"
bash "$repo/pi/rpc-readiness.sh" "$work/global-good" --check > "$work/global-before.log"
cp "$repo/pi/rpc-readiness.sh" "$private/pi/rpc-readiness.sh"
ln -s "$work/global-good/dist/bundle/cli.js" "$work/bin/pi"
for attempt in first repeated; do
  env -i "HOME=$work/home" "PATH=$work/bin:$PATH" CONFIG_PI_NO_PROMPT=1 \
    bash "$private/init.sh" --pi-no-terminal > "$work/both-$attempt.log" 2>&1
  bash "$repo/pi/rpc-readiness.sh" "$work/package" --check > "$work/fallback-$attempt.log" 2>&1
  bash "$repo/pi/rpc-readiness.sh" "$work/global-good" --check > "$work/global-$attempt.log" 2>&1
done
printf 'PASS: ordinary global setup patches both fresh fallback and selected global, idempotently\n'
