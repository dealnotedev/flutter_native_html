import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';
import './test_support.mjs';
import { hasLeadingDoctype } from './chrome_markup.mjs';
import { chromeShimCss, flutterConfig } from './common.mjs';
import { align, compareJob, compareOverflow, lineIndex, registeredCssProperties } from './compare_lib.mjs';
import { mjmlOptions } from './collect/lib/mjml_options.mjs';
import { darkGate } from './dark_gate.mjs';

test('doctype scan is linear and ignores comments and non-leading markup', () => {
  const start = performance.now();
  assert.equal(hasLeadingDoctype('<!-- <!DOCTYPE html>-->'.repeat(30)), false);
  assert.ok(performance.now() - start < 50);
  assert.equal(hasLeadingDoctype(' <!-- comment --> <!DoCtYpE html>'), true);
  assert.equal(hasLeadingDoctype('<!-- unfinished <!DOCTYPE html>'), false);
  assert.equal(hasLeadingDoctype('text <!DOCTYPE html>'), false);
});

test('MJML collection never expands local includes', () => {
  assert.equal(mjmlOptions.ignoreIncludes, true);
});

test('both harness sides start with normal line height', () => {
  assert.doesNotMatch(chromeShimCss, /line-height/);
  assert.equal(Object.hasOwn(flutterConfig, 'defaultLineHeight'), false);
});

test('alignment timeout is distinct from an empty alignment', () => {
  const words = (prefix) => Array.from({ length: 4000 }, (_, n) => ({ n: prefix + n }));
  assert.deepEqual(align(words('a'), words('b'), { timeout: 0 }), { timedOut: true });
  assert.deepEqual(align([], []), { pairs: [], missing: [], extra: [] });
  const side = (prefix) => ({ width: 10, words: words(prefix).map(({ n }) => ({ t: n })) });
  const score = compareJob('timeout', side('a'), side('b'), { timeout: 0 });
  assert.equal(score.alignmentTimeout, true);
  assert.equal(score.score, 9);
});

test('RTL words staying on the same y-center stay on a single line', () => {
  assert.deepEqual(lineIndex([
    { x: 60, y: 0, w: 20, h: 10, b: 0 },
    { x: 30, y: 0, w: 20, h: 10, b: 0 },
    { x: 60, y: 12, w: 20, h: 10, b: 0 },
    { x: 0, y: 12, w: 20, h: 10, b: 1 },
  ]), [0, 0, 1, 2]);
});

test('CJK graphemes are matched across multiple visual lines', () => {
  const words = ['你', '好', '世', '界'].map((t, index) => ({
    t, b: 0, x: index % 2 * 11, y: Math.floor(index / 2) * 14, w: 11, h: 12,
  }));
  assert.deepEqual(lineIndex(words), [0, 0, 1, 1]);
  const score = compareJob('cjk', { width: 24, words }, { width: 24, words });
  assert.equal(score.score, 0);
});

test('box and content overflows are compared independently in both directions', () => {
  const contentOutside = { words: [], contentWidth: 255, boxWidth: 200 };
  const boxOutside = { words: [], contentWidth: 200, boxWidth: 255 };
  assert.deepEqual(compareOverflow(contentOutside, boxOutside, 200), {
    content: { chrome: true, flutter: false },
    box: { chrome: false, flutter: true },
    penalty: 1,
  });
});

test('tiled and non-tiled background requests match browser backgrounds', () => {
  const images = ['repeat', 'fixed'].map((src) => ({ src, bg: true, x: 0, y: 0, w: 10, h: 10 }));
  const result = compareJob('bg', { width: 20, words: [], images }, {
    width: 20, words: [], images: images.map(({ src, bg }) => ({ src, bg })),
  });
  assert.deepEqual(result.imageIssues, []);
});

test('registry inventory distinguishes properties from value literals', () => {
  const registered = registeredCssProperties(fs.readFileSync(
    new URL('../../lib/src/css/css_property_registry.dart', import.meta.url), 'utf8',
  ));
  assert.ok(registered.has('text-overflow'));
  assert.ok(registered.has('word-wrap'));
  assert.equal(registered.has('clip'), false);
});

test('regression gate catches cumulative drift, first errors, crashes and timeouts', (t) => {
  const store = fs.mkdtempSync(path.join(os.tmpdir(), 'email-delta-'));
  t.after(() => fs.rmSync(store, { recursive: true, force: true }));
  fs.mkdirSync(path.join(store, 'runs', 'base'), { recursive: true });
  fs.mkdirSync(path.join(store, 'runs', 'next'), { recursive: true });
  const pathFor = (run) => path.join(store, 'runs', run, 'results.json');
  const before = Array.from({ length: 40 }, (_, n) => ({ key: String(n), score: 0 }));
  fs.writeFileSync(pathFor('base'), JSON.stringify({ results: before }));
  const json = path.join(store, 'summary.json');
  const compare = () => spawnSync(process.execPath, [
    fileURLToPath(new URL('./delta.mjs', import.meta.url)), 'base', 'next', '--json', json,
  ], { encoding: 'utf8', env: { ...process.env, EMAIL_CORPUS_STORE: store } });
  const run = (results) => {
    fs.writeFileSync(pathFor('next'), JSON.stringify({ results }));
    return compare();
  };
  assert.equal(run(before).status, 0);
  assert.equal(run(before.map((row) => ({ ...row, score: 0.04 }))).status, 1);
  assert.equal(JSON.parse(fs.readFileSync(json)).exceedsTotalBudget, true);
  for (const [flag, key] of [
    [{ errors: ['synthetic error'] }, 'newErrors'],
    [{ crashed: true }, 'crashes'],
    [{ alignmentTimeout: true }, 'alignmentTimeouts'],
  ]) {
    assert.equal(run([{ ...before[0], ...flag }, ...before.slice(1)]).status, 1);
    assert.deepEqual(JSON.parse(fs.readFileSync(json)).failingKeys[key], ['0']);
  }
});

test('dark comparison fails for a three point low-contrast regression', () => {
  const initial = { key: 'synthetic', darkSupport: true, chromeLow: 0.04, flutterLow: 0.04 };
  const worse = { ...initial, flutterLow: 0.07 };
  assert.equal(darkGate([initial]).failed, false);
  assert.equal(darkGate([worse]).failed, true);
  assert.equal(darkGate([worse], { baseline: [initial] }).failed, true);
  assert.equal(darkGate([worse], { baseline: [worse] }).failed, false);
});
