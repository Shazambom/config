// Cohesive Rex 1.0.1 helpers for session-lifecycle.ts and supervisor.mjs.
// Dynamically imported only when a Rex terminal is active so tmux/--t3 sessions
// load zero Rex code.
import { execFile } from 'node:child_process';
import { accessSync, constants, statSync } from 'node:fs';
import { homedir } from 'node:os';
import { delimiter, join } from 'node:path';
import { promisify } from 'node:util';

const exec = promisify(execFile);
const REX_BLOCK_RE = /^block:[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;

export const REX_POLL_MS = 1000;
export const REX_MONITOR_CODES = Object.freeze([
  'REX_QUERY_TIMEOUT',
  'REX_QUERY_FAILED',
  'REX_CLIENT_LIST_INVALID',
]);

let cachedBinKey = '';
let cachedBinPath = null;

function isExecutableFile(filePath) {
  try {
    if (!statSync(filePath).isFile()) return false;
    accessSync(filePath, constants.X_OK);
    return true;
  } catch {
    return false;
  }
}

function rexBinary() {
  const binDir = process.env.REX_BIN_DIR ?? '';
  const pathEnv = process.env.PATH ?? '';
  const home = homedir();
  const key = `${binDir}\0${pathEnv}\0${home}`;
  if (key === cachedBinKey) return cachedBinPath;

  let found = null;
  if (binDir) {
    const candidate = join(binDir, 'rex');
    if (isExecutableFile(candidate)) found = candidate;
  }
  if (!found && pathEnv) {
    for (const dir of pathEnv.split(delimiter)) {
      if (!dir) continue;
      const candidate = join(dir, 'rex');
      if (isExecutableFile(candidate)) {
        found = candidate;
        break;
      }
    }
  }
  if (!found) {
    const appRex = join(
      home,
      'Library',
      'Application Support',
      'com.superlogical.rex',
      'RexServer',
      'Versions',
      'Current',
      'Rex Server.app',
      'Contents',
      'MacOS',
      'rex',
    );
    if (isExecutableFile(appRex)) found = appRex;
  }
  cachedBinKey = key;
  cachedBinPath = found;
  return found;
}

const isExecTimeout = error => error?.code == null && error?.killed === true && error?.signal === 'SIGTERM';

async function runRex(args, timeoutMs = 1000) {
  const bin = rexBinary();
  if (!bin) throw Object.assign(new Error('rex CLI not found'), { code: 'REX_QUERY_FAILED' });
  // Give Rex CLI a slightly longer deadline than Node's execFile timeout so
  // timeouts deterministically classify as REX_QUERY_TIMEOUT without racing.
  const cliTimeoutSec = Math.max(2, Math.ceil(timeoutMs / 1000) + 1);
  try {
    return (
      await exec(bin, ['--autostart=false', '--timeout', `${cliTimeoutSec}s`, ...args], {
        encoding: 'utf8',
        timeout: timeoutMs,
      })
    ).stdout;
  } catch (error) {
    if (isExecTimeout(error)) {
      throw Object.assign(new Error('Rex query timed out'), { code: 'REX_QUERY_TIMEOUT' });
    }
    throw error;
  }
}

async function isAncestor(targetPid) {
  if (process.pid === targetPid || process.ppid === targetPid) return true;
  try {
    const { stdout } = await exec('ps', ['-eo', 'pid=,ppid='], { encoding: 'utf8', timeout: 1500 });
    const parents = new Map();
    for (const line of stdout.split('\n')) {
      const m = line.trim().match(/^(\d+)\s+(\d+)$/);
      if (m) parents.set(Number(m[1]), Number(m[2]));
    }
    let cur = process.ppid;
    for (let hop = 0; hop < 32 && cur > 1; hop++) {
      if (cur === targetPid) return true;
      const next = parents.get(cur);
      if (!next || next === cur) return false;
      cur = next;
    }
    return cur === targetPid;
  } catch {
    return false;
  }
}

/**
 * Verifies that this process runs inside `process.env.REX_BLOCK` (outside tmux)
 * and returns tagged `{ mux: 'rex', block }` metadata, or undefined. Callers
 * gate on `terminalMux !== 'tmux'` before importing this module.
 */
export async function resolveRexTerminal() {
  const block = process.env.REX_BLOCK;
  if (process.env.TMUX || !REX_BLOCK_RE.test(block ?? '')) return undefined;
  try {
    const childPid = JSON.parse(await runRex(['block', 'call', '-b', block, 'process'], 2000))?.child?.pid;
    if (Number.isInteger(childPid) && childPid > 0 && (await isAncestor(childPid))) return { mux: 'rex', block };
  } catch {}
  return undefined;
}

/**
 * Checks whether at least one connected kind:"app" Rex client is attached to
 * the session owning `block`. Distinguishes confirmed absence (`target.resolve`
 * `status === 'not_found'`) from query failures and malformed replies.
 */
export async function appClientAttached(block, timeoutMs = 1000) {
  let stdout;
  try {
    stdout = await runRex(['client', 'ls', '-s', block, '--json'], timeoutMs);
  } catch (error) {
    if (error.code === 'REX_QUERY_TIMEOUT') throw error;
    if (error.code === 3) {
      let resolved;
      try {
        resolved = JSON.parse(
          await runRex(
            ['api', 'call', 'target.resolve', JSON.stringify({ kinds: ['block'], queries: [block] })],
            timeoutMs,
          ),
        );
      } catch (resolveErr) {
        if (resolveErr.code === 'REX_QUERY_TIMEOUT') throw resolveErr;
        throw Object.assign(new Error('Rex target.resolve failed'), { code: 'REX_QUERY_FAILED' });
      }
      if (
        Array.isArray(resolved?.results) &&
        resolved.results.length === 1 &&
        resolved.results[0]?.query === block &&
        resolved.results[0]?.status === 'not_found'
      ) {
        return false;
      }
      throw Object.assign(new Error('Rex target.resolve did not confirm absence'), { code: 'REX_QUERY_FAILED' });
    }
    throw Object.assign(new Error('Rex client query failed'), { code: 'REX_QUERY_FAILED' });
  }

  let parsed;
  try {
    parsed = JSON.parse(stdout);
  } catch {
    throw Object.assign(new Error('Rex client list is not valid JSON'), { code: 'REX_CLIENT_LIST_INVALID' });
  }

  const clients = parsed?.clients;
  const valid =
    Array.isArray(clients) &&
    clients.every(
      c =>
        typeof c?.client_id === 'string' &&
        c.client_id.startsWith('client:') &&
        (c.info === undefined || (typeof c.info === 'object' && c.info !== null)) &&
        (c.connection_state === undefined || typeof c.connection_state === 'string'),
    );
  if (!valid) {
    throw Object.assign(new Error('Rex client list schema invalid'), { code: 'REX_CLIENT_LIST_INVALID' });
  }

  return clients.some(c => c.info?.kind === 'app' && c.connection_state !== 'lost');
}

/**
 * Focuses `targetBlock` from `fromBlock` when both reside in the same Rex
 * session, then verifies via `session inspect` that the target window and block
 * actually became active/focused. Refuses safely across sessions.
 */
export async function focusRexOwner(fromBlock, targetBlock, timeoutMs = 1000) {
  if (!REX_BLOCK_RE.test(fromBlock ?? '') || !REX_BLOCK_RE.test(targetBlock ?? '')) {
    throw Object.assign(new Error('Invalid Rex block identifier'), { code: 'REX_NAVIGATION_UNSUPPORTED' });
  }
  const resolved = JSON.parse(
    await runRex(
      ['api', 'call', 'target.resolve', JSON.stringify({ kinds: ['block'], queries: [fromBlock, targetBlock] })],
      timeoutMs,
    ),
  );
  const mine = resolved?.results?.find(r => r?.query === fromBlock && r?.status === 'resolved')?.target;
  const theirs = resolved?.results?.find(r => r?.query === targetBlock && r?.status === 'resolved')?.target;
  if (!mine?.session_id || !theirs?.session_id || !theirs?.window_id) {
    throw new Error('Could not resolve Rex block locations');
  }
  if (mine.session_id !== theirs.session_id) {
    throw Object.assign(new Error('Cross-session Rex navigation unsupported'), {
      code: 'REX_NAVIGATION_UNSUPPORTED',
    });
  }
  await runRex(['focus', targetBlock], timeoutMs);
  const inspected = JSON.parse(await runRex(['session', 'inspect', targetBlock, '--json'], timeoutMs));
  const win = inspected?.windows?.find(w => w?.window_id === theirs.window_id);
  if (inspected?.active_window_id !== theirs.window_id || win?.focused_block_id !== targetBlock) {
    throw new Error('Target Rex block focus not observed');
  }
}
