// Per-job and cumulative score regression gate.
import path from 'node:path';
import { readJson, runDir, writeJson } from './common.mjs';

const [base, next, ...args] = process.argv.slice(2);
const option = (name, fallback) => {
  const i = args.indexOf(name);
  return i < 0 ? fallback : args[i + 1];
};
const threshold = Number(option('--threshold', 0.05));
const totalBudget = Number(option('--total-budget', 1));
const output = option('--json');
if (!base || !next || !Number.isFinite(threshold) || threshold < 0 ||
    !Number.isFinite(totalBudget) || totalBudget < 0) {
  throw new Error('Usage: node delta.mjs <baseline run> <candidate run> [--threshold N] [--total-budget N] [--json <file>]');
}

function load(run) {
  const { totals, results } = readJson(path.join(runDir(run), 'results.json'));
  if (!results.length || totals?.skipped) {
    throw new Error('Incomplete comparison: ' + run);
  }
  return new Map(results.map((result) => [result.key, result]));
}

const before = load(base);
const after = load(next);
const rows = [];
const crashes = [];
const alignmentTimeouts = [];
const newErrors = [];
for (const [key, result] of after) {
  const previous = before.get(key);
  if (!previous) continue;
  const errors = [previous.errors?.length ?? 0, result.errors?.length ?? 0];
  const delta = result.score - previous.score;
  rows.push({ key, before: previous.score, after: result.score, delta, errors });
  if (result.crashed && !previous.crashed) crashes.push(key);
  if (result.alignmentTimeout && !previous.alignmentTimeout) alignmentTimeouts.push(key);
  if (!errors[0] && errors[1]) newErrors.push(key);
}
const worse = rows.filter((row) => row.delta - threshold > 1e-9).sort((a, b) => b.delta - a.delta);
const better = rows.filter((row) => row.delta + threshold < -1e-9).sort((a, b) => a.delta - b.delta);
const missing = [...before.keys()].filter((key) => !after.has(key));
const added = [...after.keys()].filter((key) => !before.has(key));
const sum = (run) => [...run.values()].reduce((total, result) => total + result.score, 0);
const totalBefore = sum(before);
const totalAfter = sum(after);
const totalDelta = totalAfter - totalBefore;
const exceedsTotalBudget = totalDelta - totalBudget > 1e-9;

console.log(`jobs ${rows.length}; total score ${totalBefore.toFixed(1)} -> ${totalAfter.toFixed(1)}; better ${better.length}, worse ${worse.length}`);
function printRows(name, values) {
  console.log(name + ':');
  for (const row of values.slice(0, 30)) {
    console.log(`  ${row.delta.toFixed(3)}\t${row.before} -> ${row.after}\t${row.key}\terrors ${row.errors.join('->')}`);
  }
}
printRows('worse', worse);
printRows('better', better);
if (missing.length || added.length) {
  console.error(`Job sets differ: ${missing.length} missing, ${added.length} added`);
}
if (exceedsTotalBudget) console.error(`Total score increased by ${totalDelta.toFixed(3)} (budget ${totalBudget})`);
if (newErrors.length) console.error(`Jobs with new renderer errors: ${newErrors.join(', ')}`);
if (crashes.length) console.error(`New crashes: ${crashes.join(', ')}`);
if (alignmentTimeouts.length) console.error(`New alignment timeouts: ${alignmentTimeouts.join(', ')}`);

const failed = Boolean(worse.length || missing.length || added.length ||
  exceedsTotalBudget || newErrors.length || crashes.length || alignmentTimeouts.length);
if (output) {
  writeJson(output, {
    failed, jobs: rows.length, better: better.length, worse: worse.length,
    totalBefore, totalAfter, totalDelta, totalBudget, exceedsTotalBudget,
    failingKeys: {
      worse: worse.map((row) => row.key), missing, added, newErrors, crashes, alignmentTimeouts,
    },
  });
}
if (failed) process.exitCode = 1;
