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
