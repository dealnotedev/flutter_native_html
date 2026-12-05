// Downloads referenced images only for an explicitly opted-in public corpus.
// Both renderers then read the same local cache without network access.
import fs from 'node:fs';
import path from 'node:path';
import { assetsDir, imageRequests, loadCorpus, readJson, sha256, writeJson } from './common.mjs';
import { fetchPublicImage, isTrackerSize } from './net_guard.mjs';

const args = process.argv.slice(2);
if (!args.includes('--public-corpus')) {
  console.error('assets.mjs fetches every remote image of the corpus; pass --public-corpus only for public templates and archive pages, never for personal mail');
  process.exit(2);
}
const positional = args.filter((arg) => arg !== '--public-corpus');
const source = positional.shift();
if (!source || (positional.length && (positional[0] !== '--concurrency' || positional.length !== 2))) {
  console.error('usage: node assets.mjs <manifest.jsonl|dir> --public-corpus [--concurrency N]');
  process.exit(2);
}
const concurrency = Number(positional[1] ?? 16);
if (!Number.isSafeInteger(concurrency) || concurrency < 1) {
  console.error('--concurrency must be a positive integer');
  process.exit(2);
}

const indexFile = path.join(assetsDir, 'index.json');
const index = readJson(indexFile, {});
const urls = new Map();
for (const email of loadCorpus(source)) {
  for (const { url, width, height, relativeSize } of imageRequests(fs.readFileSync(email.file, 'utf8'))) {
    urls.set(url, (urls.get(url) ?? true) && !relativeSize && isTrackerSize(width, height));
  }
}
fs.mkdirSync(assetsDir, { recursive: true });

const pending = [];
for (const [url, trackerOnly] of urls) {
  if (trackerOnly) {
    index[url] = { status: 'skipped-tracker' };
  } else if (index[url]?.status !== 200 || index[url].retry) {
    pending.push(url);
  }
}
console.log(urls.size + ' image URLs, ' + pending.length + ' to fetch');

async function fetchOne(url) {
  const { body, ...entry } = await fetchPublicImage(url, {
    maxBytes: 8 * 1024 * 1024,
    timeoutMs: 15000,
  });
  if (body) {
    entry.file = sha256(url) + '.bin';
    fs.writeFileSync(path.join(assetsDir, entry.file), body);
  }
  return entry;
}

let next = 0;
let done = 0;
await Promise.all(
  Array.from({ length: Math.min(concurrency, pending.length) }, async () => {
    while (next < pending.length) {
      const url = pending[next++];
      index[url] = await fetchOne(url);
      if (++done % 200 === 0) {
        console.log(done + '/' + pending.length);
        writeJson(indexFile, index);
      }
    }
  }),
);
writeJson(indexFile, index);
const ok = Object.values(index).filter((entry) => entry.file).length;
console.log('cached ' + ok + '/' + Object.keys(index).length + ' -> ' + indexFile);
