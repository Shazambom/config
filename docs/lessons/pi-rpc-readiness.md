# Pi RPC readiness lessons

These are client-neutral runtime contracts. Host-specific behavior belongs in an
opt-in adapter, not Pi's RPC dispatcher. The implementation is repo-owned and
version/hash gated; it does not modify T3.

## A successful ACK was not proof of the selected runtime

The ownership guard's queued freshness replacement could retire the runtime that
accepted RPC input or model/thinking/name updates. Tests with event-driven replies
reproduced both lost input and successful ACKs followed by old runtime values.
Polling the response every 10 ms masked the race by spacing client commands.

Public input hooks do not cover registered commands or metadata setters. They also
swallow errors rather than reject the original RPC request. A pre-model hook runs
after automatic compaction. Do not bolt retries onto those hooks or infer readiness
from a successful `get_state` on the unpatched runtime.

The patch emits error-propagating `rpc_ready` before dispatch and after external
session changes. Its immutable event identifies command, phase and AbortSignal;
it does not replay caller payloads. UI responses and abort remain serviceable.
Held requests cannot migrate into a different session. Consumers may distinguish
read-only discovery from inference admission. This is not a firewall around
arbitrary autonomous work performed by trusted extensions.

The fixed readiness deadline is a code constant. Expiry must not dispatch later,
release an otherwise valid writer lease, or claim the task was handled. Missing
native support is not an authorization grant. `ctx.rpcReadiness` identifies the
patched API; supported launch paths also verify all native assets before execution.

## Cancellation must outlive the model loop

The low-level agent clears its active signal before `agent_before_settle`. An
extension awaiting children there could therefore hang `abort()`, which waited
for that extension to return. The patch gives the boundary its own operation
signal, aborted by stop, replacement and teardown. `continue:true` requests real
inference and must not be used as a keepalive.

Settlement must carry the finishing run's actual abort outcome. Capture it before
awaited handlers/deferred work, and reset it per run. Tests prove both external
abort and hook-requested abort report true, later successful runs report false,
and successful commands do not fabricate settlement events.

## Commands need their own tool scope

Exposing nested tool execution unchanged failed on empty history because the
existing helper required a previous assistant message. Do not invent an assistant
or transcript tool result to satisfy that precondition.

Command execution reuses argument validation, permission/result hooks and nested
execution under a command-owned lifetime. `ctx.executeTool` returns the actual
outcome; abort, handler completion and replacement close authority. Late calls
must refuse, and replacement `withSession` callbacks must not inherit old command
authority. Tool hooks must tolerate the explicitly absent assistant metadata for
command-origin execution. Normal model-origin execution retains its metadata.

## Verify the actual artifact and dependency ownership

The installed CLI executes a bundle, while SDK consumers can use unbundled files.
The helper verifies both and their declarations, plus the agent-core type contract.
Unknown, mixed or unsupported assets refuse mutation. Check mode is read-only.
A private candidate must copy patched dependency assets: a symlinked `node_modules`
can otherwise turn an isolated test into an edit of the active installation.
Use `pi/tests/rpc-readiness/copy-package.sh` for candidate construction.

Deployment exposed a gap in isolated tests: an installation beneath a Git root
made `git apply` silently skip staging-relative paths. Output hashes correctly
refused installation, while top-level setup continued with a warning. Clear
inherited Git context and set the staging directory's parent as Git's discovery
ceiling. The deployment regression now creates a surrounding Git repository.
Check the selected runtime with `--check` after setup; setup exit zero alone is
not deployment success. Report this kind of failure immediately.

A suspected alias bug did not reproduce. Real CLI `--session <symlink>` and RPC
`switch_session(<symlink>)` retained the lexical alias while loading fresh canonical
history. Keep the regression; do not add canonicalization machinery without a
failing case. Explicit client switches still cancel held requests.

Sources and checks:

- `pi/patches/rpc-readiness.patch`, `rpc-readiness-bundle.json`
- `pi/rpc-readiness.sh`, invoked by `pi/setup.sh`
- `pi/agent/lifecycle/session-lifecycle.ts`
- `pi/test-rpc-readiness.sh`, `pi/tests/rpc-readiness/`
- Lifecycle guard, team and memory-stop suites on the selected private candidate

## Porting to a new Pi version (1.6.0)

The global CLI updates independently, so the exact-version gate refused 1.6.0 and
`pi --t3` stopped starting until the patch was ported. What the port showed:

- Port by intent, not by reapplying hunks. Upstream had moved the anchors:
  `_startRun` replaced `_runAgentPrompt`, rpc-mode no longer calls
  `rebindSession()` after session commands, `agent_settled` already carries
  `aborted`, and the bundled `createContext` uses `getModel=`. Diff the old patch
  against the new unbundled sources, then rebuild the bundle edits.
- The global package no longer ships esbuild. `build-bundle.mjs` takes a fourth
  argument naming a package that does; use the repo's pinned Pi.
- The bundler renames only shadowed locals. Before trusting generated bundle
  edits, check that every free identifier exists in the pristine chunk.
- Chunk names change with every release. Update them in `rpc-readiness.sh`,
  `build-bundle.mjs`, `tests/rpc-readiness/deployment.sh` and `test-delivery.sh`.
- The deployment test composed readiness with the autocomplete patch. That patch
  does not support 1.6.0, so the test now asserts it refuses and leaves the
  sibling chunk untouched. Restore the composition check if it is ported.
- A deployed readiness patch affects every new Pi process, including subagents
  of sessions that are already running. Running processes keep their old code.

Evidence covers Pi 1.6.0 on macOS with synthetic histories, real bundled CLI and
scripted providers; the same suites passed on 1.0.4 before the port. Do not infer
Linux behavior, universal extension compatibility, or actual host integration
from these tests. Native changes require a new process;
do not restart unrelated user sessions during deployment.

## Upgrade preflight and evidence

A successful `pi update` installed a newer global runtime while setup's native
patch guard refused its version. `pi --version` still succeeded, but an actual
RPC prompt exited with the lifecycle notification that readiness support was
missing. CLI installation success and guarded T3 compatibility are separate
outcomes.

Check the target runtime's patch compatibility before replacing a working global
installation. Keep a pristine package and qualify a private candidate, then deploy
through `init.sh --pi-delivery` and inspect the selected runtime again. Do not
remove version/hash checks to make an upgrade appear successful. The fallback
package pin does not identify the active global CLI.

Follow [the upgrade runbook](../runbooks/pi-upgrade.md), including its reused
self-reflection method. Record the earlier preventive check and correct any
completion claim that only established package installation. Keep evidence for
static readiness, bundled RPC behavior and actual T3 integration separate.

Pi 1.7.0 qualification retained the readiness semantics and exact hash guards;
source hunk offsets and bundle chunk identities changed. Parent verification
covered the bundled RPC suite, deployment refusal/idempotence and checked delivery.
After `init.sh --pi-delivery`, the selected global runtime passed its static check
and the full RPC suite. Actual T3 0.1.11 leaf, controls, arena, full STOP and
same-thread resume passed against the installed runtime and deployed adapter using
private state and scripted providers. Live inference, GUI behavior and Linux were
not exercised. UI autocomplete/render-width patches remain separately unsupported.

## Full upgrades include every managed runtime patch

A T3-only port was reported as the upgrade while setup still rejected autocomplete
and render-width patches. Reporting those warnings did not satisfy the requested
complete upgrade. Keep the user's capability scope intact: inventory every setup
patch and both global/fallback runtimes before choosing tests, and require each
capability to be patched or verified as supplied upstream. Only the user can
accept an exclusion. A successful RPC receipt is not a whole-installation check.

A clean npm install can hoist agent-core beside coding-agent. Resolve that verified
adjacent scoped package when the nested package is absent; an existing invalid or
symlinked nested package must still refuse. Keep private copies of patched type
assets and test both layouts. The 1.8 distribution does not supply esbuild, so
bundle regeneration uses the repository's explicit development dependency rather
than an incidental compiler bundled by an older fallback.

Ordinary setup must patch the fallback as well as a separately selected global
runtime. A lockfile upgrade reinstalls pristine fallback assets; patching only the
global CLI leaves that fallback unready until a later isolated launch repairs it.
`pi/tests/delivery/both-runtimes.sh` reproduces a fresh fallback plus patched global,
runs real setup twice, and checks both installations after each run.
