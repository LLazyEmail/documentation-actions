// Opt-in resolvers for same-repo merge conflicts in union-merge-paths:
// 1. addition-only: both sides only added lines against the merge base → keep both (git merge-file --union)
// 2. markdown tables: rows keyed by the first cell, empty cells yield to non-empty ones;
//    contradictory non-empty values are not resolved.
const {execFileSync} = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');

const splitLines = text => String(text || '').split('\n');
const empty = value => !String(value || '').trim();
const isTableRow = line => /^\s*\|.*\|\s*$/.test(line);
const isSeparator = line => /^\s*\|?\s*:?-{3,}:?\s*(\|\s*:?-{3,}:?\s*)+\|?\s*$/.test(line);

function onlyAdded(base, side) {
  const b = splitLines(base);
  const s = splitLines(side);
  let i = 0;
  for (const line of s) {
    if (i < b.length && line === b[i]) i++;
  }
  return i >= b.length;
}

function mergeFileUnion(base, ours, theirs) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'union-'));
  const write = (name, text) => {
    const file = path.join(dir, name);
    fs.writeFileSync(file, text);
    return file;
  };
  try {
    return execFileSync('git', ['merge-file', '-p', '--union', write('ours', ours), write('base', base), write('theirs', theirs)],
      {encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe']});
  } finally { fs.rmSync(dir, {recursive: true, force: true}); }
}

function parseCells(line) {
  const trimmed = line.trim();
  const inner = trimmed.startsWith('|') ? trimmed.slice(1) : trimmed;
  const body = inner.endsWith('|') ? inner.slice(0, -1) : inner;
  return body.split('|').map(cell => cell.trim());
}

function formatRow(cells) {
  return `| ${cells.join(' | ')} |`;
}

function readBlocks(text) {
  const lines = splitLines(text);
  const blocks = [];
  let i = 0;
  while (i < lines.length) {
    if (isTableRow(lines[i]) && i + 1 < lines.length && isSeparator(lines[i + 1])) {
      const header = parseCells(lines[i]);
      const sep = lines[i + 1];
      const rows = [];
      i += 2;
      while (i < lines.length && isTableRow(lines[i]) && !isSeparator(lines[i])) {
        rows.push(parseCells(lines[i]));
        i++;
      }
      blocks.push({type: 'table', header, sep, rows});
    } else {
      const start = i;
      i++;
      while (i < lines.length && !(isTableRow(lines[i]) && i + 1 < lines.length && isSeparator(lines[i + 1]))) i++;
      blocks.push({type: 'text', text: lines.slice(start, i).join('\n')});
    }
  }
  return blocks;
}

function mergeCells(ours, theirs) {
  const width = Math.max(ours.length, theirs.length);
  const cells = [];
  for (let i = 0; i < width; i++) {
    const a = ours[i] || '';
    const b = theirs[i] || '';
    if (a === b || empty(a) && empty(b)) cells.push(a || b);
    else if (empty(a)) cells.push(b);
    else if (empty(b)) cells.push(a);
    else return null;
  }
  return cells;
}

function keyRows(rows) {
  const map = new Map();
  for (const row of rows) {
    const key = row[0] == null ? '' : row[0];
    if (map.has(key)) return null;
    map.set(key, row);
  }
  return map;
}

function mergeTable(ours, theirs) {
  if (ours.header.join('\0') !== theirs.header.join('\0')) return null;
  const o = keyRows(ours.rows);
  const t = keyRows(theirs.rows);
  if (!o || !t) return null;
  const keys = [];
  for (const key of o.keys()) if (!keys.includes(key)) keys.push(key);
  for (const key of t.keys()) if (!keys.includes(key)) keys.push(key);
  const rows = [];
  for (const key of keys) {
    if (!o.has(key)) { rows.push(t.get(key)); continue; }
    if (!t.has(key)) { rows.push(o.get(key)); continue; }
    const cells = mergeCells(o.get(key), t.get(key));
    if (!cells) return null;
    rows.push(cells);
  }
  return {type: 'table', header: ours.header, sep: ours.sep, rows};
}

function renderBlocks(blocks) {
  return blocks.map(block => {
    if (block.type === 'text') return block.text;
    return [formatRow(block.header), block.sep, ...block.rows.map(formatRow)].join('\n');
  }).join('\n');
}

function mergeMarkdownTables(base, ours, theirs) {
  const o = readBlocks(ours);
  const t = readBlocks(theirs);
  if (o.length !== t.length) return null;
  const blocks = [];
  for (let i = 0; i < o.length; i++) {
    if (o[i].type !== t[i].type) return null;
    if (o[i].type === 'text') {
      if (o[i].text === t[i].text) { blocks.push(o[i]); continue; }
      // Allow one side to only have changed tables; prose must match.
      return null;
    }
    const merged = mergeTable(o[i], t[i]);
    if (!merged) return null;
    blocks.push(merged);
  }
  // Require at least one table, otherwise this isn't the right resolver.
  if (!blocks.some(b => b.type === 'table')) return null;
  return renderBlocks(blocks);
}

function resolveUnion(base, ours, theirs) {
  if (base == null || ours == null || theirs == null) return null;
  if (onlyAdded(base, ours) && onlyAdded(base, theirs)) return mergeFileUnion(base, ours, theirs);
  return mergeMarkdownTables(base, ours, theirs);
}

module.exports = {onlyAdded, mergeFileUnion, mergeMarkdownTables, resolveUnion, parseCells, mergeCells};
