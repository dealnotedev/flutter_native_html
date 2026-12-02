### Links

- **New: rich link callbacks.** `HtmlRenderConfig.links` takes an
  `HtmlLinkCallbacks` with `onTap`, `onLongPress` (touch; replaces the text
  selection long press on links), `onSecondaryTap` (right click; suppresses
  the selection context menu on links) and `onHover` (mouse; `null` when the
  pointer leaves the last link). Each callback receives an `HtmlLinkInfo`:
  `rawHref`, the normalized `url`, a parsed `uri`, the visible `text`,
  `isAutoDetected`, `isFragment`, `isRelative`, `isDeceptive`, the anchor
  `attributes` and the link's `globalRect` for positioning menus.
- **New: deceptive link detection.** `HtmlLinkInfo.isDeceptive` is true when
  the visible text is a URL, domain or email address on a different host than
  the link opens (`https://bank.example.com` linking elsewhere). Hosts are
  compared in punycode, ignoring `www.` and subdomains of the shown host.
- **Deprecated: `HtmlRenderConfig.onLinkTap`.** It keeps working; use
  `links: HtmlLinkCallbacks(onTap: ...)` instead. When both are set,
  `links.onTap` wins.
- **Fixed: hrefs are normalized before they reach the host.** Leading and
  trailing spaces and control characters are trimmed, tabs and line breaks
  removed, `//host` links resolved to `https:`, backslashes fixed and Unicode
  hosts converted to punycode, like a browser. `launchUrl(Uri.parse(url))` no
  longer throws on such links; hrefs that are not URLs even after
  normalization are not passed to `onLinkTap`. The normalizer is public as
  `HtmlNormalizedUrl`.
- **New: pluggable link detection.** `HtmlRenderConfig.linkDetector` takes any
  `HtmlLinkDetector`; the default is `DefaultHtmlLinkDetector(bareDomains:
  true, emails: true, phones: false, idn: true)`. Detected targets whose
  scheme the sanitizer does not allow are dropped.
- **Fixed: auto-linking could freeze the UI.** The regex used to detect links
  was quadratic on long tokens without spaces (a 50,000-character token took
  tens of seconds). Detection is now linear and skips tokens over 2 KB.
- **Fixed: auto-link accuracy.**
  - An `@` in a URL path (`youtube.com/@channel`) no longer turns the link
    into a `mailto:` link.
  - Internationalized domains (`bücher.de`, `пример.рф`) are linked whole
    instead of being cut down to a different ASCII domain.
  - File names such as `README.md`, `main.py`, `lib.rs` or `Node.js` are no
    longer linked; bare domains inside `<code>`/`<pre>` are not linked.
  - A balanced `)` stays in the URL (`.../Mercury_(planet)`); URLs stop at
    CJK text, full-width punctuation, guillemets and quotes.
  - A URL broken with `<wbr>` is one link, and copied text no longer contains
    the invisible U+200B break characters.
  - Email addresses accept any letters-only top-level domain (such as
    `.test`), but image and file names like `icon@2x.png` are not linked.
  - Auto-detected links report `HtmlLinkInfo.isAutoDetected` and the
    attributes `href` and `data-auto-link` (`url`, `email` or `phone`), also
    through the deprecated `onLinkTap`.
- **Fixed: one link is one screen reader element.** A link drawn with several
  styles (`<a>click <b>here</b></a>`) or wrapping blocks is announced once,
  as a link labelled with its whole text (or its `aria-label`).
- **Docs:** `autoLinkColor` now describes the actual default (auto-links use
  the link blue with an underline unless the email's own `a` styles say
  otherwise).
