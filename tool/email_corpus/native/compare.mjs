import path from 'node:path';

import { checkStructure, compareJob } from '../compare_lib.mjs';
import { harnessDir, jobKey, loadCorpus, readJson, writeJson } from '../common.mjs';

const [jobsFile, webviewFile, flutterFile, reportFile, manifest = path.join(harnessDir, 'mime_fixtures', 'manifest.jsonl')] = process.argv.slice(2);
if (!reportFile) {
  throw new Error('Usage: node native/compare.mjs <jobs.json> <webview.json> <flutter.json> <report.json> [MIME manifest]');
}

const corpus = loadCorpus(manifest);
const fixtures = new Map(corpus.map((fixture) => [fixture.id, fixture]));
const { jobs } = readJson(jobsFile);
const widths = [...new Set(jobs.map(({ width }) => width))];
const expectedKeys = new Set(corpus.flatMap(({ id }) => widths.map((width) => jobKey(id, width))));
const keys = new Set();
for (const { id, width, key } of jobs) {
  if (!fixtures.has(id) || !Number.isSafeInteger(width) || width <= 0 || key !== jobKey(id, width) || keys.has(key)) {
    throw new Error(`Invalid or duplicate capture job: ${id} at ${width}`);
  }
  keys.add(key);
}
if (!keys.size || keys.size !== expectedKeys.size || fixtures.size !== corpus.length) {
  throw new Error('The jobs must cover each MIME fixture at every specified width');
}

function indexDumps(file) {
  const dumps = new Map();
  for (const dump of readJson(file)) {
    if (!keys.has(dump.key) || dumps.has(dump.key)) {
      throw new Error(`${file} contains an unexpected or duplicate job: ${dump.key}`);
    }
    dumps.set(dump.key, dump);
  }
  return dumps;
}

const webviews = indexDumps(webviewFile);
const flutters = indexDumps(flutterFile);
const contentBottom = ({ words, images }) =>
  Math.max(0, ...[...words, ...images.filter(({ bg }) => !bg)].map(({ y, h }) => y + h));
const round = (value) => Math.round(value * 10) / 10;
const platform = (dump) => dump.platform?.engine === 'Android WebView' ? 'android' : dump.platform;
const engine = (dump) => dump.platform?.engine ?? dump.engine;
const cases = jobs.map(({ id, key, width }) => {
  const reference = webviews.get(key);
  const flutter = flutters.get(key);
  const problems = [];
  for (const [label, dump] of [['WebView', reference], ['Flutter', flutter]]) {
    if (!dump || dump.id !== id || dump.width !== width || !Array.isArray(dump.words) || !Array.isArray(dump.images)) {
      problems.push(`${label} capture is missing or has invalid layout data`);
    }
  }
  if (problems.length) return { id, key, width, problems, errors: flutter?.errors ?? [] };
  const referenceEngine = engine(reference);
  const referencePlatform = platform(reference);
  if (!['Android WebView', 'WKWebView'].includes(referenceEngine) || referencePlatform !== flutter.platform) {
    problems.push('WebView and Flutter must run on the same mobile platform');
  }
  if (flutter.capture?.complete !== true) problems.push('Flutter capture is incomplete');
  if (flutter.failedImages) problems.push(`${flutter.failedImages} images failed to decode`);

  const browser = { ...reference, capture: { mime: true } };
  const result = compareJob(key, browser, flutter);
  if (result.alignmentTimeout) problems.push('Word alignment timed out');
  if (result.extra) problems.push(`${result.extra} unexpected visible words`);
  problems.push(...checkStructure(result, browser, flutter, fixtures.get(id), referenceEngine));
  const webviewBottom = round(contentBottom(browser));
  const flutterBottom = round(contentBottom(flutter));
  const inlineImages = (dump) => dump.images.filter(({ bg, nw, nh }) => !bg && nw > 0 && nh > 0);
  // The MIME manifest uses distinct intrinsic sizes to identify each image.
  const imagePositions = inlineImages(browser).flatMap((image) => {
    const match = inlineImages(flutter).find(({ nw, nh }) => nw === image.nw && nh === image.nh);
    if (!match) return [];
    return [{
      intrinsic: [image.nw, image.nh],
      webview: [image.x, image.y, image.w, image.h].map(round),
      flutter: [match.x, match.y, match.w, match.h].map(round),
    }];
  });
  return {
    ...result,
    engine: referenceEngine,
    platform: referencePlatform,
    contentBottom: { webview: webviewBottom, flutter: flutterBottom, delta: round(flutterBottom - webviewBottom) },
    imagePositions,
    problems,
  };
});

const failed = cases.filter(({ problems }) => problems.length > 0);
const reference = webviews.values().next().value;
writeJson(reportFile, {
  reference: {
    engine: engine(reference ?? {}),
    platform: reference?.platform,
    platformVersion: reference?.platformVersion,
    userAgent: reference?.userAgent,
  },
  widths,
  passed: cases.length - failed.length,
  cases,
});
for (const item of failed) console.error(`${item.id} at ${item.width}: ${[...item.problems, ...item.errors].join('; ')}`);
console.log(`${cases.length - failed.length}/${cases.length} structural checks passed (${widths.join(', ')} CSS px). ${reportFile}`);
if (failed.length) process.exitCode = 1;
