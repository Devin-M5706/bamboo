import test from 'node:test';
import assert from 'node:assert/strict';
import { execFile } from 'node:child_process';
import fs from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { binDirFor, firstRunState, onPath, readiness } from '../src/firstrun.js';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const CLI = path.join(root, 'src', 'cli.js');

/** Run the CLI as a user would, against a throwaway home. execFile has no TTY. */
function bamboo(args, home) {
  return new Promise((resolve) => {
    execFile(
      process.execPath,
      [CLI, ...args],
      { env: { ...process.env, BAMBOO_HOME: home, NO_COLOR: '1' } },
      (err, stdout, stderr) => resolve({ code: err ? err.code : 0, stdout, stderr }),
    );
  });
}

async function tmpHome() {
  return fs.mkdtemp(path.join(os.tmpdir(), 'bamboo-firstrun-'));
}

async function snapshot(dir) {
  const out = {};
  for (const name of (await fs.readdir(dir)).sort()) {
    out[name] = (await fs.readFile(path.join(dir, name))).toString('base64');
  }
  return out;
}

test('firstRunState: wizard only for an unconfigured real terminal', () => {
  assert.equal(firstRunState({ hasConfig: false, isTTY: true }), 'wizard');
  assert.equal(firstRunState({ hasConfig: false, isTTY: false }), 'hint');
  assert.equal(firstRunState({ hasConfig: true, isTTY: true }), 'status');
  assert.equal(firstRunState({ hasConfig: true, isTTY: false }), 'status');
});

test('onPath matches exact entries, ignoring trailing slashes, and case only on Windows', () => {
  assert.ok(onPath('/home/a/.local/bin', '/usr/bin:/home/a/.local/bin/', 'linux'));
  assert.ok(!onPath('/home/a/.local/bin', '/usr/bin:/home/a/.local/bin2', 'linux'));
  assert.ok(!onPath('/Home/A/.local/bin', '/home/a/.local/bin', 'linux'));
  assert.ok(onPath('C:\\Users\\a\\AppData\\Local\\bamboo', 'C:\\Windows;c:\\users\\A\\appdata\\local\\bamboo\\', 'win32'));
  assert.ok(!onPath('C:\\x', '', 'win32'));
});

test('binDirFor finds the folder holding the bamboo command on each platform', () => {
  // unix: the shebang runs the symlink in <prefix>/bin
  assert.equal(binDirFor('/home/a/.local/bin/bamboo', 'linux'), '/home/a/.local/bin');
  // windows: bamboo.cmd passes the real file; the shim lives in the prefix
  assert.equal(
    binDirFor('C:\\Users\\a\\AppData\\Local\\bamboo\\node_modules\\bamboo\\src\\cli.js', 'win32'),
    'C:\\Users\\a\\AppData\\Local\\bamboo',
  );
  // a clone is taken at face value
  assert.equal(binDirFor('C:\\code\\bamboo\\src\\cli.js', 'win32'), 'C:\\code\\bamboo\\src');
});

test('bare bamboo with no terminal and no setup writes nothing and points at the terminal', async () => {
  const home = await tmpHome();
  const before = await snapshot(home);
  const r = await bamboo([], home);
  assert.equal(r.code, 0, r.stderr);
  assert.match(r.stdout, /run bamboo in a terminal to set up/);
  assert.doesNotMatch(r.stdout, /\x1b\[/, 'NO_COLOR output must contain no escapes');
  assert.deepEqual(await snapshot(home), before);
});

test('a leading flag is still bare bamboo, not an unknown command', async () => {
  const home = await tmpHome();
  const r = await bamboo(['--no-color'], home);
  assert.equal(r.code, 0, r.stderr);
  assert.match(r.stdout, /run bamboo in a terminal to set up/);
});

test('bare bamboo after setup shows the same numbers check does, and writes nothing', async () => {
  const home = await tmpHome();
  assert.equal((await bamboo(['setup'], home)).code, 0);
  await fs.writeFile(path.join(home, 'config.json'), '{}\n');
  const before = await snapshot(home);

  const bare = await bamboo([], home);
  assert.equal(bare.code, 0, bare.stderr);
  assert.deepEqual(await snapshot(home), before);

  const check = await bamboo(['check'], home);
  const r = await readiness({
    ledgerFile: path.join(home, 'ledger.json'),
    answersFile: path.join(home, 'answers.json'),
    queueFile: path.join(home, 'queue.json'),
  });

  const dd = `${r.dropdowns.set}/${r.dropdowns.total} profile fields set`;
  assert.ok(check.stdout.includes(`DROPDOWN ${dd}`), check.stdout);
  assert.ok(bare.stdout.includes(dd), bare.stdout);
  assert.ok(check.stdout.includes(`QUEUE    ${r.queue.pending} pending`), check.stdout);
  assert.ok(bare.stdout.includes(`${r.queue.pending} pending`), bare.stdout);
  assert.match(bare.stdout, r.ready ? /bamboo feed/ : /bamboo check/);
});

test('bamboo install seeds a fresh home and never overwrites an existing ledger', async () => {
  const home = await tmpHome();
  const first = await bamboo(['install'], home);
  assert.equal(first.code, 0, first.stderr);
  const ledger = path.join(home, 'ledger.json');
  await fs.writeFile(ledger, '{"facts":[],"mine":true}\n');
  const again = await bamboo(['install'], home);
  assert.equal(again.code, 0, again.stderr);
  assert.equal(await fs.readFile(ledger, 'utf8'), '{"facts":[],"mine":true}\n');
});
