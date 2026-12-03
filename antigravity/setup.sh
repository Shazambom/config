#!/usr/bin/env bash
# Invoked through init.sh --antigravity or default init.sh.
# Deploys bundled claude/skills/ as real directory copies (not symlinks, because
# antigravity-acp enforces realpath-based allowed_dirs containment for view_file)
# into ~/.gemini/config/skills and any T3 Code Antigravity provider homes under
# ~/.t3/userdata/providers/antigravity/*. Local extra skills, noncolliding commands
# (local files override bundled defaults), and rules use plugins/local-config.
# Import private MCP definitions without logging credentials or seeding ~/.claude.
set -euo pipefail
umask 077
command -v jq >/dev/null || { echo 'jq is required for Antigravity setup.' >&2; exit 1; }

repo="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
skills_source="$repo/claude/skills"

if [[ ! -d "$skills_source" ]]; then
  printf 'Bundled skills directory not found: %s\n' "$skills_source" >&2
  exit 1
fi

skill_sources=()
for source in "$skills_source"/*; do
  [[ -d "$source" && -f "$source/SKILL.md" ]] || continue
  skill_sources+=("$source")
done

if (( ${#skill_sources[@]} == 0 )); then
  printf 'No bundled skills found under %s\n' "$skills_source" >&2
  exit 1
fi

if [[ -n "$(find "$skills_source" -type l -print -quit)" ]]; then
  printf 'Refusing to deploy symlinks inside %s; Antigravity requires real files inside config/skills.\n' "$skills_source" >&2
  exit 1
fi

current_stage=''
cleanup() {
  if [[ -n "$current_stage" && -d "$current_stage" ]]; then
    rm -rf -- "$current_stage"
  fi
  if [[ -n "${stage:-}" && -d "$stage" ]]; then
    rm -rf -- "$stage"
  fi
}
trap cleanup EXIT

assert_safe_dir() {
  local path="$1"
  if [[ -L "$path" || ( -e "$path" && ! -d "$path" ) ]]; then
    printf 'Refusing to deploy into symlink or non-directory: %s\n' "$path" >&2
    exit 1
  fi
}

validate_target() {
  local target="$1"
  local config_dir="$target/config"
  local skills_dir="$config_dir/skills"
  local source name

  assert_safe_dir "$target"
  assert_safe_dir "$config_dir"
  assert_safe_dir "$skills_dir"
  assert_safe_dir "$config_dir/plugins"
  assert_safe_dir "$config_dir/plugins/local-config"
  if [[ -L "$config_dir/mcp_config.json" || ( -e "$config_dir/mcp_config.json" && ! -f "$config_dir/mcp_config.json" ) ]]; then
    printf 'Refusing unsafe MCP config: %s\n' "$config_dir/mcp_config.json" >&2
    exit 1
  fi

  for source in "${skill_sources[@]}"; do
    name="${source##*/}"
    assert_safe_dir "$skills_dir/$name"
  done
}

deploy_target() {
  local target="$1"
  local config_dir="$target/config"
  local skills_dir="$config_dir/skills"
  local source name dest updated=0

  mkdir -p "$skills_dir"

  for source in "${skill_sources[@]}"; do
    name="${source##*/}"
    dest="$skills_dir/$name"
    if [[ -d "$dest" ]] && diff -qr "$source" "$dest" >/dev/null 2>&1; then
      continue
    fi
    if [[ -z "$current_stage" ]]; then
      current_stage="$(mktemp -d "$config_dir/.skills-deploy.XXXXXX")"
    fi
    mkdir -p "$current_stage/$name"
    cp -pR "$source/." "$current_stage/$name/"
    if [[ -d "$dest" ]]; then
      mv "$dest" "$current_stage/prev-$name"
      if ! mv "$current_stage/$name" "$dest"; then
        mv "$current_stage/prev-$name" "$dest" || true
        exit 1
      fi
    else
      mv "$current_stage/$name" "$dest"
    fi
    updated=$((updated + 1))
  done

  if [[ -n "$current_stage" ]]; then
    rm -rf -- "$current_stage"
    current_stage=''
  fi

  if (( updated == 0 )); then
    printf 'Antigravity skills up to date (%d) in %s\n' "${#skill_sources[@]}" "$skills_dir" >&2
  else
    printf 'Deployed %d/%d Antigravity skills to %s\n' "$updated" "${#skill_sources[@]}" "$skills_dir" >&2
  fi
}

targets=("$HOME/.gemini")
t3_providers="$HOME/.t3/userdata/providers/antigravity"
if [[ ! -L "$HOME/.t3" && ! -L "$HOME/.t3/userdata" && ! -L "$HOME/.t3/userdata/providers" && -d "$t3_providers" && ! -L "$t3_providers" ]]; then
  for entry in "$t3_providers"/*; do
    [[ -d "$entry" && ! -L "$entry" ]] || continue
    targets+=("$entry")
  done
fi

plugin_name='local-config'
max_skill_bytes=23500

# Validate every destination before writing any target or preparing private data.
for target in "${targets[@]}"; do
  validate_target "$target"
done
stage="$(mktemp -d "${TMPDIR:-/tmp}/antigravity-setup.XXXXXX")"

plugin_stage="$stage/$plugin_name"
mkdir -p "$plugin_stage/skills" "$plugin_stage/rules"

jq -n --arg name "$plugin_name" '{
  name: $name,
  displayName: "Local Config",
  version: "1.0.0",
  description: "Shared skills, slash commands, and rules deployed from the config repository."
}' > "$plugin_stage/plugin.json"

cp "$repo/antigravity/AGENTS.md" "$plugin_stage/rules/AGENTS.md"

# Normalize a SKILL.md so Antigravity's loader never drops it for missing
# frontmatter, name, or description. Existing valid frontmatter is kept intact.
normalize_skill_md() {
  local file="$1" skill_name="$2"
  local has_fm=0 has_name=0 has_desc=0 desc_fallback
  if [[ "$(head -n 1 "$file")" == '---' ]]; then
    has_fm=1
    awk 'NR==1{next} $0=="---"{exit} /^name:[[:space:]]*[^[:space:]]/{found=1; exit} END{exit !found}' "$file" && has_name=1 || true
    awk 'NR==1{next} $0=="---"{exit} /^description:[[:space:]]*[^[:space:]]/{found=1; exit} END{exit !found}' "$file" && has_desc=1 || true
  fi
  if [[ "$has_fm" == 1 && "$has_name" == 1 && "$has_desc" == 1 ]]; then
    return 0
  fi

  desc_fallback="$(awk '
    NR==1 && $0=="---" { in_fm=1; next }
    in_fm && $0=="---" { in_fm=0; next }
    in_fm { next }
    /^[[:space:]]*$/ { next }
    /^[[:space:]]*#/ { next }
    { gsub(/^[[:space:]]+|[[:space:]]+$/, ""); print; exit }
  ' "$file")"
  [[ -n "$desc_fallback" ]] || desc_fallback="Run the $skill_name skill."
  desc_fallback="$(jq -rn --arg d "$desc_fallback" '$d | @json')"

  if [[ "$has_fm" == 0 ]]; then
    {
      printf -- '---\n'
      printf 'name: %s\n' "$skill_name"
      printf 'description: %s\n' "$desc_fallback"
      printf -- '---\n\n'
      cat "$file"
    } > "$file.tmp"
    mv "$file.tmp" "$file"
  else
    awk -v sname="$skill_name" -v has_name="$has_name" -v has_desc="$has_desc" -v desc="$desc_fallback" '
      NR==1 {
        print
        if (has_name == 0) print "name: " sname
        if (has_desc == 0) print "description: " desc
        next
      }
      { print }
    ' "$file" > "$file.tmp"
    mv "$file.tmp" "$file"
  fi
}

# 1. Copy all real skills from $HOME/.claude/skills (skip non-skill dirs like synced/).
claude_home="$HOME/.claude"
if [[ -d "$claude_home/skills" ]]; then
  shopt -s nullglob
  for src in "$claude_home/skills"/*; do
    [[ -d "$src" && -f "$src/SKILL.md" ]] || continue
    name="$(basename -- "$src")"
    # Bundled loose skills are authoritative; never duplicate stale Claude copies.
    [[ ! -f "$skills_source/$name/SKILL.md" ]] || continue
    dst="$plugin_stage/skills/$name"
    mkdir -p "$dst"
    cp -pRL "$src/." "$dst/"
    normalize_skill_md "$dst/SKILL.md" "$name"
  done
  shopt -u nullglob
fi

# 2. Convert non-colliding Claude slash commands ($HOME/.claude/commands/**/*.md)
#    into Antigravity skills so they work as /<command> slash commands.
# Overlay local command files on bundled defaults without seeding or migrating ~/.claude.
commands_source="$stage/commands"
mkdir -p "$commands_source"
if [[ -d "$repo/claude/commands" ]]; then
  cp -pRL "$repo/claude/commands/." "$commands_source/"
fi
if [[ -d "$claude_home/commands" ]]; then
  cp -pRL "$claude_home/commands/." "$commands_source/"
fi
: > "$stage/command_names"
if [[ -d "$commands_source" ]]; then
  while IFS= read -r -d '' cmd_file; do
    name="$(basename -- "$cmd_file" .md)"
    if grep -Fxq -- "$name" "$stage/command_names"; then
      printf 'Duplicate Claude command /%s; rename one to avoid shadowing.\n' "$name" >&2
      exit 1
    fi
    printf '%s\n' "$name" >> "$stage/command_names"

    # Never shadow a full skill with a same-name alias command (e.g. design, code-review).
    [[ ! -d "$plugin_stage/skills/$name" && ! -f "$skills_source/$name/SKILL.md" ]] || continue

    dst="$plugin_stage/skills/$name"
    mkdir -p "$dst"

    desc_line="$(awk '
      NR==1 && $0=="---" { in_fm=1; next }
      in_fm && $0=="---" { exit }
      in_fm && /^description:/ { print; exit }
    ' "$cmd_file")"

    awk '
      NR==1 && $0=="---" { in_fm=1; next }
      in_fm && $0=="---" { in_fm=0; next }
      in_fm { next }
      { print }
    ' "$cmd_file" > "$stage/cmd_body"

    if [[ -z "$desc_line" ]]; then
      fallback="$(awk '/^[[:space:]]*$/ { next } /^[[:space:]]*#/ { next } { gsub(/^[[:space:]]+|[[:space:]]+$/, ""); print; exit }' "$stage/cmd_body")"
      [[ -n "$fallback" ]] || fallback="Run the $name command."
      desc_line="description: $(jq -rn --arg d "$fallback" '$d | @json')"
    fi

    args_note=''
    if grep -Eq '\$ARGUMENTS|\$1' "$stage/cmd_body"; then
      args_note='> Note: Apply any `$ARGUMENTS` or `$1` placeholders below to the user'\''s request.'
    fi

    {
      printf -- '---\n'
      printf 'name: %s\n' "$name"
      printf '%s\n' "$desc_line"
      printf -- '---\n\n'
      if [[ -n "$args_note" ]]; then
        printf '%s\n\n' "$args_note"
      fi
      cat "$stage/cmd_body"
    } > "$dst/SKILL.md"

    # Antigravity truncates skill bodies past 24,000 bytes; keep large commands
    # intact in references/instructions.md so nothing is silently dropped.
    skill_bytes="$(wc -c < "$dst/SKILL.md" | tr -d ' ')"
    if [[ "$skill_bytes" -gt "$max_skill_bytes" ]]; then
      mkdir -p "$dst/references"
      {
        if [[ -n "$args_note" ]]; then
          printf '%s\n\n' "$args_note"
        fi
        cat "$stage/cmd_body"
      } > "$dst/references/instructions.md"
      {
        printf -- '---\n'
        printf 'name: %s\n' "$name"
        printf '%s\n' "$desc_line"
        printf -- '---\n\n'
        printf '# %s\n\n' "$name"
        printf 'Read [references/instructions.md](./references/instructions.md) completely and follow all of its instructions for the user'\''s request.\n'
      } > "$dst/SKILL.md"
    fi
  done < <(find "$commands_source" -type f -name '*.md' -print0)
fi

# 3. Convert supported private MCP servers from ~/.claude.json without printing secrets.
# HOME-only sources and targets: inherited provider variables must not escape isolation.
claude_json="$HOME/.claude.json"
has_mcp_source=0
if [[ -f "$claude_json" ]] && jq -e '(.mcpServers // {}) | type == "object" and length > 0' "$claude_json" >/dev/null 2>&1; then
  # Warn on legacy SSE servers (Antigravity requires Streamable HTTP or stdio).
  jq -r '
    .mcpServers | to_entries[] |
    select((.value.type // "") == "sse" or ((.value.url // "") | test("/sse/?$"))) |
    .key
  ' "$claude_json" | while IFS= read -r sse_name; do
    [[ -n "$sse_name" ]] || continue
    printf 'Skipping legacy SSE MCP server %s (unsupported by Antigravity; use Streamable HTTP or mcp-remote).\n' "$sse_name" >&2
  done

  jq '
    (.mcpServers // {}) | to_entries | map(
      .key as $k | .value as $s |
      if (($s.type // "") == "sse") or (($s.url // "") | test("/sse/?$")) then
        empty
      elif ($s.command | type == "string" and length > 0) and ($s.url == null) then
        (
          if $s.command == "docker" and (($s.args // []) | type == "array") and (all(($s.args // [])[]; type == "string")) then
            reduce range(0; ($s.args // []) | length) as $i
              ({args: [], env: ($s.env // {})};
                $s.args[$i] as $arg |
                if $i > 0 and ($s.args[$i - 1] == "-e" or $s.args[$i - 1] == "--env") and
                   ($arg | test("^[A-Za-z_][A-Za-z0-9_]*=")) then
                  ($arg | index("=")) as $eq |
                  .args += [$arg[:$eq]] | .env[$arg[:$eq]] = $arg[$eq + 1:]
                else
                  .args += [$arg]
                end)
          else
            {args: ($s.args // []), env: ($s.env // {})}
          end
        ) as $parsed |
        {
          key: $k,
          value: (
            {command: $s.command}
            + (if ($parsed.args | length) > 0 then {args: $parsed.args} else {} end)
            + (if ($parsed.env | length) > 0 then {env: $parsed.env} else {} end)
            + (if ($s.cwd | type == "string" and length > 0) then {cwd: $s.cwd} else {} end)
          )
        }
      elif ($s.url | type == "string" and length > 0) then
        {
          key: $k,
          value: (
            {serverUrl: $s.url}
            + (if ($s.headers | type == "object" and length > 0) then {headers: $s.headers} else {} end)
          )
        }
      else
        empty
      end
    ) | from_entries
  ' "$claude_json" > "$stage/claude_mcp.json"
  chmod 600 "$stage/claude_mcp.json"
  if jq -e 'length > 0' "$stage/claude_mcp.json" >/dev/null; then
    has_mcp_source=1
  fi
fi

deploy_plugin() {
  local cfg_root="$1"
  local plugins_dir="$cfg_root/plugins"
  local target="$plugins_dir/$plugin_name"
  if [[ -L "$plugins_dir" || ( -e "$plugins_dir" && ! -d "$plugins_dir" ) ]]; then
    printf 'Refusing to deploy into non-directory plugins path: %s\n' "$plugins_dir" >&2
    exit 1
  fi
  if [[ -L "$target" || ( -e "$target" && ! -d "$target" ) ]]; then
    printf 'Refusing to replace symlink or non-directory plugin target: %s\n' "$target" >&2
    exit 1
  fi
  if [[ -d "$target" ]] && diff -qr "$plugin_stage" "$target" >/dev/null 2>&1; then
    return 0
  fi
  mkdir -p "$plugins_dir"
  local tmp_plug old_plug
  tmp_plug="$(mktemp -d "$plugins_dir/.$plugin_name.new.XXXXXX")"
  cp -pR "$plugin_stage/." "$tmp_plug/"
  chmod 755 "$tmp_plug"
  if [[ -d "$target" ]]; then
    old_plug="$plugins_dir/.$plugin_name.old.$$"
    rm -rf -- "$old_plug"
    mv "$target" "$old_plug"
    mv "$tmp_plug" "$target"
    rm -rf -- "$old_plug"
  else
    mv "$tmp_plug" "$target"
  fi
}

deploy_mcp() {
  local cfg_root="$1"
  [[ "$has_mcp_source" == 1 ]] || return 0
  local target="$cfg_root/mcp_config.json"
  if [[ -L "$target" || ( -e "$target" && ! -f "$target" ) ]]; then
    printf 'Refusing to replace symlink or non-file MCP config: %s\n' "$target" >&2
    exit 1
  fi
  mkdir -p "$cfg_root"

  local base_json="$stage/base_mcp.json"
  local had_nonempty=0
  if [[ -f "$target" ]] && grep -q '[^[:space:]]' "$target"; then
    had_nonempty=1
    jq -e 'type == "object" and ((.mcpServers // {}) | type == "object")' "$target" >/dev/null 2>&1 || {
      printf 'Cannot import MCP config: %s is not a valid JSON object.\n' "$target" >&2
      exit 1
    }
    cp "$target" "$base_json"
  else
    printf '{}\n' > "$base_json"
  fi
  chmod 600 "$base_json"

  # Check each imported server for conflicts against existing entries.
  local changed=0
  local names_file="$stage/mcp_names"
  jq -r 'keys[]' "$stage/claude_mcp.json" > "$names_file"
  cp "$base_json" "$stage/merged_mcp.json"
  chmod 600 "$stage/merged_mcp.json"

  while IFS= read -r name; do
    [[ -n "$name" ]] || continue
    if jq -e --arg name "$name" '(.mcpServers // {}) | has($name)' "$stage/merged_mcp.json" >/dev/null; then
      if jq -e --arg name "$name" --slurpfile incoming "$stage/claude_mcp.json" '
        def norm:
          (if has("url") and (has("serverUrl") | not) then . + {serverUrl: .url} | del(.url) else . end)
          | (if .disabled == false then del(.disabled) else . end)
          | (if .args == [] then del(.args) else . end)
          | (if .env == {} then del(.env) else . end)
          | (if .headers == {} then del(.headers) else . end);
        (.mcpServers[$name] | norm) == ($incoming[0][$name] | norm)
      ' "$stage/merged_mcp.json" >/dev/null; then
        continue
      fi
      printf 'Antigravity MCP server %s in %s differs from Claude config; refusing to overwrite.\n' "$name" "$target" >&2
      exit 1
    fi
    jq --arg name "$name" --slurpfile incoming "$stage/claude_mcp.json" '
      .mcpServers = ((.mcpServers // {}) + {($name): $incoming[0][$name]})
    ' "$stage/merged_mcp.json" > "$stage/merged_mcp.next"
    mv "$stage/merged_mcp.next" "$stage/merged_mcp.json"
    chmod 600 "$stage/merged_mcp.json"
    changed=1
  done < "$names_file"

  [[ "$changed" == 1 ]] || return 0

  if [[ "$had_nonempty" == 1 ]]; then
    local backup
    backup="$(mktemp "$cfg_root/mcp_config.json.before-claude-mcp.XXXXXX")"
    cp "$target" "$backup"
    chmod 600 "$backup"
  fi
  local tmp_out
  tmp_out="$(mktemp "$cfg_root/.mcp_config.json.XXXXXX")"
  cp "$stage/merged_mcp.json" "$tmp_out"
  chmod 600 "$tmp_out"
  mv "$tmp_out" "$target"
}

for target in "${targets[@]}"; do
  deploy_target "$target"
  deploy_plugin "$target/config"
  deploy_mcp "$target/config"
done
printf '%s\n' 'Antigravity/Neon setup complete.' >&2
