# Pi optimization

## Human invariants precede tuning

Root changed reasoning effort despite the human's comparator-matching instruction, aided by a contradictory skill sentence allowing effort tuning. The correction is a top-of-session/resume invariant register with value, human source, effective override/precedence, and proof; every launch checks it and a separate experiment-variable allowlist. Model/provider/auth, effort, human-fixed sampling/token limits, task/grader per comparison, resource/time budgets, required verification/permissions, baseline/fresh-state conditions, and trial budgets remain pinned unless the user explicitly changes them. Missing/ambiguous pins require clarification, not invented defaults. Check recorded actual values after exit. Violations retain grade and spent allowance but are protocol-invalid and excluded from winner selection, without silent exploratory relabeling, promotion, refund, or automatic rerun. Stop launches and seek human direction. The tight loop does not override this gate.

## Applicability precedes attribution

Campaign traces showed four valid Git-task runs using only Bash; one of them exposed fourteen file tools directly. `toolsAdded`/`toolsRemoved` establish declaration changes, not actual use; native tools without `promptSnippet` can be absent from prose tool sections. Inspect declarations and actual calls separately. A raw MCP library fixture proves its own protocol path, not guarded Pi discovery, codemode access, or model use. Do not keep probing a mock harness instead of checking whether the official task exercises the proposed capability.

## Preserve the whole qualified environment

A grader setup failed after image preparation retained package holds. Restoring the original HOLD selections in the subsequent comparison allowed setup to pass. Preserve package-manager selections as well as version pins; restoring `/etc/apt` and package lists while preserving installed versions did not restore the hold selections. Keep this attribution limited to the observed setup correction. Reuse exact qualified image/dependency bundles and repeat broader preflight only when changed inputs or new failures justify it.

## Bound decisions, not just process count

`claude/skills/pi-optimize/` defaults to one attempt at a time. Human-authorized concurrency must have an explicit cap, identical frozen profile across different tasks in a batch, aggregate resource/cost monitoring, and unchanged total/sub-budgets. Root reviews every batch result before choosing another configuration or batch; finishing one attempt does not authorize early slot refill. Concurrent wall time can be confounded by resource contention.

Keep the three-question decision and readiness handoff prompt. Record decision-to-launch gaps and reduce avoidable preparation without weakening identity, grade, or metric checks. Documentation and deeper analysis should not gate an already-ready next cycle.

## Human process corrections change the operating method

Root prioritized a repeat despite explicit config-first direction. Default the next optimization trial to an eligible existing-config change addressing actual trace friction; screen config before prompt changes. Noisy results alone do not justify repeating. Strong-candidate confirmation remains available when necessary and explicitly justified within human guidance, as do human-directed repeats and unchanged new baselines. Preserve all human pins and required verification.

Capture each substantive genuine human process correction in the existing lesson/operating rule and a focused test where appropriate, after visibly correcting affected ledger/history conclusions. Automation/advisory messages are not human instructions. Merge supported guidance rather than accumulating duplicate incident notes; update off the critical path without blocking ready authorized work.

## Prepare launchable cells before batching

Root accepted parallel permission without preparing a second resource-compatible task. Use a bounded approved-benchmark × eligible-config matrix keyed by frozen profile/invariant versions. Reuse valid completed cells, exclude protocol-invalid cells from controls, and record pending source/image qualification and aggregate RAM/CPU/cost fit. Prepare eligible cells before launch so permission is operational, not merely acknowledged. Default the same candidate profile across different tasks; no unqualified cells, exhaustive Cartesian sweep, budget reset, early slot refill, or active-profile change. Root still reviews every batch result before selecting the next batch.

## Apply qualified settings without reopening the experiment

An explicit human request to apply already-qualified saved configuration authorizes the requested deployment, not another benchmark/design round. Reuse frozen artifacts, change only authorized repository settings via existing init, verify deployed values against source, and delegate bookkeeping. `pi/test-setup.sh` previously hardcoded OM enabled and an obsolete model; it now compares source/deployed OM enablement/models, default tools, codemode, native MCP selection and wrapper presence, with isolated matching/mismatching policy fixtures. Source remains authoritative across either enabled state. This is configuration deployment proof, not runtime capability or performance proof.

## Audit saved usage before tuning

Two regressions multiplied root-session cost about twentyfold per call and were
visible only in saved session usage, not in any benchmark. An ephemeral context
message broke provider cache continuation ([task cues](pi-task-cues.md)). Disabling
observational memory removed the only Astra compaction threshold, so fallback
compaction moved to the context window minus `compaction.reserveTokens`, well past
the 272,000-token point where Codex doubles Astra's fresh and cached rates.
Earlier reasoning that the cue's overhead was minimal measured its size, not its
effect on caching.

After changing extensions, compaction, memory or model windows, read per-call
`usage` from recent root session files: cache-read share by day, context size per
call, and `tokensBefore` on compaction entries. Compare against the days before
the change. A setting that owns a threshold can be the only thing holding it;
check what takes over when it is disabled. The Astra window in `pi/agent/models.json`
now sets the fallback start point, and `pi/test-setup.sh` checks that it stays below
the double-rate tier. Cost figures in session files are API-price estimates, not
subscription billing. The expected recovery to earlier per-call cost is an estimate
until a long root session is measured after deployment.

## Self-chosen command timeouts cost long builds

On two long build tasks the solver set a 200-second timeout on an install or build
step with nothing in the instructions suggesting that value. The step was killed
and run again, costing about 200 seconds each time. Earlier advice to "choose a
timeout that allows the build to finish" had left the model choosing 120 seconds.
A firm rule in `pi/agent/AGENTS.md` (never set a timeout on build, install or
test-suite commands; log their output; timeouts only for quick inspections) was
followed exactly in both trials: no step killed, 694s to 529s on one task and
1,301s to 1,200s on the other, official grade unchanged. Accepted tradeoff: a
command that truly hangs runs until the surrounding limit. Evidence is one pair
per task, and the second ran beside image builds.

When a run is slower than a reference at similar call counts, list each command's
duration, timeout and error flag before looking at prompts or tools. Separate
startup from working time as well: the launcher's setup took about 19 seconds in
emulated benchmark containers and 1.4 seconds on the host.

## Verification and limits

Make preflight assertions control the command's exit status. A compound Docker
probe ended in a success message, masking possible earlier assertion failures.
Enforce `set -e` or explicit conditional exits inside the container shell, then
preserve the actual output and exit. Rechecking the frozen images confirmed the
expected runtime; the defect was in the observation method, not installation.

Check observation freshness before interpreting a quiet log as idle execution.
The benchmark's stdout filtering pipeline can buffer events, so its last visible
assistant-start event does not establish that the assistant is still generating.
Use native session timestamps and completed tool records to assess intervals;
distinguish unknown provider/generation time from gaps in log delivery. Do not
infer a reasoning loop from absent live output.

Reusing a frozen profile proves input identity, not compliance with the current
campaign protocol. Before admitting it, check effective instruction metadata as
well as settings. An inherited solver skill still said "Must always apply" despite
the solver-specific exception. Preserve the old artifact and charge, record the
qualification correction, and reject that metadata in the next launcher. Keep
orchestrator policy unchanged; do not infer a runtime role from the benchmark's
task scope. A negative check against the inherited copy and a positive check
against the corrected isolated copy cover this failure without model calls.

Keep the active checklist authoritative when the user retires an experiment family. Remove its pending variants from the queue, preserve unfavorable evidence, and distinguish a user-directed exclusion from proof that every component is harmful. Completion of one requested experiment is a decision checkpoint, not an automatic stop when the user has authorized continued exploration.

Qualify stateful tracking tools before measuring their effect on prioritization. The upstream TODO example returned shallow snapshots and restored their objects by reference; toggling an item changed earlier live session history while the saved JSONL retained the original value. A private copy fixed this by copying scalar task objects at both boundaries. The useful regression compares actual CLI live history with durable history, then exercises restart and immediate mutation after reconstruction. Scripted provider fixtures prove state and transport behavior, not model focus or performance. Keep local workflow grades separate from official benchmark scores.

Evaluate tools and settings for their intended task horizon. Bounded tasks can measure overhead while missing benefits during sustained work. When minimal overhead is acceptable to the user, lack of a speedup does not justify removal; require relevant evidence of worse sustained focus, completion, recovery or required verification against a valid baseline. Preserve correctness and state-integrity checks. Distinguish provisional retention with unproven benefit from a demonstrated gain. Record actual calls, context use and unfinished obligations; elapsed compilation time alone is not a long-context test. Check existing configuration before building automatic activation, whose complexity can cost more than small overhead. Schema characters are not a token or latency measurement.

Shorter instructions need semantic review as well as size checks. Compression can
broaden a restriction accidentally: a rule about search/fetch providers must not
become a prohibition on all hosted services. Map retained obligations before
freezing a candidate, verify the actual delivered prompt, and compare initial
input separately from whole-task calls and tokens. A smaller initial context did
not consistently reduce total work in matched trials. Equal test counts also hid
different exercised paths; inspect coverage rather than assuming equivalence.
Describe how to discover mutable configuration instead of copying enabled states
or model defaults into prose that can become stale.
Report constraint compliance and smaller context separately from task quality.
A proxy improvement does not outweigh adverse end-to-end results. Check whether
verification assertions propagate failure; an unconditional success message and
a zero final shell exit can conceal an earlier failed assertion.

Run `bash claude/test-pi-optimize.sh` for source-guidance contracts, isolated seeding, selected-Pi parser/catalog filtering, customization preservation, and archive/reseed behavior. It makes no paid model calls and launches no benchmark. It cannot prove live-model adherence, universal package behavior, task-level causality, or a performance gain. Private campaign logs retain incident-specific evidence; committed guidance contains only reusable corrections. Deployment remains through the existing `init.sh` path after source review.

## Qualify upstream replacements before carrying a patch forward

Pi 1.8 supplies `asciiVisibleWidth` in both bundled and native TUI code. Reapplying
the old styled-ASCII rewrite is unnecessary. `render-width.sh` accepts only the
verified upstream hashes, including the autocomplete-patched bundle, without
changing width code. Unknown assets still fail qualification.

`test-render-width.sh` removes only the fast path in a private reference and
compares real width outputs and segmentation counts against upstream. It checks
both native and bundled code, Unicode behavior, hash refusal and autocomplete
composition. Run the fullscreen streaming/resize test as well; width equivalence
alone does not prove terminal rendering or draft preservation.
