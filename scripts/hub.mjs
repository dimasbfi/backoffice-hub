#!/usr/bin/env node
// Backoffice Hub: one terminal menu for the daily workspace steps (`npm run hub`).
// Node built-ins only, so nobody needs `npm install` at the workspace root.
// It only calls the existing scripts (scripts/*.sh) and Claude Code; their safety checks stay theirs.
// It never commits, pushes or opens PRs, and never reads or prints env values.
import { spawn, spawnSync } from 'node:child_process';
import { copyFileSync, existsSync, mkdirSync, readdirSync, readFileSync, rmSync, statSync } from 'node:fs';
import { basename, dirname, extname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import readline from 'node:readline';

const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const TTY = Boolean(process.stdin.isTTY && process.stdout.isTTY);
const COLOR = process.stdout.isTTY && !process.env.NO_COLOR;
const paint = (code) => (s) => (COLOR ? `\x1b[${code}m${s}\x1b[0m` : String(s));
const bold = paint('1'), dim = paint('2'), cyan = paint('36'), green = paint('32'), yellow = paint('33'), red = paint('31');

const USAGE = `Backoffice Hub: the daily workspace steps in one place.

Usage (from the workspace root):
  npm run hub                                       interactive menu: arrows or numbers, Enter; q/Esc back; Ctrl+C quit
  npm run hub -- status                             branch and local changes per repo (read-only, no fetch)
  npm run hub -- sync [scopes]                      fresh master, then code graphs (all, or e.g. fe,be)
  npm run hub -- env <fe|be|qa> [env] [--dry-run]   set up env config (env defaults to sit)
  npm run hub -- env check [fe|be|qa|all] [env]     what is missing (names only, never values)
  npm run hub -- branch <KEY> <slug> [type] [scopes] story branch: scripts/start-branch.sh
  npm run hub -- graph                              refresh each repo's code graph: scripts/graph.sh
  npm run hub -- ship <KEY> [--scope fe|be|qa] [extra context]   Claude Code: /fullstack:ship-story
  npm run hub -- trace <feature or endpoint>        Claude Code: /fullstack:trace-feature
  npm run hub -- docs                               where the docs are
  npm run hub -- help

Scopes: proto, be, fe, qa as a comma list without spaces, or all. Nothing here commits or pushes.`;

// ---------- workspace.yaml (tiny reader for the known layout: scopes.<name>.repo/path) -----------
function readScopes(block = 'scopes') {
  const file = join(ROOT, 'workspace.yaml');
  if (!existsSync(file)) throw new Error(`workspace.yaml not found at ${file}`);
  const scopes = [];
  let inScopes = false, cur = null;
  for (const raw of readFileSync(file, 'utf8').split('\n')) {
    const line = raw.replace(/\s+#.*$/, '');
    if (/^\S/.test(line) && !line.startsWith('#')) { inScopes = line.replace(/\s+$/, '') === `${block}:`; cur = null; continue; }
    if (!inScopes) continue;
    let m = line.match(/^ {2}([A-Za-z0-9_-]+):\s*$/);
    if (m) { cur = { name: m[1], repo: '', path: '', graph: '', with: '' }; scopes.push(cur); continue; }
    m = cur && line.match(/^ {4}(repo|path|graph|with):\s*["']?([^"'\s]+)["']?\s*$/);
    if (m) cur[m[1]] = m[2];
  }
  return scopes.filter((s) => s.path);
}

// Repos synced together with a scope (workspace.yaml companions:), e.g. QA's knowledge vault. Sync only.
const readCompanions = () => readScopes('companions');

// ---------- running things ----------------------------------------------------------------------
const shq = (a) => (/^[\w@%+=:,./-]+$/.test(a) ? a : `'${String(a).replace(/'/g, `'\\''`)}'`);

function run(cmd, args) {
  screen();
  console.log('');
  const ignore = () => {};               // Ctrl+C goes to the child; the hub stays alive
  process.on('SIGINT', ignore);
  const r = spawnSync(cmd, args, { cwd: ROOT, stdio: 'inherit' });
  process.removeListener('SIGINT', ignore);
  if (r.error) return { code: r.error.code === 'ENOENT' ? 127 : 1, error: r.error };
  return { code: r.status ?? (r.signal ? 130 : 1) };
}

const script = (name, args) => {
  const r = run(join('scripts', name), args);
  if (r.error) console.error(red(`could not start scripts/${name}: ${r.error.message}`));
  return r.code;
};

function claude(prompt) {
  const r = run('claude', [prompt]);
  if (r.error) {
    console.log(yellow('Claude Code (`claude`) was not found on PATH. Start it yourself from the workspace root:'));
    console.log(`  cd ${shq(ROOT)} && claude ${shq(prompt)}`);
  }
  return r.code;
}

// TTY: every step starts on a clean screen under a header that says where you are.
let crumb = '';
let inMenu = false;                      // direct commands (`npm run hub -- sync`) never clear your terminal
function screen() {
  if (!TTY || !inMenu) return;
  console.clear();
  console.log(`${bold('Backoffice Hub')}${crumb ? ` ${dim('›')} ${bold(crumb)}` : ''} ${dim(ROOT)}`);
}

// ---------- task list: a live line per repo, all running side by side (listr-style, no packages) --
const SPIN = '⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏';
const MARK = { running: (f) => yellow(SPIN[f % SPIN.length]), done: () => green('✔'), skipped: () => yellow('↓'), failed: () => red('✖') };
const MAX_DETAILS = 8;

// Run one script with its output captured line by line (no prompts: git may not ask for credentials).
function runCaptured(file, args, onLine) {
  return new Promise((done) => {
    const child = spawn(join('scripts', file), args, {
      cwd: ROOT, stdio: ['ignore', 'pipe', 'pipe'], env: { ...process.env, GIT_TERMINAL_PROMPT: '0', NO_COLOR: '1' },
    });
    const lines = [];
    const reader = () => {
      let rest = '';
      return {
        add: (buf) => { const parts = (rest + buf).split('\n'); rest = parts.pop(); parts.filter((l) => l.trim()).forEach((l) => { lines.push(l); onLine(l); }); },
        end: () => { if (rest.trim()) { lines.push(rest); onLine(rest); } },
      };
    };
    const out = reader(), err = reader();
    child.stdout.on('data', out.add);
    child.stderr.on('data', err.add);
    child.on('error', (e) => done({ code: 127, lines: [...lines, `could not start scripts/${file}: ${e.message}`] }));
    child.on('close', (code, signal) => { out.end(); err.end(); done({ code: code ?? (signal ? 130 : 1), lines }); });
  });
}

// jobs: [{ title, file, args, finish(code, lines) -> { state: done|skipped|failed, title, details? } }]
async function taskList(title, jobs) {
  const rows = jobs.map((j) => ({ title: j.title, state: 'running', output: '', details: [] }));
  const width = () => (process.stdout.columns || 100) - 1;
  const cut = (str, indent) => (str.length > width() - indent ? `${str.slice(0, width() - indent - 1)}…` : str);
  let frame = 0, drawn = 0;
  const draw = (final) => {
    const count = (st) => rows.filter((r) => r.state === st).length;
    const summary = [['done', 'ok'], ['skipped', 'skipped'], ['failed', 'failed']]
      .filter(([st]) => count(st)).map(([st, word]) => `${count(st)} ${word}`).join(' · ');
    const head = !final ? MARK.running(frame) : count('failed') ? MARK.failed() : count('skipped') ? MARK.skipped() : MARK.done();
    const lines = [`${head} ${bold(title)}${final ? `  ${dim(summary)}` : ''}`];
    for (const r of rows) {
      lines.push(`  ${MARK[r.state](frame)} ${cut(r.title, 4)}`);
      if (r.state === 'running' && r.output) lines.push(`    ${dim(`→ ${cut(r.output.trim(), 6)}`)}`);
      for (const d of r.details) lines.push(`    ${dim(cut(d, 4))}`);
    }
    if (TTY && drawn) process.stdout.write(`\x1b[${drawn}F\x1b[J`);
    process.stdout.write(`${lines.join('\n')}\n`);
    drawn = lines.length;
  };
  const ignore = () => {};               // Ctrl+C reaches the scripts; the hub stays to show where they stopped
  process.on('SIGINT', ignore);
  let timer = null;
  if (TTY) { process.stdout.write('\x1b[?25l'); draw(false); timer = setInterval(() => { frame++; draw(false); }, 80); }
  const codes = await Promise.all(jobs.map(async (j, i) => {
    const { code, lines } = await runCaptured(j.file, j.args, (l) => { rows[i].output = l; });
    Object.assign(rows[i], { details: [], ...j.finish(code, lines) });
    return code;
  }));
  if (timer) clearInterval(timer);
  draw(true);
  if (TTY) process.stdout.write('\x1b[?25h');
  process.removeListener('SIGINT', ignore);
  return codes;
}

// Sync master, one sync-master.sh per repo at once. Same exit code as the script: 1 if any skipped or failed.
async function syncRepos(list) {
  const all = readScopes();
  const names = all.map((s) => s.name);
  const scopes = !list || list === 'all' ? names : list.split(',').filter(Boolean);
  const bad = scopes.filter((s) => !names.includes(s));
  if (!scopes.length || bad.length) {
    console.error(red(`unknown scope(s): ${bad.join(',') || '(none)'}; use ${names.join(', ')} or all, as a comma list without spaces`));
    return 1;
  }
  const companions = readCompanions().filter((c) => scopes.includes(c.with));
  const repos = [
    ...scopes.map((s) => ({ name: s, path: all.find((x) => x.name === s).path, args: [s, '--no-companions'] })),
    ...companions.map((c) => ({ name: c.name, path: c.path, args: [c.name] })),
  ];
  const codes = await taskList('Sync master', repos.map(({ name: s, path, args }) => ({
    title: `${s}  ${path}`,
    file: 'sync-master.sh',
    args,
    finish: (code, lines) => {
      const last = [...lines].reverse().find((l) => /^(ok|skip|FAIL)\s/.test(l));
      if (!last) return { state: 'failed', title: `${s}  ${lines.at(-1) ?? `exit code ${code}`}` };
      const text = last.replace(/^(ok|skip|FAIL)\s+\S+ \([^)]*\): /, '');
      return { state: last.startsWith('ok') ? 'done' : last.startsWith('skip') ? 'skipped' : 'failed', title: `${s}  ${text}` };
    },
  })));
  // then refresh the code graphs of the repos that are now on a fresh master, so agents read current code
  const synced = scopes.filter((_, i) => codes[i] === 0);   // companions are never graphed
  const graphs = synced.length ? await graphRepos(synced) : 0;
  return codes.some((c) => c !== 0) || graphs !== 0 ? 1 : 0;
}

// Code graphs, one graph.sh per repo at once (graphify update; a first graph is built in Claude Code).
async function graphRepos(only) {
  // scopes with `graph: false` (proto) have no graph by design: left out, not shown as skipped
  const all = readScopes().filter((s) => s.graph !== 'false' && (!only || only.includes(s.name)));
  if (!all.length) return 0;
  if (only) console.log('');             // after Sync master: a gap between the two lists
  let failed = false;
  const fail = (row) => { failed = true; return row; };
  const codes = await taskList('Code graphs', all.map((s) => ({
    title: `${s.name}  ${s.path}`,
    file: 'graph.sh',
    args: [s.name],
    finish: (code, lines) => {
      const last = [...lines].reverse().find((l) => /^(ok|skip|FAIL|new)\s/.test(l)) ?? lines.at(-1) ?? `exit code ${code}`;
      if (/^ok\s/.test(last)) return { state: 'done', title: `${s.name}  updated` };
      if (/not cloned/.test(last)) return { state: 'skipped', title: `${s.name}  not cloned (run: mani sync)` };
      if (/^new\s/.test(last)) return fail({ state: 'failed', title: `${s.name}  no graph yet`, details: [`build it once: cd ${s.path} && claude, then /graphify .`] });
      return fail({ state: 'failed', title: `${s.name}  ${last.replace(/^FAIL\s+/, 'graphify update failed: ')}` });
    },
  })));
  return failed || codes.some((c) => c !== 0) ? 1 : 0;
}

// Env check, one env.sh check per scope at once. Same exit codes as the script (2: config checkout missing).
async function envCheck(scope, env) {
  const scopes = !scope || scope === 'all' ? ENV_SCOPES : [scope];
  const codes = await taskList(`Env check · ${env || 'sit'}`, scopes.map((s) => ({
    title: s,
    file: 'env.sh',
    args: ['check', s, ...(env ? [env] : [])],
    finish: (code, lines) => {
      const issues = lines.filter((l) => /^(miss|warn|error)\b/.test(l));
      const miss = lines.filter((l) => /^miss\b/.test(l)).length;
      const warn = lines.filter((l) => /^warn\b/.test(l)).length;
      const warnings = warn ? `${warn} warning${warn > 1 ? 's' : ''}` : '';
      const details = issues.length || code === 0 ? issues.slice(0, MAX_DETAILS) : lines.slice(-1);
      if (issues.length > MAX_DETAILS) details.push(`… ${issues.length - MAX_DETAILS} more: scripts/env.sh check ${s}${env ? ` ${env}` : ''}`);
      const text = code === 0 ? ['complete', warnings].filter(Boolean).join(', ')
        : code === 2 ? 'config checkout missing'
        : [miss && `${miss} missing`, warnings].filter(Boolean).join(', ') || `exit code ${code}`;
      return { state: code === 0 ? 'done' : 'failed', title: `${s}  ${text}`, details };
    },
  })));
  return codes.includes(2) ? 2 : codes.some((c) => c !== 0) ? 1 : 0;
}

const git = (dir, args) => {
  const r = spawnSync('git', ['-C', dir, ...args], { encoding: 'utf8' });
  return r.status === 0 ? r.stdout.trim() : null;
};

// ---------- actions (each returns an exit code) -------------------------------------------------
function status() {
  const rows = [['scope', 'repo', 'branch', 'local changes', 'vs upstream']];
  for (const s of readScopes()) {
    const dir = join(ROOT, s.path);
    if (git(dir, ['rev-parse', '--git-dir']) === null) { rows.push([s.name, s.path, red('not cloned'), 'run: mani sync', '']); continue; }
    const branch = git(dir, ['branch', '--show-current']) || `(detached ${git(dir, ['rev-parse', '--short', 'HEAD'])})`;
    const porcelain = git(dir, ['status', '--porcelain']) ?? '';
    const n = porcelain ? porcelain.split('\n').length : 0;
    const counts = git(dir, ['rev-list', '--left-right', '--count', 'HEAD...@{upstream}']);
    let vs = dim('no upstream');
    if (counts) {
      const [ahead, behind] = counts.split(/\s+/).map(Number);
      vs = ahead || behind ? yellow(`ahead ${ahead}, behind ${behind}`) : green('up to date');
    }
    rows.push([s.name, s.path, branch, n ? yellow(`${n} changed`) : green('clean'), vs]);
  }
  const cfg = process.env.BACKOFFICE_CONFIG_DIR || join(ROOT, 'repos/backoffice-config');
  const width = (i) => Math.max(...rows.map((r) => r[i].replace(/\x1b\[[0-9;]*m/g, '').length));
  const pad = (s, w) => s + ' '.repeat(Math.max(0, w - s.replace(/\x1b\[[0-9;]*m/g, '').length));
  console.log('');
  rows.forEach((r, k) => console.log(r.map((c, i) => pad(k ? c : bold(c), width(i))).join('  ').trimEnd()));
  console.log(`\nenv config: ${existsSync(cfg) ? green('present') : yellow('missing')} (${cfg})`);
  console.log(dim('Upstream numbers are from the last fetch; Sync master refreshes them.'));
  return 0;
}

const ENV_SCOPES = ['fe', 'be', 'qa'];
function envCmd(args) {
  let check = false, scope = '', env = '', dry = false;
  for (const a of args) {
    const v = a.toLowerCase();
    if (v === 'check') check = true;
    else if (v === '-n' || v === '--dry-run') dry = true;
    else if ([...ENV_SCOPES, 'all'].includes(v)) { if (scope) return usageError('env: one scope at a time'); scope = v; }
    else if (!env && !v.startsWith('-')) env = v;
    else return usageError(`env: unexpected '${a}'`);
  }
  if (check) {
    if (dry) return usageError('env: --dry-run is for setup, not check');
    screen();
    return envCheck(scope, env);
  }
  if (!scope || scope === 'all') return usageError('env: name a scope to set up (fe, be or qa), or use `env check`');
  return script('env.sh', [scope, ...(env ? [env] : []), ...(dry ? ['--dry-run'] : [])]);
}

function shipPrompt(args) {
  const [key, ...rest] = args;
  if (!key) return { error: 'ship: Jira key missing' };
  let scope = null; const context = [];
  for (let i = 0; i < rest.length; i++) {
    const a = rest[i];
    let val;
    if (a === '--scope') val = rest[++i] ?? '';
    else if (a.startsWith('--scope=')) val = a.slice(8);
    else { context.push(a); continue; }
    if (scope !== null) return { error: 'ship: --scope given more than once' };
    scope = val.toLowerCase();
    if (!ENV_SCOPES.includes(scope)) return { error: `ship: --scope must be fe, be or qa (got '${val}')` };
  }
  return { prompt: ['/fullstack:ship-story', key, ...(scope ? ['--scope', scope] : []), ...context].join(' ') };
}

function docs() {
  console.log('');
  for (const [p, what] of [
    ['README.md', 'everything: setup, daily flow, hub, scripts, plugin, QA harness, troubleshooting'],
    ['workspace.yaml', 'team config: repos, commands, rules, branch pattern'],
    ['docs/system-map.md', 'FE ↔ BE ↔ proto ↔ automation links'],
  ]) console.log(`  ${join(ROOT, p)}  ${dim(what)}`);
  return 0;
}

function usageError(msg) {
  console.error(red(msg));
  console.error(`\n${USAGE}`);
  return 1;
}

function direct(argv) {
  const [cmd, ...args] = argv;
  switch ((cmd || '').toLowerCase()) {
    case 'help': case '--help': case '-h': console.log(USAGE); return 0;
    case 'status': return args.length ? usageError('status takes no arguments') : status();
    case 'sync': return args.length > 1 ? usageError('sync: one scope list, e.g. fe,be') : syncRepos(args[0]);
    case 'env': return envCmd(args);
    case 'graph': return args.length ? usageError('graph takes no arguments') : graphRepos();
    case 'branch': return args.length < 2 ? usageError('branch: <KEY> <slug> [type] [scopes]') : script('start-branch.sh', args);
    case 'ship': { const r = shipPrompt(args); return r.error ? usageError(r.error) : claude(r.prompt); }
    case 'trace': return args.length ? claude(`/fullstack:trace-feature ${args.join(' ')}`) : usageError('trace: what feature or endpoint?');
    case 'docs': return docs();
    default: return usageError(`unknown command '${cmd}'`);
  }
}

// ---------- interactive input --------------------------------------------------------------------
// Piped (non-TTY) input: one shared line queue, so scripted answers are never lost between prompts.
let lineQueue = null;
function pipedLine() {
  if (!lineQueue) {
    lineQueue = { lines: [], waiters: [], done: false };
    const rl = readline.createInterface({ input: process.stdin });
    rl.on('line', (l) => { const w = lineQueue.waiters.shift(); w ? w(l) : lineQueue.lines.push(l); });
    rl.on('close', () => { lineQueue.done = true; lineQueue.waiters.splice(0).forEach((w) => w(null)); });
  }
  if (lineQueue.lines.length) return Promise.resolve(lineQueue.lines.shift());
  if (lineQueue.done) return Promise.resolve(null);
  return new Promise((r) => lineQueue.waiters.push(r));
}

function bye(code = 0) {
  if (TTY) { process.stdin.setRawMode?.(false); process.stdout.write('\x1b[?25h'); }
  console.log('');
  process.exit(code);
}

async function ask(question, { def = '' } = {}) {
  const q = `${bold('?')} ${question}${def ? dim(` (${def})`) : ''}: `;
  let answer;
  if (TTY) {
    const rl = readline.createInterface({ input: process.stdin, output: process.stdout });
    rl.on('SIGINT', () => { rl.close(); bye(130); });
    answer = await new Promise((r) => rl.question(q, r));
    rl.close();
  } else {
    process.stdout.write(q);
    answer = await pipedLine();
    if (answer === null) bye(0);
    console.log(answer);
  }
  return answer.trim() || def;
}

// ---------- images for Extra context (macOS clipboard via osascript; no packages) ----------------
const IMAGE_EXT = /\.(png|jpe?g|gif|webp|heic|bmp|tiff?)$/i;

// The next free work/<KEY>/context/image-N<ext> (relative to ROOT), creating the folder.
function nextImage(dir, ext) {
  mkdirSync(join(ROOT, dir), { recursive: true });
  const used = readdirSync(join(ROOT, dir)).map((f) => Number(/^image-(\d+)\./.exec(f)?.[1] || 0));
  return join(dir, `image-${Math.max(0, ...used) + 1}${ext.toLowerCase()}`);
}
const imageRef = (rel) => `[Image ${/image-(\d+)/.exec(rel)[1]}: ${rel}]`;

// An image file on disk → copied into dir; returns its reference text, or null.
function addImageFile(src, dir) {
  try {
    if (!IMAGE_EXT.test(src) || !statSync(src).isFile()) return null;
    const rel = nextImage(dir, extname(src));
    copyFileSync(src, join(ROOT, rel));
    return imageRef(rel);
  } catch { return null; }
}

// The file copied in Finder (Cmd+C on a file), or null when the clipboard holds no file.
function clipboardFile() {
  const info = spawnSync('osascript', ['-e', 'clipboard info'], { encoding: 'utf8' }).stdout || '';
  if (!info.includes('furl')) return null;
  const p = (spawnSync('osascript', ['-e', 'POSIX path of (the clipboard as «class furl»)'], { encoding: 'utf8' }).stdout || '').trim();
  return p && existsSync(p) ? p : null;
}

// Image data on the clipboard (a screenshot, "Copy image") → dir/image-N.png; its reference, or null.
function pasteImageData(dir) {
  const rel = nextImage(dir, '.png');
  const abs = join(ROOT, rel).replace(/"/g, '\\"');
  const r = spawnSync('osascript', [
    '-e', `set f to open for access POSIX file "${abs}" with write permission`,
    '-e', 'try', '-e', 'set eof f to 0', '-e', 'write (the clipboard as «class PNGf») to f',
    '-e', 'on error e', '-e', 'close access f', '-e', 'error e', '-e', 'end try', '-e', 'close access f',
  ], { encoding: 'utf8' });
  if (r.status === 0) return imageRef(rel);
  rmSync(join(ROOT, rel), { force: true });   // osascript created an empty file before it failed
  return null;
}

// Pasted text that stands for image files → their references; null leaves the text as pasted.
//   a file name alone (Cmd+V of a file copied in Finder): the copied file, when its name matches
//   one or more paths (a file dragged from Finder): each, when every one is an image that exists
function imagesFromPaste(chunk, dir) {
  const t = chunk.trim();
  if (!t || t.includes('\n')) return null;
  if (!t.includes('/') && IMAGE_EXT.test(t)) {
    const f = clipboardFile();
    return f && basename(f) === t ? addImageFile(f, dir) : null;
  }
  const paths = [...t.matchAll(/'([^']+)'|"([^"]+)"|((?:\\.|[^\s\\])+)/g)]
    .map((m) => m[1] ?? m[2] ?? m[3].replace(/\\(.)/g, '$1'));
  if (!paths.length || !paths.every((p) => p.startsWith('/') && IMAGE_EXT.test(p) && existsSync(p))) return null;
  const refs = paths.map((p) => addImageFile(p, dir));
  return refs.every(Boolean) ? refs.join(' ') : null;
}

// Multi-line text, like Claude Code's prompt box. Enter sends; Shift+Enter (terminals that send ESC+Enter,
// e.g. VS Code with Claude Code's keybinding), Option+Enter or "\" then Enter add a line; pasted text keeps
// its lines; an image (clipboard data, a file copied in Finder, a file dragged in) is copied into imageDir
// and shown as [Image N: path]; Esc goes back (null).
// Piped input: one line, as ask().
async function askMultiline(question, { imageDir } = {}) {
  if (!TTY) {
    const a = await ask(question);
    return a;
  }
  const hint = dim(`Enter send · Shift+Enter or \\ Enter new line · Ctrl+V paste image${imageDir ? '' : ' (off)'} · Esc back`);
  const head = `${bold('?')} ${question}`;
  const out = process.stdout;
  let text = '', pasting = false, pasteFrom = 0, drawn = 0, note = '';
  const rows = (line) => Math.max(1, Math.ceil(line.replace(/\x1b\[[0-9;]*m/g, '').length / (out.columns || 80)));
  const draw = () => {
    const lines = [head, hint, ...(note ? [yellow(note)] : []), ...text.split('\n').map((l, i) => `${i ? '  ' : cyan('› ')}${l}`)];
    out.write(`\r${drawn > 1 ? `\x1b[${drawn - 1}A` : ''}\x1b[J${lines.join('\n')}`);
    drawn = lines.reduce((n, l) => n + rows(l), 0);
  };
  return new Promise((done) => {
    const finish = (v) => {
      process.stdin.removeListener('keypress', onKey);
      out.write('\x1b[?2004l\n');               // bracketed paste off
      process.stdin.setRawMode(false);
      process.stdin.pause();
      done(v);
    };
    const onKey = (str, key = {}) => {
      note = '';
      if (key.ctrl && key.name === 'c') { finish(null); bye(130); }
      if (key.name === 'paste-start') { pasting = true; pasteFrom = text.length; return; }
      if (key.name === 'paste-end') {
        pasting = false;
        const refs = imageDir ? imagesFromPaste(text.slice(pasteFrom), imageDir) : null;
        if (refs) text = `${text.slice(0, pasteFrom)}${refs} `;
        draw();
        return;
      }
      if (key.name === 'return' || key.name === 'enter') {
        if (pasting || key.meta || key.shift) text += '\n';
        else if (text.endsWith('\\')) text = `${text.slice(0, -1)}\n`;
        else return finish(text.trim());
      } else if (key.name === 'escape' && !pasting) return finish(null);
      else if (key.name === 'backspace') text = text.slice(0, -1);
      else if (key.ctrl && key.name === 'u') text = '';
      else if (key.ctrl && key.name === 'v') {
        const file = imageDir ? clipboardFile() : null;
        const img = !imageDir ? null : file ? addImageFile(file, imageDir) : pasteImageData(imageDir);
        if (img) text += `${text && !/\s$/.test(text) ? ' ' : ''}${img} `;
        else {
          const clip = spawnSync('pbpaste', { encoding: 'utf8' }).stdout || '';
          if (clip) text += clip.replace(/\r\n?/g, '\n'); else note = 'Clipboard holds no image or text.';
        }
      } else if (str && !key.ctrl && !key.meta && (str >= ' ' || str === '\t')) text += str;
      else if (str && pasting && str === '\n') text += '\n';
      if (!pasting) draw();
    };
    readline.emitKeypressEvents(process.stdin);
    process.stdin.setRawMode(true);
    process.stdin.resume();
    process.stdin.on('keypress', onKey);
    out.write('\x1b[?2004h');                   // bracketed paste on: a pasted newline is text, not Enter
    draw();
  });
}

// items: [{ label, desc?, value }]; returns the value, or null for back (q / Esc / empty / "← Main menu")
async function select(title, items, { main = false } = {}) {
  if (TTY) {
    screen();
    if (!main) items = [...items, { label: '← Main menu', desc: 'back without running anything', value: null }];
  }
  if (!TTY) {
    console.log(`\n${bold(title)}`);
    items.forEach((it, i) => console.log(`  ${i + 1}. ${it.label}${it.desc ? dim(`  ${it.desc}`) : ''}`));
    for (;;) {
      const a = await ask('Choose a number');
      if (!a || a.toLowerCase() === 'q') return null;
      const n = Number(a);
      if (Number.isInteger(n) && n >= 1 && n <= items.length) return items[n - 1].value;
      console.log(red(`  pick 1-${items.length}`));
    }
  }
  return new Promise((done) => {
    const out = process.stdout;
    let i = 0, drawn = 0;
    const cols = () => (out.columns || 80) - 1;
    const cut = (s) => (s.length > cols() ? `${s.slice(0, cols() - 1)}…` : s);
    const draw = () => {
      if (drawn) out.write(`\x1b[${drawn}F\x1b[J`);
      const lines = [bold(cut(title)), ...items.map((it, k) => (k === i ? cyan(cut(`❯ ${k + 1}. ${it.label}`)) : cut(`  ${k + 1}. ${it.label}`))),
        '', dim(cut(items[i].desc || '')), dim('↑/↓ or number, Enter to choose, q/Esc back, Ctrl+C quit')];
      out.write(`${lines.join('\n')}\n`);
      drawn = lines.length;
    };
    const finish = (v) => {
      process.stdin.removeListener('keypress', onKey);
      process.stdin.setRawMode(false);
      process.stdin.pause();
      out.write('\x1b[?25h');
      done(v);
    };
    const onKey = (str, key = {}) => {
      if (key.ctrl && key.name === 'c') { finish(null); bye(130); }
      else if (key.name === 'up' || key.name === 'k') { i = (i + items.length - 1) % items.length; draw(); }
      else if (key.name === 'down' || key.name === 'j' || key.name === 'tab') { i = (i + 1) % items.length; draw(); }
      else if (key.name === 'return' || key.name === 'enter') finish(items[i].value);
      else if (key.name === 'escape' || key.name === 'q') finish(null);
      else if (/^[1-9]$/.test(str || '') && Number(str) <= items.length) { i = Number(str) - 1; draw(); finish(items[i].value); }
    };
    readline.emitKeypressEvents(process.stdin);
    process.stdin.setRawMode(true);
    process.stdin.resume();
    process.stdin.on('keypress', onKey);
    out.write('\n\x1b[?25l');
    draw();
  });
}

// ---------- menu wizards (each returns an exit code, or null when the user went back) -------------
async function chooseScopes(verb, { withCompanions = false } = {}) {
  const names = readScopes().map((s) => s.name);
  const comps = withCompanions ? readCompanions() : [];
  const allDesc = [names.join(', '), ...comps.map((c) => c.name)].join(' + ');
  const someNote = comps.map((c) => `; ${c.with} also syncs ${c.name}`).join('');
  const pick = await select(`${verb}: which repos?`, [
    { label: 'All repos', desc: allDesc, value: 'all' },
    { label: 'Only some', desc: `type a comma list without spaces, from: ${names.join(',')}${someNote}`, value: 'some' },
  ]);
  if (pick !== 'some') return pick;
  return (await ask(`Scopes, e.g. ${names.slice(1, 3).join(',')} (empty = back)`)).replace(/\s+/g, '') || null;
}

async function syncWizard() {
  const scopes = await chooseScopes('Sync master', { withCompanions: true });
  if (scopes === null) return null;
  screen();
  return syncRepos(scopes);
}

async function envWizard() {
  const action = await select('Env config', [
    { label: 'Check', desc: 'list missing files and key names (never values); changes nothing', value: 'check' },
    { label: 'Set up', desc: 'write the env config for one scope (backs up, gitignored files only)', value: 'setup' },
    { label: 'Set up, dry run', desc: 'show what Set up would change, write nothing', value: 'dry' },
  ]);
  if (!action) return null;
  const scopes = [
    { label: 'fe', desc: 'FE .env.yarn', value: 'fe' },
    { label: 'be', desc: 'BE .env + credential files (needs sops and your age key)', value: 'be' },
    { label: 'qa', desc: "QA's own qa:config tool (local, sit or uat only)", value: 'qa' },
  ];
  if (action === 'check') scopes.unshift({ label: 'all', desc: 'fe, be and qa', value: 'all' });
  const scope = await select('Env config: which scope?', scopes);
  if (!scope) return null;
  const envs = [
    { label: 'sit', desc: 'the team default', value: 'sit' },
    { label: 'uat', value: 'uat' },
    scope === 'qa' ? { label: 'local', value: 'local' } : { label: 'Other…', desc: 'type an env folder name from the config repo', value: 'other' },
  ];
  let env = await select('Env config: which env?', envs);
  if (env === 'other') env = (await ask('Env name (empty = back)')).toLowerCase() || null;
  if (!env) return null;
  return action === 'check' ? envCmd(['check', scope, env]) : envCmd([scope, env, ...(action === 'dry' ? ['--dry-run'] : [])]);
}

async function branchWizard() {
  const key = (await ask('Jira key, e.g. DMTM-1234 (empty = back)')).toUpperCase();
  if (!key) return null;
  const slug = (await ask('Slug: 2-5 lowercase kebab-case words from the ticket title (empty = back)')).toLowerCase();
  if (!slug) return null;
  const type = await select('Branch type', ['feat', 'fix', 'chore', 'hotfix'].map((t) => ({ label: t, desc: t === 'feat' ? 'default' : '', value: t })));
  if (!type) return null;
  const scopes = await chooseScopes('Start branch');
  return scopes === null ? null : script('start-branch.sh', [key, slug, type, scopes]);
}

async function shipWizard() {
  const key = (await ask('Jira key, e.g. DMTM-1234 (empty = back)')).toUpperCase();
  if (!key) return null;
  const scope = await select('Which repos?', [
    { label: 'Every repo the story touches', value: 'none' },
    { label: 'fe only', value: 'fe' }, { label: 'be only', value: 'be' }, { label: 'qa only', value: 'qa' },
  ]);
  if (!scope) return null;
  const context = await askMultiline('Extra context for the agents (optional, Enter on empty to skip)',
    { imageDir: /^[A-Z][A-Z0-9]+-\d+(-\d+)*$/.test(key) ? join('work', key, 'context') : undefined });
  if (context === null) return null;
  const args = [key, ...(scope === 'none' ? [] : ['--scope', scope]), ...(context ? [context] : [])];
  console.log(dim('It analyzes and plans first, then stops for your approval before any branch or code.'));
  return claude(shipPrompt(args).prompt);
}

async function traceWizard() {
  const target = await ask('Feature or endpoint to trace (empty = back)');
  return target ? claude(`/fullstack:trace-feature ${target}`) : null;
}

const MENU = [
  { label: 'Workspace status', desc: 'branch and local changes per repo; read-only, no fetch', value: status },
  { label: 'Sync master', desc: 'fresh master in all or some repos, then their code graphs (sync-master.sh, graph.sh); skips repos with changes', value: syncWizard },
  { label: 'Env config', desc: 'check or set up FE/BE/QA env config, SIT by default (scripts/env.sh)', value: envWizard },
  { label: 'Code graphs', desc: "refresh each repo's graphify graph for the agents (scripts/graph.sh); no API cost", value: () => graphRepos() },
  { label: 'Start branch', desc: 'one story branch in the repos you pick (scripts/start-branch.sh)', value: branchWizard },
  { label: 'Ship story', desc: 'Claude Code /fullstack:ship-story: plan, your approval, then build', value: shipWizard },
  { label: 'Trace feature', desc: 'Claude Code /fullstack:trace-feature: where a feature lives in every repo', value: traceWizard },
  { label: 'Docs', desc: 'where README, workspace.yaml and the system map are', value: docs },
  { label: 'Exit', desc: '', value: 'exit' },
];

async function menu() {
  inMenu = true;
  if (!TTY) console.log(`${bold('Backoffice Hub')} ${dim(ROOT)}`);
  for (;;) {
    crumb = '';
    const action = await select('What do you want to do?', MENU, { main: true });
    if (action === 'exit' || action === null) bye(0);
    crumb = MENU.find((m) => m.value === action).label;
    screen();
    const code = await action();
    if (code !== null) {
      console.log(code === 0 ? green('\n✔ done') : red(`\n✖ exit code ${code}`));
      if (TTY) await ask('Press Enter to return to the menu');
    }
  }
}

// ---------- main ----------------------------------------------------------------------------------
try {
  if (process.argv.length > 2) process.exit(await direct(process.argv.slice(2)));
  await menu();
} catch (e) {
  console.error(red(`hub: ${e.message}`));
  process.exit(1);
}
