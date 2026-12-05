// Prepares the same MIME corpus for the Android and iOS reference apps.
import fs from 'node:fs';
import path from 'node:path';
import { chromeShimCss, harnessDir, jobKey, loadCorpus, widths, writeJson } from '../common.mjs';
import { prepareHtml } from '../chrome_markup.mjs';
import { dumpLayout } from '../webview_layout.mjs';

const [outDir, manifest = path.join(harnessDir, 'mime_fixtures', 'manifest.jsonl')] = process.argv.slice(2);
if (!outDir) throw new Error('Usage: node native/jobs.mjs <output directory> [MIME manifest]');

const viewport = '<meta name="viewport" content="width=device-width,initial-scale=1,shrink-to-fit=no">';
const contentPolicy = '<meta http-equiv="Content-Security-Policy" content="default-src \'none\'; img-src data:; style-src \'unsafe-inline\'">';
const jobWidths = process.env.WIDTHS == null ? [390, 1280] : widths;
const jobs = [];
const messages = Object.create(null);
for (const fixture of loadCorpus(manifest)) {
  const { id, emlFile, file } = fixture;
  if (!emlFile || typeof id !== 'string' || !id || Object.hasOwn(messages, id)) {
    throw new Error(`Expected a distinct MIME fixture ID and EML file: ${id}`);
  }
  const html = prepareHtml(fs.readFileSync(file, 'utf8'), chromeShimCss, viewport + contentPolicy);
  messages[id] = fs.readFileSync(emlFile).toString('base64');
  for (const width of jobWidths) jobs.push({ id, key: jobKey(id, width), width, html });
}
if (!jobs.length) throw new Error('No MIME capture jobs');
writeJson(path.join(outDir, 'jobs.json'), { script: `(${dumpLayout.toString()})(true)`, jobs });
writeJson(path.join(outDir, 'flutter-defines.json'), {
  FNH_CORPUS_JOBS: JSON.stringify({
    jobs: jobs.map(({ id, key, width }) => ({ id, key, width })),
    messages,
  }),
});
