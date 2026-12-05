// Renders each corpus email in headless Chrome and writes a layout dump + PNG.
// Usage: node chrome_capture.mjs <manifest.jsonl|dir> --run <name>
//   [--scheme light|dark] [--auto-dark] [--concurrency 8] [--force] [--filter re]
import fs from 'node:fs';
import path from 'node:path';
import puppeteer from 'puppeteer-core';
import { prepareHtml } from './chrome_markup.mjs';
import { dumpLayout } from './webview_layout.mjs';
import {
  assetFingerprint,
  assetsDir,
  captureJobs,
  captureSourceHash,
  captureKey,
  captureSettings,
  chromePath,
  chromeShimCss,
  clearCapture,
  fingerprintFiles,
  fontsManifest,
  harnessDir,
  hasCachedCapture,
  loadCorpus,
  readJson,
  runDir,
} from './common.mjs';

const args = process.argv.slice(2);
const option = (name, fallback) => {
  const i = args.indexOf(name);
  return i >= 0 ? args[i + 1] : fallback;
};
const source = args[0];
const run = option('--run', 'pilot');
const packageDefaults = args.includes('--package-defaults');
const fitToWidth = args.includes('--fit-to-width');
const shimCss = chromeShimCss + (packageDefaults
  ? ':where(html){font-size:14px}:where(table){border-spacing:0}' : '');
const concurrency = Number(option('--concurrency', '8'));
if (!Number.isSafeInteger(concurrency) || concurrency < 1) {
  throw new Error('--concurrency must be a positive integer');
}
const force = args.includes('--force');
const filter = option('--filter') ? new RegExp(option('--filter')) : null;
// Dark-mode references: `--scheme dark` emulates prefers-color-scheme (the
// CSS standard: author dark styles, `color-scheme` canvas); `--auto-dark`
// adds Chromium's algorithmic darkening (Android WebView's force dark),
// which applies at paint time, so only the screenshot shows its colors.
const scheme = option('--scheme', null);
const autoDark = args.includes('--auto-dark');
if (args.includes('--scheme') && !['light', 'dark'].includes(scheme)) {
  throw new Error('--scheme must be light or dark');
}
const outDir = path.join(runDir(run), 'chrome');
const assetIndex = readJson(path.join(assetsDir, 'index.json'), {});
const assetsFor = assetFingerprint(assetIndex);
const chrome = fs.statSync(chromePath);
const settingsKey = captureSettings(outDir, {
  scheme, autoDark, chromePath, shimCss, packageDefaults, fitToWidth,
  chromeSize: chrome.size, chromeModified: chrome.mtimeMs,
  inputs: fingerprintFiles([
    fontsManifest,
    ...Object.values(readJson(fontsManifest, {}).families ?? {})
      .flatMap((family) => family.faces.map((face) => face.file)),
    path.join(harnessDir, 'common.mjs'),
    path.join(harnessDir, 'chrome_markup.mjs'),
    path.join(harnessDir, 'webview_layout.mjs'),
    path.join(harnessDir, 'chrome_capture.mjs'),
    path.join(harnessDir, 'package-lock.json'),
  ]),
});
const ORIGIN = 'http://email.test/';

async function captureOne(page, { email, width, key, sourceHash }) {
  const base = path.join(outDir, key);
  const source = fs.readFileSync(email.file, 'utf8');
  if (captureSourceHash(email, source) !== sourceHash) {
    throw new Error(`Fixture changed during capture: ${email.id}`);
  }
  const html = prepareHtml(source, shimCss);
  const cacheKey = captureKey(settingsKey, sourceHash, assetsFor(html));
  if (!force && hasCachedCapture(base, cacheKey)) return 'cached';
  clearCapture(base);
  page.removeAllListeners('request');
  page.on('request', (request) => {
    const url = request.url();
    if (url === ORIGIN) {
      return request.respond({ status: 200, contentType: 'text/html; charset=utf-8', body: html });
    }
    const type = request.resourceType();
    if (type === 'image' || /\.(png|jpe?g|gif|webp|svg|bmp|ico)(\?|$)/i.test(url)) {
      const entry = assetIndex[url];
      if (entry?.file) {
        return request.respond({
          status: 200,
          contentType: entry.type || 'application/octet-stream',
          body: fs.readFileSync(path.join(assetsDir, entry.file)),
        });
      }
      return request.respond({ status: 404, body: '' });
    }
    // No external stylesheets, web fonts, frames or scripts: the renderer has none.
    return request.abort('blockedbyclient');
  });
  await page.setViewport({ width, height: 900, deviceScaleFactor: 1 });
  const started = Date.now();
  await page.goto(ORIGIN, { waitUntil: 'load', timeout: 30000 });
  const dump = await page.evaluate(dumpLayout, Boolean(email.emlFile));
  dump.id = email.id;
  dump.ms = Date.now() - started;
  const height = Math.min(Math.max(dump.docHeight, 1), 16000);
  await page.screenshot({
    path: base + '.png',
    clip: { x: 0, y: 0, width, height },
    captureBeyondViewport: true,
  });
  dump.capture = {
    key: cacheKey, settingsKey, sourceHash, complete: true, png: true,
    ...(email.emlFile ? { mime: true } : {}),
  };
  fs.writeFileSync(base + '.json', JSON.stringify(dump));
  return 'ok';
}

const corpus = loadCorpus(source).filter((email) => !filter || filter.test(email.id));
const jobs = [...captureJobs(corpus, outDir).values()];
const browser = await puppeteer.launch({
  executablePath: chromePath,
  headless: true,
  args: ['--hide-scrollbars', '--font-render-hinting=none', '--disable-lcd-text', '--force-color-profile=srgb'],
});
const stats = { ok: 0, cached: 0, failed: 0 };
const failures = [];
let next = 0;
await Promise.all(
  Array.from({ length: concurrency }, async () => {
    const page = await browser.newPage();
    await page.setJavaScriptEnabled(false);
    await page.setRequestInterception(true);
    const client = await page.createCDPSession();
    // Monospace like the renderer's Windows mapping (Chrome's own default is Consolas).
    await client.send('Page.setFontFamilies', { fontFamilies: { fixed: 'Courier New' } });
    if (scheme) await page.emulateMediaFeatures([{ name: 'prefers-color-scheme', value: scheme }]);
    if (autoDark) await client.send('Emulation.setAutoDarkModeOverride', { enabled: true });
    while (next < jobs.length) {
      const job = jobs[next++];
      try {
        stats[await captureOne(page, job)]++;
      } catch (error) {
        stats.failed++;
        failures.push({ id: job.email.id, width: job.width, error: String(error.message ?? error).slice(0, 300) });
      }
      const done = stats.ok + stats.cached + stats.failed;
      if (done % 50 === 0) console.log(`${done}/${jobs.length}`, stats);
    }
    await page.close();
  }),
);
await browser.close();
fs.writeFileSync(path.join(outDir, '_failures.json'), JSON.stringify(failures, null, 1));
console.log('chrome done', stats);
if (stats.failed) process.exitCode = 1;
