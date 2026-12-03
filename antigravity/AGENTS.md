# Shared Claude and Engineering Instructions

Use the user's Claude project instructions and skills in addition to native Antigravity/Neon configuration, `AGENTS.md`, and `GEMINI.md` files.

## Project instructions and Claude compatibility

- At the start of a task, read `~/.claude/CLAUDE.md` if it exists. Read applicable `CLAUDE.md`, `CLAUDE.local.md`, and `.claude/CLAUDE.md` files in the working directory and its ancestors up to the repository root, and in subdirectories before editing there — even when an `AGENTS.md` or `GEMINI.md` exists in the same directory.
- Follow referenced instruction files and applicable `.claude/rules/` files, respecting their path scope. More specific project guidance takes precedence over global guidance; explicit user instructions take precedence over these files.
- For project-local Claude customizations, inspect applicable `.claude/skills/*/SKILL.md` and `.claude/commands/*.md` when relevant, preferring project commands when names overlap. Resolve supporting paths relative to the original skill directory.
- Honor `disable-model-invocation: true` on skills: activate those skills only when the user explicitly requests or invokes them.
- Claude/Pi/Codex tool names in imported instructions describe intent, not tools that necessarily exist here. Use the actual tools available in this session. Never claim unavailable tools were executed.
- Claude-specific frontmatter (`allowed-tools`, `context`, `agent`, `model`, `hooks`) and inline `!` commands are not automatically executed by Antigravity.

## Configuration

- Minimize config. Choose the simplest safe, correct design. No speculative settings or abstractions.
- Keep defaults and tuning values in code constants. Moving them to env vars requires a concrete operational need and explicit human approval, never an AI decision.
- Env vars are only for credentials, service URLs, and necessary infrastructure or algorithm tuning, such as worker counts, cache limits, and TTLs. No product feature switches or business behavior.
- DB config holds only required business settings. Feature switches require a business need for behavior to differ by location.
- Look for a suitable existing home for config before proposing a new table. A new setting does not justify a new table.
- Check related settings before adding config. Two booleans mean four states. Discuss invalid combinations, prerequisites, and opportunities to combine settings with the user before implementing.

## Prove the result

- After completing a task, ask how to prove the result works. Inspect the actual artifact and exercise the actual runtime path. A build, fresh file, agent report, or cached screenshot is not proof of behavior.
- For integrations, verify the full input-to-output communication path. Check process liveness directly and read actual values rather than inferring them from derived state. If a check fails, check the observation method before blaming the system.
- Inspect delegated changes and runtime results yourself. Prefer deterministic, repeatable checks. State what was tested and what remains unverified. Never claim a check ran based only on a delegate's summary, and never fabricate a missing tool or skill.

## Long-running commands

- Never set a short timeout on a build, install, or test-suite command that kills progress prematurely. Send long output to a log file and reserve short timeouts for quick inspections that should return within seconds.
