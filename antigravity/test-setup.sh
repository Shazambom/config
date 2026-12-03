#!/usr/bin/env bash
set -euo pipefail
repo="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
test_dir="$(mktemp -d "${TMPDIR:-/tmp}/antigravity-setup-test.XXXXXX")"
trap 'rm -rf "$test_dir"' EXIT
# Never let inherited provider/config paths reach real user state.
unset GEMINI_HOME ANTIGRAVITY_HOME T3_HOME CLAUDE_CONFIG_JSON
export ANTIGRAVITY_HOME="$test_dir/decoy-antigravity"
export T3_HOME="$test_dir/decoy-t3"
export CLAUDE_CONFIG_JSON="$test_dir/decoy-claude.json"
printf '{"mcpServers":{"decoy":{"command":"must-not-import"}}}\n' > "$CLAUDE_CONFIG_JSON"

assert_skills_match() {
  local src_root="$1" dst_root="$2"
  local src name dst
  [[ -d "$dst_root" && ! -L "$dst_root" ]]
  for src in "$src_root"/*; do
    [[ -d "$src" && -f "$src/SKILL.md" ]] || continue
    name="${src##*/}"
    dst="$dst_root/$name"
    [[ -d "$dst" && ! -L "$dst" ]]
    diff -qr "$src" "$dst" >/dev/null
    [[ -z "$(find "$dst" -type l -print -quit)" ]]
  done
  [[ -z "$(find "$(dirname -- "$dst_root")" -maxdepth 1 -name '.skills-deploy.*' -print -quit)" ]]
}

# 1. Fresh end-to-end deploy through init.sh --antigravity across ~/.gemini and T3 provider homes.
home1="$test_dir/home1"
decoy_gemini="$test_dir/decoy-gemini"
link_outside="$test_dir/link-outside"
mkdir -p \
  "$home1/.t3/userdata/providers/antigravity/inst-a/antigravity-acp" \
  "$home1/.t3/userdata/providers/antigravity/inst-b" \
  "$link_outside"
printf '{"auth":{"type":"oauth-personal"}}\n' > "$home1/.t3/userdata/providers/antigravity/inst-a/antigravity-acp/settings.json"
printf 'keep\n' > "$home1/.t3/userdata/providers/antigravity/metadata.txt"
ln -s "$link_outside" "$home1/.t3/userdata/providers/antigravity/linked-inst"

HOME="$home1" GEMINI_HOME="$decoy_gemini" bash "$repo/init.sh" --antigravity

assert_skills_match "$repo/claude/skills" "$home1/.gemini/config/skills"
assert_skills_match "$repo/claude/skills" "$home1/.t3/userdata/providers/antigravity/inst-a/config/skills"
assert_skills_match "$repo/claude/skills" "$home1/.t3/userdata/providers/antigravity/inst-b/config/skills"
[[ -x "$home1/.gemini/config/skills/complaint/scripts/complaints.sh" ]]
[[ -x "$home1/.t3/userdata/providers/antigravity/inst-a/config/skills/complaint/scripts/complaints.sh" ]]
[[ ! -e "$decoy_gemini" ]]
[[ ! -e "$link_outside/config" ]]
[[ "$(< "$home1/.t3/userdata/providers/antigravity/metadata.txt")" == keep ]]
[[ ! -e "$home1/.pi" && ! -e "$home1/.claude" && ! -e "$home1/.config/nvim" ]]

# 2. Idempotence and preservation of custom skills and unrelated config/state.
mkdir -p "$home1/.gemini/config/skills/custom-local"
printf -- '---\nname: custom-local\ndescription: local\n---\n' > "$home1/.gemini/config/skills/custom-local/SKILL.md"
printf '{"mcpServers":{}}\n' > "$home1/.gemini/config/mcp_config.json"

HOME="$home1" GEMINI_HOME="$decoy_gemini" bash "$repo/init.sh" --antigravity

assert_skills_match "$repo/claude/skills" "$home1/.gemini/config/skills"
assert_skills_match "$repo/claude/skills" "$home1/.t3/userdata/providers/antigravity/inst-a/config/skills"
[[ -f "$home1/.gemini/config/skills/custom-local/SKILL.md" ]]
[[ "$(< "$home1/.gemini/config/mcp_config.json")" == '{"mcpServers":{}}' ]]
[[ "$(< "$home1/.t3/userdata/providers/antigravity/inst-a/antigravity-acp/settings.json")" == '{"auth":{"type":"oauth-personal"}}' ]]

# 3. Updating a bundled skill replaces stale files while keeping custom skills intact.
fixture="$test_dir/fixture-repo"
mkdir -p "$fixture/claude/skills/sample/references" "$fixture/antigravity"
cp "$repo/init.sh" "$fixture/init.sh"
cp "$repo/antigravity/setup.sh" "$fixture/antigravity/setup.sh"
cp "$repo/antigravity/AGENTS.md" "$fixture/antigravity/AGENTS.md"
printf -- '---\nname: sample\ndescription: v1\n---\nbody v1\n' > "$fixture/claude/skills/sample/SKILL.md"
printf 'old ref\n' > "$fixture/claude/skills/sample/references/old.md"

home2="$test_dir/home2"
mkdir -p "$home2/.gemini/config/skills/keep-me"
printf 'keep\n' > "$home2/.gemini/config/skills/keep-me/SKILL.md"

HOME="$home2" bash "$fixture/init.sh" --antigravity
[[ -f "$home2/.gemini/config/skills/sample/references/old.md" ]]
[[ ! -e "$home2/.t3" ]]

# A stale seeded Claude copy must neither override nor duplicate the fresh bundle.
mkdir -p "$home2/.claude/skills" "$home2/.claude/commands"
cp -pR "$fixture/claude/skills/sample" "$home2/.claude/skills/"
printf 'alias must not shadow bundle\n' > "$home2/.claude/commands/sample.md"

# Empty T3 providers directory succeeds cleanly without creating stray entries.
mkdir -p "$home2/.t3/userdata/providers/antigravity"
printf -- '---\nname: sample\ndescription: v2\n---\nbody v2\n' > "$fixture/claude/skills/sample/SKILL.md"
rm "$fixture/claude/skills/sample/references/old.md"
printf 'new ref\n' > "$fixture/claude/skills/sample/references/new.md"

HOME="$home2" bash "$fixture/init.sh" --antigravity
diff -qr "$fixture/claude/skills/sample" "$home2/.gemini/config/skills/sample" >/dev/null
[[ ! -e "$home2/.gemini/config/skills/sample/references/old.md" ]]
[[ -f "$home2/.gemini/config/skills/sample/references/new.md" ]]
grep -q 'body v1' "$home2/.claude/skills/sample/SKILL.md"
[[ ! -e "$home2/.gemini/config/plugins/local-config/skills/sample" ]]
[[ ! -e "$ANTIGRAVITY_HOME" && ! -e "$T3_HOME" ]]
[[ ! -e "$home2/.gemini/config/mcp_config.json" ]]
[[ "$(< "$home2/.gemini/config/skills/keep-me/SKILL.md")" == keep ]]
[[ -z "$(ls -A "$home2/.t3/userdata/providers/antigravity")" ]]

# 4. Refusal paths: symlinks and non-directory collisions must fail without touching targets.
outside="$test_dir/outside-sentinel"
mkdir -p "$outside"
printf 'untouched\n' > "$outside/marker"

for case_name in root-link config-link skills-link skill-link skill-file t3-provider-collision t3-plugin-link t3-mcp-link; do
  bad_home="$test_dir/bad-$case_name"
  mkdir -p "$bad_home"
  case "$case_name" in
    root-link)
      ln -s "$outside" "$bad_home/.gemini"
      ;;
    config-link)
      mkdir -p "$bad_home/.gemini"
      ln -s "$outside" "$bad_home/.gemini/config"
      ;;
    skills-link)
      mkdir -p "$bad_home/.gemini/config"
      ln -s "$outside" "$bad_home/.gemini/config/skills"
      ;;
    skill-link)
      mkdir -p "$bad_home/.gemini/config/skills"
      ln -s "$outside" "$bad_home/.gemini/config/skills/sample"
      ;;
    skill-file)
      mkdir -p "$bad_home/.gemini/config/skills"
      printf 'do-not-clobber\n' > "$bad_home/.gemini/config/skills/sample"
      ;;
    t3-plugin-link)
      mkdir -p "$bad_home/.t3/userdata/providers/antigravity/inst-bad/config"
      ln -s "$outside" "$bad_home/.t3/userdata/providers/antigravity/inst-bad/config/plugins"
      ;;
    t3-mcp-link)
      mkdir -p "$bad_home/.t3/userdata/providers/antigravity/inst-bad/config"
      ln -s "$outside/marker" "$bad_home/.t3/userdata/providers/antigravity/inst-bad/config/mcp_config.json"
      ;;
    t3-provider-collision)
      mkdir -p "$bad_home/.t3/userdata/providers/antigravity/inst-bad/config/skills"
      ln -s "$outside" "$bad_home/.t3/userdata/providers/antigravity/inst-bad/config/skills/sample"
      ;;
  esac
  if HOME="$bad_home" bash "$fixture/init.sh" --antigravity >/dev/null 2>&1; then
    printf 'FAIL: expected refusal for %s\n' "$case_name" >&2
    exit 1
  fi
  [[ "$(< "$outside/marker")" == untouched ]]
  [[ ! -e "$outside/sample" && ! -e "$outside/skills" && ! -e "$outside/config" ]]
  if [[ "$case_name" == skill-file ]]; then
    [[ "$(< "$bad_home/.gemini/config/skills/sample")" == do-not-clobber ]]
  fi
  if [[ "$case_name" == t3-* ]]; then
    [[ ! -e "$bad_home/.gemini" ]]
  fi
done

# 5. init.sh dispatch: --antigravity runs only Antigravity; --pi skips it; default runs Pi then Antigravity.
dispatch="$test_dir/dispatch"
mkdir -p "$dispatch/repo/pi" "$dispatch/repo/tmux" "$dispatch/repo/iterm2" "$dispatch/repo/antigravity" "$dispatch/repo/nvim" "$dispatch/home"
cp "$repo/init.sh" "$dispatch/repo/init.sh"
printf 'ensure_pi_runtime() { :; }\n' > "$dispatch/repo/pi/runtime.sh"
printf 'ensure_pi_jq() { :; }\n' > "$dispatch/repo/pi/jq.sh"
for pair in \
  pi/setup.sh:pi \
  tmux/setup.sh:tmux \
  iterm2/setup.sh:iterm2 \
  iterm2/runtime.sh:iterm-runtime \
  antigravity/setup.sh:antigravity; do
  printf 'printf "%%s\\n" %q >> %q\n' "${pair#*:}" "$dispatch/calls" > "$dispatch/repo/${pair%:*}"
done
# Stop default init.sh right as Neovim starts so we verify ordering without touching Neovim.
printf 'printf "nvim-start\\n" >> %q; exit 42\n' "$dispatch/calls" > "$dispatch/repo/nvim/setup-language-tools.sh"
: > "$dispatch/repo/init.vim"
: > "$dispatch/repo/coc-settings.json"

HOME="$dispatch/home" bash "$dispatch/repo/init.sh" --antigravity
printf 'antigravity\n' > "$dispatch/expected"
cmp "$dispatch/calls" "$dispatch/expected"

: > "$dispatch/calls"
HOME="$dispatch/home" CONFIG_PI_HOME="$dispatch/managed" bash "$dispatch/repo/init.sh" --pi
printf 'pi\ntmux\niterm2\niterm-runtime\n' > "$dispatch/expected"
cmp "$dispatch/calls" "$dispatch/expected"

: > "$dispatch/calls"
set +e
HOME="$dispatch/home" CONFIG_PI_HOME="$dispatch/managed" bash "$dispatch/repo/init.sh"
rc=$?
set -e
[[ "$rc" == 42 ]]
printf 'pi\ntmux\niterm2\niterm-runtime\nantigravity\nnvim-start\n' > "$dispatch/expected"
cmp "$dispatch/calls" "$dispatch/expected"

printf '%s\n' 'PASS: Antigravity init deploys skills to ~/.gemini and T3 provider homes, updates cleanly, preserves custom state, refuses unsafe targets, and dispatches properly.'

# Plugin and private MCP regression scenarios.
umask 077

repo="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
work="$(mktemp -d "${TMPDIR:-/tmp}/antigravity-setup-test.XXXXXX")"
trap 'rm -rf "$work" "$test_dir"' EXIT

find_antigravity_cli() {
  if [[ -n "${ANTIGRAVITY_AGENTAPI_EXE:-}" && -x "${ANTIGRAVITY_AGENTAPI_EXE}" ]]; then
    printf '%s\n' "$ANTIGRAVITY_AGENTAPI_EXE"
    return 0
  fi
  if command -v agy >/dev/null 2>&1; then
    command -v agy
    return 0
  fi
  local candidate
  for candidate in "$HOME"/.t3/tools/antigravity-acp/*/versions/*/antigravity; do
    if [[ -x "$candidate" ]]; then
      printf '%s\n' "$candidate"
      return 0
    fi
  done
  return 1
}

ag_cli="$(find_antigravity_cli || true)"

# --- Scenario 1: Fresh isolated HOME with standalone ~/.gemini + two T3 providers ---
export HOME="$work/home"
unset GEMINI_HOME || true
mkdir -p \
  "$HOME/.gemini/config" \
  "$HOME/.t3/userdata/providers/antigravity/prov-aaa/config" \
  "$HOME/.t3/userdata/providers/antigravity/prov-bbb/config" \
  "$HOME/.claude/skills/synced/uuid-1/nested" \
  "$HOME/.claude/skills/custom-local"

# Empty 0-byte mcp_config.json matches real fresh Antigravity installations.
: > "$HOME/.gemini/config/mcp_config.json"
: > "$HOME/.t3/userdata/providers/antigravity/prov-aaa/config/mcp_config.json"

# Existing unrelated server in prov-bbb must be preserved.
printf '{"mcpServers":{"existing-srv":{"serverUrl":"https://keep.example/mcp"}}}\n' \
  > "$HOME/.t3/userdata/providers/antigravity/prov-bbb/config/mcp_config.json"

# Existing unrelated plugin and loose skill must stay untouched.
mkdir -p "$HOME/.gemini/config/plugins/other-plugin" "$HOME/.gemini/config/skills/loose-skill"
printf '{"name":"other-plugin"}\n' > "$HOME/.gemini/config/plugins/other-plugin/plugin.json"
printf -- '---\nname: loose-skill\ndescription: keep me\n---\nKeep.\n' > "$HOME/.gemini/config/skills/loose-skill/SKILL.md"

# Non-skill directory (synced) should be skipped; custom local skill without name frontmatter should be normalized.
printf -- '---\nname: nested\ndescription: nested synced\n---\nNested\n' > "$HOME/.claude/skills/synced/uuid-1/nested/SKILL.md"
printf '# Custom Local\n\nA local skill without frontmatter.\n' > "$HOME/.claude/skills/custom-local/SKILL.md"
mkdir -p "$HOME/.claude/commands"
printf 'Local bro override.\n' > "$HOME/.claude/commands/bro.md"
cp "$HOME/.claude/commands/bro.md" "$work/bro.before"

# Private Claude MCP definitions (fake credentials; must never appear in stdout/stderr).
fake_secret='fake_token_$LITERAL\tail'
jq -n --arg secret "$fake_secret" '{
  mcpServers: {
    grafana: {
      type: "stdio",
      command: "docker",
      args: [
        "run", "--rm", "-i",
        "-e", "GRAFANA_URL=https://grafana.example.test",
        "-e", ("GRAFANA_SERVICE_ACCOUNT_TOKEN=" + $secret),
        "mcp/grafana:latest", "-t", "stdio"
      ],
      env: {}
    },
    linear: {
      type: "http",
      url: "https://mcp.linear.app/mcp"
    },
    legacy_sse: {
      type: "sse",
      url: "https://legacy.example.test/sse"
    }
  }
}' > "$HOME/.claude.json"

bash "$repo/init.sh" --antigravity > "$work/run1.out" 2> "$work/run1.err"

# Secret value must never leak to stdout or stderr.
if grep -Fq "$fake_secret" "$work/run1.out" "$work/run1.err"; then
  echo 'FAIL: secret leaked in setup output' >&2
  exit 1
fi

targets=(
  "$HOME/.gemini/config"
  "$HOME/.t3/userdata/providers/antigravity/prov-aaa/config"
  "$HOME/.t3/userdata/providers/antigravity/prov-bbb/config"
)

for cfg in "${targets[@]}"; do
  plug="$cfg/plugins/local-config"
  [[ -f "$plug/plugin.json" ]]
  jq -e '.name == "local-config" and (.version | length > 0)' "$plug/plugin.json" >/dev/null

  # Rules deployed from repo.
  cmp -s "$repo/antigravity/AGENTS.md" "$plug/rules/AGENTS.md"

  # Bundled skills (spot check + supporting files + count).
  assert_skills_match "$repo/claude/skills" "$cfg/skills"
  [[ ! -e "$plug/skills/design" && ! -e "$plug/skills/code-review" ]]

  # Local extra skill included and normalized; synced directory skipped.
  [[ -f "$plug/skills/custom-local/SKILL.md" ]]
  grep -q '^name: custom-local$' "$plug/skills/custom-local/SKILL.md"
  grep -q '^description:' "$plug/skills/custom-local/SKILL.md"
  [[ ! -e "$plug/skills/synced" ]]

  # Non-colliding commands converted to skills (including typesafe alias).
  [[ -f "$plug/skills/tdd/SKILL.md" ]]
  grep -q '^name: tdd$' "$plug/skills/tdd/SKILL.md"
  [[ -f "$plug/skills/bro/SKILL.md" ]]
  grep -Fxq 'Local bro override.' "$plug/skills/bro/SKILL.md"
  cmp "$work/bro.before" "$HOME/.claude/commands/bro.md"
  [[ -f "$plug/skills/typesafe/SKILL.md" ]]
  [[ -f "$plug/skills/prove-it/SKILL.md" ]]

  # Colliding commands (code-review, design) did not overwrite the full skills.
  cmp -s "$repo/claude/skills/design/SKILL.md" "$cfg/skills/design/SKILL.md"
  cmp -s "$repo/claude/skills/code-review/SKILL.md" "$cfg/skills/code-review/SKILL.md"

  # Large command (plan-review > 24KB) keeps full instructions without silent truncation.
  [[ -f "$plug/skills/plan-review/SKILL.md" ]]
  pr_size="$(wc -c < "$plug/skills/plan-review/SKILL.md" | tr -d ' ')"
  [[ "$pr_size" -le 24000 ]]
  [[ -f "$plug/skills/plan-review/references/instructions.md" ]]
  grep -Fq 'The default posture is skepticism.' "$plug/skills/plan-review/references/instructions.md"

  # MCP servers imported cleanly with private permissions.
  mcp="$cfg/mcp_config.json"
  [[ -f "$mcp" ]]
  perms="$(ls -l "$mcp")"
  [[ "${perms:0:10}" == '-rw-------' ]]
  jq -e --arg secret "$fake_secret" '
    .mcpServers.grafana.command == "docker" and
    .mcpServers.grafana.args == ["run", "--rm", "-i", "-e", "GRAFANA_URL", "-e", "GRAFANA_SERVICE_ACCOUNT_TOKEN", "mcp/grafana:latest", "-t", "stdio"] and
    .mcpServers.grafana.env.GRAFANA_URL == "https://grafana.example.test" and
    .mcpServers.grafana.env.GRAFANA_SERVICE_ACCOUNT_TOKEN == $secret and
    (.mcpServers.grafana | has("type") | not) and
    .mcpServers.linear.serverUrl == "https://mcp.linear.app/mcp" and
    (.mcpServers.linear | has("type") | not) and
    (.mcpServers | has("legacy_sse") | not)
  ' "$mcp" >/dev/null
done

# Unrelated server in prov-bbb preserved.
jq -e '.mcpServers["existing-srv"].serverUrl == "https://keep.example/mcp"' \
  "$HOME/.t3/userdata/providers/antigravity/prov-bbb/config/mcp_config.json" >/dev/null

# Unrelated plugin and loose skill untouched.
[[ -f "$HOME/.gemini/config/plugins/other-plugin/plugin.json" ]]
[[ -f "$HOME/.gemini/config/skills/loose-skill/SKILL.md" ]]

# Native Antigravity CLI validation (plugin validate, plugin list, mcp list).
if [[ -n "$ag_cli" ]]; then
  unset GEMINI_HOME ANTIGRAVITY_HOME T3_HOME CLAUDE_CONFIG_JSON
  "$ag_cli" plugin validate "$HOME/.gemini/config/plugins/local-config" > "$work/validate.out" 2>&1
  "$ag_cli" plugin list --json > "$work/plugins.json"
  jq -e 'any(.[]; .name == "local-config" and .enabled == true and (.skills | index("design") == null) and (.skills | index("tdd") != null) and (.skills | index("plan-review") != null) and (.skills | index("typesafe") != null))' "$work/plugins.json" >/dev/null
  "$ag_cli" mcp list > "$work/mcp.out"
  grep -q 'grafana' "$work/mcp.out"
  grep -q 'linear' "$work/mcp.out"
  printf 'PASS: native CLI plugin validate/list and MCP list (%s).\n' "$ag_cli"
else
  printf '%s\n' 'SKIP: native Antigravity CLI unavailable.'
fi

# --- Scenario 2: Idempotence + stale skill removal ---
cp "$HOME/.gemini/config/mcp_config.json" "$work/mcp.once"
rm -rf "$HOME/.claude/skills/custom-local"
bash "$repo/init.sh" --antigravity > "$work/run2.out" 2> "$work/run2.err"
cmp -s "$work/mcp.once" "$HOME/.gemini/config/mcp_config.json"
[[ ! -e "$HOME/.gemini/config/plugins/local-config/skills/custom-local" ]]
[[ -z "$(find "$HOME/.gemini/config" -maxdepth 1 -name 'mcp_config.json.before-*' -print)" ]]

# --- Scenario 3: Conflict refusal leaves mcp_config.json untouched ---
jq '.mcpServers.linear.serverUrl = "https://different.example/mcp"' \
  "$HOME/.gemini/config/mcp_config.json" > "$work/conflict.json"
mv "$work/conflict.json" "$HOME/.gemini/config/mcp_config.json"
cp "$HOME/.gemini/config/mcp_config.json" "$work/conflict.before"
if bash "$repo/init.sh" --antigravity > "$work/conflict.out" 2> "$work/conflict.err"; then
  echo 'FAIL: expected conflict refusal' >&2
  exit 1
fi
cmp -s "$work/conflict.before" "$HOME/.gemini/config/mcp_config.json"

# --- Scenario 4: Symlink refusal on mcp_config.json ---
rm -f "$HOME/.gemini/config/mcp_config.json"
ln -s "$work/mcp.once" "$HOME/.gemini/config/mcp_config.json"
if bash "$repo/init.sh" --antigravity > "$work/symlink.out" 2> "$work/symlink.err"; then
  echo 'FAIL: expected symlink refusal' >&2
  exit 1
fi
[[ -L "$HOME/.gemini/config/mcp_config.json" ]]

# --- Scenario 5: Standalone machine without ~/.t3 does not create ~/.t3 ---
export HOME="$work/home-no-t3"
mkdir -p "$HOME"
bash "$repo/init.sh" --antigravity > "$work/not3.out" 2> "$work/not3.err"
[[ -f "$HOME/.gemini/config/plugins/local-config/plugin.json" ]]
[[ ! -e "$HOME/.t3" ]]

printf '%s\n' 'PASS: Antigravity/Neon setup deploys plugin (skills, commands, rules) and private MCPs to standalone and T3 targets, stays idempotent, and refuses conflicts/symlinks.'
