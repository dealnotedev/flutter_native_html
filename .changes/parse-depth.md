### Robustness

- Deeply nested markup no longer makes parsing quadratic. A linear pre-scan
  bounds nesting at `maxDomDepth` before the HTML5 parser runs, keeping the
  text, images and other void elements of the flattened part: 49,000
  unclosed `<div>`s now parse in about 50 ms instead of 35 s, and markup that
  keeps re-opening unclosed `<font>`/`<b>` tags across blocks is bounded too.
- New `HtmlRenderConfig.maxBoxNesting` (default 64). Nested inline-blocks,
  decorated, padded or `nowrap` spans, `<sub>`/`<sup>`, decorated blocks,
  floats and flex rows beyond it render flat, without their own decoration
  or padding, instead of overflowing the stack (300 nested bordered spans
  used to crash; 500 nested `<span style="padding:1px">` took 18 s to build
  or overflowed). Unstyled inline wrappers no longer add a text span level
  each, so deeply nested `<font>`/`<span>` markup stays shallow.
  Custom handlers can use the same budget through
  `HtmlTreeBuilder.canNestBox` and `HtmlTreeBuilder.nestBox`.
- Computed font sizes stay between 1 and 2000 logical px (`0` is kept), so
  deeply nested `<sup>`/`<sub>` and compounding percentages no longer break
  layout. An empty `<sub>`/`<sup>` no longer fails under `fitToWidth`.

### Limits API

- `HtmlRenderConfig.maxDomDepth` (default 512) is now configurable; the view
  re-parses when it changes.
- `HtmlContentLimitException` now says which limit was hit: `limit`
  (`HtmlContentLimit.htmlCharacters`, `domNodes`, `domDepth`,
  `cssCharacters`, `cssRules`, `selectorBudget`), `observed` and `allowed`.
  `message` and `toString()` remain. Breaking: the constructor now takes
  `(limit, observed:, allowed:)` instead of a message string; `on
  HtmlContentLimitException` catch sites are unaffected.
- `ParsedEmail.limits` reports limits that were applied by simplifying the
  message rather than rejecting it (`flattenedDepth`, `flattenedTags`,
  `applied`).
- Inline `data:` images (`src`, `href`, `background`, `poster`) no longer
  count against `maxHtmlCharacters`; they have their own allowance,
  `HtmlRenderConfig.maxDataUriCharacters` / `HtmlEmailParser.maxDataUriCharacters`
  (default 8 MiB). Only the excess counts as HTML.

### Sanitizer

- Calendar, maps, calling and meeting links (`webcal:`, `geo:`, `maps:`,
  `sip:`, `facetime:`, `msteams:`, `zoommtg:`, …) are kept by default
  (`HtmlSanitizer.defaultAllowedLinkSchemes`). Hosts that route their own app
  links can set `allowUnknownLinkSchemes: true`; `blockedLinkSchemes`
  (`file:`, `intent:`, `ms-msdt:`, … by default) still applies, and
  `javascript:`, `vbscript:` and `data:` links are always removed.
- The legacy `background` attribute now follows the same image policy as
  `<img src>` and CSS `url()`: `cid:` and (with `allowDataUriImages`) `data:`
  table backgrounds from Outlook render instead of being stripped.
- Readable fallback content of unsupported elements is kept: the text and
  links of a `<form>` (its controls are still removed), `<button>` labels,
  `<fieldset>`/`<legend>`, `<noscript>` content (parsed as HTML, as a view
  with scripting disabled shows it), the fallback children of `<object>`, and
  a `<video>`'s `poster` as an image under the image policy.
  `defaultForbiddenTags` no longer lists `noscript`, `object`, `form`,
  `button`, `fieldset`, `legend` and `video`.
- `<details>` shows only its `<summary>` (with a disclosure triangle) unless
  it has the `open` attribute, like a browser before interaction. Register a
  handler for `details` to make it interactive.
- `HtmlSanitizer` has value equality, so an equal policy created on every
  rebuild no longer re-parses the message.
- The sanitizer documents its guarantee: it is render-safe, not
  serialize-safe. Hosts that re-serialize `ParsedEmail.root` must sanitize
  that markup themselves.
