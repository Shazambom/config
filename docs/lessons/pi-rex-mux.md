# Pi Rex terminal multiplexer lessons

Read this before changing `terminalMux`, the Rex subagent backend, Rex session
supervision, or the Rex test lab. The work used Rex 1.0.1 and Pi 1.8.0 on macOS.

- Launcher selection: `pi/terminal-mux.sh`, used by `pi.sh`, `init.sh`, `pi/setup.sh`.
- Subagent backend: `mux.ts` in `pi/patches/interactive-subagents.patch`. It
  dispatches by surface id (`block:` is Rex, `%` is tmux). `tmux.ts` keeps zero
  relative imports so the capacity tests can load it alone.
- Session lifecycle: `pi/agent/lifecycle/rex.mjs`, loaded by `supervisor.mjs`
  and `session-lifecycle.ts` only when a Rex terminal is in play.
- Lab: `pi/tests/rex/lab.sh` starts a private Rex server on a short socket path
  with its own HOME, and `app-client.mjs` attaches a real `kind: "app"` client.

Do not hand-edit `pi/upstream/`. Apply the patch to the pinned source in a
scratch checkout, edit there, regenerate the patch with `git diff`, and run
`bash pi/upstream.sh`.

## What a code review found after every acceptance test passed

The first implementation passed its own suites. An independent review then
confirmed twenty defects. The ones worth remembering:

- **A sync call wrapped in `async` still blocks.** Receipt-less polling (Claude
  children) read the Rex screen with `execFileSync` inside an `async` arrow. Every
  tick froze the parent Pi, for up to six seconds if Rex stalled. Use `execFile`.
  The regression test pauses the lab server with `SIGSTOP` and measures the
  longest event-loop stall while polling.
- **`access(X_OK)` succeeds on directories.** A `rex/` folder on `PATH` or in
  `REX_BIN_DIR` was taken for the CLI, while Bash's `type -P` skipped it, so the
  launcher and the extension disagreed. Check `isFile()` as well.
- **Rex child blocks inherit the server's environment, not the parent Pi's.**
  Anything a nested launch needs must be exported by the launch script. `PATH`
  was carried; `REX_BIN_DIR` and `CONFIG_PI_HOME` were not. Search credentials
  stay out on purpose, because launch scripts are written mode 0755.
- **Setting fallback must follow the managed home.** `mux.ts` and
  `session-lifecycle.ts` fell back to `~/.pi/agent/settings.json` whenever
  `CONFIG_PI_HOME` was unset in the process, so an isolated run could read the
  host's setting. Both now read the active agent directory, then
  `${CONFIG_PI_HOME:-~/.pi}/agent`, which is the directory `pi.sh` launches with.
  An explicit key, including `null` or an invalid value, is final and means tmux.
- **Dynamic imports need the same failure path as the code they feed.** The
  supervisor awaited `import('./rex.mjs')` outside its `try` under a
  fire-and-forget call. A missing helper crashed it without a failure message or
  a lease release.
- **Equal timeouts race.** The Rex CLI `--timeout` matched Node's `execFile`
  timeout, so a real timeout could surface as a generic failure. The CLI deadline
  is now longer, so Node's kill decides the classification.
- **Managed workers need a location too.** Skipping Rex tagging for workers left
  their owner record without a location, so a second open showed "location
  unavailable" and could not navigate. The supervisor already skips detach
  monitoring for workers; tagging is independent of monitoring.
- **A changed launcher can hollow out an old assertion.** `pi.sh` began passing
  `--pi-no-terminal` on every launch, which made "headless skipped terminal
  setup" true by construction. Assert the effect (the setup log stays empty),
  not the flag.
- **Tests inherit the operator's terminal.** Lifecycle unit tests cleared `TMUX`
  but not `REX_BLOCK`, so running them inside Rex probed the live block. Clear
  `REX_BLOCK`, `REX_SERVER` and `REX_BIN_DIR` too, and pin `terminalMux` in any
  test that drives tmux panes from deployed settings.

## Testing rules that held up

- Test the conflict menu through a real Pi. The helper-level test imported
  `rex.mjs` directly and never ran the menu, the owner probes, or the shutdown.
  `pi/test-rex-e2e.sh` now opens the owned session from a second Pi, reads the
  menu from `rex capture`, and chooses with `rex send-key`.
- Mutate before trusting a new test that passed on its first run. Each added
  regression test was run against a deliberately broken copy of the fix and
  failed for the stated reason.
- The lab socket path must stay under the 104-byte `sun_path` limit, and the lab
  HOME must sit outside the developer's home, or Pi finds `~/.pi` as an
  untrusted ancestor project.
- `rex block call -b <block> process` gives the block's root PID. Ownership is
  proven by walking this process's parents to that PID, never by trusting
  `REX_BLOCK` alone. A foreign live block must fail the check.
- Block absence is only `target.resolve` returning `not_found`. A CLI error or a
  paused server is uncertainty, not exit.

## Copy and status in Rex

- A first hand test of "the Rex integration" ran entirely in tmux: `terminalMux`
  was `tmux`, so `pi` started tmux inside the Rex window. Check the session's
  owner record (`location`) before believing a Rex test exercised Rex.
- Pi reports program status (OSC 7501) only after the terminal answers its
  support query. tmux swallows both, so Rex shows nothing for Pi inside tmux.
- Cmd+C did not copy from Pi in Rex. Pi's fullscreen mode owns the highlight and
  copies on a `super+c` key event; Rex keeps Cmd+C for its native copy, which has
  no selection. `rex/rex.lua` handles Cmd+C in a config action: while the
  block's program status names `pi` it writes `CSI 99;9u` into the block with
  the terminal `write` method, otherwise it queues the client's `pane.copy`.
- Two earlier versions loaded cleanly, passed a decision-only test and did not
  copy for the user: queuing the client's `pane.send_key { key = "cmd+c" }`,
  and a function binding that returned false so Rex would pass the key through.
  Neither delivery was ever observed. Writing the bytes server-side was, in the
  real app: a system-level Cmd+C in a pane reporting `app=pi` produced exactly
  `CSI 99;9u`, and Cmd+A then Cmd+C in a plain pane put its text on the
  clipboard. Copying a real Pi highlight this way was left for the user to confirm.
- Driving the real Rex app from a script: System Events keystrokes need
  Accessibility permission for the host app; the app shows Rex "windows" as
  tabs of one OS window, so `rex run` without `--split` lands in a tab that is
  not visible and keys go to whatever pane is; split below the visible block,
  then check frontmost app and focused block immediately before each key. Two
  unguarded letters were typed into the user's own session before this was
  understood. `rex -C <app> do …` is refused unless Remote Control is on.
- `rex.log` in a key-triggered action is not in `rex server logs`. A temporary
  `rex.exec` append to a file showed that a real key press runs the bound action
  with `origin = "key"` and the focused `block_id`.
- Rex API facts that were not obvious: a config action cannot call a client
  action directly, it queues one with `rex.client.queue` from inside
  `rex.action`; `rex.block.call` needs a block in context, so a CLI test must
  pass `rex do <action> -b <block>`; `dofile` works in `init.lua`.
- The user asked for Ctrl+C at first, then corrected it: follow the macOS
  defaults. Cmd+C copies, Ctrl+C interrupts. Do not make Ctrl+C copy.

## Verify

```
bash rex/test.sh
bash pi/tests/rex/lab.sh self-test
bash pi/test-rex-subagents.sh
bash pi/test-rex-lifecycle.sh
bash pi/test-rex-e2e.sh
node --test pi/tests/lifecycle-guard/rex-terminal.test.mjs pi/tests/lifecycle-guard/monitor.test.mjs
bash pi/test-command.sh
```

The Rex suites need the Rex CLI and report `BLOCKED` without it.

## Not proven

- Everything above ran against a headless private server with a scripted app
  client. Behavior in the Rex desktop app (real windows, focus, resize, quitting
  the app) has not been checked by hand.
- No automated test presses a key in the Rex app. `rex/test.sh` proves the
  decision and the bytes written; the app-level checks above were run by hand
  through System Events and are not repeatable in CI.
- Linux is untested. Rex discovery falls back to a macOS application path.
- Rex 1.0.1 has no tail read: `rex capture` and the block `format` method both
  return the whole scrollback. A child without an exit receipt (Claude CLI) is
  polled by capturing all of it each second, and past Node's 1 MiB `execFile`
  buffer the screen sentinel stops being seen. The Stop-hook sentinel file still
  ends the wait. Giving those children an exit receipt would remove the read.
- Each child with an exit receipt runs one `target.resolve` per poll tick. That
  was left unbatched; it matches the per-tick cost of the tmux backend.
- `auto` mode inside a Rex block it cannot verify repeats the ownership probe
  for each mux call while refusing a launch (three in total). Left as is: it
  only affects that refusal path.
