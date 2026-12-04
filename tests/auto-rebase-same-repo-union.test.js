// supersede-union-paths also keeps both sides on a same-repo merge (aem #488).
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const {execFileSync} = require('node:child_process');
const {gitMerge, run} = require('../actions/auto-rebase/rebase');

const root = fs.mkdtempSync(path.join(os.tmpdir(), 'same-repo-union-'));
const bare = path.join(root, 'bare.git');
const work = path.join(root, 'work');
execFileSync('git', ['-c', 'init.defaultBranch=main', 'init', '--bare', '-q', bare]);
execFileSync('git', ['clone', '-q', bare, work]);
const sh = (cwd, ...args) => execFileSync('git', ['-c', 'user.name=t', '-c', 'user.email=t@t', ...args], {cwd, encoding: 'utf8'});
const write = (file, text) => { const p = path.join(work, file); fs.mkdirSync(path.dirname(p), {recursive: true}); fs.writeFileSync(p, text); };
sh(work, 'checkout', '-q', '-b', 'main');
write('website/docs/tools/deliverability-tools.md', '- InboxShield\n');
sh(work, 'add', '.'); sh(work, 'commit', '-qm', 'base'); sh(work, 'push', '-q', 'origin', 'main');
sh(work, 'checkout', '-q', '-b', 'supersede/pr-469');
write('website/docs/tools/deliverability-tools.md', '- InboxShield\n- MyIPScan\n');
sh(work, 'add', '.'); sh(work, 'commit', '-qm', 'myipscan'); sh(work, 'push', '-q', 'origin', 'supersede/pr-469');
const prSha = sh(bare, 'rev-parse', 'refs/heads/supersede/pr-469').trim();
sh(work, 'checkout', '-q', 'main');
write('website/docs/tools/deliverability-tools.md', '- InboxShield\n- 12happy MX Lookup\n');
sh(work, 'add', '.'); sh(work, 'commit', '-qm', '12happy'); sh(work, 'push', '-q', 'origin', 'main');
const remoteUrl = () => bare;
const pr = {number: 488, state: 'open', mergeable: false, mergeable_state: 'dirty', title: 'supersede',
  head: {sha: prSha, ref: 'supersede/pr-469', repo: {full_name: 'org/repo'}},
  base: {ref: 'main', repo: {full_name: 'org/repo', default_branch: 'main'}}};

(async () => {
  let r = gitMerge(pr, '', {push: false, remoteUrl});
  assert.equal(r.ok, false);
  r = gitMerge(pr, '', {remoteUrl, unionPaths: [/^website\/docs\/.*\.md$/]});
  assert.equal(r.ok, true, r.message);
  assert.deepEqual(r.unioned, ['website/docs/tools/deliverability-tools.md']);
  const text = sh(bare, 'show', 'refs/heads/supersede/pr-469:website/docs/tools/deliverability-tools.md');
  assert.match(text, /MyIPScan/);
  assert.match(text, /12happy MX Lookup/);

  // run() with only supersedeUnionPaths (no separate union-merge input) on a new pair of adds.
  sh(work, 'checkout', '-q', '-B', 'supersede/pr-2', 'origin/main');
  write('README.md', '- One\n');
  sh(work, 'add', '.'); sh(work, 'commit', '-qm', 'one'); sh(work, 'push', '-q', '-u', 'origin', 'supersede/pr-2');
  const sha2 = sh(bare, 'rev-parse', 'refs/heads/supersede/pr-2').trim();
  sh(work, 'checkout', '-q', '-B', 'main', 'origin/main');
  write('README.md', '- Two\n');
  sh(work, 'add', '.'); sh(work, 'commit', '-qm', 'two'); sh(work, 'push', '-q', 'origin', 'main');
  const pr2 = {number: 2, state: 'open', mergeable: false, mergeable_state: 'dirty', title: 'two',
    head: {sha: sha2, ref: 'supersede/pr-2', repo: {full_name: 'org/repo'}},
    base: {ref: 'main', repo: {full_name: 'org/repo', default_branch: 'main'}}};
  const st = {warnings: [], errors: [], failed: false, tables: []};
  const github = {paginate: async () => [{number: 2}], rest: {
    pulls: {get: async () => ({data: pr2}), list: 'list', updateBranch: async () => { throw new Error('not behind'); }},
    issues: {addLabels: async () => {}, removeLabel: async () => {}, createComment: async () => {}},
  }};
  const summary = {addHeading() { return this; }, addCodeBlock() { return this; }, addTable(t) { st.tables.push(t); return this; }, async write() {}};
  const core = {summary, info() {}, warning: m => st.warnings.push(m), error: m => st.errors.push(m), setFailed() { st.failed = true; }};
  await run({github, context: {repo: {owner: 'o', repo: 'r'}}, core, numbers: '2',
    supersedeUnionPaths: 'README.md',
    merge: (p, t, opts) => gitMerge(p, t, {...opts, remoteUrl})});
  assert.equal(st.failed, false, st.warnings.join('\n') + st.errors.join('\n'));
  const readme = sh(bare, 'show', 'refs/heads/supersede/pr-2:README.md');
  assert.match(readme, /One/);
  assert.match(readme, /Two/);
  console.log('auto-rebase same-repo union: ok');
})().catch(err => { console.error(err); process.exitCode = 1; }).finally(() => {
  fs.rmSync(root, {recursive: true, force: true});
});
