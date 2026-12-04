// Rex subagent backend boundary tests (layout, bursts, capacity, ownership,
// real child CLI completion, steering, ask_question + native OSC 7501).
// Invoked inside a real Rex lab block by pi/test-rex-subagents.sh.
import assert from 'node:assert/strict';
import { createServer } from 'node:http';
import { EventEmitter } from 'node:events';
import { execFileSync, spawn } from 'node:child_process';
import { appendFileSync, existsSync, mkdirSync, readFileSync, realpathSync, rmSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { createRequire } from 'node:module';
import { pathToFileURL } from 'node:url';
import { createJiti } from 'jiti';

const log = msg => {
  if (process.env.REX_LOG_FILE) appendFileSync(process.env.REX_LOG_FILE, `${msg}\n`);
  console.log(msg);
};

const [source, lab, mode] = process.argv.slice(2);
const rexBin = process.env.REX_LAB_BIN;
assert(rexBin, 'REX_LAB_BIN required');

const rex = (...args) =>
  execFileSync(rexBin, ['--autostart=false', '--timeout', '5s', ...args], {
    encoding: 'utf8',
    stdio: ['ignore', 'pipe', 'pipe'],
  }).trim();

let root = dirname(realpathSync(process.env.REX_TEST_CLI));
while (
  !existsSync(join(root, 'package.json')) ||
  JSON.parse(readFileSync(join(root, 'package.json'), 'utf8')).name !== '@earendil-works/pi-coding-agent'
) {
  assert.notEqual(root, dirname(root));
  root = dirname(root);
}
const require = createRequire(join(root, 'package.json'));
const resolvePkg = name => {
  if (name === '@earendil-works/pi-coding-agent' || name === '@earendil-works/pi-ai') {
    const dir = name.endsWith('/pi-coding-agent') ? root : join(root, 'node_modules', name);
    return join(dir, JSON.parse(readFileSync(join(dir, 'package.json'), 'utf8')).exports['.'].import);
  }
  return require.resolve(name);
};

const jiti = createJiti(import.meta.url, {
  alias: Object.fromEntries(
    [
      ['@mariozechner/pi-tui', '@earendil-works/pi-tui'],
      ['@mariozechner/pi-coding-agent', '@earendil-works/pi-coding-agent'],
      ['@mariozechner/pi-ai', '@earendil-works/pi-ai'],
      ['@sinclair/typebox', 'typebox'],
    ].map(([a, b]) => [a, resolvePkg(b)]),
  ),
});

const mux = await jiti.import(join(source, 'pi-extension/subagents/mux.ts'));
const team = await jiti.import(join(source, 'pi-extension/subagents/team.ts'));
const parentBlock = process.env.REX_BLOCK;
assert(parentBlock && parentBlock.startsWith('block:'), 'Must run inside a real Rex lab block');

function collectLeaves(node, out = []) {
  if (!node) return out;
  if (node.block_id) out.push(node);
  if (node.split) {
    collectLeaves(node.split.before, out);
    collectLeaves(node.split.after, out);
  }
  return out;
}

function viewLayout() {
  const view = JSON.parse(rex('api', 'call', '-s', parentBlock, 'session.view', '{}'));
  const win = view.windows.find(w => w.window_id === view.active_window_id) ?? view.windows[0];
  const leaves = collectLeaves(win.layers[0].layout);
  return { win, leaves };
}

if (mode === 'capacity') {
  // Server started with --max-panes 5 (1 parent + 4 children).
  assert.equal(mux.muxName(), 'rex');
  assert.equal(mux.isMuxAvailable(), true);
  const created = [];
  for (let i = 0; i < 4; i++) created.push(mux.createSurface(`cap-${i}`));
  assert.throws(
    () => mux.createSurface('cap-overflow'),
    err => {
      const parsed = JSON.parse(err.message);
      assert.equal(parsed.code, 'REX_PANE_CAPACITY');
      assert.equal(parsed.launched, false);
      assert.equal(parsed.queued, false);
      assert.equal(parsed.retryable, true);
      return true;
    },
  );
  // Free one slot and verify retry succeeds.
  mux.closeSurface(created.pop());
  const retried = mux.createSurface('cap-retry');
  assert.match(retried, /^block:/);
  created.push(retried);
  for (const b of created) mux.closeSurface(b);
  log('PASS: Rex --max-panes 5 structured REX_PANE_CAPACITY refusal and retry after close');
  process.exit(0);
}

// ── 1. Ownership, role-local fallback, and terminalMux="tmux" zero-call control ──
{
  assert.equal(mux.muxName(), 'rex', 'expected muxName() === "rex" when terminalMux="rex"');
  assert.equal(mux.isMuxAvailable(), true, 'expected isMuxAvailable() === true in owned Rex block');

  // Foreign live block (created in a second session) must fail ancestry proof.
  const foreignBlock = process.env.REX_FOREIGN_BLOCK;
  assert(foreignBlock && foreignBlock.startsWith('block:'));
  const savedBlock = process.env.REX_BLOCK;
  process.env.REX_BLOCK = foreignBlock;
  assert.equal(mux.isMuxAvailable(), false, 'foreign live REX_BLOCK must not verify ownership');
  process.env.REX_BLOCK = savedBlock;

  // Non-TTY stdout must refuse Rex surface operations.
  const origIsTTY = process.stdout.isTTY;
  Object.defineProperty(process.stdout, 'isTTY', { value: false, configurable: true });
  assert.equal(mux.isMuxAvailable(), false, 'non-TTY stdout must refuse Rex');
  Object.defineProperty(process.stdout, 'isTTY', { value: origIsTTY, configurable: true });

  // Role-local PI_CODING_AGENT_DIR without terminalMux falls back to ~/.pi/agent/settings.json when CONFIG_PI_HOME is unset.
  const roleDir = join(lab, 'role-agent');
  mkdirSync(roleDir, { recursive: true });
  writeFileSync(join(roleDir, 'settings.json'), JSON.stringify({ defaultModel: 'test' }));
  const fallbackDir = join(process.env.HOME, '.pi', 'agent');
  mkdirSync(fallbackDir, { recursive: true });
  writeFileSync(join(fallbackDir, 'settings.json'), JSON.stringify({ terminalMux: 'rex' }));
  const savedAgentDir = process.env.PI_CODING_AGENT_DIR;
  const savedConfigHome = process.env.CONFIG_PI_HOME;
  delete process.env.CONFIG_PI_HOME;
  process.env.PI_CODING_AGENT_DIR = roleDir;
  assert.equal(mux.muxName(), 'rex', 'role-local settings.json without terminalMux must fall back to ~/.pi/agent/settings.json');

  // Under CONFIG_PI_HOME the fallback is the managed $CONFIG_PI_HOME/agent, never the host ~/.pi.
  const managedHome = join(lab, 'managed-home');
  mkdirSync(join(managedHome, 'agent'), { recursive: true });
  process.env.CONFIG_PI_HOME = managedHome;
  for (const [managedMux, hostMux] of [['rex', 'tmux'], ['tmux', 'rex']]) {
    writeFileSync(join(managedHome, 'agent', 'settings.json'), JSON.stringify({ terminalMux: managedMux }));
    writeFileSync(join(fallbackDir, 'settings.json'), JSON.stringify({ terminalMux: hostMux }));
    assert.equal(mux.muxName(), managedMux, 'role-local settings.json without terminalMux must fall back to $CONFIG_PI_HOME/agent');
  }
  process.env.PI_CODING_AGENT_DIR = savedAgentDir;
  if (savedConfigHome !== undefined) process.env.CONFIG_PI_HOME = savedConfigHome;
  else delete process.env.CONFIG_PI_HOME;

  // A directory named rex in REX_BIN_DIR and ahead on PATH must not shadow the executable.
  const shadowBin = join(lab, 'shadow-bin');
  mkdirSync(join(shadowBin, 'rex'), { recursive: true });
  const savedPath = process.env.PATH;
  const savedBinDir = process.env.REX_BIN_DIR;
  process.env.PATH = `${shadowBin}:${savedPath}`;
  process.env.REX_BIN_DIR = shadowBin;
  assert.equal(mux.isMuxAvailable(), true, 'a rex/ directory must not be taken for the rex CLI');

  // terminalMux="tmux" + live owned REX_BLOCK must make zero rex calls.
  const tmuxDir = join(lab, 'tmux-only-agent');
  mkdirSync(tmuxDir, { recursive: true });
  writeFileSync(join(tmuxDir, 'settings.json'), JSON.stringify({ terminalMux: 'tmux' }));
  const spyBin = join(lab, 'spy-bin');
  mkdirSync(spyBin, { recursive: true });
  const spyLog = join(lab, 'spy-rex.log');
  writeFileSync(join(spyBin, 'rex'), `#!/bin/sh\necho "$*" >> ${JSON.stringify(spyLog)}\nexit 99\n`, { mode: 0o755 });
  process.env.PI_CODING_AGENT_DIR = tmuxDir;
  process.env.PATH = `${spyBin}:${savedPath}`;
  process.env.REX_BIN_DIR = spyBin;
  assert.equal(mux.muxName(), 'tmux');
  assert.equal(mux.isMuxAvailable(), false);
  assert.equal(existsSync(spyLog), false, 'terminalMux="tmux" must make zero rex calls');
  process.env.PI_CODING_AGENT_DIR = savedAgentDir;
  process.env.PATH = savedPath;
  if (savedBinDir !== undefined) process.env.REX_BIN_DIR = savedBinDir;
  else delete process.env.REX_BIN_DIR;

  log('PASS: ownership proof, foreign-block/non-TTY refusal, role-local and managed fallback, rex/ directory, and tmux zero-call control');
}

// ── 2. Layout, 9-child equal-row burst, close-3-add-2, label control, paneOwner ──
{
  const first = mux.createSurface('limit reached label control');
  assert.match(first, /^block:/);
  let { win, leaves } = viewLayout();
  assert.equal(win.focused_block_id, parentBlock, 'first child stole focus');
  assert.equal(leaves.length, 2);
  const pLeaf = leaves.find(l => l.block_id === parentBlock);
  const cLeaf = leaves.find(l => l.block_id === first);
  assert(Math.abs(pLeaf.rect[2] - 0.5) < 0.01, `parent width=${pLeaf.rect[2]}`);
  assert(Math.abs(cLeaf.rect[0] - 0.5) < 0.01 && Math.abs(cLeaf.rect[2] - 0.5) < 0.01);

  // Verify surfacePid and team.paneOwner on live Rex block.
  const expectedPid = JSON.parse(rex('block', 'call', '-b', first, 'process')).child.pid;
  const owner = team.paneOwner(first);
  assert.equal(owner.panePid, expectedPid);
  assert(owner.paneIdentity && owner.paneIdentity.length > 0);

  // 8 more rapid children -> 9 children at 1/9 height each.
  const children = [first];
  for (let i = 1; i < 9; i++) children.push(mux.createSurface(`burst-${i}`));
  ({ win, leaves } = viewLayout());
  assert.equal(win.focused_block_id, parentBlock, '9-child burst stole focus');
  assert.equal(leaves.length, 10);
  const parentAfter9 = leaves.find(l => l.block_id === parentBlock);
  assert(Math.abs(parentAfter9.rect[2] - 0.5) < 0.01, `parent width crushed to ${parentAfter9.rect[2]}`);
  for (const childId of children) {
    const leaf = leaves.find(l => l.block_id === childId);
    assert(leaf, `missing child ${childId}`);
    assert(Math.abs(leaf.rect[3] - 1 / 9) < 0.005, `child ${childId} height=${leaf.rect[3]} expected ~0.111`);
  }

  // Close 3, add 2 -> survivors grow, newcomers get ~1/7 then ~1/8; close all -> parent full width.
  for (let i = 0; i < 3; i++) mux.closeSurface(children.pop());
  children.push(mux.createSurface('after-close-1'));
  children.push(mux.createSurface('after-close-2'));
  ({ win, leaves } = viewLayout());
  assert.equal(win.focused_block_id, parentBlock);
  assert.equal(leaves.length, 9);
  const newest = leaves.find(l => l.block_id === children[children.length - 1]);
  assert(Math.abs(newest.rect[3] - 1 / 8) < 0.005, `newest height=${newest.rect[3]} expected ~0.125`);
  for (const childId of children) mux.closeSurface(childId);
  ({ leaves } = viewLayout());
  assert.equal(leaves.length, 1);
  assert(Math.abs(leaves[0].rect[2] - 1.0) < 0.01);

  // Non-capacity error control: invalid block close must propagate (never swallowed) and never look like capacity.
  assert.throws(
    () => mux.closeSurface('block:00000000-0000-0000-0000-000000000000'),
    err => !String(err.message).includes('REX_PANE_CAPACITY'),
  );
  log('PASS: 1-child, 9-child 1/9 burst, close-3-add-2, paneOwner, and error propagation');
}

// ── 2b. Launch environment and receipt-less (Claude) sentinel polling ──
{
  const sleep = ms => new Promise(r => setTimeout(r, ms));
  const probeBlock = mux.createSurface('launch-env');
  await sleep(400);

  // Child blocks inherit the Rex server's environment, so the launch script must
  // carry the CLI location and the isolated Pi home that nested launches need.
  const envOut = join(lab, 'launch-env.out');
  const savedBinDir = process.env.REX_BIN_DIR;
  const savedConfigHome = process.env.CONFIG_PI_HOME;
  process.env.REX_BIN_DIR = dirname(rexBin);
  process.env.CONFIG_PI_HOME = join(lab, 'managed-home');
  mux.sendLongCommand(probeBlock, `printf '%s\\n%s\\n' "$REX_BIN_DIR" "$CONFIG_PI_HOME" > ${mux.shellEscape(envOut)}`, {
    scriptPath: join(lab, 'launch-env.sh'),
  });
  if (savedBinDir !== undefined) process.env.REX_BIN_DIR = savedBinDir;
  else delete process.env.REX_BIN_DIR;
  if (savedConfigHome !== undefined) process.env.CONFIG_PI_HOME = savedConfigHome;
  else delete process.env.CONFIG_PI_HOME;
  for (let i = 0; i < 100 && !existsSync(envOut); i++) await sleep(50);
  assert.equal(readFileSync(envOut, 'utf8'), `${dirname(rexBin)}\n${join(lab, 'managed-home')}\n`, 'launch script dropped REX_BIN_DIR or CONFIG_PI_HOME');

  // Without an exit receipt the poller reads the screen every tick. A stalled
  // Rex server must not stall this process's event loop while it does.
  const serverPid = Number(process.env.REX_LAB_SERVER_PID);
  assert(Number.isInteger(serverPid) && serverPid > 1);
  const poll = mux.pollForExit(probeBlock, new AbortController().signal, { interval: 100 });
  let last = Date.now();
  let longestStall = 0;
  const ticker = setInterval(() => {
    longestStall = Math.max(longestStall, Date.now() - last);
    last = Date.now();
  }, 20);
  process.kill(serverPid, 'SIGSTOP');
  try {
    await sleep(1200);
  } finally {
    process.kill(serverPid, 'SIGCONT');
  }
  clearInterval(ticker);
  assert(longestStall < 500, `screen polling blocked the event loop for ${longestStall}ms`);
  mux.sendCommand(probeBlock, `printf '__SUBAGENT_DONE_%s__\\n' 7`);
  const sentinel = await poll;
  assert.deepEqual([sentinel.reason, sentinel.exitCode], ['sentinel', 7]);
  mux.closeSurface(probeBlock);
  log('PASS: launch environment carries REX_BIN_DIR/CONFIG_PI_HOME; receipt-less polling stays async and reads the sentinel');
}

// ── 3. Real child CLIs: completion (0, 23), steering (leading - & multiline), ask_question + OSC 7501 blocked, SIGSTOP vs confirmed-absent ──
{
  const { ModelRuntime, ModelRegistry, SessionManager } = await import(pathToFileURL(resolvePkg('@earendil-works/pi-coding-agent')));
  const { InMemoryCredentialStore } = await import(pathToFileURL(resolvePkg('@earendil-works/pi-ai')));
  const extension = (await jiti.import(join(source, 'pi-extension/subagents/index.ts'))).default;

  const requests = [];
  const pending = [];
  function respond(res, text, askQuestion = false) {
    res.writeHead(200, { 'Content-Type': 'text/event-stream' });
    const delta = askQuestion
      ? {
          role: 'assistant',
          tool_calls: [{
            index: 0,
            id: 'ask-1',
            type: 'function',
            function: { name: 'ask_question', arguments: JSON.stringify({ question: text }) },
          }],
        }
      : { role: 'assistant', content: text };
    res.write(`data: ${JSON.stringify({ id: 'rex-sub', object: 'chat.completion.chunk', choices: [{ index: 0, delta, finish_reason: null }] })}\n\n`);
    res.write(`data: ${JSON.stringify({ id: 'rex-sub', object: 'chat.completion.chunk', choices: [{ index: 0, delta: {}, finish_reason: askQuestion ? 'tool_calls' : 'stop' }] })}\n\n`);
    res.end('data: [DONE]\n\n');
  }

  const server = createServer((req, res) => {
    let text = '';
    req.on('data', b => { text += b; });
    req.on('end', () => {
      const body = JSON.parse(text);
      requests.push(body);
      pending.push({ res, body });
    });
  });
  await new Promise(r => server.listen(0, '127.0.0.1', r));

  const provider = {
    baseUrl: `http://127.0.0.1:${server.address().port}/v1`,
    api: 'openai-completions',
    apiKey: 'synthetic-only',
    models: [{ id: 'test', name: 'test', reasoning: false, input: ['text'], contextWindow: 128000, maxTokens: 1000, cost: { input: 0, output: 0, cacheRead: 0, cacheWrite: 0 } }],
  };
  writeFileSync(join(process.env.PI_CODING_AGENT_DIR, 'models.json'), JSON.stringify({ providers: { rexsub: provider } }));
  writeFileSync(join(process.env.PI_CODING_AGENT_DIR, 'settings.json'), JSON.stringify({
    terminalMux: 'rex',
    defaultProvider: 'rexsub',
    defaultModel: 'test',
    retry: { enabled: false },
    compaction: { enabled: false },
  }));
  const agentsDir = join(process.env.PI_CODING_AGENT_DIR, 'agents');
  mkdirSync(agentsDir, { recursive: true });
  writeFileSync(join(agentsDir, 'fixture.md'), '---\nname: fixture\ndescription: rex subagent fixture\nauto-exit: true\n---\nReply concisely.\n');
  const extDir = join(process.env.PI_CODING_AGENT_DIR, 'extensions');
  mkdirSync(extDir, { recursive: true });
  writeFileSync(
    join(extDir, 'exit23.ts'),
    `export default function(pi) { pi.on('agent_end', () => { if (process.env.PI_SUBAGENT_NAME === 'nonzero') process.exit(23); }); }\n`,
  );

  const runtime = await ModelRuntime.create({ credentials: new InMemoryCredentialStore(), modelsPath: null, allowModelNetwork: false });
  runtime.registerProvider('rexsub', provider);
  const tools = new Map();
  const hooks = new Map();
  const events = new EventEmitter();
  const notifications = [];
  const manager = SessionManager.create(lab, join(lab, 'sessions'));
  const ctx = {
    cwd: lab,
    sessionManager: manager,
    model: runtime.getModel('rexsub', 'test'),
    modelRegistry: new ModelRegistry(runtime),
    hasUI: false,
    isIdle: () => true,
    hasPendingMessages: () => false,
    ui: { notify() {} },
  };
  extension({
    on(n, cb) { hooks.set(n, [...(hooks.get(n) ?? []), cb]); },
    events: { emit: (n, v) => events.emit(n, v), on(n, cb) { events.on(n, cb); return () => events.off(n, cb); } },
    registerFlag() {},
    getFlag() { return false; },
    registerTool: t => tools.set(t.name, t),
    registerCommand() {},
    registerMessageRenderer() {},
    sendMessage(message, options) { notifications.push({ message, options }); },
    getActiveTools: () => [],
    setActiveTools() {},
  });

  const tick = () => new Promise(r => setTimeout(r, 40));
  async function until(fn, label, timeout = 20000) {
    const end = Date.now() + timeout;
    while (Date.now() < end) {
      const val = fn();
      if (val) return val;
      await tick();
    }
    throw new Error(`Timeout: ${label}`);
  }
  const call = (tool, args) => tools.get(tool).execute('rex-sub-test', args, undefined, undefined, ctx);

  const prevArgv1 = process.argv[1];
  process.argv[1] = process.env.REX_TEST_CLI;
  process.env.PI_SUBAGENT_SHELL_READY_DELAY_MS = '400';

  // Record Rex events for OSC 7501 verification.
  const eventsFile = join(lab, 'subagent-events.jsonl');
  const evProc = spawn(rexBin, ['--autostart=false', 'events', '-s', parentBlock, '--json'], {
    stdio: ['ignore', 'pipe', 'ignore'],
  });
  let eventLines = '';
  evProc.stdout.on('data', chunk => {
    eventLines += chunk.toString('utf8');
    writeFileSync(eventsFile, eventLines);
  });

  try {
    for (const cb of hooks.get('session_start') ?? []) await cb({ type: 'session_start', reason: 'startup' }, ctx);

    // 3a. Fresh exit 0 + steering (leading '-' and multiline) + receipt while request held.
    const steerBefore = notifications.length;
    const steerLaunch = await call('subagent', { agent: 'fixture', name: 'steer-child', task: 'INITIAL_STEER_TASK', cwd: lab });
    assert(!steerLaunch.isError, `steer-child launch failed: ${JSON.stringify(steerLaunch)}`);
    let req1;
    try {
      req1 = await until(() => pending.shift(), 'steer-child initial request', 8000);
    } catch (e) {
      log(`DEBUG notifications: ${JSON.stringify(notifications.slice(steerBefore))}`);
      const scriptFile = steerLaunch.details?.launchScriptFile;
      if (scriptFile && existsSync(scriptFile)) log(`DEBUG launchScript:\n${readFileSync(scriptFile, 'utf8')}`);
      if (scriptFile && existsSync(`${scriptFile}.status`)) log(`DEBUG status: ${readFileSync(`${scriptFile}.status`, 'utf8')}`);
      const { leaves: liveLeaves } = viewLayout();
      for (const l of liveLeaves) {
        if (l.block_id && l.block_id !== parentBlock) {
          try { log(`DEBUG child ${l.block_id} capture:\n${rex('capture', '-b', l.block_id, '--trim')}`); } catch {}
        }
      }
      throw e;
    }
    const steerPayload = '-leading-dash-flag\nline two with $HOME and "quotes"';
    await call('subagent_message', { name: 'steer-child', message: steerPayload });
    await until(
      () => notifications.slice(steerBefore).some(n => n.message?.customType === 'subagent-message-received'),
      'steering receipt while request held',
    );
    respond(req1.res, 'AFTER_FIRST');
    const req2 = await until(() => pending.shift(), 'steer-child steered follow-up');
    const steeredJson = JSON.stringify(req2.body);
    assert(steeredJson.includes('-leading-dash-flag') && steeredJson.includes('line two with $HOME'), 'steered payload mangled');
    respond(req2.res, 'STEER_DONE');
    await until(
      () => notifications.slice(steerBefore).some(n => n.message?.customType === 'subagent_result' && n.message?.details?.name === 'steer-child' && n.message?.details?.exitCode === 0),
      'steer-child completion exit 0',
    );
    log('PASS: real child CLI exit 0 + stdin literal steering (leading - and multiline) + receipt');

    // 3b. Nonzero exit 23 receipt preservation.
    const nzBefore = notifications.length;
    await call('subagent', { agent: 'fixture', name: 'nonzero', task: 'NONZERO_TASK', cwd: lab });
    const nzReq = await until(() => pending.shift(), 'nonzero request');
    respond(nzReq.res, 'BYE_23');
    await until(
      () => notifications.slice(nzBefore).some(n => n.message?.customType === 'subagent_result' && n.message?.details?.name === 'nonzero' && n.message?.details?.exitCode === 23),
      'nonzero exit 23 receipt',
    );
    log('PASS: real child CLI exit 23 receipt preserved on Rex');

    // 3c. ask_question -> OSC 7501 blocked:kind=question persists past agent_settled -> answer resumes & clears.
    const askBefore = notifications.length;
    const askLaunch = await call('subagent', { agent: 'fixture', name: 'asker', task: 'ASK_TASK', cwd: lab });
    assert(!askLaunch.isError, `asker launch failed: ${JSON.stringify(askLaunch)}`);
    const askBlock = viewLayout().leaves.find(l => l.block_id && l.block_id !== parentBlock)?.block_id;
    assert(askBlock && askBlock.startsWith('block:'), 'expected asker block in session.view');
    const askReq = await until(() => pending.shift(), 'asker request');
    respond(askReq.res, 'Should we use option A or B?', true);
    await until(
      () => notifications.slice(askBefore).some(n => n.message?.customType === 'subagent_question' && n.message?.details?.name === 'asker'),
      'asker question notification',
    );
    // Complete the tool-result assistant turn so agent_settled actually fires!
    const askPostToolReq = await until(() => pending.shift(), 'asker post-tool turn');
    respond(askPostToolReq.res, 'Waiting for your choice.');
    // Give agent_settled time to fire; native ProgramStatusReporter must keep state === "blocked" (not "done").
    await new Promise(r => setTimeout(r, 400));
    const statusReply = JSON.parse(rex('block', 'call', '-b', askBlock, 'program_status'));
    const ps = statusReply.records?.[0];
    assert.equal(ps?.state, 'blocked', `expected blocked program_status after settle, got: ${JSON.stringify(statusReply)}`);
    assert.equal(ps?.kind, 'question', `expected kind=question, got: ${JSON.stringify(statusReply)}`);
    assert.equal(ps?.app, 'pi', `expected app=pi, got: ${JSON.stringify(statusReply)}`);

    // Answer via subagent_message; typed text must reach child and clear blocked.
    await call('subagent_message', { name: 'asker', message: 'Use option B.' });
    const askReq2 = await until(() => pending.shift(), 'asker answer follow-up');
    assert(JSON.stringify(askReq2.body).includes('Use option B.'), `answer did not reach asker: ${JSON.stringify(askReq2.body)}`);
    respond(askReq2.res, 'OPTION_B_APPLIED');
    await until(
      () => notifications.slice(askBefore).some(n => n.message?.customType === 'subagent_result' && n.message?.details?.name === 'asker' && n.message?.details?.exitCode === 0),
      'asker completion after answer',
    );
    assert(eventLines.includes('"working"'), 'expected native OSC 7501 working event');
    assert(eventLines.includes('"blocked"'), 'expected OSC 7501 blocked event');
    log('PASS: ask_question native OSC 7501 blocked:kind=question persists past settle, answer resumes & completes');

    // 3d. SIGSTOP server outage must NOT invent exit; closing block confirms paneAbsent via target.resolve.
    const serverPid = Number(process.env.REX_LAB_SERVER_PID);
    assert(Number.isInteger(serverPid) && serverPid > 1);
    const stopBlock = mux.createSurface('sigstop-control');
    const ac = new AbortController();
    const statusPath = join(lab, 'never-written.status');
    let resolved = false;
    const pollPromise = mux.pollForExit(stopBlock, ac.signal, { interval: 100, exitStatusFile: statusPath }).then(r => {
      resolved = true;
      return r;
    });
    process.kill(serverPid, 'SIGSTOP');
    await new Promise(r => setTimeout(r, 600));
    process.kill(serverPid, 'SIGCONT');
    assert.equal(resolved, false, 'SIGSTOPped Rex server must NOT trigger paneAbsent exit');
    mux.closeSurface(stopBlock);
    const absentResult = await pollPromise;
    assert.equal(absentResult.paneAbsent, true, 'closing block must confirm paneAbsent via target.resolve');
    log('PASS: SIGSTOP outage produces uncertainty (no false exit); block close confirms paneAbsent');
  } finally {
    process.argv[1] = prevArgv1;
    evProc.kill('SIGTERM');
    server.closeAllConnections?.();
    server.close();
  }
}
process.exit(0);
