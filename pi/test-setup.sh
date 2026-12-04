#!/usr/bin/env bash
# Regression checks for deployment validation and preservation of private state.
set -euo pipefail
source "$(dirname -- "${BASH_SOURCE[0]}")/tests/common.sh"
[[ $# == 0 ]] || fail 'Usage: pi/test-setup.sh'
agent="$CONFIG_PI_HOME/agent"
commands="$HOME/.claude/commands"
for source in "$repo/claude/skills"/*; do
  diff -r "$source" "$HOME/.claude/skills/${source##*/}" >/dev/null || fail 'Bundled skill contents differ'
done
for source in "$repo/claude/commands"/*.md; do
  cmp -s "$source" "$commands/${source##*/}" || fail 'Bundled command missing'
done
printf '%s\n' 'Private command' > "$commands/bro.md"
printf '%s\n' 'Private skill' > "$HOME/.claude/skills/comment/SKILL.md"
rm "$HOME/.claude/skills/how/references/explorer-prompt.md"
rm "$commands/debug.md"
rm -rf "$HOME/.claude/skills/grafana-logs"
ln -s "$test_dir/absent-skill" "$HOME/.claude/skills/grafana-logs"
mkdir -p "$commands/nested"
odd_name=$'quoted "command"\nname.md'
printf '%s\n' 'Unusual filename fixture.' > "$commands/nested/$odd_name"
printf '%s\n' '{"fixture":"not a credential"}' > "$agent/auth.json"
cp "$agent/auth.json" "$test_dir/auth.expected"
mkdir -p "$agent/extensions/browser/.profile" "$agent/extensions/subagent"
printf '%s\n' 'private browser fixture' > "$agent/extensions/browser/.profile/state"
printf '%s\n' '{"custom":true}' > "$agent/web-search.json"
cp "$repo/pi/tests/legacy-subagent-config.json" "$agent/extensions/subagent/config.json"
cp "$repo/pi/tests/legacy-mascot.ts" "$agent/extensions/mascot.ts"
printf '%s\n' \
  'touch "$HOME/zshrc-executed"' \
  'export GOOGLE_SEARCH_API_KEY="fixture-key"' \
  "export GOOGLE_CSE_ID='fixture-id' # literal credential" > "$HOME/.zshrc"
"$repo/init.sh" --pi
[[ "$(< "$commands/bro.md")" == 'Private command' ]] || fail 'Existing Claude command overwritten'
[[ "$(< "$HOME/.claude/skills/comment/SKILL.md")" == 'Private skill' ]] || fail 'Existing Claude skill overwritten'
[[ ! -e "$HOME/.claude/skills/how/references/explorer-prompt.md" ]] || fail 'Existing skill directory merged'
[[ -L "$HOME/.claude/skills/grafana-logs" && ! -e "$test_dir/absent-skill" ]] || fail 'Existing skill symlink changed'
cmp -s "$repo/claude/commands/debug.md" "$commands/debug.md" || fail 'Missing command not restored'
cmp -s "$repo/pi/agent/extensions/claude-skills.ts" "$agent/extensions/claude-skills.ts" || fail 'Claude discovery extension not deployed'
cmp -s "$repo/pi/agent/extensions/todo.ts" "$agent/extensions/todo.ts" || fail 'TODO extension not deployed'
search_auth="$agent/extensions/web-search/auth.json"
jq -e '.google_search_api_key == "fixture-key" and .google_cse_id == "fixture-id"' "$search_auth" >/dev/null || fail 'Search auth import failed'
[[ ! -e "$HOME/zshrc-executed" ]] || fail 'Executed .zshrc'
[[ "$(ls -l "$search_auth")" == -rw-------* ]] || fail 'Search auth permissions'
cp "$search_auth" "$test_dir/search-auth.expected"
printf '%s\n' 'export GOOGLE_SEARCH_API_KEY=$(touch "$HOME/expansion-executed")' 'export GOOGLE_CSE_ID=other-id' > "$HOME/.zshrc"
bash "$repo/pi/search-auth.sh" "$agent"
cmp -s "$search_auth" "$test_dir/search-auth.expected" || fail 'Existing search auth overwritten'
mkdir -p "$test_dir/auth-agent"
bash "$repo/pi/search-auth.sh" "$test_dir/auth-agent"
[[ ! -e "$HOME/expansion-executed" && ! -e "$test_dir/auth-agent/extensions/web-search/auth.json" ]] || fail 'Accepted shell expansion as credentials'
jq -e --arg path "$commands/nested/$odd_name" '.prompts | index($path) != null' \
  "$agent/settings.json" >/dev/null || fail 'Unusual command path changed'
cmp -s "$agent/auth.json" "$test_dir/auth.expected" || fail 'Private auth overwritten'
[[ "$(< "$agent/extensions/browser/.profile/state")" == 'private browser fixture' ]] || fail 'Browser profile overwritten'
[[ "$(< "$agent/web-search.json")" == '{"custom":true}' ]] || fail 'Custom legacy config removed'
[[ ! -e "$agent/extensions/subagent/config.json" ]] || fail 'Managed legacy config retained'
for extension in browser prompt-snippets web-fetch web-search; do
  [[ -f "$agent/extensions/$extension/index.ts" && -L "$agent/extensions/$extension/node_modules" ]] || fail "Missing $extension deployment"
done
for source in "$repo/pi/agent/extensions/prompt-snippets/snippets/"*.md; do
  cmp -s "$source" "$agent/extensions/prompt-snippets/snippets/${source##*/}" || fail 'Repository snippet not deployed'
done
jq -e 'has("subagents") | not' "$agent/settings.json" >/dev/null || fail 'Legacy subagent settings'
# Remote sources must survive deployment unchanged, in either supported entry shape.
jq -e --slurpfile source "$repo/pi/agent/settings.json" '
  def remote_sources: [.packages[]? | (if type == "string" then . else .source end) |
    select(test("^(git:|npm:|https?://|git@)"))];
  remote_sources == ($source[0] | remote_sources)
' "$agent/settings.json" >/dev/null || fail 'Remote package source changed during deployment'
# Managed behavior follows repository settings, including false/disabled values.
# Paths are resolved during deployment; compare wrapper presence, not path spelling.
assert_managed_settings() {
  jq -e --slurpfile source "$1" '
    def managed: {
      terminalMux: (.terminalMux // "tmux"),
      memory: (.["observational-memory"] | {enabled, models}),
      defaultTools, codemode,
      nativeMcp: [.extensions[]? | select(test("^[+-]?builtin:mcp$"))],
      grafanaWrapperCount: ([.packages[]? |
        (if type == "string" then . else .source end) |
        select(endswith("/grafana-mcp.ts"))] | length)
    };
    managed == ($source[0] | managed)
  ' "$2" >/dev/null
}
assert_managed_settings "$repo/pi/agent/settings.json" "$agent/settings.json" || fail 'Managed OM/tools/codemode/native MCP/terminalMux settings differ from source'
jq -e '.terminalMux == "tmux" or .terminalMux == "rex" or .terminalMux == "auto"' "$agent/settings.json" >/dev/null || fail 'terminalMux missing or invalid in deployed settings'
# Exercise both policy states without editing source or deployed real settings.
for enabled in true false; do
  jq --argjson enabled "$enabled" '
    .["observational-memory"].enabled = $enabled |
    .["observational-memory"].models |= with_entries(.value.id += "-fixture") |
    .defaultTools = (if $enabled then ["bash"] else ["bash", "codemode"] end) |
    .codemode.mode = (if $enabled then "off" else "on" end) |
    .extensions = [if $enabled then "-builtin:mcp" else "+builtin:mcp" end] |
    .packages = (if $enabled then [{source:"../overrides/grafana-mcp.ts"}] else [] end)
  ' "$repo/pi/agent/settings.json" > "$test_dir/settings-source-fixture.json"
  cp "$test_dir/settings-source-fixture.json" "$test_dir/settings-deployed-fixture.json"
  assert_managed_settings "$test_dir/settings-source-fixture.json" "$test_dir/settings-deployed-fixture.json" || fail 'Source-based contract rejected matching policy state'
  jq '.["observational-memory"].enabled |= not' "$test_dir/settings-deployed-fixture.json" > "$test_dir/settings-mismatch.json"
  if assert_managed_settings "$test_dir/settings-source-fixture.json" "$test_dir/settings-mismatch.json"; then
    fail 'Source-based contract accepted changed OM state'
  fi
done
jq -e '.["observational-memory"].compactAtContextTokens == 700000 and
  .["observational-memory"].compactAtContextTokensByModel == {"openai-codex/gpt-6-astra": 350000} and
  .["observational-memory"].tailTokens == 40000 and
  .compaction.enabled == true and .compaction.reserveTokens == 128000 and
  .compaction.keepRecentTokens == 40000' "$agent/settings.json" >/dev/null || fail 'Long-context compaction drift'
cmp -s "$repo/pi/agent/models.json" "$agent/models.json" || fail 'Model overrides not deployed'
jq -e '.theme == "jetbrains-dark"' "$agent/settings.json" >/dev/null || fail 'Theme default drift'
for theme in vim-darcula jetbrains-dark; do
  cmp -s "$repo/pi/agent/themes/$theme.json" "$agent/themes/$theme.json" || fail 'Theme not deployed'
  jq -e --arg name "$theme" --slurpfile base "$repo/pi/node_modules/@earendil-works/pi-coding-agent/dist/modes/interactive/theme/dark.json" '
    . as $theme |
    .name == $name and
    (($base[0].colors | keys) - (.colors | keys) | length == 0) and
    all(.colors[]; . as $color | ($theme.vars[$color] // $color) | test("^#[0-9A-Fa-f]{6}$"))
  ' "$agent/themes/$theme.json" >/dev/null || fail 'Theme colors invalid'
done
jq -e '. as $theme | [.colors.toolPendingBg, .colors.toolSuccessBg, .colors.toolErrorBg] |
  map(. as $color | $theme.vars[$color] // $color) | unique | . == ["#1E1F22"]' \
  "$agent/themes/jetbrains-dark.json" >/dev/null || fail 'Live tool panels must remain charcoal'
[[ ! -e "$agent/extensions/mascot.ts" ]] || fail 'Retired mascot retained'
printf '%s\n' '// User-customized extension' > "$agent/extensions/mascot.ts"
cp "$agent/extensions/mascot.ts" "$test_dir/mascot.expected"
"$repo/init.sh" --pi > "$test_dir/mascot-setup.log" 2>&1
cmp -s "$agent/extensions/mascot.ts" "$test_dir/mascot.expected" || fail 'Customized mascot removed'
grep -q 'Preserving customized .*mascot.ts' "$test_dir/mascot-setup.log" || fail 'Missing customized mascot warning'
rm "$agent/extensions/mascot.ts"
"$repo/init.sh" --pi > "$test_dir/mascot-setup.log" 2>&1
[[ ! -e "$agent/extensions/mascot.ts" ]] || fail 'Retired mascot redeployed'
jq -e '.vars.editor == "#2B2B2B" and .vars.text == "#A9B7C6" and
  .vars.orange == "#CC7832" and .vars.green == "#6A8759" and
  .colors.syntaxFunction == "#FFC66D" and .colors.syntaxNumber == "#6897BB"' \
  "$agent/themes/vim-darcula.json" >/dev/null || fail 'Vim palette drift'
jq -e '.providers.anthropic.modelOverrides["claude-fable-5"].contextWindow == 1000000 and
  .providers.anthropic.modelOverrides["claude-fable-5-1"].contextWindow == 1000000' "$agent/models.json" >/dev/null || fail 'Long-context model drift'
# Codex bills Astra at double rate from 272,000 context tokens, so native compaction must start below that.
jq -e -n --slurpfile models "$agent/models.json" --slurpfile settings "$agent/settings.json" \
  '($models[0].providers["openai-codex"].modelOverrides["gpt-6-astra"].contextWindow - $settings[0].compaction.reserveTokens) as $start |
  $settings[0].compaction.enabled and $start > $settings[0].compaction.keepRecentTokens and $start < 272000' >/dev/null || fail 'Astra compaction starts in the double-rate tier'
PI_CODING_AGENT_DIR="$agent" node "$repo/pi/tests/memory-threshold-fixture.mjs"
cp "$agent/settings.json" "$test_dir/settings.expected"

expect_setup_failure() {
  if "$repo/init.sh" --pi > "$test_dir/setup.log" 2>&1; then
    fail "Setup unexpectedly accepted $1"
  fi
  cmp -s "$agent/settings.json" "$test_dir/settings.expected" || fail "$1 changed deployed settings"
  [[ -z "$(find "$agent" -name '.deploy.*' -print)" ]] || fail "$1 leaked staging files"
}
cp "$commands/nested/$odd_name" "$commands/$odd_name"
expect_setup_failure 'duplicate commands'
grep -q 'Duplicate Claude command /' "$test_dir/setup.log" || fail 'Missing duplicate diagnostic'
rm "$commands/$odd_name"
# Inject discovery failures without modifying repository resources.
real_find="$(command -v find)"
mkdir "$test_dir/bin"
printf '#!/usr/bin/env bash\nfor arg; do\n  if [[ "$arg" == "$PI_TEST_FAIL_DIR" ]]; then exit 42; fi\ndone\nexec "$PI_TEST_FIND" "$@"\n' > "$test_dir/bin/find"
chmod +x "$test_dir/bin/find"
export PI_TEST_FIND="$real_find" PATH="$test_dir/bin:$PATH"
export PI_TEST_FAIL_DIR="$commands"
expect_setup_failure 'command discovery failure'
export PI_TEST_FAIL_DIR="$repo/pi/agent"
expect_setup_failure 'resource discovery failure'
# A globally available Pi must not cause npm inspection, upgrade or downgrade.
unset PI_TEST_FAIL_DIR
printf '#!/usr/bin/env bash\nexit 0\n' > "$test_dir/bin/pi-cli"
chmod +x "$test_dir/bin/pi-cli"
ln -s pi-cli "$test_dir/bin/pi"
printf '#!/usr/bin/env bash\necho "Unexpected global npm call" >&2\nexit 99\n' > "$test_dir/bin/npm"
chmod +x "$test_dir/bin/pi" "$test_dir/bin/npm"
(unset CONFIG_PI_HOME; "$repo/init.sh" --pi)
jq -e '.packages | length > 0' "$HOME/.pi/agent/settings.json" >/dev/null || fail 'Standard global config missing'
source "$repo/pi/command-path.sh"
pi_is_launcher "$test_dir/bin/pi" || fail 'Plain pi launcher not installed'
[[ "$(pi_real_command "$test_dir/bin/pi")" == "$(cd "$test_dir/bin" && pwd -P)/pi-cli" ]] || fail 'Global CLI target changed'
# Verify setup rejects invalid terminalMux and passes --no-tmux to system-tools.sh only for rex.
mux_repo="$test_dir/mux-repo"
mkdir -p "$mux_repo/pi/agent" "$mux_repo/claude"
cp "$repo/pi/setup.sh" "$mux_repo/pi/setup.sh"
[[ ! -f "$repo/pi/terminal-mux.sh" ]] || cp "$repo/pi/terminal-mux.sh" "$mux_repo/pi/terminal-mux.sh"
printf '#!/usr/bin/env bash\nexit 0\n' > "$mux_repo/claude/setup.sh"
printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$*" > %q\nexit 88\n' "$test_dir/sys-tools.args" > "$mux_repo/pi/system-tools.sh"
printf '#!/usr/bin/env bash\nexit 0\n' > "$mux_repo/pi/upstream.sh"
mkdir -p "$mux_repo/pi/node_modules/.bin"
printf '#!/usr/bin/env bash\nexit 0\n' > "$mux_repo/pi/node_modules/.bin/pi"
cp "$repo/pi/package-lock.json" "$mux_repo/pi/package-lock.json"
cp "$repo/pi/package-lock.json" "$mux_repo/pi/node_modules/.portable-lock.json"
chmod +x "$mux_repo/claude/setup.sh" "$mux_repo/pi/system-tools.sh" "$mux_repo/pi/upstream.sh" "$mux_repo/pi/node_modules/.bin/pi"
printf '{"terminalMux":"invalid"}\n' > "$mux_repo/pi/agent/settings.json"
rm -f "$test_dir/sys-tools.args"
if bash "$mux_repo/pi/setup.sh" >"$test_dir/bad-mux.log" 2>&1; then
  fail 'setup.sh accepted invalid terminalMux'
fi
[[ ! -e "$test_dir/sys-tools.args" ]] || fail 'setup.sh invoked system-tools.sh before rejecting invalid terminalMux'
grep -q 'tmux' "$test_dir/bad-mux.log" && grep -q 'rex' "$test_dir/bad-mux.log" && grep -q 'auto' "$test_dir/bad-mux.log" \
  || fail 'setup.sh invalid terminalMux diagnostic omitted allowed values'
printf '{"terminalMux":"rex"}\n' > "$mux_repo/pi/agent/settings.json"
bash "$mux_repo/pi/setup.sh" >/dev/null 2>&1 || true
[[ "$(< "$test_dir/sys-tools.args")" == '--no-tmux' ]] || fail 'setup.sh did not pass --no-tmux for terminalMux=rex'
printf '{"terminalMux":"auto"}\n' > "$mux_repo/pi/agent/settings.json"
bash "$mux_repo/pi/setup.sh" >/dev/null 2>&1 || true
[[ -z "$(< "$test_dir/sys-tools.args")" ]] || fail 'setup.sh unexpectedly passed --no-tmux for terminalMux=auto'

printf '%s\n' 'PASS: deployment validation, private-state preservation, standard config and executable launcher installation.'
