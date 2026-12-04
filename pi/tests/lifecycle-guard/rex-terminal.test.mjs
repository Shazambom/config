import test from 'node:test';
import assert from 'node:assert/strict';
import { once } from 'node:events';
import { mkdtemp, mkdir, copyFile, readFile, writeFile, rm } from 'node:fs/promises';
import { existsSync } from 'node:fs';
import { join } from 'node:path';
import { tmpdir } from 'node:os';
import { createJiti } from 'jiti';
import { createEventBus } from '@earendil-works/pi-coding-agent';

// The real extension decides, before claim(), whether this runtime is a Rex
// terminal. A recording helper captures the claim; a rex shim answers the
// block-ownership probe with this process's PID and logs every call.
const block = 'block:11111111-2222-3333-4444-555555555555';
const key = Symbol.for('portable-pi.session-lifecycle');
const managed = ['PI_CODING_AGENT_DIR', 'PI_LIFECYCLE_OWNER', 'CONFIG_PI_HOME', 'HOME', 'PATH', 'TMUX', 'TMUX_PANE', 'REX_BLOCK', 'REX_SERVER', 'REX_BIN_DIR'];

async function claimedTerminal({ settings, managedSettings, homeSettings, worker = false, withHelper = true }) {
  const root = await mkdtemp(join(tmpdir(), 'pi-rex-terminal-'));
  const saved = Object.fromEntries(managed.map(name => [name, process.env[name]]));
  const agentDir = join(root, 'role', 'agent');
  const calls = join(root, 'rex-calls');
  const claim = join(root, 'claim.json');
  let child;
  try {
    for (const dir of [join(agentDir, 'lifecycle'), join(root, 'managed', 'agent'), join(root, 'home', '.pi', 'agent'), join(root, 'bin')]) {
      await mkdir(dir, { recursive: true });
    }
    for (const [dir, value] of [[agentDir, settings], [join(root, 'managed', 'agent'), managedSettings], [join(root, 'home', '.pi', 'agent'), homeSettings]]) {
      if (value !== undefined) await writeFile(join(dir, 'settings.json'), JSON.stringify(value));
    }
    for (const name of ['session-lifecycle.ts', 'owner-client.mjs', ...(withHelper ? ['rex.mjs'] : [])]) {
      await copyFile(new URL(`../../agent/lifecycle/${name}`, import.meta.url), join(agentDir, 'lifecycle', name));
    }
    await writeFile(join(agentDir, 'lifecycle', 'supervisor.mjs'), `
import { writeFileSync } from 'node:fs';
process.on('message', message => {
  if (message.type === 'release') process.exit(0);
  if (message.type === 'claim') {
    writeFileSync(${JSON.stringify(claim)}, JSON.stringify(message));
    process.send({ type: 'owned', sessionFile: message.file, generation: 'fixture' });
  }
});
`);
    await writeFile(join(root, 'bin', 'rex'), `#!/bin/sh\necho "$*" >> ${JSON.stringify(calls)}\nprintf '{"child":{"pid":%s}}\\n' ${process.pid}\n`, { mode: 0o700 });
    for (const name of managed) delete process.env[name];
    Object.assign(process.env, {
      PI_CODING_AGENT_DIR: agentDir,
      CONFIG_PI_HOME: join(root, 'managed'),
      HOME: join(root, 'home'),
      PATH: `${join(root, 'bin')}:${saved.PATH}`,
      REX_BLOCK: block,
    });
    if (worker) process.env.PI_LIFECYCLE_OWNER = JSON.stringify({ pid: process.pid });
    const handlers = {};
    const pi = { events: createEventBus(), on: (name, handler) => { handlers[name] = handler; }, registerCommand() {}, sendUserMessage() {} };
    const ctx = { mode: 'tui', hasUI: true, sessionManager: { getSessionFile: () => join(root, 'session.jsonl') },
      ui: { setWidget() {}, setStatus() {}, notify() {} }, shutdown() {}, abort() {} };
    (await createJiti(import.meta.url).import(join(agentDir, 'lifecycle', 'session-lifecycle.ts'))).default(pi);
    await handlers.session_start({ reason: 'startup' }, ctx);
    child = globalThis[key]?.child;
    assert.equal(globalThis[key]?.mode, 'owned');
    return { terminal: JSON.parse(await readFile(claim, 'utf8')).terminal, probed: existsSync(calls) };
  } finally {
    // The extension unrefs its helper; hold it until its exit is observed.
    if (child?.connected) { child.ref(); const exited = once(child, 'exit'); child.send({ type: 'release' }); await exited; }
    delete globalThis[key];
    for (const name of managed) {
      if (saved[name] === undefined) delete process.env[name]; else process.env[name] = saved[name];
    }
    await rm(root, { recursive: true, force: true });
  }
}

test('a verified Rex block is tagged before claim', async () => {
  assert.deepEqual(await claimedTerminal({ settings: { terminalMux: 'rex' } }), { terminal: { mux: 'rex', block }, probed: true });
});

test('a managed worker also records its Rex block', async () => {
  const { terminal } = await claimedTerminal({ settings: { terminalMux: 'auto' }, worker: true });
  assert.deepEqual(terminal, { mux: 'rex', block });
});

test('terminalMux tmux makes zero Rex calls and never loads the Rex helper', async () => {
  for (const settings of [{ terminalMux: 'tmux' }, { terminalMux: null }, { terminalMux: 'Rex' }]) {
    assert.deepEqual(await claimedTerminal({ settings, managedSettings: { terminalMux: 'rex' }, withHelper: false }), { terminal: undefined, probed: false });
  }
});

test('an agent directory without terminalMux falls back to the managed default, never the host home', async () => {
  assert.deepEqual(
    await claimedTerminal({ settings: {}, managedSettings: { terminalMux: 'rex' }, homeSettings: { terminalMux: 'tmux' } }),
    { terminal: { mux: 'rex', block }, probed: true });
  assert.deepEqual(
    await claimedTerminal({ managedSettings: { terminalMux: 'tmux' }, homeSettings: { terminalMux: 'rex' }, withHelper: false }),
    { terminal: undefined, probed: false });
});
