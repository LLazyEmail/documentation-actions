// union-merge-paths: addition-only line unions and markdown-table cell merges on a
// same-repo merge of main into a dirty PR (no force-push). Mocked only at the git remote.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const {execFileSync} = require('node:child_process');
const {gitMerge, run} = require('../actions/auto-rebase/rebase');
const {onlyAdded, mergeMarkdownTables, resolveUnion} = require('../actions/auto-rebase/union');

const table = rows => {
  const header = '| # | Local folder | Live link | Notes |\n|---|--------------|-----------|-------|\n';
  const body = rows.map(r => `| ${r.join(' | ')} |`).join('\n');
  return `# Published\n\n${header}${body}\n`;
};

(function unit() {
  assert.equal(onlyAdded('a\nb\n', 'a\nx\nb\n'), true);
  assert.equal(onlyAdded('a\nb\n', 'a\n'), false);
  // Table: each side fills a different empty cell of the same row, plus a row the other left.
  const base = table([
    ['1', '', 'https://lnkd.in/p/aaa', ''],
    ['2', '', 'https://lnkd.in/p/bbb', ''],
  ]);
  const ours = table([
    ['1', 'posts/13-3d-part/', 'https://lnkd.in/p/aaa', '3D part'],
    ['2', '', 'https://lnkd.in/p/bbb', ''],
  ]);
  const theirs = table([
    ['1', '', 'https://lnkd.in/p/aaa', ''],
    ['2', 'posts/12-field-test/', 'https://lnkd.in/p/bbb', 'Field test'],
  ]);
  const merged = mergeMarkdownTables(base, ours, theirs);
  assert.match(merged, /posts\/13-3d-part\/.*https:\/\/lnkd\.in\/p\/aaa.*3D part/);
  assert.match(merged, /posts\/12-field-test\/.*https:\/\/lnkd\.in\/p\/bbb.*Field test/);
  // Contradictory non-empty cells are not resolved.
  const clash = table([['1', 'posts/a/', 'https://lnkd.in/p/aaa', '']]);
  const clash2 = table([['1', 'posts/b/', 'https://lnkd.in/p/aaa', '']]);
  assert.equal(mergeMarkdownTables(base, clash, clash2), null);
  // Addition-only lists keep both sides.
  const unioned = resolveUnion('one\n', 'one\nA\n', 'one\nB\n');
  assert.match(unioned, /one/);
  assert.match(unioned, /A/);
  assert.match(unioned, /B/);
  console.log('union unit: ok');
})();

const root = fs.mkdtempSync(path.join(os.tmpdir(), 'union-merge-'));
const bare = path.join(root, 'bare.git');
const work = path.join(root, 'work');
execFileSync('git', ['-c', 'init.defaultBranch=main', 'init', '--bare', '-q', bare]);
execFileSync('git', ['clone', '-q', bare, work]);
const sh = (cwd, ...args) => execFileSync('git', ['-c', 'user.name=t', '-c', 'user.email=t@t', ...args], {cwd, encoding: 'utf8'});
const write = (file, text) => { const p = path.join(work, file); fs.mkdirSync(path.dirname(p), {recursive: true}); fs.writeFileSync(p, text); };
sh(work, 'checkout', '-q', '-b', 'main');
write('LI/published.md', table([['1', '', 'https://lnkd.in/p/aaa', ''], ['2', '', 'https://lnkd.in/p/bbb', '']]));
write('README.md', 'hello\n');
sh(work, 'add', '.'); sh(work, 'commit', '-qm', 'base'); sh(work, 'push', '-q', 'origin', 'main');
// PR fills row 1; then main fills row 2 (and a later published post's notes).
sh(work, 'checkout', '-q', '-b', 'pr-163');
write('LI/published.md', table([['1', 'posts/13-3d-part/', 'https://lnkd.in/p/aaa', '3D part'], ['2', '', 'https://lnkd.in/p/bbb', '']]));
write('LI/posts/13-3d-part/post.md', 'post\n');
sh(work, 'add', '.'); sh(work, 'commit', '-qm', 'fill row 1'); sh(work, 'push', '-q', 'origin', 'pr-163');
const prSha = sh(bare, 'rev-parse', 'refs/heads/pr-163').trim();
sh(work, 'checkout', '-q', 'main');
write('LI/published.md', table([['1', '', 'https://lnkd.in/p/aaa', ''], ['2', 'posts/12-field-test/', 'https://lnkd.in/p/bbb', 'Field test']]));
sh(work, 'add', '.'); sh(work, 'commit', '-qm', 'main fills row 2'); sh(work, 'push', '-q', 'origin', 'main');
const remoteUrl = () => bare;
const pr = {number: 163, state: 'open', mergeable: false, mergeable_state: 'dirty',
  title: '3d part',
  head: {sha: prSha, ref: 'pr-163', repo: {full_name: 'org/repo'}},
  base: {ref: 'main', repo: {full_name: 'org/repo', default_branch: 'main'}}};

(async () => {
  // Without the opt-in the merge aborts (same as a skipped sweep).
  let r = gitMerge(pr, '', {push: false, remoteUrl});
  assert.equal(r.ok, false);
  assert.deepEqual(r.files, ['LI/published.md']);

  // With union-merge-paths: both rows are filled, pushed as a merge commit, no force-push.
  r = gitMerge(pr, '', {remoteUrl, unionPaths: [/^LI\/published\.md$/]});
  assert.equal(r.ok, true, r.message);
  assert.deepEqual(r.unioned, ['LI/published.md']);
  assert.match(r.message, /no force-push/);
  assert.match(r.message, /union-merged: LI\/published\.md/);
  const parents = sh(bare, 'log', '-1', '--format=%P', 'refs/heads/pr-163').trim().split(' ');
  assert.equal(parents[0], prSha);
  const merged = sh(bare, 'show', 'refs/heads/pr-163:LI/published.md');
  assert.match(merged, /posts\/13-3d-part\/.*3D part/);
  assert.match(merged, /posts\/12-field-test\/.*Field test/);

  // run() on a sweep updates the dirty PR instead of skipping it.
  const second = path.join(root, 'second');
  execFileSync('git', ['clone', '-q', bare, second]);
  sh(second, 'checkout', '-q', '-b', 'pr-169', 'origin/main');
  // Reset published.md on a new branch from the *updated* main? Use original pattern on a new file.
  // Start from current main (already has row 2 filled). Fill row 1 in a conflicting way against a
  // further main edit of row 1's empty folder... main now has row 2 filled; make main also
  // change nothing conflicting: add a third row on main after the branch starts? Simpler: use run()
  // against the already-updated pr-163? It's no longer dirty.
  // Create pr-171 from the first main parent? We'll use a fresh bare state via another branch
  // off the commit before the union push... Use refs/heads/main as is, branch, fill a new row 3
  // that main then also fills differently? Easier unit already covered gitMerge. For run():
  sh(second, 'checkout', '-q', 'main');
  const write2 = (file, text) => { const p = path.join(second, file); fs.mkdirSync(path.dirname(p), {recursive: true}); fs.writeFileSync(p, text); };
  sh(second, 'checkout', '-q', '-b', 'pr-list');
  write2('NOTES.md', 'alpha\n');
  sh(second, 'add', '.'); sh(second, 'commit', '-qm', 'alpha'); sh(second, 'push', '-q', 'origin', 'pr-list');
  const listSha = sh(bare, 'rev-parse', 'refs/heads/pr-list').trim();
  sh(second, 'checkout', '-q', 'main');
  write2('NOTES.md', 'beta\n');
  sh(second, 'add', '.'); sh(second, 'commit', '-qm', 'beta'); sh(second, 'push', '-q', 'origin', 'main');
  // that's a content conflict that's not addition-only (base empty / both added?).
  // both added NOTES.md? main didn't have NOTES.md. PR added alpha, main added beta → AA or
  // if main never had it and both added, both-added. resolveUnion with empty base, onlyAdded
  // should keep both via merge-file --union.

  const prList = {number: 171, state: 'open', mergeable: false, mergeable_state: 'dirty', title: 'notes',
    head: {sha: listSha, ref: 'pr-list', repo: {full_name: 'org/repo'}},
    base: {ref: 'main', repo: {full_name: 'org/repo', default_branch: 'main'}}};
  const st = {warnings: [], errors: [], failed: false, tables: [], comments: 0, added: []};
  const github = {
    paginate: async () => [{number: 171}],
    rest: {
      pulls: {get: async () => ({data: prList}), list: 'list', updateBranch: async () => { throw new Error('not behind'); }},
      issues: {addLabels: async () => {}, removeLabel: async () => {}, createComment: async () => { st.comments++; }},
    },
  };
  const summary = {addHeading() { return this; }, addCodeBlock() { return this; }, addTable(t) { st.tables.push(t); return this; }, async write() {}};
  const core = {summary, info() {}, warning: m => st.warnings.push(m), error: m => st.errors.push(m), setFailed() { st.failed = true; }};
  // Default sweep still skips (no union-merge-paths).
  await run({github, context: {repo: {owner: 'o', repo: 'r'}}, core, numbers: '', merge: (p, t, opts) => gitMerge(p, t, {...opts, remoteUrl})});
  assert.equal(st.failed, false);
  assert.ok(st.warnings.some(w => /#171: Skipped: conflicts/.test(w)));

  st.warnings.length = 0;
  await run({github, context: {repo: {owner: 'o', repo: 'r'}}, core, numbers: '171',
    unionMergePaths: 'NOTES.md',
    merge: (p, t, opts) => gitMerge(p, t, {...opts, remoteUrl})});
  assert.equal(st.failed, false);
  const notes = sh(bare, 'show', 'refs/heads/pr-list:NOTES.md');
  assert.match(notes, /alpha/);
  assert.match(notes, /beta/);

  // supersede-union-paths is reused for same-repo unions when union-merge-paths is empty
  // (aem #488: a supersede PR later conflicted in website/docs/**/*.md).
  sh(second, 'checkout', '-q', '-B', 'pr-fallback', 'origin/main');
  // origin/main may have moved after the union merge of pr-list; start from current main
  // after the NOTES.md beta commit. Add a new file on both sides.
  const mainNow = sh(bare, 'rev-parse', 'refs/heads/main').trim();
  sh(second, 'checkout', '-q', '-B', 'pr-fallback', mainNow);
  write2('LIST.md', '- MyIPScan\n');
  sh(second, 'add', '.'); sh(second, 'commit', '-qm', 'myipscan'); sh(second, 'push', '-q', '-u', 'origin', 'pr-fallback');
  const fbSha = sh(bare, 'rev-parse', 'refs/heads/pr-fallback').trim();
  sh(second, 'checkout', '-q', '-B', 'main', mainNow);
  write2('LIST.md', '- 12happy MX Lookup\n');
  sh(second, 'add', '.'); sh(second, 'commit', '-qm', '12happy'); sh(second, 'push', '-q', 'origin', 'main');
  const prFb = {number: 488, state: 'open', mergeable: false, mergeable_state: 'dirty', title: 'supersede',
    head: {sha: fbSha, ref: 'pr-fallback', repo: {full_name: 'org/repo'}},
    base: {ref: 'main', repo: {full_name: 'org/repo', default_branch: 'main'}}};
  github.rest.pulls.get = async ({pull_number}) => ({data: pull_number === 488 ? prFb : prList});
  st.warnings.length = 0;
  await run({github, context: {repo: {owner: 'o', repo: 'r'}}, core, numbers: '488',
    supersedeUnionPaths: 'LIST.md',
    merge: (p, t, opts) => gitMerge(p, t, {...opts, remoteUrl})});
  assert.equal(st.failed, false);
  const list = sh(bare, 'show', 'refs/heads/pr-fallback:LIST.md');
  assert.match(list, /MyIPScan/);
  assert.match(list, /12happy MX Lookup/);
  console.log('union gitMerge/run: ok');
})().catch(err => { console.error(err); process.exitCode = 1; }).finally(() => {
  fs.rmSync(root, {recursive: true, force: true});
});
