// Runs inside the page. Must be self-contained.
export function dumpLayout(mime) {
  const W = window.innerWidth;
  const out = { words: [], blocks: [], images: [] };
  const blockIds = new Map();
  const clipCache = new Map();
  const opacityCache = new Map();
  const graphemes = new Intl.Segmenter(undefined, { granularity: 'grapheme' });
  const eastAsian = /[\u3040-\u30ff\u3400-\u9fff\uac00-\ud7af\uf900-\ufaff\u{20000}-\u{323af}]/u;
  function* wordRanges(text) {
    for (const match of text.matchAll(/\S+/g)) {
      const word = match[0];
      if (!eastAsian.test(word)) {
        yield [match.index, word];
      } else {
        for (const { index, segment } of graphemes.segment(word)) {
          yield [match.index + index, segment];
        }
      }
    }
  }

  const isInline = (d) => d.startsWith('inline') && d !== 'inline-block' && d !== 'inline-table' && d !== 'inline-flex';
  const clipOf = (el) => {
    if (!el || el === document.documentElement) return null;
    if (clipCache.has(el)) return clipCache.get(el);
    let clip = clipOf(el.parentElement);
    const cs = getComputedStyle(el);
    if (cs.overflowX !== 'visible' || cs.overflowY !== 'visible') {
      const r = el.getBoundingClientRect();
      const own = { l: r.left, t: r.top, r: r.right, b: r.bottom };
      clip = clip
        ? { l: Math.max(clip.l, own.l), t: Math.max(clip.t, own.t), r: Math.min(clip.r, own.r), b: Math.min(clip.b, own.b) }
        : own;
    }
    clipCache.set(el, clip);
    return clip;
  };
  const opacityOf = (el) => {
    if (!el) return 1;
    if (opacityCache.has(el)) return opacityCache.get(el);
    const value = Number(getComputedStyle(el).opacity) * opacityOf(el.parentElement);
    opacityCache.set(el, value);
    return value;
  };
  const visibleRect = (rect, el) => {
    if (rect.width <= 0 || rect.height <= 0) return false;
    if (rect.right <= 0 || rect.bottom <= 0) return false;
    const clip = clipOf(el);
    if (clip) {
      const w = Math.min(rect.right, clip.r) - Math.max(rect.left, clip.l);
      const h = Math.min(rect.bottom, clip.b) - Math.max(rect.top, clip.t);
      if (w <= 0 || h <= 0 || (w * h) / (rect.width * rect.height) < 0.5) return false;
    }
    return opacityOf(el) > 0.1;
  };

  // Elements styled by an @media rule that currently matches.
  const mediaStyled = new Set();
  const collect = (rules, inMedia) => {
    for (const rule of rules) {
      if (rule instanceof CSSMediaRule) {
        if (matchMedia(rule.media.mediaText).matches) collect(rule.cssRules, true);
      } else if (rule instanceof CSSStyleRule && inMedia) {
        try {
          for (const el of document.querySelectorAll(rule.selectorText)) mediaStyled.add(el);
        } catch {}
      }
    }
  };
  for (const sheet of document.styleSheets) {
    try {
      collect(sheet.cssRules, false);
    } catch {}
  }

  const featuresOf = (el) => {
    const f = [];
    const cs = getComputedStyle(el);
    const tag = el.localName;
    f.push(`${tag}:${cs.display}`);
    if (cs.float !== 'none') f.push('float');
    if (cs.position !== 'static') f.push(`pos:${cs.position}`);
    if (cs.maxWidth !== 'none') f.push('max-width');
    if (cs.minWidth !== '0px' && cs.minWidth !== 'auto') f.push('min-width');
    const w = el.style.width || el.getAttribute('width') || '';
    if (w.endsWith('%')) f.push('width:%');
    else if (w) f.push('width:px');
    const h = el.style.height || el.getAttribute('height') || '';
    if (h && tag !== 'img') f.push('height');
    if (cs.overflowX !== 'visible' || cs.overflowY !== 'visible') f.push('overflow');
    if (cs.whiteSpace !== 'normal') f.push(`ws:${cs.whiteSpace}`);
    if (cs.textTransform !== 'none') f.push('text-transform');
    if (cs.letterSpacing !== 'normal') f.push('letter-spacing');
    if (el.style.lineHeight) f.push('line-height');
    if (cs.direction === 'rtl') f.push('rtl');
    if (cs.transform !== 'none') f.push('transform');
    if (cs.backgroundImage !== 'none') f.push(cs.backgroundImage.includes('gradient') ? 'bg-gradient' : 'bg-image');
    if (cs.boxSizing === 'border-box') f.push('border-box');
    if (cs.tableLayout === 'fixed') f.push('table-fixed');
    if (cs.display.includes('flex')) f.push(`flex:${cs.flexDirection}`);
    if (cs.display.includes('grid')) f.push('grid');
    if (cs.textAlign !== 'start' && cs.textAlign !== 'left') f.push(`text-align:${cs.textAlign}`);
    if (cs.display === 'table-cell' && cs.verticalAlign !== 'middle') f.push(`valign:${cs.verticalAlign}`);
    if (['top', 'bottom', 'text-top', 'text-bottom', 'super', 'sub'].includes(cs.verticalAlign) && cs.display !== 'table-cell') f.push(`va:${cs.verticalAlign}`);
    for (const attr of ['align', 'colspan', 'rowspan', 'cellpadding', 'cellspacing', 'bgcolor', 'background', 'dir']) {
      if (el.hasAttribute(attr)) f.push(`@${attr}`);
    }
    if (['font', 'center', 'sup', 'sub', 'blockquote', 'pre', 'li', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'button'].includes(tag)) f.push(`<${tag}>`);
    const pad = ['Top', 'Right', 'Bottom', 'Left'].some((s) => cs[`padding${s}`] !== '0px');
    if (pad) f.push('padding');
    const margin = ['Top', 'Right', 'Bottom', 'Left'].map((s) => cs[`margin${s}`]);
    if (margin.some((m) => m.startsWith('-'))) f.push('negative-margin');
    if (el.style.marginLeft === 'auto' || el.style.marginRight === 'auto' || /margin\s*:[^;]*auto/.test(el.getAttribute('style') ?? '')) f.push('margin-auto');
    if (['Top', 'Right', 'Bottom', 'Left'].some((s) => cs[`border${s}Width`] !== '0px' && cs[`border${s}Style`] !== 'none')) f.push('border');
    if (cs.borderTopLeftRadius !== '0px') f.push('radius');
    if (mediaStyled.has(el)) f.push('@media');
    return f;
  };

  const blockOf = (el) => {
    let block = el;
    while (block.parentElement && block !== document.body && isInline(getComputedStyle(block).display)) block = block.parentElement;
    if (blockIds.has(block)) return blockIds.get(block);
    const sig = new Set();
    const chain = [];
    for (let a = el, depth = 0; a && a !== document.documentElement && depth < 10; a = a.parentElement, depth++) {
      for (const f of featuresOf(a)) sig.add(f);
      chain.push(a.localName + (a.className && typeof a.className === 'string' ? '.' + a.className.trim().split(/\s+/)[0] : ''));
    }
    const r = block.getBoundingClientRect();
    const id = out.blocks.length;
    out.blocks.push({
      tag: block.localName,
      path: chain.reverse().join('>'),
      sig: [...sig],
      x: r.left + scrollX,
      y: r.top + scrollY,
      w: r.width,
      h: r.height,
    });
    blockIds.set(block, id);
    return id;
  };

  const underlined = (el) => {
    for (let a = el; a && a !== document.body; a = a.parentElement) {
      const cs = getComputedStyle(a);
      if (cs.textDecorationLine.includes('underline')) return true;
      if (!isInline(cs.display)) break;
    }
    return false;
  };

  const range = document.createRange();
  const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
  for (let node = walker.nextNode(); node; node = walker.nextNode()) {
    const el = node.parentElement;
    if (!el || el.closest('style,script,title,noscript,template,head')) continue;
    const text = node.data;
    if (!/\S/.test(text)) continue;
    const cs = getComputedStyle(el);
    const fontSize = parseFloat(cs.fontSize);
    const hidden = cs.visibility !== 'visible' || fontSize < 2 || /rgba\(.*,\s*0\)$/.test(cs.color) || cs.color === 'transparent';
    let block = null;
    let underline = null;
    for (const [offset, word] of wordRanges(text)) {
      range.setStart(node, offset);
      range.setEnd(node, offset + word.length);
      const rects = [...range.getClientRects()].filter((r) => r.width > 0 && r.height > 0);
      if (!rects.length) continue;
      const left = Math.min(...rects.map((r) => r.left));
      const top = Math.min(...rects.map((r) => r.top));
      const right = Math.max(...rects.map((r) => r.right));
      const bottom = Math.max(...rects.map((r) => r.bottom));
      const rect = { left, top, right, bottom, width: right - left, height: bottom - top };
      const visible = !hidden && visibleRect(rect, el);
      if (!visible) continue;
      block ??= blockOf(el);
      underline ??= underlined(el);
      out.words.push({
        t: word,
        x: left + scrollX,
        y: top + scrollY,
        w: rect.width,
        h: rect.height,
        lines: rects.length,
        fs: fontSize,
        fw: Number(cs.fontWeight),
        it: cs.fontStyle !== 'normal',
        c: cs.color,
        u: underline,
        ff: cs.fontFamily,
        b: block,
        glue: offset === 0 && !/^\s/.test(text),
      });
    }
  }

  for (const img of document.images) {
    const r = img.getBoundingClientRect();
    if (!visibleRect(r, img)) continue;
    out.images.push({
      src: img.currentSrc || img.src,
      x: r.left + scrollX,
      y: r.top + scrollY,
      w: r.width,
      h: r.height,
      nw: img.naturalWidth,
      nh: img.naturalHeight,
    });
  }
  if (mime) {
    out.links = [...document.querySelectorAll('a[href]')]
      .filter((anchor) => getComputedStyle(anchor).visibility === 'visible' &&
        [...anchor.getClientRects()].some((rect) => visibleRect(rect, anchor)))
      .map((anchor) => anchor.href);
  }
  out.boxWidth = 0;
  for (const el of [document.body, ...document.body.querySelectorAll('*')]) {
    const style = getComputedStyle(el);
    const bg = style.backgroundImage;
    const r = el.getBoundingClientRect();
    if (!visibleRect(r, el)) continue;
    const paints = bg !== 'none' || style.backgroundColor !== 'rgba(0, 0, 0, 0)' ||
      style.boxShadow !== 'none' ||
      ['Top', 'Right', 'Bottom', 'Left'].some((side) => parseFloat(style['border' + side + 'Width']) > 0);
    if (paints) out.boxWidth = Math.max(out.boxWidth, r.right + scrollX);
    for (const [, src] of bg.matchAll(/url\("?(.*?)"?\)/g)) {
      out.images.push({ src, bg: true, x: r.left + scrollX, y: r.top + scrollY, w: r.width, h: r.height });
    }
  }
  out.contentWidth = [...out.words, ...out.images.filter((image) => !image.bg)]
    .reduce((right, box) => Math.max(right, box.x + box.w), 0);
  const docEl = document.documentElement;
  out.width = W;
  out.docWidth = Math.max(docEl.scrollWidth, document.body.scrollWidth);
  out.docHeight = Math.max(docEl.scrollHeight, document.body.scrollHeight);
  out.compatMode = document.compatMode;
  out.colorScheme = getComputedStyle(docEl).colorScheme;
  return out;
}
