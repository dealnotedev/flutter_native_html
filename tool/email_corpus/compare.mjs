// Compares Chrome and Flutter layout dumps of a run and writes metrics,
// root-cause clusters and an HTML report.
// Usage: node compare.mjs --run <name> [--corpus <manifest|dir>]
//   [--require-structure <expectations.json|mime-manifest.jsonl>]
import fs from 'node:fs';
import path from 'node:path';
import { checkStructure, compareJob, registeredCssProperties } from './compare_lib.mjs';
import { comparisonJobs, currentCaptureSettings, jobKey, loadCorpus, matchesCaptureSettings, readJson, repoDir, runDir, widths, writeJson } from './common.mjs';

const args = process.argv.slice(2);
const option = (name, fallback) => {
  const i = args.indexOf(name);
  return i >= 0 ? args[i + 1] : fallback;
};
const run = option('--run', 'pilot');
const structureFile = option('--require-structure');
if (args.includes('--require-structure') && !structureFile) {
  throw new Error('--require-structure requires an expectations file');
}
const mimeStructures = structureFile?.endsWith('.jsonl');
const expectedEntries = !structureFile ? null : mimeStructures
  ? loadCorpus(structureFile).map((fixture) => [fixture.id, fixture])
  : Object.entries(readJson(structureFile));
const expectations = expectedEntries && new Map(expectedEntries);
if (expectations?.size === 0) throw new Error('No structural expectations supplied');
if (expectations && expectations.size !== expectedEntries.length) {
  throw new Error('Duplicate structural fixture ID');
}
const strings = (values) => Array.isArray(values) &&
  values.every((value) => typeof value === 'string' && value.trim());
const dimensions = ({ width, height } = {}) =>
  [width, height].every((value) => Number.isSafeInteger(value) && value > 0);
for (const [id, expected] of expectations ?? []) {
  if (typeof id !== 'string' || !id.trim() || !expected) {
    throw new Error(`Invalid structural expectations for ${id}`);
  }
  const { decodedImage } = expected;
  const valid = mimeStructures
    ? expected.emlFile && strings(expected.visibleText) && expected.visibleText.length > 0 &&
      strings(expected.hiddenText) && strings(expected.links) && strings(expected.attachments) &&
      Array.isArray(expected.images) && expected.images.every((image) => image && dimensions(image))
    : typeof expected.text === 'string' && expected.text.trim() &&
      (decodedImage === undefined ||
        (typeof decodedImage?.src === 'string' && decodedImage.src && dimensions(decodedImage)));
  if (!valid) throw new Error(`Invalid structural expectations for ${id}`);
}
const dir = runDir(run);
const reportDir = path.join(dir, 'report');
fs.mkdirSync(path.join(reportDir, 'jobs'), { recursive: true });

// ---------- run over all jobs ----------
const chromeDir = path.join(dir, 'chrome');
const flutterDir = path.join(dir, 'flutter');
const chromeSettings = currentCaptureSettings(chromeDir);
const flutterSettings = currentCaptureSettings(flutterDir);
if (!chromeSettings || !flutterSettings) throw new Error('Run both capture tools before comparing');
const jobs = comparisonJobs(chromeDir, flutterDir);
const results = [];
const blocksByJob = new Map();
const incomplete = [];
const structuralFailures = [];
const requiredJobs = new Set(
  [...(expectations?.keys() ?? [])].flatMap((id) => widths.map((width) => jobKey(id, width))),
);
// Sources whose public web view is not the sent email (e.g. Flodesk renders
// text in SVG foreignObject on the web, as images in the email).
const exclude = new RegExp(option('--exclude', '(?:^|/)flodesk-'));
for (const [key, job] of jobs) {
  if (exclude.test(job.id) || exclude.test(key)) continue;
  const file = key + '.json';
  const chrome = readJson(path.join(chromeDir, file), null);
  const flutter = readJson(path.join(flutterDir, file), null);
  if (!chrome || !flutter || !chrome.capture?.complete || !job.sourceHash ||
      chrome.capture.sourceHash !== job.sourceHash ||
      flutter.capture?.sourceHash !== job.sourceHash ||
      !matchesCaptureSettings(chrome, chromeSettings) ||
      !matchesCaptureSettings(flutter, flutterSettings)) {
    incomplete.push(key);
    continue;
  }
  if (!flutter.capture.complete || !flutter.words) {
    results.push({ key, id: chrome.id, width: chrome.width, score: 9, crashed: true, errors: flutter.errors, words: chrome.words.length, issueWords: {}, blockIssues: [], imageIssues: [] });
    continue;
  }
  const result = compareJob(key, chrome, flutter);
  if (expectations) {
    const expected = expectations.get(job.id);
    requiredJobs.delete(key);
    const problems = expected
      ? checkStructure(result, chrome, flutter, expected)
      : ['fixture has no structural expectations'];
    if (problems.length) structuralFailures.push({ key, problems });
  }
  results.push(result);
  blocksByJob.set(key, chrome.blocks);
}
for (const key of requiredJobs) {
  structuralFailures.push({ key, problems: ['required capture is missing or invalid'] });
}
results.sort((a, b) => b.score - a.score);

// ---------- feature lift clustering (unit: Chrome block with words) ----------
const featureStats = new Map();
const categoryTotals = {};
let totalBlocks = 0;
for (const result of results) {
  const blocks = blocksByJob.get(result.key);
  if (!blocks) continue;
  const issuesByBlock = new Map(result.blockIssues.map((b) => [b.block, b.issues]));
  blocks.forEach((block, id) => {
    totalBlocks++;
    const issues = issuesByBlock.get(id) ?? [];
    for (const issue of new Set(issues)) categoryTotals[issue] = (categoryTotals[issue] ?? 0) + 1;
    for (const feature of block.sig) {
      let s = featureStats.get(feature);
      if (!s) featureStats.set(feature, (s = { feature, blocks: 0, emails: new Set(), issues: {} }));
      s.blocks++;
      s.emails.add(result.id);
      for (const issue of new Set(issues)) {
        const t = (s.issues[issue] ??= { blocks: 0, emails: new Set() });
        t.blocks++;
        t.emails.add(result.id);
      }
    }
  });
}
const clusters = {};
for (const [issue, count] of Object.entries(categoryTotals)) {
  const base = count / totalBlocks;
  clusters[issue] = [...featureStats.values()]
    .filter((s) => s.issues[issue] && s.blocks >= 5)
    .map((s) => {
      const hit = s.issues[issue];
      const rate = hit.blocks / s.blocks;
      return { feature: s.feature, lift: Math.round((rate / base) * 100) / 100, rate: Math.round(rate * 1000) / 1000, blocks: s.blocks, issueBlocks: hit.blocks, emails: hit.emails.size };
    })
    .filter((c) => c.lift > 1.3 && c.emails >= 2)
    .sort((a, b) => b.emails * (b.lift - 1) - a.emails * (a.lift - 1))
    .slice(0, 25);
}

// ---------- static CSS coverage ----------
const supported = registeredCssProperties(fs.readFileSync(
  path.join(repoDir, 'lib/src/css/css_property_registry.dart'), 'utf8',
));
const cssUsage = new Map();
const categoryById = new Map();
const corpusSource = option('--corpus');
if (corpusSource) {
  for (const email of loadCorpus(corpusSource)) {
    categoryById.set(email.id, email.category ?? email.source ?? email.id.split('/')[0] ?? 'uncategorized');
    if (!fs.existsSync(email.file)) continue;
    const html = fs.readFileSync(email.file, 'utf8');
    const css = [...html.matchAll(/<style[^>]*>([\s\S]*?)<\/style>/gi)].map((m) => m[1]).join('\n');
    const inline = [...html.matchAll(/\sstyle\s*=\s*("([^"]*)"|'([^']*)')/gi)].map((m) => m[2] ?? m[3]).join(';');
    const props = new Set();
    for (const m of (css.replace(/\/\*[\s\S]*?\*\//g, '') + ';' + inline).matchAll(/(?:^|[;{\s])(-?[a-z][a-z-]*)\s*:(?!:)/gi)) props.add(m[1].toLowerCase());
    for (const m of css.matchAll(/@([a-z-]+)/gi)) props.add('@' + m[1].toLowerCase());
    for (const prop of props) {
      if (supported.has(prop)) continue;
      cssUsage.set(prop, (cssUsage.get(prop) ?? 0) + 1);
    }
  }
}
const unsupportedCss = [...cssUsage]
  .filter(([p]) => !p.startsWith('mso-') && !p.startsWith('-ms-') && !p.startsWith('-webkit-text-size') && !/^(http|https|mailto)$/.test(p))
  .sort((a, b) => b[1] - a[1])
  .slice(0, 80);

// ---------- totals ----------
const totals = {
  jobs: results.length,
  skipped: incomplete.length,
  crashed: results.filter((r) => r.crashed).length,
  alignmentTimeouts: results.filter((r) => r.alignmentTimeout).length,
  ...(expectations && { structuralFailures: structuralFailures.length }),
};
const categories = new Map();
for (const r of results) {
  const category = categoryById.get(r.id) ?? 'uncategorized';
  if (!categories.has(category)) categories.set(category, { jobs: 0, score: 0 });
  const scores = categories.get(category);
  scores.jobs++;
  scores.score += r.score;
  for (const [issue, words] of Object.entries(r.issueWords ?? {})) {
    const t = (totals[issue] ??= { jobs: 0, words: 0 });
    t.jobs++;
    t.words += words;
  }
  if (r.errors?.length) totals.flutterErrors = (totals.flutterErrors ?? 0) + 1;
  for (const [kind, status] of Object.entries({ content: r.overflow?.content, box: r.overflow?.box })) {
    if (status?.flutter && !status.chrome) {
      const key = kind + 'FlutterOnlyOverflow';
      totals[key] = (totals[key] ?? 0) + 1;
    }
  }
  if (r.heightRatio && Math.abs(Math.log(r.heightRatio)) > 0.1) totals.heightOff10 = (totals.heightOff10 ?? 0) + 1;
}
const byCategory = Object.fromEntries([...categories].map(([key, { jobs, score }]) => [
  key, { jobs, meanScore: Math.round(score / jobs * 1000) / 1000 },
]));
const errorKinds = {};
// The first error is the root cause; "not laid out" follow-ups cascade from it.
const errorKind = (e) => e.replace(/#[0-9a-f]+/g, '').replace(/[\d.]+/g, 'N').replace(/ relayoutBoundary.*| NEEDS-.*/, '').slice(0, 120);
for (const r of results) {
  const root = (r.errors ?? []).find((e) => !e.startsWith('RenderBox was not laid out')) ?? r.errors?.[0];
  if (root) errorKinds[errorKind(root)] = (errorKinds[errorKind(root)] ?? 0) + 1;
}
writeJson(path.join(dir, 'results.json'), {
  totals, byCategory, incomplete, clusters, unsupportedCss, errorKinds, results,
  ...(expectations && { structuralFailures }),
});

// ---------- HTML report ----------
const esc = (s) => String(s ?? '').replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' })[c]);
const style = `<style>body{font:13px/1.4 system-ui,sans-serif;margin:16px;color:#222}table{border-collapse:collapse}td,th{border:1px solid #ddd;padding:3px 6px;vertical-align:top}th{background:#f4f4f4;text-align:left}.num{text-align:right}code{font-size:12px}h2{margin-top:28px}.pair{display:flex;gap:12px;align-items:flex-start}.pane{position:relative;border:1px solid #999}.pane img{display:block}.box{position:absolute;border:1.5px solid}.m{border-color:#e00;background:#e002}.e{border-color:#a0f;background:#a0f2}.b{border-color:#f80}.i{border-color:#08f}</style>`;
const issueCols = ['missing', 'extra', 'x', 'wrap', 'vgap', 'line-height', 'glyph-width', 'font-size', 'weight', 'color', 'underline', 'italic', 'img-missing', 'img-size', 'img-x', 'bg-missing'];
let html = `<!doctype html><meta charset=utf-8><title>Parity report ${esc(run)}</title>${style}<h1>Browser parity: ${esc(run)}</h1>`;
html += `<h2>Totals</h2><pre>${esc(JSON.stringify(totals, null, 1))}</pre>`;
html += `<h2>Flutter errors</h2><table><tr><th>jobs</th><th>error</th></tr>${Object.entries(errorKinds).sort((a, b) => b[1] - a[1]).map(([e, n]) => `<tr><td class=num>${n}</td><td><code>${esc(e)}</code></td></tr>`).join('')}</table>`;
html += `<h2>Clusters (feature lift per issue)</h2>`;
for (const [issue, list] of Object.entries(clusters)) {
  if (!list.length) continue;
  html += `<h3>${esc(issue)} — ${categoryTotals[issue]} blocks</h3><table><tr><th>feature</th><th>lift</th><th>rate</th><th>issue blocks</th><th>emails</th><th>blocks with feature</th></tr>${list.map((c) => `<tr><td><code>${esc(c.feature)}</code></td><td class=num>${c.lift}</td><td class=num>${c.rate}</td><td class=num>${c.issueBlocks}</td><td class=num>${c.emails}</td><td class=num>${c.blocks}</td></tr>`).join('')}</table>`;
}
if (unsupportedCss.length) {
  html += `<h2>CSS not mentioned by the renderer (emails using it)</h2><table><tr><th>property / at-rule</th><th>emails</th></tr>${unsupportedCss.map(([p, n]) => `<tr><td><code>${esc(p)}</code></td><td class=num>${n}</td></tr>`).join('')}</table>`;
}
html += `<h2>Jobs by score</h2><table><tr><th>job</th><th>score</th><th>words</th><th>h ratio</th>${issueCols.map((c) => `<th>${c}</th>`).join('')}<th>errors</th></tr>`;
for (const r of results) {
  html += `<tr><td><a href="jobs/${encodeURIComponent(r.key)}.html">${esc(r.key)}</a>${r.crashed ? ' <b>CRASH</b>' : ''}</td><td class=num>${r.score}</td><td class=num>${r.words}</td><td class=num>${r.heightRatio ?? ''}</td>${issueCols.map((c) => `<td class=num>${r.issueWords?.[c] ?? ''}</td>`).join('')}<td>${esc((r.errors ?? []).slice(0, 2).join(' | ').slice(0, 160))}</td></tr>`;
}
html += `</table>`;
fs.writeFileSync(path.join(reportDir, 'index.html'), html);

// Per-job pages with overlays.
for (const r of results) {
  const blocks = blocksByJob.get(r.key) ?? [];
  const rect = (b, cls, title) => `<div class="box ${cls}" title="${esc(title)}" style="left:${b.x}px;top:${b.y}px;width:${Math.max(2, b.w)}px;height:${Math.max(2, b.h)}px"></div>`;
  const chromeBoxes = [
    ...r.blockIssues.map((bi) => blocks[bi.block] && rect(blocks[bi.block], 'b', `${bi.issues.join(',')} dx=${bi.dx} gap=${bi.gap} lines=${bi.lines}`)),
    ...(r.missingWords ?? []).map((w) => rect(w, 'm', 'missing: ' + w.t)),
    ...r.imageIssues.map((ii) => rect(ii.c, 'i', ii.kind)),
  ].filter(Boolean);
  const flutterBoxes = [...(r.extraWords ?? []).map((w) => rect(w, 'e', 'extra: ' + w.t)), ...r.imageIssues.filter((ii) => ii.f).map((ii) => rect(ii.f, 'i', ii.kind))];
  let page = `<!doctype html><meta charset=utf-8><title>${esc(r.key)}</title>${style}<p><a href="../index.html">← report</a></p><h1>${esc(r.key)} — score ${r.score}</h1>`;
  page += `<pre>${esc(JSON.stringify({ words: r.words, missing: r.missing, extra: r.extra, issueWords: r.issueWords, heightRatio: r.heightRatio, overflow: r.overflow, errors: r.errors, ms: r.ms }, null, 1))}</pre>`;
  page += `<table><tr><th>block</th><th>issues</th><th>words</th><th>dx</th><th>gap</th><th>lines c/f</th><th>glyph w</th><th>path</th><th>features</th></tr>${r.blockIssues.map((bi) => `<tr><td>${bi.block}</td><td>${esc(bi.issues.join(', '))}</td><td class=num>${bi.words}</td><td class=num>${bi.dx ?? ''}</td><td class=num>${bi.gap ?? ''}</td><td>${esc(bi.lines?.join('/'))}</td><td>${bi.wr ?? ''}</td><td><code>${esc(blocks[bi.block]?.path)}</code></td><td><code>${esc(blocks[bi.block]?.sig.join(' '))}</code></td></tr>`).join('')}</table>`;
  page += `<div class=pair><div><b>Chrome</b><div class=pane><img src="../../chrome/${encodeURIComponent(r.key)}.png">${chromeBoxes.join('')}</div></div><div><b>Flutter</b><div class=pane><img src="../../flutter/${encodeURIComponent(r.key)}.png">${flutterBoxes.join('')}</div></div></div>`;
  fs.writeFileSync(path.join(reportDir, 'jobs', r.key + '.html'), page);
}
console.log(JSON.stringify(totals));
console.log(`report: ${path.join(reportDir, 'index.html')}`);
if (!results.length || incomplete.length || totals.crashed || totals.alignmentTimeouts) {
  console.error(`Incomplete comparison: ${incomplete.length} missing or stale, ${totals.crashed} crashed, ${totals.alignmentTimeouts} alignment timeouts`);
  process.exitCode = 1;
}
for (const { key, problems } of structuralFailures) {
  console.error(`${key}: ${problems.join('; ')}`);
  process.exitCode = 1;
}
