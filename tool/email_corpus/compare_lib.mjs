import { diffArrays } from 'diff';

const ZERO_WIDTH = /[­͏؜ᅟᅠ឴឵᠎​-‏‪-‮⁠-⁯ㅤ﻿ﾠ]/g;
const norm = (t) => t.normalize('NFKC').replace(ZERO_WIDTH, '').toLowerCase();
const MARKER = /^([•◦▪▫■□‣⁃-]|\d+\.|[a-z]\.|[ivxlc]+\.)$/i;
const parseColor = (c) => {
  const m = String(c).match(/rgba?\(([^)]+)\)/);
  if (!m) return [0, 0, 0, 1];
  const p = m[1].split(',').map((v) => parseFloat(v));
  return [p[0], p[1], p[2], p[3] ?? 1];
};
const colorDelta = (a, b) => {
  const x = parseColor(a);
  const y = parseColor(b);
  return Math.max(Math.abs(x[0] - y[0]), Math.abs(x[1] - y[1]), Math.abs(x[2] - y[2]), Math.abs(x[3] - y[3]) * 255);
};
const median = (values) => {
  if (!values.length) return 0;
  const s = [...values].sort((a, b) => a - b);
  return s[Math.floor(s.length / 2)];
};

/** Aligns two word streams; returns pairs [chromeIdx[], flutterIdx[]] plus unmatched indices. */
export function align(cw, fw, { timeout = 5000 } = {}) {
  const a = cw.map((w) => w.n);
  const b = fw.map((w) => w.n);
  const parts = diffArrays(a, b, { timeout });
  if (parts === undefined) return { timedOut: true };
  const pairs = [];
  const missing = [];
  const extra = [];
  let i = 0;
  let j = 0;
  for (let k = 0; k < parts.length; k++) {
    const part = parts[k];
    if (!part.added && !part.removed) {
      for (let n = 0; n < part.count; n++) pairs.push([[i++], [j++]]);
      continue;
    }
    // Collect one removed+added hunk and try to match it by concatenation.
    let removed = [];
    let added = [];
    while (k < parts.length && (parts[k].added || parts[k].removed)) {
      const p = parts[k];
      const idx = Array.from({ length: p.count }, (_, n) => (p.removed ? i : j) + n);
      if (p.removed) {
        removed = removed.concat(idx);
        i += p.count;
      } else {
        added = added.concat(idx);
        j += p.count;
      }
      k++;
    }
    k--;
    const joinA = removed.map((x) => a[x]).join('');
    const joinB = added.map((x) => b[x]).join('');
    if (removed.length && added.length && joinA === joinB) {
      pairs.push([removed, added]);
    } else {
      missing.push(...removed);
      extra.push(...added);
    }
  }
  return { pairs, missing, extra };
}

const unionRect = (words) => {
  const l = Math.min(...words.map((w) => w.x));
  const t = Math.min(...words.map((w) => w.y));
  const r = Math.max(...words.map((w) => w.x + w.w));
  const b = Math.max(...words.map((w) => w.y + w.h));
  return { x: l, y: t, w: r - l, h: b - t, cy: (t + b) / 2 };
};

/** Splits a word stream into visual lines (y-center jumps). */
export function lineIndex(words) {
  let line = 0;
  let prev = null;
  return words.map((w) => {
    const cy = w.y + w.h / 2;
    if (prev && (w.b !== prev.block || cy - prev.cy > Math.min(w.h, prev.h) * 0.6)) line++;
    prev = { cy, h: w.h, block: w.b };
    return line;
  });
}

export function compareJob(key, chrome, flutter, alignmentOptions) {
  const width = chrome.width;
  const cw = chrome.words.map((w) => ({ ...w, n: norm(w.t) })).filter((w) => w.n);
  const fw = flutter.words.map((w) => ({ ...w, n: norm(w.t) })).filter((w) => w.n);
  const aligned = align(cw, fw, alignmentOptions);
  if (aligned.timedOut) {
    return {
      key, id: chrome.id, width, score: 9, alignmentTimeout: true,
      errors: flutter.errors ?? [], words: cw.length, issueWords: {}, blockIssues: [], imageIssues: [],
    };
  }
  const { pairs, missing, extra } = aligned;
  const extraReal = extra.filter((i) => !MARKER.test(fw[i].t));
  const missingReal = missing.filter((i) => !MARKER.test(cw[i].t));

  const cLines = lineIndex(cw);
  const fLines = lineIndex(fw);
  const blocks = new Map();
  let prev = null;
  for (const [ci, fi] of pairs) {
    const c = unionRect(ci.map((i) => cw[i]));
    const f = unionRect(fi.map((i) => fw[i]));
    const cWord = cw[ci[0]];
    const fWord = fw[fi[0]];
    const block = cWord.b;
    if (!blocks.has(block)) {
      blocks.set(block, { id: block, words: 0, dx: [], lineStartDx: [], gap: null, cLines: new Set(), fLines: new Set(), wr: [], style: {}, lineBreakDiff: 0, pitch: [] });
    }
    const s = blocks.get(block);
    s.words++;
    const dx = f.x - c.x;
    s.dx.push(dx);
    const cStart = ci[0] === 0 || cLines[ci[0]] !== cLines[ci[0] - 1];
    const fStart = fi[0] === 0 || fLines[fi[0]] !== fLines[fi[0] - 1];
    if (cStart && fStart) s.lineStartDx.push(dx);
    if (cStart !== fStart) s.lineBreakDiff++;
    s.cLines.add(cLines[ci[0]]);
    s.fLines.add(fLines[fi[0]]);
    if (ci.length === 1 && fi.length === 1 && c.w > 4) s.wr.push(f.w / c.w);
    if (prev) {
      const delta = f.cy - prev.f.cy - (c.cy - prev.c.cy);
      if (prev.block !== block && s.gap === null) {
        s.gap = delta;
        s.prevBlock = prev.block;
      }
      else if (prev.block === block && cStart && fStart) s.pitch.push(delta);
    } else if (s.gap === null) {
      s.gap = f.cy - c.cy;
    }
    const mark = (name) => (s.style[name] = (s.style[name] ?? 0) + 1);
    if (Math.abs(fWord.fs - cWord.fs) > 0.5) mark('font-size');
    if (fWord.fw >= 600 !== cWord.fw >= 600) mark('weight');
    if (fWord.it !== cWord.it) mark('italic');
    if (colorDelta(fWord.c, cWord.c) > 40) mark('color');
    if (fWord.u !== cWord.u) mark('underline');
    prev = { c, f, block };
  }

  const blockIssues = [];
  const issueWords = {};
  const add = (name, n) => (issueWords[name] = (issueWords[name] ?? 0) + n);
  for (const s of blocks.values()) {
    const issues = [];
    const startDx = median(s.lineStartDx.length ? s.lineStartDx : s.dx);
    if (Math.abs(startDx) > 3) issues.push('x');
    if (s.cLines.size !== s.fLines.size || s.lineBreakDiff > 0) issues.push('wrap');
    if (s.gap !== null && Math.abs(s.gap) > 4) issues.push('vgap');
    if (s.pitch.length && Math.abs(median(s.pitch)) > 1.5) issues.push('line-height');
    const wr = median(s.wr);
    if (s.wr.length >= 2 && Math.abs(wr - 1) > 0.06) issues.push('glyph-width');
    for (const [name, count] of Object.entries(s.style)) if (count / s.words > 0.3) issues.push(name);
    for (const issue of issues) add(issue, s.words);
    if (issues.length) {
      blockIssues.push({
        block: s.id,
        issues,
        words: s.words,
        dx: Math.round(startDx * 10) / 10,
        gap: s.gap === null ? null : Math.round(s.gap * 10) / 10,
        prev: s.prevBlock ?? null,
        lines: [s.cLines.size, s.fLines.size],
        wr: Math.round(wr * 100) / 100,
      });
    }
  }
  // Missing/extra words per block (Chrome side) for clustering.
  const missingByBlock = {};
  for (const i of missingReal) missingByBlock[cw[i].b] = (missingByBlock[cw[i].b] ?? 0) + 1;
  for (const [block, count] of Object.entries(missingByBlock)) {
    const existing = blockIssues.find((b) => b.block === Number(block));
    if (existing) existing.issues.push('missing');
    else blockIssues.push({ block: Number(block), issues: ['missing'], words: count });
  }
  if (missingReal.length) add('missing', missingReal.length);
  if (extraReal.length) add('extra', extraReal.length);

  // MIME fixtures use distinct intrinsic sizes so we can compare an
  // embedded browser reference with an image decoded from a CID.
  const mimeImages = chrome.capture?.mime && flutter.capture?.mime;
  const imageKey = (image) => mimeImages && image.nw > 0 && image.nh > 0
    ? `size:${image.nw}×${image.nh}` : image.src;
  const fImages = new Map();
  const fBackgrounds = new Set();
  for (const img of flutter.images ?? []) {
    if (img.bg) {
      if (img.src) fBackgrounds.add(img.src);
    } else {
      const key = imageKey(img);
      if (!key) continue;
      if (!fImages.has(key)) fImages.set(key, []);
      fImages.get(key).push(img);
    }
  }
  const imageIssues = [];
  for (const img of chrome.images ?? []) {
    if (!img.src || img.w < 2 || img.h < 2) continue;
    if (img.bg) {
      if (!fBackgrounds.has(img.src)) imageIssues.push({ kind: 'bg-missing', src: img.src, c: img });
      continue;
    }
    const list = fImages.get(imageKey(img));
    const match = list?.shift();
    if (!match) {
      imageIssues.push({ kind: img.bg ? 'bg-missing' : 'img-missing', src: img.src, c: img });
      continue;
    }
    if (!img.bg && (Math.abs(match.w - img.w) > 2 || Math.abs(match.h - img.h) > 2)) {
      imageIssues.push({ kind: 'img-size', src: img.src, c: img, f: match });
    } else if (!img.bg && Math.abs(match.x - img.x) > 3) {
      imageIssues.push({ kind: 'img-x', src: img.src, c: img, f: match });
    }
  }
  for (const issue of imageIssues) add(issue.kind, 1);

  const contentBottom = (dump) => Math.max(0, ...dump.words.map((w) => w.y + w.h), ...(dump.images ?? []).map((i) => i.y + i.h));
  const cBottom = contentBottom(chrome);
  const fBottom = contentBottom(flutter);
  const heightRatio = cBottom > 0 ? fBottom / cBottom : 1;
  const overflow = compareOverflow(chrome, flutter, width);
  const total = cw.length || 1;
  const frac = (name) => (issueWords[name] ?? 0) / total;
  const layoutFrac = Math.min(1, frac('x') + frac('wrap') + frac('vgap') + frac('line-height'));
  const styleFrac = Math.min(1, frac('font-size') + frac('weight') + frac('color') + frac('italic') + frac('underline') + frac('glyph-width'));
  const score =
    3 * Math.min(1, missingReal.length / total) +
    3 * Math.min(1, extraReal.length / total) +
    layoutFrac +
    0.5 * styleFrac +
    Math.min(1, Math.abs(Math.log(heightRatio || 1))) +
    overflow.penalty +
    (flutter.errors?.length ? 0.5 : 0) +
    0.2 * Math.min(5, imageIssues.length);
  return {
    key,
    id: chrome.id,
    width,
    score: Math.round(score * 1000) / 1000,
    words: cw.length,
    flutterWords: fw.length,
    missing: missingReal.length,
    extra: extraReal.length,
    issueWords,
    heightRatio: Math.round(heightRatio * 1000) / 1000,
    overflow,
    errors: flutter.errors ?? [],
    ms: flutter.ms,
    blockIssues,
    imageIssues,
    missingWords: missingReal.slice(0, 60).map((i) => cw[i]),
    extraWords: extraReal.slice(0, 60).map((i) => fw[i]),
  };
}

/** Structural checks for controlled fixtures. Layout scores are diagnostic. */
export function checkStructure(result, chrome, flutter, expected, referenceName = 'Chrome') {
  const problems = [];
  if (result.missing) problems.push(`${result.missing} missing visible words`);
  if (result.errors?.length) problems.push(`${result.errors.length} renderer errors`);
  if (flutter.pendingImages) problems.push(`${flutter.pendingImages} undecoded images`);

  const phrase = (text) => norm(text).replace(/\s+/g, ' ').trim();
  const required = expected.visibleText ?? [expected.text];
  for (const [name, dump] of [[referenceName, chrome], ['Flutter', flutter]]) {
    const text = phrase(dump.words.map((word) => word.t).join(' '));
    for (const label of required) {
      if (!text.includes(phrase(label))) problems.push(`${name} is missing required text: ${label}`);
    }
    for (const label of expected.hiddenText ?? []) {
      if (text.includes(phrase(label))) problems.push(`${name} shows attachment-only text: ${label}`);
    }
    if (expected.links && JSON.stringify(dump.links) !== JSON.stringify(expected.links)) {
      problems.push(`${name} has different link targets from the fixture`);
    }
    if (expected.images) {
      const sizes = (dump.images ?? [])
        .filter((image) => !image.bg && image.w > 0 && image.h > 0)
        .map((image) => [image.nw, image.nh]);
      const requiredSizes = expected.images.map(({ width, height }) => [width, height]);
      if (JSON.stringify(sizes) !== JSON.stringify(requiredSizes)) {
        problems.push(`${name} has different decoded images from the fixture (expected ${JSON.stringify(requiredSizes)}, captured ${JSON.stringify(sizes)})`);
      }
    }
    if (expected.decodedImage) {
      const { src, width, height } = expected.decodedImage;
      if (!dump.images?.some((image) => !image.bg && image.src === src &&
          image.w > 0 && image.h > 0 && image.nw === width && image.nh === height)) {
        problems.push(`${name} is missing the decoded ${width}×${height} image: ${src}`);
      }
    }
  }
  if (expected.attachments && JSON.stringify(flutter.attachments) !== JSON.stringify(expected.attachments)) {
    problems.push('Flutter has different attachments from the fixture');
  }
  return problems;
}

/** Compare renderer overflows independently for glyphs/images and paint boxes. */
export function compareOverflow(chrome, flutter, width) {
  const contentWidth = (dump) => {
    if (dump.contentWidth != null) return dump.contentWidth;
    const leaves = [...dump.words, ...(dump.images ?? []).filter((image) => !image.bg)];
    return leaves.reduce((right, box) => Math.max(right, box.x + box.w), 0);
  };
  const over = (extent) => extent > width + 1;
  const content = { chrome: over(contentWidth(chrome)), flutter: over(contentWidth(flutter)) };
  const box = {
    chrome: over(chrome.boxWidth ?? chrome.docWidth),
    flutter: over(flutter.boxWidth ?? flutter.docWidth),
  };
  return {
    content,
    box,
    penalty: (content.chrome === content.flutter ? 0 : 0.5) +
      (box.chrome === box.flutter ? 0 : 0.5),
  };
}

/** Read property keys from CssPropertyRegistry, without including value literals. */
export function registeredCssProperties(source) {
  const properties = new Set(
    [...source.matchAll(/\bCssPropertyInfo\(\s*'([a-z-]+)'/g)].map((match) => match[1]),
  );
  const aliases = source.match(/_aliases\s*=\s*\{([^}]+)\}/)?.[1] ?? '';
  for (const [, alias] of aliases.matchAll(/'([a-z-]+)'\s*:/g)) properties.add(alias);
  return properties;
}
