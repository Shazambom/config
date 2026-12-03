# Upgrade Pi and its custom integrations

Run commands from this repository's root. Pi's global runtime updates separately
from the fallback runtime and extensions pinned in `pi/package-lock.json`.
An upstream release is not automatically compatible with our native patches.
A complete upgrade covers both runtimes and every managed integration, not just
T3. Do not mark it complete while setup reports an unsupported custom patch.
Only an explicit user instruction can exclude a capability from this scope.

Read [RPC readiness lessons](../lessons/pi-rpc-readiness.md),
[T3 integration lessons](../lessons/pi-t3-integration.md), and
[delivery lessons](../lessons/pi-delivery.md) before porting a release.

## Record the starting point

```bash
git status --short
source pi/command-path.sh
cli="$(pi_real_command "$(command -v pi)")"
package="${cli%/dist/bundle/cli.js}"
[[ "$package" != "$cli" ]] || { echo 'Inspect this CLI layout before proceeding'; exit 1; }
work="$(mktemp -d "${TMPDIR:-/tmp}/pi-upgrade.XXXXXX")"
chmod 700 "$work"
printf '%s\n' "$cli" > "$work/previous-cli.txt"
"$cli" --version > "$work/previous-version.txt"
bash pi/rpc-readiness.sh "$package" --check-json > "$work/previous-readiness.json"
```

If the readiness check fails, record the failure. Do not call that installation a
known-good rollback target. Preserve unrelated repository edits. Record the target
release, installed T3 version, required features and any accepted exclusions.
Never copy credentials or user histories into evidence or commits.

## Qualify the release before replacing a working installation

Inspect the target's release notes and shipped API documentation. Obtain a pristine
package in private temporary storage, with its matching dependencies, using the
repository's installation conventions. Do not replace the working global CLI just
to discover whether a release is compatible. A private candidate is a test fixture,
not a second user installation.

For a runtime already installed, make a private runnable candidate with:

```bash
bash pi/tests/rpc-readiness/copy-package.sh "$package" "$work/candidate"
```

The copier gives patched dependency assets their own files. Never patch through a
`node_modules` symlink into the installed runtime. Keep a separate pristine copy
for comparisons and bundle generation.

1. Reproduce the failure through the actual bundled CLI or guarded launch path.
   Save the failing command, exit status and output.
2. Compare the upstream implementation with the intent of
   `pi/patches/rpc-readiness.patch`. Check command admission, session replacement,
   cancellation, command-owned tool execution and settlement ordering. An applying
   hunk is not proof that the lifecycle contract still holds.
3. Port source hunks and regenerate `rpc-readiness-bundle.json` with
   `pi/tests/rpc-readiness/build-bundle.mjs`. Its arguments are pristine package,
   patched candidate, output JSON and a package supplying esbuild. Review bundled
   free identifiers and method boundaries; compiler output can rename locals.
4. Update the exact version, package identity, asset paths and original/patched
   hashes in `pi/rpc-readiness.sh`, along with affected fixtures. Keep unknown,
   mixed, modified and symlinked assets refusing mutation. Never make a future
   version pass by removing the guard or substituting a wildcard.
5. Qualify autocomplete and render-width behavior in both the bundled CLI and
   extension-resolved native TUI. Upstream may already implement an optimization;
   verify its behavior and exact assets rather than reapply an obsolete patch.
   RPC support alone is not a completed upgrade.
6. Align the fallback Pi dependency and lockfile with the qualified release for a
   full upgrade. Verify normal npm dependency hoisting, pinned-policy checks, and
   maintenance compiler availability. Do not bump unrelated extension pins merely
   to silence warnings; test their compatibility with the selected runtime.

Use the repository's explicit esbuild development dependency for bundle
regeneration if the target no longer ships that compiler. Keep temporary evidence out of Git.

## Verify before deployment

Keep a short coverage table for the global runtime, fallback runtime, autocomplete,
render width, RPC/T3, Vim/selection/scrolling, diff/review, quotas, workflow,
lifecycle, subagents/memory and wakeups. Record the actual CLI or SDK path for each
check. A test that silently selects the old fallback is not latest-release proof.
Run setup twice in a private repository with clean locked dependencies before
promoting either runtime. Check all patch combinations and unknown-asset refusal.

Run `pi/test-path-completion.sh` with `PI_PATH_CLI` set to the candidate executable,
`pi/test-render-width.sh` and `pi/test-render-stability.sh` against the candidate
package. Include the extension-resolved editor as well as the native bundle.
Preserve Vim-on/off, delayed completion, ASCII/Unicode width and resize coverage.

Run the candidate through the bundled runtime tests, not only source assertions:

```bash
bash pi/rpc-readiness.sh "$work/candidate" --check
bash pi/test-rpc-readiness.sh "$work/candidate/dist/bundle/cli.js" \
  > "$work/rpc-runtime.log" 2>&1
bash pi/test-command.sh > "$work/command.log" 2>&1
bash pi/test-launch-args.sh > "$work/launch-args.log" 2>&1
```

Also run `pi/tests/rpc-readiness/deployment.sh` and `pi/test-delivery.sh`. These
fixtures resolve the active installed CLI; verify that it is the intended release
before interpreting their results. They must cover check-only behavior,
idempotence and refusal without mutation, including an installation under a Git
root. Never claim candidate coverage from tests that selected another runtime.

Run `pi/test-t3-adapter.sh` against the pinned, patched subagent source and candidate
CLI. Cover native leaf, shipped-profile resume, arena and cancellation. On macOS,
run `pi/test-t3-runtime.sh` with the installed T3 app and private credential-free
settings pointing at the candidate lifecycle and adapter. Include leaf, arena and controls so steering receipts and question answers are
exercised, plus resume or stop checks affected by the upstream changes. Follow
[`pi/tests/t3-runtime/README.md`](../../pi/tests/t3-runtime/README.md) for exact
arguments and fixture requirements.

A baseline parent-only reply does not prove child delegation. Check the actual
model input, native completion delivery, tool outcomes and process cleanup. These
tests use scripted providers; report live-model or GUI behavior as unverified
unless separately exercised. Get an independent review of the diff and inspect
its findings before deployment.

## Install, deploy and check the selected runtime

Only after qualifying the target, update the global runtime through its existing
installation manager. For the repository's npm-backed global installation:

```bash
pi update > "$work/update.log" 2>&1
```

This selects the latest upstream release at execution time, not necessarily the
release just tested. Resolve the executable again and compare its version with
the qualified target. If they differ, stop and qualify the actual version or use
the installation manager's exact-version route. Do not run `--all` or
`--extensions` unless extension updates are part of the task.

Deploy repository-owned changes through init, never by editing `~/.pi/agent` or
the global package by hand:

```bash
./init.sh --pi-delivery "$work/delivery.json" > "$work/deploy.log" 2>&1
source pi/command-path.sh
cli="$(pi_real_command "$(command -v pi)")"
package="${cli%/dist/bundle/cli.js}"
"$cli" --version
bash pi/rpc-readiness.sh "$package" --check-json > "$work/installed-readiness.json"
bash pi/test-rpc-readiness.sh "$cli" > "$work/installed-rpc.log" 2>&1
```

Inspect every exit status, the receipt, and setup warnings. Any unsupported patch
warning means a complete upgrade has not finished. Setup exit zero alone is insufficient;
ordinary setup may warn and continue without RPC readiness. The delivery receipt
proves static artifact checks only. Rerun the native T3 path against the deployed
runtime and matching deployed adapter before calling T3 working.

Start a fresh Pi/T3 session to load native changes. `/reload` cannot replace code
already loaded by the process. Do not restart unrelated sessions automatically.
Offer `/diff` for production-focused review and report the evidence directory,
versions, tested paths, remaining warnings and unverified behavior.

## Failure and recovery

Keep the current working installation if preflight fails. If an update has already
replaced it, stop new guarded T3 launches and inspect the failed artifacts. Do not
relax readiness checks or repeatedly rerun setup without diagnosing the failure.

Restore a recorded, previously verified runtime through the same installation
manager and exact version, then rerun `./init.sh --pi-delivery` with a new receipt
path. Verify that the repository patch manifest supports that restored version;
rolling back the npm package alone may not restore compatibility. Restore only the
relevant repository patch changes if needed, preserving unrelated work. Repeat
the installed readiness and runtime checks before resuming T3. Never overwrite an
old receipt or relabel failed evidence as success.

## Self-reflection and improvement

Reuse the method from
[Pi optimization's self-reflection section](../../claude/skills/pi-optimize/references/lessons.md#self-reflection-method)
and the reflection fields in its
[runbook template](../../claude/skills/pi-optimize/references/runbook.md#one-trial-record-per-attempt-next-cycle-only-after-root-decides).
Keep this brief after each upgrade, unexpected check or human correction:

- **What could I have done better?** Name the assumption, missed evidence or
  instruction, earlier preventive check, confidence error or premature stop.
- **Correct the record.** State which earlier conclusion was wrong and what the
  evidence now shows. A surprising result alone does not establish its cause.
- **Make the next upgrade better.** Record a concrete next-time action and how to
  verify it. Separate a transferable decision principle from Pi-specific API,
  bundle and lifecycle details. Mark an unknown cause as unknown.
- **Retain only supported lessons.** Refine the relevant record under
  `docs/lessons/` and its `CLAUDE.md` index if needed. Merge duplicates and retire
  disproven advice rather than adding an incident diary. Add a focused regression
  when the failure warrants one; do not invent a lesson or expand scope.

Record in the private upgrade evidence:

```text
Observed outcome and evidence:
What I could have done better:
Earlier preventive check:
Correction to a prior claim, if any:
Verified improvement / regression test:
Remaining uncertainty and next action:
Reusable lesson updated, or no update warranted:
```

Keep private paths, transcripts and credentials out of committed lessons. Reflection
must not delay reporting a known result or imply that untested changes are approved.
