import test from 'node:test';
import assert from 'node:assert/strict';
import { fork } from 'node:child_process';
import { mkdtemp, mkdir, writeFile, copyFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';

const supervisor = fileURLToPath(new URL('../../agent/lifecycle/supervisor.mjs', import.meta.url));

// The supervisor may signal only this disposable root, never the test runner.
const rootSource = `
import { fork } from 'node:child_process';
const child = fork(process.argv[2], [], { stdio: ['ignore', 'ignore', 'ignore', 'ipc'] });
let timer, finished = false;
function finish(result) {
  if (finished) return;
  finished = true;
  clearTimeout(timer);
  process.send(result);
  child.send({ type: 'release' }, () => {});
}
child.on('message', message => {
  if (message.type === 'owned') timer = setTimeout(() => finish({ type: 'alive' }), Number(process.env.MONITOR_ALIVE_MS ?? 400));
  else finish(message);
});
child.on('exit', () => process.exit(finished ? 0 : 2));
child.send({ type: 'claim', file: process.argv[3], pid: process.pid,
  terminal: JSON.parse(process.env.MONITOR_TERMINAL) });
setTimeout(() => { child.kill('SIGKILL'); process.exitCode = 2; }, 8000).unref();
`;

async function runMonitorCase({ name, terminal, shimName, shimScript, extraEnv = {}, pathPrefix = '', aliveMs, timeout = 12000 }) {
  const root = await mkdtemp(join(tmpdir(), 'pi-monitor-'));
  await mkdir(join(root, 'bin'));
  await writeFile(join(root, 'root.mjs'), rootSource);
  await writeFile(join(root, 'bin', shimName), shimScript, { mode: 0o700 });
  const env = {
    ...process.env,
    PATH: `${pathPrefix ? `${pathPrefix}:` : ''}${join(root, 'bin')}:${process.env.PATH}`,
    MONITOR_TERMINAL: JSON.stringify(terminal),
    MONITOR_ALIVE_MS: String(aliveMs),
    ...extraEnv,
  };
  if (!Object.hasOwn(extraEnv, 'REX_BIN_DIR')) delete env.REX_BIN_DIR;
  const child = fork(join(root, 'root.mjs'), [supervisor, join(root, 'session.jsonl')], {
    cwd: root,
    env,
    stdio: ['ignore', 'ignore', 'pipe', 'ipc'],
  });
  const messages = [];
  let errors = '';
  child.on('message', message => messages.push(message));
  child.stderr.on('data', data => { errors += data; });
  const outcome = await new Promise((resolve, reject) => {
    child.once('error', reject);
    child.once('close', (code, signal) => resolve({ code, signal }));
  });
  await writeFile(join(root, 'result.json'), JSON.stringify({ name, outcome, messages }));
  return { root, outcome, messages, errors };
}

for (const [name, output, commandExit, expected] of [
  ['linked session still attached', '%1\t0\n%1\t2\n%2\t1\n', 0, 'alive'],
  ['only unrelated session attached', '%1\t0\n%2\t1\n', 0, 'stop'],
  ['valid complete enumeration confirms target pane is gone', '%2\t1\n', 0, 'stop'],
  ['malformed attached count', '%1\tunknown\n', 0, 'terminal-monitor'],
  ['empty reply is not confirmed terminal loss', '', 0, 'terminal-monitor'],
  ['malformed unrelated row is uncertain', 'unexpected output\n', 0, 'terminal-monitor'],
  ['query failed', '', 7, 'terminal-monitor'],
]) {
  test(name, { timeout: 10000 }, async () => {
    const outDir = await mkdtemp(join(tmpdir(), 'pi-monitor-out-'));
    const outFile = join(outDir, 'output');
    await writeFile(outFile, output);
    const { root, outcome, messages, errors } = await runMonitorCase({
      name,
      terminal: { socket: 'private-fixture', pane: '%1' },
      shimName: 'tmux',
      shimScript: `#!/bin/sh\ncat "$MONITOR_OUTPUT"\nexit ${commandExit}\n`,
      extraEnv: { MONITOR_OUTPUT: outFile },
      aliveMs: expected === 'alive' ? 400 : 4000,
    });
    assert.deepEqual(outcome, { code: 0, signal: null }, errors);
    assert.equal(messages.length, 1);
    assert.equal(messages[0].type, expected);
    if (expected === 'terminal-monitor') {
      assert.equal(messages[0].available, false);
      assert.equal(messages[0].code, commandExit ? 'TMUX_QUERY_FAILED' : 'TMUX_CLIENT_COUNT_INVALID');
    }
    console.log(`Monitor proof: ${root}`);
  });
}

const rexBlock = 'block:11111111-2222-3333-4444-555555555555';
for (const [name, clientOut, clientExit, resolveOut, resolveExit, expected, expectedCode, sleepSec = 0] of [
  [
    'rex: connected app client keeps root alive',
    JSON.stringify({ clients: [{ client_id: 'client:1', info: { kind: 'app' }, connection_state: 'connected' }] }),
    0, '', 0, 'alive', null,
  ],
  [
    'rex: lost app client only stops root',
    JSON.stringify({ clients: [{ client_id: 'client:1', info: { kind: 'app' }, connection_state: 'lost' }] }),
    0, '', 0, 'stop', null,
  ],
  [
    'rex: cli client only stops root',
    JSON.stringify({ clients: [{ client_id: 'client:2', info: { kind: 'cli' }, connection_state: 'connected' }] }),
    0, '', 0, 'stop', null,
  ],
  [
    'rex: empty client list stops root',
    JSON.stringify({ clients: [] }),
    0, '', 0, 'stop', null,
  ],
  [
    'rex: clients: null is invalid schema warning, not detach',
    JSON.stringify({ clients: null }),
    0, '', 0, 'terminal-monitor', 'REX_CLIENT_LIST_INVALID',
  ],
  [
    'rex: info: null is invalid schema warning, not detach',
    JSON.stringify({ clients: [{ client_id: 'client:1', info: null, connection_state: 'connected' }] }),
    0, '', 0, 'terminal-monitor', 'REX_CLIENT_LIST_INVALID',
  ],
  [
    'rex: malformed JSON is invalid schema warning',
    'not-json',
    0, '', 0, 'terminal-monitor', 'REX_CLIENT_LIST_INVALID',
  ],
  [
    'rex: exit 4 (no server) warns without stopping root',
    '',
    4, '', 0, 'terminal-monitor', 'REX_QUERY_FAILED',
  ],
  [
    'rex: query timeout warns without stopping root',
    '',
    0, '', 0, 'terminal-monitor', 'REX_QUERY_TIMEOUT', 3,
  ],
  [
    'rex: exit 3 + target.resolve not_found stops root',
    '',
    3, JSON.stringify({ results: [{ query: rexBlock, status: 'not_found' }] }), 0, 'stop', null,
  ],
  [
    'rex: exit 3 + target.resolve failure warns without stopping root',
    '',
    3, '', 4, 'terminal-monitor', 'REX_QUERY_FAILED',
  ],
]) {
  test(name, { timeout: 15000 }, async () => {
    const outDir = await mkdtemp(join(tmpdir(), 'pi-rex-monitor-out-'));
    const cFile = join(outDir, 'client.out');
    const rFile = join(outDir, 'resolve.out');
    await writeFile(cFile, clientOut);
    await writeFile(rFile, resolveOut);
    const shim = `#!/bin/sh
if [ "${sleepSec}" != "0" ]; then sleep ${sleepSec}; fi
case " $* " in
  *" client ls "*) cat "$REX_CLIENT_OUT"; exit ${clientExit} ;;
  *" target.resolve "*) cat "$REX_RESOLVE_OUT"; exit ${resolveExit} ;;
  *) exit 2 ;;
esac
`;
    const { root, outcome, messages, errors } = await runMonitorCase({
      name,
      terminal: { mux: 'rex', block: rexBlock },
      shimName: 'rex',
      shimScript: shim,
      extraEnv: { REX_CLIENT_OUT: cFile, REX_RESOLVE_OUT: rFile },
      aliveMs: expected === 'alive' ? 1400 : 7500,
    });
    assert.deepEqual(outcome, { code: 0, signal: null }, errors);
    assert.equal(messages.length, 1);
    assert.equal(messages[0].type, expected);
    if (expected === 'terminal-monitor') {
      assert.equal(messages[0].available, false);
      assert.equal(messages[0].code, expectedCode);
    }
    console.log(`Monitor proof: ${root}`);
  });
}

test('rex: directory named rex in REX_BIN_DIR and ahead on PATH is skipped for the real executable', { timeout: 10000 }, async () => {
  const outDir = await mkdtemp(join(tmpdir(), 'pi-rex-dir-shadow-'));
  const shadowDir = join(outDir, 'shadow');
  await mkdir(join(shadowDir, 'rex'), { recursive: true });
  const cFile = join(outDir, 'client.out');
  await writeFile(cFile, JSON.stringify({ clients: [{ client_id: 'client:1', info: { kind: 'app' }, connection_state: 'connected' }] }));
  const { outcome, messages, errors } = await runMonitorCase({
    name: 'rex dir shadow',
    terminal: { mux: 'rex', block: rexBlock },
    shimName: 'rex',
    shimScript: '#!/bin/sh\ncat "$REX_CLIENT_OUT"\n',
    pathPrefix: shadowDir,
    extraEnv: { REX_CLIENT_OUT: cFile, REX_BIN_DIR: shadowDir },
    aliveMs: 1400,
  });
  assert.deepEqual(outcome, { code: 0, signal: null }, errors);
  assert.equal(messages[0].type, 'alive');
});

test('rex: missing rex.mjs helper reports structured failure instead of crashing unhandled', { timeout: 10000 }, async () => {
  const root = await mkdtemp(join(tmpdir(), 'pi-rex-missing-helper-'));
  await copyFile(supervisor, join(root, 'supervisor.mjs'));
  await copyFile(fileURLToPath(new URL('../../agent/lifecycle/lease.mjs', import.meta.url)), join(root, 'lease.mjs'));
  await writeFile(join(root, 'root.mjs'), rootSource);
  const child = fork(join(root, 'root.mjs'), [join(root, 'supervisor.mjs'), join(root, 'session.jsonl')], {
    cwd: root,
    env: {
      ...process.env,
      MONITOR_TERMINAL: JSON.stringify({ mux: 'rex', block: rexBlock }),
      MONITOR_ALIVE_MS: '3000',
    },
    stdio: ['ignore', 'ignore', 'pipe', 'ipc'],
  });
  const messages = [];
  let errors = '';
  child.on('message', m => messages.push(m));
  child.stderr.on('data', d => { errors += d; });
  const outcome = await new Promise((resolve, reject) => {
    child.once('error', reject);
    child.once('close', (code, signal) => resolve({ code, signal }));
  });
  assert.deepEqual(outcome, { code: 0, signal: null }, errors);
  assert.equal(messages.length, 1);
  assert.equal(messages[0].type, 'failure');
});
