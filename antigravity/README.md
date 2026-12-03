# Antigravity / Neon setup

`./init.sh --antigravity` deploys bundled skills, extra Claude skills, converted
slash commands, shared rules and private MCP definitions without running Pi or
Neovim setup. Default `./init.sh` runs Pi, Antigravity, then Neovim.

## Targets

Deployment uses `$HOME/.gemini/config` and every real existing provider directory
under `$HOME/.t3/userdata/providers/antigravity/*/config`.

Targets derive from `$HOME`, not inherited `GEMINI_HOME`, `ANTIGRAVITY_HOME` or
`T3_HOME`. T3 uses isolated provider homes; a session's environment must not redirect
an isolated setup outside its selected HOME.

## What is deployed

- Bundled `claude/skills/` directories go directly into `config/skills/` as real
  copies, preserving executable modes. Unchanged copies are skipped. Updates
  remove stale files inside bundled skill directories, preserving unrelated loose
  skills. The repository remains authoritative even if `~/.claude/skills` contains
  an older seeded copy.
- The managed `config/plugins/local-config/` plugin contains extra local Claude
  skills, non-colliding converted commands and rules from `antigravity/AGENTS.md`.
  Commands use bundled defaults overlaid by local `~/.claude/commands` files;
  Antigravity setup reads but does not seed or modify `~/.claude`.
  Bundled skills are not duplicated in the plugin. Full skills win over same-name
  command aliases. Commands over the skill body limit keep their full text in
  `references/instructions.md`. Rebuilding the plugin removes stale managed entries
  without touching other plugins.
- `config/mcp_config.json` imports supported stdio and Streamable HTTP definitions
  from `$HOME/.claude.json`, with mode `0600`. Inline Docker `-e KEY=VAL` arguments
  move into `env`. Unrelated servers are preserved; conflicting definitions refuse
  overwrite. Legacy SSE servers are skipped with a warning. Modified non-empty
  configs receive private backups.

Real copies avoid the runtime's realpath-based access restrictions on symlinked
skill resources. Target validation rejects unsafe symlink/non-directory
collisions before deployment. Credentials are never printed or committed.

## Verification

```bash
bash antigravity/test-setup.sh
```

Tests use temporary HOME directories and fake credentials. They cover bundled
updates, executable modes, local extras and commands, private MCP import,
idempotence, unsafe-target refusal and init dispatch. Native plugin validation,
listing and MCP listing run when an Antigravity CLI is available. Start a fresh
Antigravity session to discover updated resources.
