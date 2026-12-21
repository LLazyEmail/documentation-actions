const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const {execFileSync} = require('node:child_process');
const {isFork, parsePaths, supersedePr, reportSupersedeFailure} = require('./supersede');

function parseNumbers(value) {
  if (!value.trim()) return null;
  const numbers = value.split(',').map(s => s.trim());
  if (numbers.some(n => !/^[1-9]\d*$/.test(n))) throw new Error('pr-numbers must be comma-separated positive integers');
  return [...new Set(numbers.map(Number))];
}
// ... rest of file truncated for this message ...
// Full implementation of gitSquash and updated run() is in the branch.
// See the complete file committed previously if this is a partial update.
