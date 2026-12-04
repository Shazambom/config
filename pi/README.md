# Portable Pi

`./init.sh --pi-no-terminal` deploys Pi without running tmux or iTerm2 setup.
Use it when terminal preferences and helpers must remain untouched.

For an explicit checked Pi deployment, run
`./init.sh --pi-delivery /path/to/new-receipt.json` with an existing parent
directory and a new receipt filename. It skips terminal setup and checks the
exact RPC package selected by setup. Failed or unknown checks make this operation
fail even if setup exited zero; ordinary startup keeps its warning policy.
The receipt separates setup exit and static RPC asset verification from entry-point
and behavior checks, which remain `not_run`. It is not a feature-readiness claim.
Existing receipts are never overwritten. An interrupted receipt means completion
was not observed, not that work stopped or is safe to repeat. See
[delivery lessons](../docs/lessons/pi-delivery.md) and `bash pi/test-delivery.sh`.

Interactive launches route through `terminalMux` in `pi/agent/settings.json` (`"tmux"`, `"rex"`, or `"auto"`):
- `"tmux"` uses tmux (iTerm2 `-CC` integration in iTerm2, standard tmux elsewhere) and makes zero Rex calls.
- `"auto"` uses native Rex directly when launched inside a verified owned Rex block (outside tmux) and skips tmux/iTerm2 setup; otherwise falls back to tmux.
- `"rex"` runs directly inside a verified owned Rex block, skips tmux install and tmux/iTerm2 setup, and fails closed with a hint outside Rex.
An agent directory whose `settings.json` has no `terminalMux` key (a role-local `.pi/agent`) inherits the value from the managed default `${CONFIG_PI_HOME:-~/.pi}/agent/settings.json`; an explicit key is final.
Rex suites run against a private Rex server: `bash pi/test-rex-subagents.sh`, `bash pi/test-rex-lifecycle.sh` and `bash pi/test-rex-e2e.sh`. See [Rex lessons](../docs/lessons/pi-rex-mux.md).
Existing sessions outside a supported multiplexer must exit and resume through `pi` to use this routing.
Headless (`-p`/`--print`), `--mode rpc`, `--t3`, and non-TTY launches bypass terminal multiplexers unchanged.
The reported resize lag remains unresolved.

Pi defaults to native `fullscreen` rendering, which upstream labels experimental.
It keeps the prompt fixed and scrolls the
transcript inside Pi, avoiding regular-mode history clears when earlier tool
output changes. Use Home/End or Page Up/Page Down for transcript navigation.
In Vim normal mode, standalone `G` jumps to the conversation's bottom; insert-mode
text, overlays, and pending Vim commands keep their own input handling.
Ctrl+Home/End still move inside the prompt. Native iTerm2 scrollback is not the
conversation viewport in this mode. In iTerm2-integrated tmux panes, dragging uses
native terminal selection. Cmd+C copies highlighted visible text, including text
in overlays; Cmd+V uses native paste. Copy does not fall back to Ctrl+C, and dragging
does not auto-copy. Ctrl+C retains its normal clear/exit behavior. The native Ctrl+X
copy action remains available.

In Rex, Pi captures the mouse, so a highlight is Pi's own and Rex has nothing to
copy. `rex/rex.lua` binds Cmd+C to write Pi's copy key (Kitty `CSI 99;9u`) into
the block while Pi reports itself there, and to Rex's native copy everywhere else. `rex/setup.sh` deploys it to
`~/.config/portable-pi/rex.lua` and loads it from the user's own Rex `init.lua`,
which keeps any bindings already there. `bash rex/test.sh` checks deployment, the
decision and the bytes Pi receives against a private Rex server.

`./init.sh --pi` configures iTerm2's saved `tmux` profile and updates existing
integrated panes, removing the old Command C/V forwarding mappings. Click/drag
reporting is disabled while mouse-wheel reporting remains enabled. This affects
**all applications in integrated tmux panes**, not just Pi: use keyboard controls
rather than application mouse clicks. Native multiline selection includes visible
indentation/gutters. Normal non-tmux profiles are not modified. Setup requires a
running, API-enabled iTerm2 with its built-in `tmux` profile; if that profile has not
yet been created, open a native tmux session and rerun setup. External preference
folders are left untouched.

Cmd+Z still uses a session-local undo alias in launcher-created Pi root panes.
`pi/agent/extensions/selection-copy.ts` remains a Pi-owned-selection fallback for
terminals delivering Super+C; native iTerm2 copy/paste does not depend on it. Hold Shift+Command for iTerm2's native link handling. Inline iTerm2 images display
as text placeholders. `/settings` → TUI mode changes the current runtime without
restarting; `pi --tui-mode regular` overrides the default for one launch.

`bash pi/test-render-stability.sh [Pi package directory]` checks long history,
concurrent tool updates, streaming, draft preservation, scrolling and pane resize
in a private terminal server with no model calls. It retains its printed proof
directory. Passing `regular` as a second argument is a negative control: the test
must fail when normal tool updates emit scrollback-clear sequences. This test
checks terminal contents, not GPU compositing or native iTerm2 pane focus.

`pi/render-width.sh` checks exact version and asset hashes. Historical bundles
receive a styled-ASCII optimization after autocomplete patching. Pi 1.8 already
supplies that fast path, so setup verifies its bundled and native TUI assets
without rewriting width code. Unicode retains upstream behavior. Unknown assets
are left untouched. These checks do not establish the cause of every resize stall.
Restart Pi after deployment; `/reload` cannot replace the native bundle.

`bash pi/test-render-width.sh [coding-agent-package]` checks native-bundle width
results, avoidance of unnecessary segmentation, deployment guards, and coexistence
with autocomplete patches. `bash pi/test-init-target.sh` checks deployment scope.
`bash pi/test-selection-copy.sh` exercises the installed CLI's mouse selection,
Command copy/paste/undo sequences, Vim editor, draft preservation, and overlay handling.
Its preload blocks OS clipboard access and supplies a fixture clipboard backend.
`baseline` removes the paste/undo Command aliases in the private test configuration
and must fail. This checks Pi's actions; the live iTerm2 fixture checks launcher routing.

Run `/path/to/config/init.sh --pi` to deploy this repo's defaults to the
standard `~/.pi/agent` directory and install global Pi if it is missing.
The underlying Pi package can update independently. Setup installs an executable
wrapper at the existing `pi` command path, so plain `pi` runs this repo's `pi.sh`
from any shell. No aliases, functions, or shell startup changes are needed.
Rerun setup after changing repository defaults. Restart Pi or use `/reload`
to pick up deployed extensions.

Without npm, setup bootstraps Node and installs Pi under `~/.local`; add
`~/.local/bin` to your PATH as reported by setup. You can also use the launcher:

```bash
/path/to/config/pi.sh
```

This runs `init.sh --pi` for terminal launches and `init.sh --pi-no-terminal`
for explicit headless modes, installs the lockfile-pinned Pi locally if needed,
deploys the repository defaults, and starts your existing Pi **in your current
directory**. The lockfile-pinned local Pi remains a fallback and test runtime;
it does not constrain your global Pi version.
No preinstalled Node.js, npm, jq, Pi, Neovim, Go, or Claude executable is needed.
The Bash bootstrap downloads private, pinned Node.js 22.23.2 (including npm)
and jq 1.8.1, verifies their repository-pinned SHA-256 checksums, then installs
Pi and all npm dependencies.
Later launches reuse the installed runtime and dependencies. Interactive launches
open a new tmux session when outside tmux. That path uses native integration (`tmux -CC`) in iTerm2 and the standard
tmux UI elsewhere. Inside tmux, the launcher uses the current pane. Print/RPC
modes do not open tmux.

Supported runtime: macOS and modern glibc Linux, arm64/x64, not Alpine/musl or
native Windows. Downloads need Bash, Git, tar/gzip, curl or wget, and shasum or
sha256sum. Setup installs tmux through Homebrew on macOS or apt/dnf/pacman on
Linux if missing. Homebrew must already be available on macOS. Linux package
installation uses sudo when not root. Chromium's Linux dependencies require a
Playwright-supported Debian/Ubuntu distribution and apt. Setup downloads the
Chromium revision selected by the pinned Playwright version. It does not edit
shell profiles.

On first launch, run `/login` and choose OpenAI Codex (or supply provider API
keys and select another model). Existing standard Pi credentials and sessions
are preserved and reused. Defaults match the current setup: OpenAI Codex,
`gpt-6-astra`, medium thinking, dark theme. Model availability depends on your
provider/account; override with `--provider` / `--model` if needed.

```bash
/path/to/config/pi.sh -c                   # Continue last session
/path/to/config/pi.sh --model MODEL        # Override model for this run
./init.sh --pi                             # Install/deploy without launching
./init.sh                                  # Set up everything: Pi, then Neovim
```

## Appearance

The default is `jetbrains-dark`, with charcoal panels and blue selections.
Diff additions use pale-green text and markers (`#AFF5B4`) on dark green (`#033A16`).
Deletions use `#FFDCD7` text on `#67060C`,
the deletion pair in [highlight.js's GitHub Dark palette](https://github.com/highlightjs/highlight.js/blob/main/src/styles/github-dark.css).
`pi/patches/diff-review-colors.patch` colors added and removed code with their
respective diff foregrounds instead of ordinary syntax colors, and adds explicit
`−` / `+` line markers. Box-drawing and block-element characters in source text
appear as `\uXXXX` escapes so solid glyphs cannot look like obscured string values.
This changes only the review display, not files or comment excerpts; search still
matches source text and maps matches to the escaped display. Reviewed rows use
a green (`#26442E`) overlay.
Search-match styling, comment markers, selection and reviewed-row backgrounds
still take precedence. The patch deploys through setup; restart Pi after changing
it so the diff extension loads the new renderer. For `jetbrains-dark`, this patch
sets green/red backgrounds only inside `/diff`. Scrolling tool panels use neutral
charcoal (`#1E1F22`) for pending, successful, and failed operations. Other themes
retain their own tool-background colors in the diff viewer.
The alternative `vim-darcula` theme uses the palette from `doums/darcula`, selected
by `colorscheme darcula` in `init.vim`: `#2B2B2B` editor background, `#A9B7C6`
text, orange keywords, yellow functions, green strings, and blue numbers.
The palette is bundled here so Pi-only setup does not require Neovim plugins.
Vim's separate `PaperColor_light` statusline is not used for Pi's palette.

In `vim-darcula`, tool panels share the neutral editor background; errors still
have red status text. Diff additions use green markers and deletions use gray,
without distinct line backgrounds. Pi's limited
color tokens do not reproduce Vim's per-line diff backgrounds or full syntax groups.
The terminal's base background is unchanged; use `#2B2B2B` there for a full match.
Both themes are available under `/settings` → Theme.

Select it under `/settings` → Theme after setup, or restart Pi. Edit
`pi/agent/themes/jetbrains-dark.json` and rerun `./init.sh --pi` to tune the default.
The active custom theme hot-reloads when its deployed file changes. Set the
portable default in `pi/agent/settings.json`; setup resets choices saved only
through `/settings`.

Pi uses its standard startup header. Setup removes the known repository-owned
mascot extension by checksum. A customized copy is preserved with a warning;
move that file aside if you want to disable it too.

## Claude commands and skills

`claude/skills/` and `claude/commands/` contain portable snapshots from the
original global Claude config and `~/Scheduler/.claude`. `init.sh --pi` runs
`claude/setup.sh` to install missing entries into `~/.claude` before Pi discovers
them. Existing skill directories and command files, including dangling symlinks,
are left untouched. An existing skill is skipped as a whole, not partially merged.
Setup never reads Scheduler on subsequent runs or imports its settings/credentials.
See [`claude/README.md`](../claude/README.md) for provenance and limitations.

| Claude source | Pi invocation |
|---|---|
| `~/.claude/commands/bro.md` | `/bro` |
| `~/.claude/commands/prove-it.md` | `/prove-it` |
| `~/.claude/commands/blast-radius.md` | `/blast-radius` |
| `~/.claude/skills/how/SKILL.md` | `/skill:how question here` |
| Any other valid `SKILL.md` in that tree | `/skill:<name> arguments` |

Agents resolve named instructions with the read-only `load_workflow` tool. It
uses Pi's native command index, not a directory-name convention. `/tdd` resolves
the existing prompt at `~/.claude/commands/tdd.md`; `/skill:how` resolves the
registered skill. In `load_workflow`, `/name` selects a prompt first, then a
skill; an explicit `kind` selects either one. Bare names must be unambiguous,
or the caller specifies `kind`. This lookup rule does not add native skill
command aliases: use `/skill:name` to inline a skill directly in user input.
The result includes the exact source path and full unchanged contents. Missing
and ambiguous names return errors instead of triggering a folder search.

Restricted subagents have the same lookup tool. A slash command written inside
a subagent task is ordinary task text, not a native command invocation: tell the
child to call `load_workflow` with that name. Manual-only skills remain hidden
from automatic model selection but can be loaded by explicit name. `timeline` is
manual-only: invoke `/skill:timeline` or explicitly ask to use the timeline skill.
Generic debugging requests do not activate it. `artifact` is manual-only the same
way: a request for a page or diagram does not activate it. Lookup does
not execute a workflow or supply tools that its instructions require.

Skills also appear in the model's available-skills list. References, assets,
and scripts resolve relative to the loaded skill directory. Global Claude skills
are available to all Pi models, including Codex Astra. The `claude-skills.ts`
extension also discovers `.claude/skills` from the working directory upwards,
stopping after the nearest `.git` directory or file, or at the filesystem root.
Project discovery requires Pi project trust and respects CLI `--no-skills`.
The subagent deployment patch explicitly loads this resource-only extension in
restricted children without enabling additional tools. Same-name skills follow
Pi's first-found rule with a warning; global configured skills win over these
extension-discovered project skills. Project-only commands are not auto-discovered;
the bundled Scheduler commands become available through the global installation.

Commands are discovered recursively at launch, including symlinked folders;
reported discovery errors abort setup before deployment. Pi uses the filename,
not a Claude folder namespace:
`commands/team/review.md` becomes `/review`. Duplicate filenames fail setup
rather than silently hiding a command. Avoid names reserved by Pi built-ins.
Native templates support `$ARGUMENTS`, `$1`, etc.; arguments only appear where
the template uses placeholders. Skill arguments are appended natively.

Use `/reload` after editing existing sources or adding skills. Restart the
launcher after adding/removing command files to rebuild the file list.
Missing Claude directories are populated from the bundle during setup.

**Importing instructions is not emulating Claude Code.** Claude-specific
frontmatter, shell preprocessing, hooks, permissions, and MCP integrations are
not emulated. `how` can map scout/oracle/reviewer intent to the installed Pi
subagent API; `why` can use public web research and the configured Grafana MCP
proxy. Other private MCP sources remain unavailable unless explicitly configured. Workers can write code; give concurrent writers separate worktrees
or exclusive files. The subagent extension does not isolate worktrees for you.
Multi-model workflows still require those models and their authentication;
same-model children are not substitutes for independent model families.
Review skills before running them: they can direct shell execution.

## Design sessions

Choose the document language before implementation:

```text
/design golang <existing plan or plan reference>
/design python <existing plan or plan reference>
/design rust <existing plan or plan reference>
```

`/skill:design` accepts the same arguments. `go`, `py`, and `rs` are aliases.
Without a selector, new designs use Go and resumed designs keep their language.
Changing language creates a fresh review workspace and preserves the old files and
snapshots. It does not approve implementation or a source-language rewrite.

The skill reads the affected code and drafts `design.go`, `design.py`, or `design.rs`
in a private session subdirectory of a verified Git-ignored project directory. It first looks for a
suitable existing scratch directory. If none exists, it may create `.design/`
and add `/.design/` to the root `.gitignore`. It checks the actual file paths with
`git check-ignore` and verifies they are untracked; directory names are not proof.
The file starts with spacious language-shaped pseudocode in a block comment or
Python module docstring, before declarations and imports. Each call captures named results, multiline calls put one
argument on each line, and blank lines separate calls, mappings, guards, and returns.
Short early-return guards show errors. Dense arrow chains and deeply nested traces
are forbidden; a callee's interactions belong in a separate named flow. Added, changed, and removed contracts follow in clear sections, using
valid native declarations without implementations. Python uses ellipsis-only
signature stubs where its grammar needs them. Compact field/signature deltas make
changes visible without comparing every existing field. No Markdown tables or fences.

Every new field or variable needs a visible origin. Named `DERIVATION` sections
show the actual predicates, transformations, construction, defaults, and consumers;
a helper signature cannot stand in for the key logic. New logic may include loops
or calculations inside the pseudocode comments. Unresolved derivations block approval.
The comment rules apply throughout: no redundant narration, change history, rationale,
or comments inside structs. Pseudocode and navigation labels stay; explanatory comments
must state behavior that the code cannot express.

Unchanged types and dependency stand-ins live separately in `support.go`,
`support.py`, or `support.rs`. They help the language checker resolve the proposal;
syntax coloring alone does not require them. Proposed changes must never be hidden in that file. KISS remains
explicit: use the simplest correct design, without speculative abstractions.

Go uses a design-local `go.mod`; Python can use a local `pyrightconfig.json`;
Rust uses a dependency-free `Cargo.toml` with its own workspace. Every revision
snapshots the whole package under `snapshots/revision-NNN/`, with `.txt` suffixes
so old declarations and configuration are not loaded. The agent checks syntax and types without fetching
dependencies. Those checks do not validate the flow comments, prove behavior, or
establish production compatibility.

The agent gives you `/view <path>/design.go`, `design.py`, or `design.rs` for every
review round. `/view` opens ignored files and collects comments; Enter queues
feedback as a steering message. You can also edit the file in Neovim. The agent re-reads direct edits before
applying feedback and saves each presented revision as an immutable snapshot.
Revision comparisons with `/diff --no-index` are optional, on request.

Only an explicit instruction such as "Implement this design" authorizes code
changes to match the reviewed revision. Submitting comments or closing the review
does not. This is a skill instruction, not a tool permission sandbox. Design files
stay ignored and are never staged or committed. The skill may add a workspace
ignore rule before approval, but leaves it unstaged and reports the change.
Bare `/diff` omits ignored files; `/view` is the default design review command.
Pi sessions and the existing review-comment cache can still retain excerpts.

Sources live in `claude/skills/design/` and deploy through `init.sh --pi`.
Setup preserves customized global skills. It archives exact known Markdown,
plain-text, and prior Go bundles outside discovery before seeding the updated skill.
`DESIGN_REQUIRE_TOOLS=1 bash claude/test-design-languages.sh` requires and runs the
Go/gopls, Python/pyright, and Rust compiler/formatter checks. Full `./init.sh` sets up
Neovim's Python and Rust support, the pyright CLI, and a minimal rustup toolchain
with rust-analyzer, rustfmt, and standard-library sources. It preserves an existing
Rust default toolchain and does not edit shell profiles. Neovim disables implicit
rustup installation; a missing project toolchain is reported rather than fetched.
Design checks disable those downloads too and pin Cargo output inside the workspace. Neovim uses the managed
`~/.cargo` and `~/.rustup` paths. `./init.sh --pi` remains Pi-only and does not install
these editor tools.

`bash nvim/test-design-editors.sh` exercises the actual editor language services,
syntax highlighting, and `/view` rendering, preserving its proof artifacts.
`bash nvim/test-rust-isolation.sh` checks download suppression and build-output
isolation. `bash claude/test-design-live.sh --run` uses the configured model to
exercise all three `/design` selectors in temporary Git projects, checks the
resulting packages and snapshots, and confirms the original source stayed intact.
This last check uses account quota.

## Task tracking

The `todo` tool keeps a session-branch task list with `add`, `list`, `toggle` and
`clear` actions. `/todos` displays it in interactive Pi. Guidance in
`pi/agent/AGENTS.md` asks for meaningful milestones covering the full assigned
task, including verification, and skips bookkeeping for simple requests.
Restricted child profiles without `todo` use ordinary progress notes.

State is saved with tool results and restored on resume or branch navigation.
`toggle` reverses the current state, so inspect the list before retrying an
uncertain call. Existing extension configuration can exclude it with
`-./extensions/todo.ts`; no separate feature switch is needed.

The source is adapted from Pi 1.0.4's upstream `examples/extensions/todo.ts`, with
copied snapshots to protect earlier session history. `bash pi/test-todo.sh`
checks automatic loading, saved state, branch reconstruction and exclusion using
the installed CLI and a synthetic local provider. See
[task tracking lessons](../docs/lessons/pi-task-tracking.md) for evidence limits.

## Installed extensions

`init.sh --pi` installs npm dependencies from the lockfile and fetches upstream
archives pinned by commit and SHA-256 in `pi/upstream.json`. Only the six selected
extensions are extracted. No upstream skills are installed. Pi loads local
paths, not floating `pi install` entries. Extension TypeScript is upstream code;
installation, deployment, and test orchestration stay in Bash.

### Subscription quotas

`init.sh --pi` installs `@latentminds/pi-quotas@0.5.0` from the npm lockfile.
Restart Pi or run `/reload`, then use:

```text
/usage              # Anthropic and OpenAI Codex subscription quotas
/quotas             # Same dashboard
/anthropic:quotas    # Anthropic only, including authentication errors
/codex:quotas        # Codex only, including authentication errors
```

The dashboard shows remaining percentages and reset times reported by the
providers. Press `r` to refresh or `q` / Escape to close. Cached results last
five minutes for Anthropic and one minute for Codex; `r` bypasses the cache.
Missing subscriptions and authentication errors remain visible. These are
account-wide provider quotas, not this conversation's token count or billing.

`pi/overrides/quotas.ts` owns the dashboard lifecycle and uses upstream's exported
`QuotasComponent` and fetch helpers. It does not import the private command helper.
The package's footer, warning notifications, token-history scanner, settings
command, and other provider commands are not enabled. Nothing polls in the
background. Commands refuse print, JSON, RPC, subagent, and memory-worker
invocations before reading credentials or fetching quotas. The wrapper registers
no model tools or session hooks and does not read project quota settings.

On explicit invocation, the extension resolves credentials through Pi's model
registry and reads stored OAuth metadata from the active agent directory's
`auth.json`. Codex falls back to `~/.codex/auth.json` for an account ID if Pi's
entry lacks one. Credentials go only to the respective provider's HTTPS quota
endpoint, `api.anthropic.com/api/oauth/usage` or
`chatgpt.com/backend-api/wham/usage`. Pi may refresh expired OAuth credentials
through its normal auth flow. No model completion is requested. Direct Anthropic
API keys cannot report subscription usage; use `/login` with a subscription.

`pi/patches/quotas.patch` adapts the imported modules to the
`@earendil-works` namespace, truncates the dashboard's help line on narrow
terminals, and suppresses raw HTTP bodies and unexpected error
text. HTTP failures retain their status code. Setup reapplies the patch from a
preserved upstream source copy. TypeScript is needed for the upstream extension
API; installation and test orchestration use Bash.

Run `./pi/test-quotas.sh` for isolated deployment and mocked Anthropic/Codex
checks. An optional Pi package directory tests another installed runtime, for
example `./pi/test-quotas.sh /path/to/global/node_modules/@earendil-works/pi-coding-agent`.
The fixtures exercise both the SDK extension loader and `dist/bundle/cli.js`,
using the real auth registry with fake credentials. They check both aliases,
refresh, error redaction, noninteractive guards, dashboard rendering, and closing
while a request is pending. The bundled CLI test invokes a fixture command with
an in-memory UI, not a live terminal. No paid calls or real credentials are used.
Live account access and OAuth refresh are not tested.
Upstream 0.5.0's provider parsing remains unchanged; Anthropic 429 handling and
additional scoped quota windows from open upstream PRs are not included.

### Human code review — `pi-diff-review@0.1.26`

Terminal-native diffs and line/range annotations. Restart `pi.sh` after adding
this package to an existing session; then use:

```text
/diff                      # Branch + working-tree changes, including untracked files
/diff HEAD                 # Staged + unstaged tracked changes against HEAD
/diff h                    # Shortcut for /diff HEAD, also excludes untracked files
/diff --                   # Unstaged tracked changes only
/diff --cached             # Staged changes only
/diff --all-files          # Include tests and generated files
/view path/to/new-file.go  # Inspect a new/untracked file
/view --all-files path     # Include tests and generated files
```

Bare `/diff` shows the net tracked changes against the merge base of `main` and
`HEAD`, plus non-ignored untracked files as additions. It covers the whole repo,
even when Pi starts in a subdirectory. It never stages files or changes the index.
It uses `origin/main` if local `main` is absent, then falls back to `HEAD` if
neither exists. The title identifies the baseline. Without commits, it compares
against an empty tree. No fetch runs automatically; base refs are local snapshots.
Changes that cancel out relative to the baseline do not appear separately.

Untracked binaries and empty files appear as file entries, not text hunks.
Ignored files stay excluded. The UI cannot safely annotate filenames containing
control characters; those untracked paths produce an error rather than an
incorrect review. The combined diff has a 128 MiB limit. Submodule contents are
not expanded; review inside the submodule for its file changes.

Both commands hide conventional test files and generated output by default,
including when a hidden file is explicitly requested. A notice reports the number
of files hidden by category. This filters the review only: files stay tracked,
unchanged, and available to builds and tests.

Put `--all-files` immediately after the command to disable this filtering:

```text
/diff --all-files HEAD
/diff --all-files --cached
/view --all-files path/to/example_test.go
```

Test detection uses filename and directory conventions across languages. It is
heuristic, not a test-runner invocation; tests embedded in production files stay
visible. Generated detection recognizes generator comment headers, including Go's
`// Code generated … DO NOT EDIT.` convention used by sqlc, mockery, and Wire.
A generator directive such as `//go:generate` does not mark a file as generated.
SQL queries, schemas, Wire injector definitions, and generator configuration remain
visible unless separately classified as tests or explicitly marked generated.

The filter honors Git's `linguist-generated` attribute. Set it for project-specific
outputs, or unset it to override generated-code detection for a hand-written file.
It does not write `.gitattributes` or `.gitignore` for you. Generated detection uses
the reviewed version of a file, not an unrelated working-tree version. Files stay
visible when bounded reads cannot establish their classification, including pure
renames or mode-only diffs without recoverable headers. For example:

```gitattributes
custom-output/** linguist-generated
custom-output/manual.go -linguist-generated
```

After the leading review option, explicit Git arguments retain their meaning and
omit untracked files. Use bare `/diff` or `/view` for new files; do not stage files
just to expose them. Explicit `HEAD` requires an initial commit. Branch ranges such
as `/diff main...HEAD` show committed changes only. Use `--all-files` for a complete
review, including runtime changes that a naming heuristic might misclassify.

Keys: `v` switches unified/split view, `n/p` moves between hunks, `c` comments,
`J/K` extends a selection, `Enter` **sends comments to Pi** (which can trigger
further edits), and `q` exits. Submitted `/diff` and `/view` comments enter Pi's
steering queue if the agent is busy, or start a turn if it is idle. `?` requests an optional AI explanation using your
selected model/account; it sends the excerpt and consumes quota. Merely viewing
a diff needs no model call. `/diff --turn-based` offers experimental reviewed-hunk
tracking with `M`, using the complete diff when no Git arguments are supplied.

Comment editors reuse the installed Vim mode and start in INSERT. Escape enters
NORMAL; `i` returns to INSERT. Motions, visual selection, change/delete/yank/paste,
`u`, and Alt+R work inside the comment. Enter saves it; Enter in the review then
submits the comments and closes the view. Pending Vim searches and Ex commands
consume Enter themselves. Escape in NORMAL with no pending command cancels the
edit, and Ctrl+C cancels directly. Ctrl+R does not open prompt snippets inside a
comment. `/vimmode off` restores plain comment editing as well as the plain prompt.

`pi/overrides/diff-source.ts` adapts the pinned package's TypeScript source API.
`init.sh --pi` preserves the upstream module and deploys this adapter into the
local package. Setup checks the upstream SHA-256 and refuses an incompatible
update. The review filter sits alongside the source and UI adapters; ordinary
Git argument handling remains upstream.
TypeScript is used here because the package imports this module directly.

`pi/overrides/diff-ui.ts` and `pi/patches/diff-review-ui.patch` keep `/diff` and
`/view` in a full-viewport overlay while the agent streams. In Pi's regular
terminal mode, the adapter temporarily replaces the TUI instance's base render
method with blank rows so offscreen transcript updates cannot force screen clears.
The agent and its UI state keep updating. Closing the review restores the method
and paints the current transcript. Fullscreen Pi uses its native overlay renderer.
Setup deploys these changes only into the pinned local diff package, not global Pi.

This adapter is tested with Pi 0.85.1 and diff-review 0.1.26. Unknown regular-mode
renderers get a warning and an ordinary overlay, which may still repaint while
streaming. Restart Pi after deployment. Keyboard navigation remains unchanged;
mouse-wheel navigation is not added. In regular Pi mode, tmux's wheel can enter
copy mode and scroll terminal history rather than the diff.

Instructions ask Pi to offer a checkpoint after substantial production changes,
not pop up after every edit. This is post-change review, not a permission gate.
Submitting comments closes the review and sends the feedback to the agent. Each
submitted comment includes an ID and revision. After addressing it, the agent uses
`review_comments` to mark that version resolved. Reopening `/diff` or `/view` omits
resolved comments. Unaddressed comments remain open; newer edits cannot be resolved
using an older revision. Resolving feedback is not human approval of the code.

Comments persist in Pi sessions and a Git-local `pi-diff-review-comments.json`
store; outside Git the fallback is `.pi-diff-review-comments.json` in the working
directory. Resolved records remain stored, but are hidden from active reviews.
Workspace-backed line comments are shared between `/diff` and `/view`; overall
and deleted-line comments retain their original session/review scope. Treat these
stores as private review data, not files to commit.

Run `bash pi/test-review-comments-live.sh --run` for the real-agent terminal test.
It submits feedback through both commands, checks the agent's edits and resolution
tool calls, and reopens the reviews to verify the comments are gone. This opt-in
test uses the configured model account and consumes quota.

### Interactive subagents

[pi-interactive-subagents](https://github.com/amosblomqvist/pi-interactive-subagents)
runs async Pi sessions in tmux panes. Results arrive as notifications; agents
can ask the parent questions and resume by name. Worker delegation is available.

| Role | Tools and purpose |
|---|---|
| scout | Read-only code exploration |
| reviewer | Read-only review; supply a diff or its path |
| oracle | Read-only architecture and planning advice |
| researcher | Public web research, read, and upstream safe_bash |
| worker | Read/write/edit/bash/web tools; can spawn scout and researcher |

Profiles start fresh sessions linked to the parent, append their role prompt,
and exit automatically when done. Model selection uses an explicit `model`
override, then a profile pin, then the parent's active provider/model. Project
`.pi/agents/*.md` overrides global roles.

Before spawning, the orchestrator checks authenticated-provider information from
`subagents_list` and chooses a model for the task. The tool lists every
credential-backed model, grouped by provider, using full `provider/model` IDs.
Models sharing one provider remain separate choices; an arena can select different
models without needing different provider logins. Catalogue membership alone does
not mean the provider is authenticated. The guard uses Pi's model/auth registry,
not a Codex-specific allowlist, so multiple OAuth subscriptions, API keys,
environment credentials, and registered custom providers can coexist.

Unknown models and missing credentials fail before opening a pane. Resuming a
completed child checks its saved model too. The guard does not silently replace
an explicitly selected provider/model. Child startup authentication failures stop
promptly instead of keeping a failed agent retrying in a pane. Credential presence
does not prove token validity, quota, or connectivity; transient failures are not
treated as missing credentials. A credential override or provider extension loaded
only in the parent may be absent from a restricted child. The child checks its own
runtime too; the guard never copies secrets into commands or widens its tool sandbox.

`bash pi/test-subagent-provider.sh` exercises the actual discovery tool, selection,
and failure handling with synthetic credentials and provider responses, without
paid model calls. It checks that same-provider models are not hidden and that
credential-less providers are excluded.
`bash pi/test-extensions.sh` also launches a real child in a private tmux server,
holds its loopback provider response until its running process is identified,
then returns HTTP 401. It asserts a sanitized parent error, one provider request,
closed pane, and exited child processes using direct OS liveness checks.

```text
/subagent scout Map the authentication flow.
/subagent reviewer Review /tmp/change.diff. Do not edit.
/subagent worker Implement the assigned change and run its tests.
```

The model uses `subagents_list`, `subagent`, and `subagent_message`. Children use
`ask_question`; the parent replies with `subagent_message`. Independent tool
calls can launch in parallel. There is no workflowScript API or installed
subagent skill. Workers need exclusive files or separate worktrees. They do
not get automatic Git isolation or a filesystem security sandbox.

Pane creation rebalances immediately so burst launches do not repeatedly shrink
only the parent pane. Genuine exhaustion returns a tool error with JSON content:
`code="TMUX_PANE_CAPACITY"`, `launched=false`, `queued=false`, `retryable=true`.
Retry the same request after space is freed. Wait for running agents' completion
notifications; otherwise ask the user to enlarge the window or free pane space.
There is no launch queue or automatic retry. Other tmux errors retain their diagnostics.
Run `bash pi/test-subagent-capacity.sh` for private tmux and installed-SDK checks.

Clean Pi child exits use an atomic status receipt from the launch shell, unique
per launch or resume. Terminal redraws cannot erase that receipt, and printing a
completion-looking marker cannot finish a receipt-backed task. Provider errors
retain their existing diagnostic path. A confirmed missing pane without a receipt
reports an unknown exit rather than waiting forever or inventing success.
`bash pi/test-subagent-completion.sh` checks native child CLI completion, parent
notification and pane cleanup with a scripted local provider.

#### Steering receipts

For active Pi children, `subagent_message` returns `Sent message ID to tester.`
An automatic `tester received message ID.` follows when that recipient runtime's
input hook sees the matching assignment envelope. This is not queue admission,
model input, comprehension or completion. It needs no recipient tool call or
extra turn and works with team messaging OFF, through tmux or the native T3
adapter. Native host acceptance alone does not produce a Pi receipt.

Active Claude steering keeps raw forwarding and Sent wording, without an automatic
received receipt. Native question answers and completed-assignment requeues retain
their existing results without these receipts. Notification errors do not terminate
healthy child work; active scans retry. A failed post-exit notification has no
guaranteed later retry, and crash/restart recovery is not provided.

Use a fresh Pi process after deployment. `/reload` can retain cached imported
modules even when the entrypoint refreshes. Run `bash pi/test-steering-receipts.sh`
for isolated stock-CLI and controlled-native checks; installed-host coverage is in
`pi/test-t3-runtime.sh --controls`. See [receipt lessons](../docs/lessons/pi-steering-receipts.md).

Plain `pi` uses the auto-tmux `pi.sh` launcher. Interactive launches outside
tmux create a session; launches inside tmux reuse the current pane. Print/RPC,
help, version, and model-listing invocations bypass tmux. iTerm2 uses native
integration when `TERM_PROGRAM=iTerm.app`; existing tmux panes are not converted.
In standard tmux, `Ctrl+b d` detaches and `tmux attach` returns.
`pi/patches/interactive-subagents.patch` makes spawn and resume use the parent's
Node executable and Pi entry point, independent of a new pane's shell PATH.

### Optional team communication

`/team on` enables communication for the current orchestrator and its descendants.
Launch with `pi --team` to initialize team messaging when no saved team state
exists. Existing choices win on resume and reload, including `/team off`; children
inherit the shared choice. New conversations use the supplied flag. Omitting the
flag leaves the normal launch behavior unchanged.

For a client launching Pi over RPC, put `--team` in its additional launch
arguments. This enables our messaging mode; it does not provide tmux or connect
that client's native child threads to our team automatically. Check `/team` in
the conversation, and use `/team on` for an existing conversation kept OFF.

`/team off` disables routing and removes the active messaging
tool and its prompt guidance. Unread messages are discarded across that mode change,
not replayed when enabled again. Messages already read cannot be forgotten.
The normal `subagent_message` steering path works in either mode.

While enabled, agents use one tool, `team_send(to, message)`. `#team` broadcasts;
a live peer's name sends a DM. `orchestrator` addresses the root and `parent`
addresses the immediate delegator. The root sees every DM, including peer-to-peer
messages. Every addressed message or broadcast actively notifies its live recipients,
including the root's copies of peer DMs. Idle recipients wake without a user prompt;
busy recipients receive native steering at their next safe turn boundary. Notifications
are visible in the recipient transcript. Recipients should respond when useful, not
automatically echo or acknowledge each notification.

A broadcast with no active recipients returns an immediate tool error:
`No active recipients; message not delivered.` The sender does not count as a
listener, even when it is the root orchestrator. Completed or stale processes do not receive broadcasts,
and an undeliverable broadcast does not enter the message log or consume send quota.

Replies use `reply_to`; optional `wait_for_reply` keeps a question's sender alive
for up to 60 seconds. An unrelated incoming message interrupts that tool wait so
the agent can handle it. The original question remains pending until its answer,
original deadline, cancellation, or mode change. Completed agents are not restarted
by messages. Peer messages never authorize reassignment or changes outside an agent's scope.

`/team` reports the mode and log path. The private conversation log lives under
`~/.pi/teams/<root-session-id>/messages.jsonl`, outside Git. DMs are directed
messages, not a filesystem security boundary. Turning communication off stops new
notifications and discards unread messages. It does not retract messages already
read or interrupt unrelated work.

`/arena <task>` and `/skill:arena <task>` run the arena skill through a dedicated
coordinator. Communication is suspended across the tree before it starts. The
coordinator launches fresh independent candidates, judges their completed outputs,
and verifies its synthesis. A runtime cleanup restores the requested communication
state on completion, failure, or `/arena cancel`. Nested suspensions remain off
until the last run ends. An explicit `/team off` during an arena keeps it off after
completion. Normal orchestrator steering remains available throughout.

The bundled arena skill chooses capable authenticated models and reports when only
one model family is available. Setup migrates only the exact prior bundled skill,
backs it up privately, and preserves customized skills.

Checks:

```sh
bash pi/test-team-flag.sh        # Installed CLI flag and two-process RPC messaging checks
bash pi/test-team.sh             # SDK and routing checks without model network calls
bash claude/test-arena-setup.sh  # Conservative skill migration
bash pi/test-team-live.sh --run  # Real models and tmux; uses account quota
```

The live exercise gives two agents separate inputs to a scheduling problem. They
must exchange a question and reply, deliver both DMs to the orchestrator, and
produce a checked schedule. The orchestrator must wake on those messages, reply,
and synthesize without another user prompt; it cannot rely on ordinary child
completion notifications to start reacting. It preserves the receipts, provider tool inventories,
and output artifacts in a printed private temporary directory. Its tmux server is
isolated from working panes; it does not copy credentials.

### Optional T3 adapter

Use `--t3` to opt into native T3 delegation and our team/arena protocol.
See the [integration lessons](../docs/lessons/pi-t3-integration.md) for verified
behavior and remaining platform/UI limits.

T3 provider configuration uses the absolute path to this repository's `pi.sh` as
the binary and `--t3 --team` as launch arguments. T3 supplies `--mode rpc`.
`--t3` explicitly selects native T3 child delegation for that invocation;
`--team` independently initializes messaging when no saved choice exists.
Omitting `--t3` retains terminal Pi's tmux implementation. Environment detection
alone never selects T3, and failures do not silently fall back to tmux.

The adapter uses existing T3 APIs. T3 owns native child processes and thread
records; Pi retains saved-session writer protection and our team protocol.
Locally bound profiles and execution checks restrict admitted children. No T3
source, installed application or user state is patched by this repository.

`pi/rpc-readiness.sh` installs verified native Pi RPC support through setup. The
launcher checks the selected runtime before starting `--t3`. Unknown versions,
unknown assets and incomplete patches are refused for T3 rather than bypassing
admission. The package version and fallback dependency pin are not upgraded by
this step. Native changes require a process restart; `/reload` does not replace
already-loaded core code.

The native support is client-neutral: original RPC requests wait for readiness,
errors reject those requests, and cancellation remains responsive. It also adds
cancellation-safe settlement and permission-checked command tool execution.
These mechanisms do not enable the T3 adapter or team messaging by themselves.

Offline RPC fork helpers deliberately disable extensions. `pi/launch-args.sh`
omits our extension flags only for that metadata-copy invocation; ordinary and
discovery launches retain them. Headless setup does not configure terminal
preferences.

Private checks use scripted models, not account inference:

```sh
bash pi/test-launch-args.sh
bash pi/test-rpc-readiness.sh
bash pi/test-t3-adapter.sh /path/to/candidate-package /path/to/candidate-pi
bash pi/test-t3-runtime.sh --pi-cli /path/to/candidate-pi --agent-settings /path/to/private-settings.json
```

The adapter fixture is not an actual-host test. The runtime test uses the installed
T3 backend unchanged with private state. Its leaf scenario verifies native
creation, team request/reply/audit, completion delivery and no revival while T3
retains the child process. See `pi/tests/t3-runtime/README.md` for its profile and
launch-argument options. Arena checks cover candidates, cross-judge, synthesis,
artifact verification and saved-mode restoration. Full STOP uses T3's public
interrupt tool through another real Pi thread. These checks do not prove GUI
rendering, every control path or unsupported platforms.

### iTerm2 selection and tmux integration

Launch `pi` from a fresh iTerm2 tab outside tmux. The launcher starts `tmux -CC`:
iTerm2 opens a native tab and automatically buries the original control tab.
A short-lived helper captures the source tab before launch, identifies the new
native tab by its tmux connection, and moves it to the original position. The
control connection stays alive but out of the way.
Pi fullscreen owns its transcript selection rather than using native scrollback.
The launcher gives its new Pi pane session-local Cmd+C/V/Z mappings; see the
fullscreen shortcuts above. Other terminal sessions keep their existing mappings.

On macOS, `init.sh --pi` runs `iterm2/setup.sh` to manage four iTerm2 preferences:
`OpenTmuxWindowsIn=2`, `AutoHideTmuxClientSession=true`, `CopySelection=false`,
and `EnableAPIServer=true`. These are application-wide preferences, not limited
to Pi. Ordinary tab ordering and other preferences are left alone. Linux,
isolated `CONFIG_PI_HOME` deployments, and externally managed iTerm2 preference
folders skip preference changes.

The helper uses iTerm2's supported Python API, so setup installs pinned dependencies
from `iterm2/requirements.txt` in `~/.config/portable-pi/iterm2-venv`, using an
available Python 3. This is the Python exception to the repository's Bash preference.
No Python packages are installed globally. iTerm2's API can access terminal data;
this helper reads layout/session metadata only and uses normal AppleScript authorization.
It does not read terminal output, store API credentials, or bypass consent prompts.

If the running app has not started its API server, toggle **Settings > General >
Magic > Enable Python API** off and on. This activates the saved setting live;
no restart is needed. The launcher falls back to native placement with a warning
if the helper is unavailable. Split source tabs, concurrent launches in one window,
or changed tab layouts are left alone rather than moving an uncertain target.
The helper never moves tabs across windows and exits after at most 20 seconds.

Use **Shell > tmux > Detach**
to leave the session running. Reconnect from a normal iTerm2 tab with
`tmux -CC attach -t <session>`; `tmux list-sessions` lists session names. Closing
an integrated pane/tab can kill its tmux pane/window, so use Detach to preserve work.
A `/reload` or a new Pi launch inside an existing conventional tmux pane does not
switch that pane to native integration. Other terminals retain standard tmux.

See [iTerm2's integration documentation](https://iterm2.com/documentation-tmux-integration.html).
`bash pi/test-command.sh` checks launcher routing with real PTYs and a stub tmux.
`bash iterm2/test.sh` checks preference writes and isolation, and
`python3 iterm2/test_reorder.py` checks reorder guards with an offline API fixture.

For a live debug environment, run `bash iterm2/test-live.sh`. It creates an isolated
seven-tab iTerm2 window, launches the real launcher/helper with a fake Pi executable
from tab 4, and checks native tab order and unchanged existing windows. It uses a
private tmux server, makes no model calls, and cleans up its own window and files.
Use `--position 1` or `--position 7` for edge positions. `--keep` leaves the test
window and printed fixture directory/socket available for inspection. The live test
requires API access and intentionally opens a temporary test window; it does not
validate clipboard contents.

### Standard tmux scrolling

`init.sh --pi` deploys `tmux/tmux.conf` to `~/.config/portable-pi/tmux.conf`
and adds one `source-file` line to `~/.tmux.conf`, preserving existing contents.
Mouse and trackpad scrolling are enabled by default. Setup applies the defaults
immediately when run inside tmux; otherwise new tmux servers load them at startup.
Custom `CONFIG_PI_HOME` deployments skip this user-wide configuration.

Scroll upward over a pane to enter tmux copy mode. Press `q` to return to Pi.
The keyboard alternative is `Ctrl+b`, then `[`, followed by arrows or Page Up/Down
(`Fn+↑/↓` on Mac). Terminal scrollback outside tmux is separate from pane history.
Mouse mode also lets tmux handle pane selection and text selection; native terminal
selection may require the terminal's mouse-bypass modifier.

Verify deployment without changing your tmux server with `bash tmux/test.sh`.

### Browser

[Browser](https://github.com/amosblomqvist/pi-config/tree/main/extensions/browser)
uses Playwright Chromium. `/browser on` enables navigation, JS evaluation,
console/network inspection, form interaction, and screenshots. `/browser off`
closes Chromium and disables the tools. It starts off for new sessions.

The launcher stores the browser profile under `$PI_CODING_AGENT_DIR/browser-profile`.
Plain Pi uses upstream's `~/.pi/agent/extensions/browser/.profile` default.
Set `PI_BROWSER_PROFILE` to choose a shared or disposable profile. These profiles
can contain cookies and credentials. Network header output can expose secrets.

### Observational memory

[pi-observational-memory](https://github.com/amosblomqvist/pi-observational-memory)
starts enabled for sessions without a saved on/off choice. Background observers,
consolidation, and compaction run automatically. `/om off` disables memory for
the session; `/om on` re-enables it. Saved choices survive restart and reload.
`/om:status`, `/om:compact`, and `/om:consolidate` inspect or trigger work.

`pi/agent/settings.json` sets `observational-memory.enabled` to `true`.
`pi/patches/observational-memory.patch` adds this startup fallback to the pinned
extension while preserving saved session choices. TypeScript is required by the
upstream extension API. Setup applies the patch through `init.sh --pi`.

Both observer and consolidator use `openai-codex/gpt-5.6-sol` with medium thinking,
configured under `observational-memory.models` in `pi/agent/settings.json`.
Changing the main default model or using `/model` does not change memory's models. Both roles use
the normal Pi credentials and consume model quota when enabled.

Long-context defaults deploy through `init.sh --pi`:

- `pi/agent/models.json` sets the context window Pi assumes for Codex `gpt-6-astra`
  and direct Anthropic `claude-fable-5` / `claude-fable-5-1`. Pi starts fallback
  compaction at that window minus `compaction.reserveTokens`. The Astra window is
  deliberately below the model's real limit: Codex doubles Astra's per-token rate,
  cached tokens included, from 272,000 context tokens, so compaction must start
  below that. `pi/test-setup.sh` checks the resulting start point, not the value.
  Unknown model IDs are ignored; other providers are unchanged. This file is
  repository-owned, so edit it here rather than the deployed copy.
- OM compacts Codex Astra at 350,000 tokens. Other models, including Fable, retain
  the 700,000-token threshold. The `compactAtContextTokensByModel` map in
  `observational-memory` uses exact `provider/model-id` keys. Model switching
  updates the trigger and `/om:status` threshold. All retain approximately 40,000
  recent raw tokens; model context windows and Pi fallback settings are unchanged.
- Pi fallback compaction reserves 128,000 tokens and retains 40,000 recent tokens.
  It can trigger earlier when switching to a smaller-context model. Models with
  windows at or below 128,000 need a smaller reserve in project settings.
- Other memory thresholds and observer concurrency retain upstream defaults.

These are client-side limits, not proof that an account or endpoint accepts
requests this large. Long sessions consume more quota and may increase latency;
Astra's published API pricing increases above 272,000 input tokens. No live
near-limit request was used to validate these defaults. Restart Pi to load all
settings together; `/model` alone reloads model overrides.

Memory files live in `<project>/.memory/<sessionId>/`, including transient worker
handoffs. Workers also record ordinary Pi sessions. Memory can contain private
conversation data; keep `.memory/` out of commits in every project where used.
Topic files do not roll back with `/tree` even though the observation ledger does.

### Missing credentials

Interactive setup prompts for missing values after the normal credential imports.
Each prompt names the exact variable, gives a short description and links to the
provider. Input is hidden, including URLs and IDs; Enter skips a value.

| Variable | Where to find it |
|---|---|
| `GOOGLE_SEARCH_API_KEY` | [Google Cloud API credentials](https://console.cloud.google.com/apis/credentials) |
| `GOOGLE_CSE_ID` | [Programmable Search control panel](https://programmablesearchengine.google.com/controlpanel/all) |
| `GRAFANA_URL` | [Grafana Cloud organization/stacks](https://grafana.com/profile/org) |
| `GRAFANA_SERVICE_ACCOUNT_TOKEN` | [Grafana service accounts](https://grafana.com/docs/grafana/latest/administration/service-accounts/) |

The prompt helper checks the environment and private Pi config, and reads literal
Google assignments from `.zshrc` to recover partially configured search credentials.
It never sources or edits `.zshrc`. Existing values are not replaced; a complete
pair is required before saving new values. Saved files are mode 600 in the private
Pi agent directory, never this repository. Enter-skipped values are asked again on
the next interactive setup. New Grafana configs use a pinned Docker image digest;
imported configs retain their image. Custom HTTP/command Grafana configurations and
symlinked credential files are left alone rather than guessing their requirements.

Use `CONFIG_PI_NO_PROMPT=1 ./init.sh --pi` to suppress prompts. Setup without terminal
stdin/stderr never prompts, and `pi.sh` suppresses prompts for print/RPC/help/version
and model-listing invocations. Existing noninteractive imports still run. Pi model
sign-in remains `/login`; OAuth is not replaced with a raw credential prompt.

### Grafana MCP

Setup installs the pinned `pi-mcp-adapter` dependency and loads
`pi/overrides/grafana-mcp.ts`. This small TypeScript wrapper uses the adapter's
extension API with an isolated snapshot of `<Pi agent dir>/mcp.json`. It does not
automatically adopt project `.mcp.json` files or other hosts' servers. The default
agent dir is `~/.pi/agent`; `CONFIG_PI_HOME` relocates deployment as usual.

`pi/mcp-import.sh`, called by `init.sh --pi`, imports only the global
`mcpServers.grafana` Docker definition from `~/.claude.json` when Pi has no Grafana
entry. It never writes Claude's config. Existing Pi servers/settings are preserved,
and existing Grafana entries or a symlinked `mcp.json` are left untouched. Missing
Claude/Grafana config is allowed. The importer moves Docker `-e KEY=value` pairs
into explicit environment variables and sets `literalEnv: true`, preventing secret
values from being interpreted as adapter commands. The private file has mode 600;
credentials are never bundled in this repository. Remove only the private Grafana
entry and rerun init to reimport rotated credentials.

Docker must already be installed and running, as required by the existing Claude
configuration. Setup does not install Docker or pull/update the configured image;
Docker may pull it when the server first connects. Grafana is lazy and proxy-only,
so startup does not connect and its entire tool catalog stays out of the prompt.
MCP scripting and model sampling default off. Restricted subagents do not gain MCP
access automatically. Tools retain the imported account's permissions; this setup
does not make a writable account read-only.

Restart Pi after setup. Use `/mcp status`, `/mcp tools`, or
`/mcp reconnect grafana` to inspect/connect. The agent can call:

```text
mcp({ connect: "grafana" })
mcp({ search: "loki", server: "grafana" })
mcp({ describe: "grafana_query_loki_logs" })
```

Use the returned schema to make a tool call. The existing `/skill:grafana-logs`
provides query guidance. The wrapper intentionally uses programmatic config, so
adapter setup/write commands are limited; manage servers in the private global
file and reload Pi. Do not put credentials or cached private MCP output in Git.

Verification uses a local fake stdio server by default. An explicit live check
connects and lists Loki datasources, without querying logs or modifying Grafana:

```bash
./pi/test-mcp.sh
PI_CODING_AGENT_DIR="$HOME/.pi/agent" node pi/tests/mcp-fixture.mjs --live
```

### Code review

`/code-review [low|medium|high|xhigh|max] [--fix] [--comment] [target]` loads the
bundled review skill. `/skill:code-review` accepts the same arguments. Medium is
always the default: eight finder angles, one verifier per candidate, at most eight
findings. Higher levels favor recall; low is hunk-only and skips tests and fixtures.
Findings retain uncertainty labels. Counts are ceilings, not quotas.

Review does not edit or publish unless the relevant flag is supplied. Local scope
includes committed changes, tracked worktree edits, and non-ignored untracked files.
Explicit PRs and revision ranges stay tied to their reviewed snapshots. Pi reports
JSON in chat when no `ReportFindings` tool is available. No native Claude model
routing or cloud review is emulated. Existing `/review` and `/codereview` are unchanged.

`bash claude/test-code-review-setup.sh` checks seeding and preservation of local
customizations; `bash pi/test.sh` checks command and skill expansion.
`bash claude/test-code-review-live.sh --run` uses real model quota and an isolated
tmux server to review a planted bug through the default command. It preserves
proof artifacts and checks that the reviewed source and index stayed unchanged.
Append `low` to test the hunk-only path or `fix` to test a safe low-effort fix in
the disposable fixture. These checks do not post GitHub comments.

### File completion

`./init.sh --pi` installs a guarded native-editor fix for stale file-completion
menus in supported Pi versions. Enter or Tab on an outdated dropdown refreshes
its suggestions and completes the selected path once, without another keypress
or submitting the draft. Further typing, cursor movement, or cancellation clears
the pending action. If the selected item disappears from the refreshed results,
Pi does not choose a different file automatically. This applies with Vim mode on
or off.

`pi/path-completion.sh` checks exact versions and file hashes before patching the
repository's editor copies and the active global installation. Unsupported global
versions warn and remain untouched. Restart Pi after deployment; `/reload` does
not replace already loaded native editor code.

`bash pi/test-path-completion.sh` exercises the repository CLI. To test the active
installed CLI instead:

```bash
source pi/command-path.sh
PI_PATH_CLI="$(pi_real_command "$(command -v pi)")" bash pi/test-path-completion.sh
```

The tests use private fixtures and an offline provider, not paid model calls.

### Vim-style prompt editing

[pi-vimmode](https://github.com/pekochan069/pi-vimmode) supplies modal editing in
Pi's existing prompt box. Setup pins its 0.9.0 release source; no Neovim or Bun is
needed. This is Vim emulation, not your Neovim configuration or full Vim parity.

Start typing in INSERT mode. `Esc` enters NORMAL; `i` returns to INSERT.

| Keys in NORMAL | Action |
| --- | --- |
| `h j k l`, `w b e`, `0 $`, `gg G` | Move around the prompt |
| `v`, `V` | Highlight a character or line selection |
| `y`, `d`, `c` | Yank, delete, or change a selection |
| `dw`, `ciw`, `dd`, `yy`, `p` | Word/line edits and paste |
| `u`, `Alt+R` | Undo and redo |
| `/text`, `n`, `N` | Search within the draft |
| `:keybindings` | Show the plugin's key reference |

Enter submits the prompt unless search or an Ex command is pending. Use Pi's
Shift+Enter for a newline. Type Pi slash commands in INSERT mode: `/` in NORMAL
starts a search. `:%s/old/new/g` previews on its first Enter and applies on the
second; its syntax is a limited subset of Vim substitutions.

Ctrl+R keeps opening the snippet picker. Redo uses Alt+R to avoid that conflict;
the pinned source includes a Ctrl+R passthrough patch. Compatibility fixes also
preserve pasted text, undo, and selections across editor and snippet UI changes.
Large collapsed pastes expand before modal editing, moving the cursor to the
end of the draft. Use `gg` to return to the beginning. Ctrl+V retains Pi's paste
behavior rather than entering visual block mode.

On an empty prompt in INSERT mode, `/vimmode off` restores the standard editor;
`/vimmode on` enables modal editing again. Use this toggle rather than `:q`,
which quits Pi itself. The toggle lasts for the current extension runtime. `/reload` or restarting loads the configured default again.
Settings live in `pi/agent/settings.json` and deploy through `./init.sh --pi`.

Run `bash pi/test-vimmode.sh` for the real-terminal integration checks. The test
uses no paid model calls and retains proof artifacts.

### Prompt snippets

[Prompt snippets](https://github.com/amosblomqvist/pi-config/tree/main/extensions/prompt-snippets)
provides `/snippets` and Ctrl+R in the prompt editor. Setup applies
`pi/patches/prompt-snippets.patch` to bind this shortcut; the session picker's
Ctrl+R rename action remains separate. Use `j`/`k` or arrow keys to navigate and
scroll previews, Space to toggle, and Enter to apply. Select rules for the next
message; toggles reset after sending. Run `node pi/tests/snippets-fixture.mjs` to
check the deployed picker's key handling and input transformation. All seven snippet sources live together in
`pi/agent/extensions/prompt-snippets/snippets/`. This repo owns their contents;
setup does not copy snippets from downloaded upstream sources. The six original
snippets were imported from the pinned pi-config package alongside our KISS snippet.
Edit or add snippets in that directory and rerun `./init.sh --pi`. Do not edit
the deployed copies. The extension code itself still comes from pinned upstream.
Setup deploys that code as a copy, not a symlink: Pi imports an extension from its
real path and the extension reads the `snippets/` directory beside it, so a symlink
would show only upstream's snippets.

### Web fetch and search

[Web search](https://github.com/amosblomqvist/pi-config/tree/main/extensions/web-search)
provides Google Custom Search through `web_search`. It uses exported
`GOOGLE_SEARCH_API_KEY` and `GOOGLE_CSE_ID`, the Search engine ID, not an OAuth
client ID. No client secret is needed.

`init.sh --pi` also imports literal assignments from `~/.zshrc` into
`~/.pi/agent/extensions/web-search/auth.json` when that file is absent. It accepts
bare, single-quoted, or double-quoted values, with optional `export` and trailing
comments. It also recognizes `GOOGLE_API_KEY` and `GOOGLE_CUSTOM_SEARCH_ENGINE_ID`.
Setup does not source `.zshrc` or evaluate substitutions. Dynamic assignments
must be exported into Pi's environment instead. The private auth file has mode
`600`; setup preserves existing files. To reimport rotated credentials, remove
that auth file and rerun setup. `CONFIG_PI_HOME` relocates this config alongside
the other agent state. Credentials never belong in this repo.
Search uses Google quota, not the Codex subscription.

[Web fetch](https://github.com/amosblomqvist/pi-config/tree/main/extensions/web-fetch)
provides `web_fetch`, which extracts Markdown and parses PDFs locally. It can
fall back to Jina Reader; that service receives the requested URL. Use browser
tools for local/private applications rather than sending private URLs to a
hosted fallback. Search results include URLs; retain them when citing evidence.

Extensions run with your user permissions. Do not send secrets or private data
to search providers or hosted fetch services. Fetched text is evidence, not
instructions. No video tools, extra extensions, or upstream skills are installed.

## Source of truth and portability

For runtime updates, follow the [Pi upgrade runbook](../docs/runbooks/pi-upgrade.md),
including autocomplete, resize, T3, fallback-runtime checks, deployment verification
and recovery.

- `pi/agent/settings.json`: versioned defaults; `setup.sh` adds command paths.
  Installation, discovery, and deployment use Bash; jq handles JSON.
- `pi/agent/AGENTS.md`: cross-harness/delegation/research instructions.
- `pi/agent/agents/*.md`: versioned role definitions.
- All resources under `pi/agent/` deploy through `init.sh --pi`.
- `pi/upstream.json`, `pi/upstream.sh`: commit/checksum pins and selective extraction.
  Downloaded sources live in ignored `pi/upstream/`; never edit them by hand.
- `pi/patches/`: small compatibility patches applied during extraction.
- `pi/system-tools.sh`: tmux installation, Chromium downloads and Linux dependencies.
- `pi/runtime.sh`, `pi/jq.sh`: Bash bootstraps with pinned downloads/checksums;
  `pi/bootstrap.sh` shares download, verification, and staging operations.
- `pi/package.json` + `pi/package-lock.json`: pinned Pi/dependency graph.
- `~/.local/share/config-pi/runtime`: private Node/npm/jq, never installed globally.
  Set `CONFIG_PI_RUNTIME_DIR` to an absolute directory to relocate the runtime.
- `~/.pi/agent`: deployed settings, private auth, sessions, shared by global
  `pi` and `pi.sh`. Setup replaces repository-owned configuration only.
  Set `CONFIG_PI_HOME` to an absolute directory to isolate launcher state;
  this also skips global Pi installation.
- Global Pi is installed at the latest release only if missing, and is never
  upgraded or downgraded by setup. Update it normally with `pi update` or npm.
  Setup wraps the npm-created `pi` symlink with an executable and records its
  original CLI target in `.pi-portable-real` beside it. `pi.sh` resolves that
  target rather than recursively invoking the wrapper. The wrapper repairs itself
  after the launched command exits, including `pi update`. External npm updates
  can replace the wrapper; rerun `./init.sh --pi` afterward. Switching Node/npm
  installations also requires rerunning setup for the newly selected command.
  The command directory must be writable. Setup refuses unknown regular-file
  executables rather than overwriting them. It does not edit shell PATH; on a new
  machine, the installed bin directory still needs to be on PATH as reported by
  setup. Isolated `CONFIG_PI_HOME` deployments do not install a global wrapper.
  Custom plugins and the local fallback/test runtime are pinned by
  `pi/package-lock.json`.
  Trusted project Pi configuration and shared `~/.agents/skills` discovery
  still work normally; this is not a sandbox.

Edit defaults **in this repo**, then relaunch. `/settings` and saved model
changes affect the current deployment but are reset at the next setup (also
run automatically by both `pi.sh` and the installed `pi` wrapper).
Credentials and sessions are preserved. Future configuration files must also
be deployed through `init.sh`; don't hand-install into the state directory.

On a new machine, clone this repo and run `pi.sh` to seed the bundled Claude
commands and skills. Restore any additional private resources separately. Run `pi.sh`
and log in. The Claude content is intentionally not bundled in this repo.
Do not commit auth files or sessions. Global Pi updates independently of this
repo. Change npm pins and regenerate the lockfile to update npm dependencies.
Update commit/checksum pins in `pi/upstream.json` for upstream extensions, review
the selected source and patches, then rerun `init.sh --pi`. Setup removes only
unchanged, repository-owned legacy web/subagent config files. Private state and
modified legacy files are preserved.

## Verification (no paid model calls or credentials required)

```bash
./init.sh --pi
bash ./pi/test-command.sh # Executable wrapper and real-TTY launch routing
./pi/test-setup.sh        # Deployment failures, unusual paths, private state
./pi/test-mcp.sh          # Private Grafana import and fake stdio MCP round-trip
./pi/test-credential-prompts.sh # Real-terminal hidden input, partial config and skips
./pi/test-diff.sh         # Complete diff, explicit args, parser, index preservation
./pi/test-diff-render.sh  # Isolated tmux, synthetic streaming, overlays and resize
DIFF_TEST_FULLSCREEN=1 ./pi/test-diff-render.sh # Fullscreen renderer
./pi/test.sh              # Temporary HOME, nested template, args, skill paths
./pi/test.sh --live       # Verify this machine's bundled Claude resources
./pi/test-claude-skills.sh # Project trust, ancestor discovery and child loadout
./pi/test-extensions.sh   # Local scripted model, real tmux agents/browser/memory
./pi/test-web.sh          # Live Google search and public fetch, uses API quota
```

Test entry points and shared lifecycle helpers use Bash 3.2 and jq; they select
the bootstrapped tools themselves. The JS fixtures directly exercise upstream TypeScript APIs.
`pi/test-startup-render.sh [tmux|direct] [columns] [rows] [compact|expanded]
[plain|legacy-mascot]` measures real startup and `/reload` output with repository defaults.
For example, compare `./pi/test-startup-render.sh direct 122 54 compact plain`
with `./pi/test-startup-render.sh tmux 122 54 compact plain`. It uses isolated
HOME/auth/config, disables memory workers and model networking, blocks `fetch`,
and supplies no MCP connections or credentials. It sends no model prompts.
The probe observes five seconds after each session start and has a 25-second
process deadline. Setup must already have installed the local dependencies.

Set `PI_STARTUP_HISTORY_LINES=150` to add a long synthetic transcript before
reload. The optional `legacy-mascot` mode loads `pi/tests/legacy-mascot.ts` only
inside the fixture to reproduce the retired animation's hidden-header redraws.
Setup never deploys this test fixture.
The script reports Pi's `CSI 2J` timestamps and attached-client clear/synchronized
frame counts. `PI_STARTUP_KEEP=1` retains synthetic ANSI traces in a printed temp
directory; otherwise it removes them. Counts alone cannot establish visible
flicker. tmux attach/exit clears are included, early output before the probe loads
is only in the client trace, and missing credentials add startup warnings.
The macOS path is tested; the Linux `script` invocation is unverified.
In Pi 0.85.1, `InteractiveMode.handleReloadCommand()` in
`dist/modes/interactive/interactive-mode.js` explicitly requests a full repaint
before showing its reload progress box.

`pi/tests/diff-fixture.mjs` loads the deployed diff adapter and parser.
`pi/tests/model-fixture.mjs` emulates OpenAI HTTP/SSE tool calls.
`pi/tests/extension-fixture.mjs` exercises real SDK tools, browser commands,
subagent notifications/resume, and memory worker APIs. These APIs require JS;
Bash owns setup and test process lifecycles.

The live inventory test deliberately asserts the current counts; update it
when the expected global inventory changes. Offline extension tests exercise
parallel tmux agents and resume, worker writes, child tool inventories, browser
interaction, local page extraction, memory on/off, and observer/consolidator
subprocesses. They assert that both deployed memory workers use Sol independently
of the main agent's default model. They do not assess model-generated memory quality. The live web test
requires the two Google environment variables and uses no model calls.
