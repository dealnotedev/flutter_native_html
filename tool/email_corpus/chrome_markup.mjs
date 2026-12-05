/** Offset of a leading doctype, after comments and whitespace. */
export function leadingDoctypeOffset(html) {
  let index = 0;
  while (index < html.length) {
    while (index < html.length && /\s/.test(html[index])) index++;
    if (!html.startsWith('<!--', index)) break;
    const end = html.indexOf('-->', index + 4);
    if (end < 0) return -1;
    index = end + 3;
  }
  return /^<!doctype(?=[\s>])/i.test(html.slice(index, index + 10)) ? index : -1;
}

export const hasLeadingDoctype = (html) => leadingDoctypeOffset(html) !== -1;

/** Keeps the author's doctype (forcing standards mode, like webmail) and puts the UA shim first. */
export function prepareHtml(html, shimCss, headMarkup = '') {
  let out = html.replace(/^﻿/, '');
  let doctype = leadingDoctypeOffset(out);
  if (doctype < 0) {
    out = '<!DOCTYPE html>\n' + out;
    doctype = 0;
  }
  const shim = headMarkup + `<style data-harness-shim>${shimCss}</style>`;
  if (/<head\b[^>]*>/i.test(out)) return out.replace(/<head\b[^>]*>/i, (m) => m + shim);
  if (/<html\b[^>]*>/i.test(out)) return out.replace(/<html\b[^>]*>/i, (m) => `${m}<head>${shim}</head>`);
  const end = out.indexOf('>', doctype) + 1;
  return out.slice(0, end) + shim + out.slice(end);
}
