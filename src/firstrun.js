import fs from 'node:fs/promises';
import path from 'node:path';
import { CONFIG_FILE, QUEUE_FILE } from './config.js';
import { loadLedger } from './ledger.js';
import { loadAnswers } from './answers.js';
import { validateBank } from './validator.js';
import { RULES } from './selects.js';

/**
 * What bare `bamboo` should do.
 *
 *   wizard  first run in a real terminal: set up ~/.bamboo and run init
 *   hint    first run without a terminal: print help, write nothing
 *   status  already set up: show what is still blocking you
 *
 * "Set up" means config.json exists, because init is what writes it. Pure, so the
 * decision is testable without a TTY.
 */
export function firstRunState({ hasConfig, isTTY }) {
  if (hasConfig) return 'status';
  return isTTY ? 'wizard' : 'hint';
}

export async function hasConfig(file = CONFIG_FILE) {
  return fs
    .access(file)
    .then(() => true)
    .catch(() => false);
}

/**
 * Everything `check` reports, as data. Bare `bamboo` summarises the same object, so the
 * two can never disagree about whether you are ready -- the reason matching.core.js
 * exists, applied to the status line.
 */
export async function readiness({ ledgerFile, answersFile, queueFile = QUEUE_FILE } = {}) {
  const ledger = await loadLedger(ledgerFile);
  const bank = await loadAnswers(answersFile);
  const answers = bank.ok ? validateBank(bank.answers, ledger.facts) : null;

  const prof = ledger.profile ?? {};
  const unset = RULES.map((r) => r.from).filter(
    (f) => prof[f] === undefined || prof[f] === null || prof[f] === '',
  );

  const queue = JSON.parse(await fs.readFile(queueFile, 'utf8').catch(() => '{"items":[]}'));
  const items = queue.items ?? [];
  const pending = items.filter((i) => i.status === 'pending');
  const lags = items
    .map((i) => i.detectionLagMs)
    .filter((x) => x != null)
    .sort((a, b) => a - b);

  const ledgerOk = !ledger.empty && ledger.ok;
  const answersOk = Boolean(answers?.ok);

  return {
    ledger,
    bank,
    answers,
    dropdowns: { total: RULES.length, set: RULES.length - unset.length, unset },
    queue: { pending: pending.length, total: items.length },
    medianLagMs: lags.length ? lags[Math.floor(lags.length / 2)] : null,
    lagSamples: lags.length,
    ready: ledgerOk && answersOk,
  };
}

/**
 * The directory the `bamboo` command lives in, from the script path node was given.
 *
 * On macOS/Linux the shebang runs the symlink itself (<prefix>/bin/bamboo), so its
 * directory is the answer. On Windows npm's bamboo.cmd shim hands node the real file,
 * <prefix>\node_modules\bamboo\src\cli.js, and the shim sits in <prefix>. A path with no
 * node_modules in it (a clone, `npm link` on unix) is taken at face value.
 */
export function binDirFor(scriptPath, platform = process.platform) {
  const p = platform === 'win32' ? path.win32 : path.posix;
  const parts = scriptPath.split(/[\\/]/);
  const nm = parts.lastIndexOf('node_modules');
  if (nm === -1 || platform !== 'win32') return p.dirname(scriptPath);
  return parts.slice(0, nm).join(p.sep);
}

/** Is `dir` one of the entries on PATH? Case-insensitive on Windows, like the shell. */
export function onPath(dir, envPath = process.env.PATH ?? '', platform = process.platform) {
  const win = platform === 'win32';
  const p = win ? path.win32 : path.posix;
  const norm = (d) => {
    const r = p.normalize(d).replace(/[\\/]+$/, '');
    return win ? r.toLowerCase() : r;
  };
  const want = norm(dir);
  const sep = win ? ';' : ':';
  return envPath
    .split(sep)
    .filter(Boolean)
    .some((p) => norm(p) === want);
}
