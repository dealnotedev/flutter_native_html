import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';
import './test_support.mjs';
import { captureJobs, captureKey, captureSourceHash, fingerprintFiles, jobKey, loadCorpus, writeJson } from './common.mjs';
import { checkStructure, compareJob } from './compare_lib.mjs';

function tempDirectory(t) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'email-capture-'));
  t.after(() => fs.rmSync(dir, { recursive: true, force: true }));
  return dir;
}

test('capture job names do not collide when email ids sanitize to the same name', () => {
  assert.notEqual(jobKey('source/mail', 375), jobKey('source_mail', 375));
  assert.notEqual(jobKey('source/mail', 375), jobKey('source/mail', 680));
});

test('capture keys vary with source, renderer settings and actual asset bytes', (t) => {
  const dir = tempDirectory(t);
  const input = path.join(dir, 'asset');
  fs.writeFileSync(input, 'old');
  const before = fingerprintFiles([input]);
  fs.writeFileSync(input, 'new');
  const after = fingerprintFiles([input]);
  const base = captureKey('settings', 'html', [before]);
  assert.notEqual(base, captureKey('settings', 'html', [after]));
  assert.notEqual(base, captureKey('updated', 'html', [before]));
  assert.notEqual(base, captureKey('settings', 'updated', [before]));
});

test('a manifest records all widths and rejects duplicate input ids', (t) => {
  const dir = tempDirectory(t);
  const file = path.join(dir, 'mail.html');
  fs.writeFileSync(file, '<p>Hello</p>');
  const email = { id: 'mail', file };
  const jobs = captureJobs([email], dir);
  assert.ok(jobs.size > 0);
  assert.throws(() => captureJobs([email, email], dir), /Duplicate capture job/);
  assert.throws(() => captureJobs([], dir), /No capture jobs/);
});

test('MIME jobs share a fingerprint of the original bytes and the browser reference', (t) => {
  const dir = tempDirectory(t);
  const manifest = path.join(dir, 'messages.jsonl');
  const reference = '<p>Sample reading body</p>';
  fs.writeFileSync(manifest, JSON.stringify({ id: 'mail', path: 'reference.html', eml: 'mail.eml' }));
  fs.writeFileSync(path.join(dir, 'reference.html'), reference);
  fs.writeFileSync(path.join(dir, 'mail.eml'), 'original fixture bytes');
  const [email] = loadCorpus(manifest);
  const before = captureSourceHash(email, reference);
  assert.equal(captureJobs([email], dir).values().next().value.sourceHash, before);
  fs.writeFileSync(email.emlFile, 'modified fixture bytes');
  const after = captureSourceHash(email, reference);
  assert.notEqual(after, before);
  assert.notEqual(captureSourceHash(email, reference.replace('Sample', 'Revised')), after);
});

test('MIME structure checks preserve link targets, CID image order and attached forward visibility', () => {
  const expected = {
    visibleText: ['body introduction', 'forwarded inline'],
    hiddenText: ['attached private sample'],
    links: ['https://north.example.test/page', 'https://south.example.test/page'],
    images: [{ width: 6, height: 8 }, { width: 8, height: 6 }],
    attachments: ['forward.eml'],
  };
  const dump = {
    words: ['Body', 'introduction', 'Forwarded', 'inline'].map((t) => ({ t })),
    links: expected.links,
    images: expected.images.map(({ width, height }) => ({ nw: width, nh: height, w: 20, h: 20 })),
  };
  const flutter = { ...dump, attachments: expected.attachments };
  assert.deepEqual(checkStructure({}, dump, flutter, expected), []);
  assert.deepEqual(checkStructure({}, dump, {
    ...flutter,
    words: [...flutter.words, ...['Attached', 'private', 'sample'].map((t) => ({ t }))],
    links: [...flutter.links].reverse(),
    images: [...flutter.images].reverse(),
    attachments: [],
  }, expected).map((problem) => problem.split(':')[0].split(' (')[0]), [
    'Flutter shows attachment-only text',
    'Flutter has different link targets from the fixture',
    'Flutter has different decoded images from the fixture',
    'Flutter has different attachments from the fixture',
  ]);
});

test('MIME geometry matches reference images to CID images without a shared URL', () => {
  const image = { x: 0, y: 0, w: 48, h: 33, nw: 16, nh: 11 };
  const chrome = { width: 390, words: [], capture: { mime: true }, images: [{ ...image, src: 'data:fixture' }] };
  const flutter = { ...chrome, images: [{ ...image, src: null }] };
  assert.deepEqual(compareJob('mail', chrome, flutter).imageIssues, []);
  assert.equal(compareJob('mail', chrome, {
    ...flutter, images: [{ ...image, nw: 17 }],
  }).imageIssues[0].kind, 'img-missing');
});

test('native comparison rejects missing widths and results from another platform', (t) => {
  const dir = tempDirectory(t);
  const manifest = path.join(dir, 'manifest.jsonl');
  const jobsFile = path.join(dir, 'jobs.json');
  const referenceFile = path.join(dir, 'webview.json');
  const flutterFile = path.join(dir, 'flutter.json');
  const reportFile = path.join(dir, 'report.json');
  const jobs = [390, 1280].map((width) => ({ id: 'mail', width, key: jobKey('mail', width) }));
  const text = 'Corpus';
  fs.writeFileSync(manifest, JSON.stringify({ id: 'mail', path: 'mail.html', eml: 'mail.eml', visibleText: [text] }));
  fs.writeFileSync(path.join(dir, 'mail.html'), `<p>${text}</p>`);
  fs.writeFileSync(path.join(dir, 'mail.eml'), 'synthetic fixture');
  writeJson(jobsFile, { jobs });
  const dumps = jobs.map((job) => ({
    ...job,
    words: [{ t: text, x: 0, y: 0, w: 55, h: 16, b: 0, fs: 16, fw: 400 }],
    images: [],
  }));
  writeJson(referenceFile, dumps.map((dump) => ({ ...dump, platform: { engine: 'Android WebView' } })));
  const replay = (platform, items) => {
    writeJson(flutterFile, items.map((dump) => ({ ...dump, platform, capture: { mime: true, complete: true } })));
    return spawnSync(process.execPath, [
      fileURLToPath(new URL('./native/compare.mjs', import.meta.url)),
      jobsFile, referenceFile, flutterFile, reportFile, manifest,
    ], { encoding: 'utf8' });
  };
  const clean = replay('android', dumps);
  assert.equal(clean.status, 0, clean.stderr);
  assert.equal(JSON.parse(fs.readFileSync(reportFile, 'utf8')).passed, 2);
  const missingWidth = replay('android', dumps.slice(0, 1));
  assert.equal(missingWidth.status, 1, missingWidth.stderr);
  assert.match(missingWidth.stderr, /1280: Flutter capture is missing/);
  const wrongPlatform = replay('windows', dumps);
  assert.equal(wrongPlatform.status, 1, wrongPlatform.stderr);
  assert.match(wrongPlatform.stderr, /must run on the same mobile platform/);
});

test('delta exits with an error for a regression or a missing capture', (t) => {
  const store = tempDirectory(t);
  const old = path.join(store, 'runs', 'old');
  const next = path.join(store, 'runs', 'next');
  const compare = () => spawnSync(process.execPath, [
    fileURLToPath(new URL('./delta.mjs', import.meta.url)),
    'old',
    'next',
  ], { encoding: 'utf8', env: { ...process.env, EMAIL_CORPUS_STORE: store } });
  const oldResults = [{ key: 'a', score: 0 }, { key: 'b', score: 0 }];
  writeJson(path.join(old, 'results.json'), { results: oldResults });
  writeJson(path.join(next, 'results.json'), { results: oldResults });
  const clean = compare();
  assert.equal(clean.status, 0, clean.stderr);
  writeJson(path.join(next, 'results.json'), { results: [oldResults[0]] });
  assert.match(compare().stderr, /1 missing/);
  assert.equal(compare().status, 1);
  writeJson(path.join(next, 'results.json'), { results: [{ key: 'a', score: 1 }, oldResults[1]] });
  assert.equal(compare().status, 1);
});

test('structural comparison gates visible text, decoded images, and required widths', (t) => {
  const store = tempDirectory(t);
  const run = path.join(store, 'runs', 'calibration');
  const contract = path.join(store, 'required.json');
  const src = 'https://assets.example.test/workshop-badge.png';
  writeJson(contract, { mail: { text: 'workshop handout', decodedImage: { src, width: 8, height: 8 } } });
  const key = jobKey('mail', 375);
  const paths = {};
  for (const side of ['chrome', 'flutter']) {
    const dir = path.join(run, side);
    writeJson(path.join(dir, '_jobs.json'), { [key]: { id: 'mail', sourceHash: 'fixture' } });
    writeJson(path.join(dir, '_capture.json'), { key: side });
    paths[side] = path.join(dir, `${key}.json`);
  }
  const dump = (side, x) => ({
    id: 'mail', width: 375,
    capture: { complete: true, sourceHash: 'fixture', settingsKey: side },
    blocks: [{ sig: [] }],
    words: ['Workshop', 'handout', 'available'].map((t) => ({ t, x, y: 0, w: 30, h: 10, b: 0 })),
    images: [{ src, x, y: 20, w: 48, h: 48, nw: 8, nh: 8 }],
  });
  const compare = (widths = '375') => spawnSync(process.execPath, [
    fileURLToPath(new URL('./compare.mjs', import.meta.url)),
    '--run', 'calibration', '--require-structure', contract,
  ], { encoding: 'utf8', env: { ...process.env, EMAIL_CORPUS_STORE: store, WIDTHS: widths } });
  writeJson(paths.chrome, dump('chrome', 0));
  const flutter = dump('flutter', 90);
  writeJson(paths.flutter, flutter);
  const clean = compare();
  assert.equal(clean.status, 0, clean.stderr);
  assert.match(compare('375,680').stderr, /required capture is missing/);

  flutter.images[0].nw = null;
  flutter.words.pop();
  writeJson(paths.flutter, flutter);
  const regression = compare();
  assert.equal(regression.status, 1, regression.stderr);
  assert.match(regression.stderr, /1 missing visible words/);
  assert.match(regression.stderr, /Flutter is missing the decoded 8×8 image/);
});
