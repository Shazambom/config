#!/usr/bin/env bash
# Sourced by test-render-width.sh after making a private bundle copy.
file="$work/package/dist/bundle/chunks/chunk-WXHIGTRT.js"
cp "$file" "$work/upstream.js"
pi_patch_render_width_bundle "$work/package" "$repo/pi/patches/render-width-bundle.json"
cmp "$file" "$work/upstream.js"
pi_patch_completion_bundle "$work/package" global "$repo/pi/patches/path-completion-bundle.json"
pi_patch_render_width_bundle "$work/package" "$repo/pi/patches/render-width-bundle.json"
cp "$file" "$work/composed.js"
pi_patch_completion_bundle "$work/package" global "$repo/pi/patches/path-completion-bundle.json"
cmp "$file" "$work/composed.js"
# Disable only the upstream fast path in a disposable reference. Unicode and
# terminal-sequence handling remain actual 1.8 code, not a mocked width result.
base="$(dirname -- "$file")"
jq -jn --rawfile code "$file" '
  "let asciiWidth=asciiVisibleWidth(str);if(asciiWidth!==-1)return asciiWidth;" as $old |
  $code|split($old) as $parts |
  if ($parts|length)!=2 then error("Expected one upstream width fast path") else $parts|join("") end
' > "$base/width-before.js"
cp "$file" "$base/width-after.js"
node "$repo/pi/tests/render-width-fixture.mjs" "$base/width-before.js" "$base/width-after.js"
# Copy all native assets: never mutate a symlink into the pristine source.
native="$(pi_completion_package "$package")"
cp -R "$native" "$work/native"
ln -s "$(dirname -- "$(dirname -- "$native")")" "$work/node_modules"
pi_verify_native_render_width "$work/native"
jq -jn --rawfile code "$work/native/dist/utils.js" '
  "    const asciiWidth = asciiVisibleWidth(str);\n    if (asciiWidth !== -1) {\n        return asciiWidth;\n    }\n" as $old |
  $code|split($old) as $parts |
  if ($parts|length)!=2 then error("Expected one native width fast path") else $parts|join("") end
' > "$work/native/dist/width-before.js"
node "$repo/pi/tests/render-width-fixture.mjs" "$work/native/dist/width-before.js" "$work/native/dist/utils.js"
for file in "$file" "$work/native/dist/utils.js"; do
  printf '\n// Unknown customization\n' >> "$file"
  cp "$file" "$work/customized.js"
  if [[ "$file" == */utils.js ]]; then
    if pi_verify_native_render_width "$work/native"; then exit 1; fi
  else
    if pi_patch_render_width_bundle "$work/package" "$repo/pi/patches/render-width-bundle.json"; then exit 1; fi
  fi
  cmp "$file" "$work/customized.js"
done
for target in "$work/package" "$work/native"; do
  jq '.version="99.0.0"' "$target/package.json" > "$work/unknown-package.json"
  cp "$work/unknown-package.json" "$target/package.json"
done
if pi_patch_render_width_bundle "$work/package" "$repo/pi/patches/render-width-bundle.json"; then exit 1; fi
if pi_verify_native_render_width "$work/native"; then exit 1; fi
echo 'PASS: upstream 1.8 styled ASCII no-op, native and bundle, exact hash guards and autocomplete composition.'
