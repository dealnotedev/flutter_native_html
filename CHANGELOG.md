# Changelog

## 0.2.0

### Public preview

- Use Flutter's widgets for built-in text selection and read the menu labels
  and direction from the host locale. Apps can provide handles and a menu with
  `HtmlSelectionConfig`, and pass theme brightness with
  `HtmlRenderConfig.brightness` when it differs from the platform.
- Select inline resources from the chosen MIME alternative and preserve the
  full reading body when switching a mixed message to plain text. Make MIME
  attachment decoding optionally lazy and bounded.
- Resolve each HTML part's links and embedded resources in its own MIME context
  before combining a mixed message.
- Use the same document engine for box and sliver views, including link
  activation, callbacks, failures and render policy. Discard pending link
  actions when their message changes.
- Add `waitForLayout`, `isLaidOut` and `copyDocumentText` to
  `HtmlEmailController`. The full copy includes offscreen sliver chunks.
- Report the sliver chunk count and the reason for a single-chunk layout.
  Expose the built-in image transport so apps can select a suitable policy
  on native platforms and the web.
- Keep a table cell's authored minimum width when it exceeds its maximum.
- Resolve a percentage image width against its containing block before
  applying the CSS or configured pixel cap, preserving the image's aspect ratio.
- Position overlays with CSS `translate()`, `translateX()` and `translateY()`
  and move the link hit areas with them. Resolve percentage padding and margins
  on floated images against the containing block's width.
- Add bounded, cancellable tiled capture. The host can consume and release
  one tile at a time for image export or printing.
- Document CSS and platform support and package a standalone example that
  runs with the core renderer. Gate pull requests on structural parity of
  the synthetic Chromium comparison fixtures, including original EML files
  with CID images and inline or attached forwards.

- Share column geometry across partial table spans and measure nested rowspan
  tables before laying out their containing row. Render captions and apply
  custom row and cell handlers inside tables.
- Preserve CSS declaration fallbacks and shorthand priority, honor style media
  conditions and HTML direction, and keep auto-link targets intact when their
  visible text is transformed.
- Clear old CSS backgrounds when the image changes, keep failed images from
  interrupting rendering, pause initially hidden animations, and clamp zoom
  panning when the viewport shrinks.
- Bound native remote image downloads and total selector work, and apply the
  prepared document's image policy consistently. Improve MIME and Android file
  import in the example app.

- Resolve percentage border radii against the rendered box size, including
  container-clipped avatars, backgrounds and table cells. Preserve rounded
  overflow clipping when the wrapper has no background or border.

- Add `darkBackgroundColor` to match the email canvas and adapted light neutral
  backgrounds to the host application's dark surface, preserving source alpha
  and author-provided dark themes.

- Add independent Auto / Original / Dark email color modes. Honor author
  color-scheme metadata and media queries; adapt simple mail conservatively,
  preserve complex mail in Auto, and keep image pixels unchanged in manual Dark.
  Supply a safe canvas/text pair independently of the host's text theme.
- Resolve inherited, case-sensitive CSS custom properties and :root styles,
  including theme-dependent color tokens. Keep layout analysis consistent with
  the selected appearance and add separate theme controls to the example app.

- Add `hasNoHtmlPageLayout` to conservatively identify HTML with content
  formatting but no detected page layout, using the renderer's CSS cascade.
  Keep local buttons, avatars and data tables separate from page scaffolding;
  leave the decision to add padding to the host.
- Preserve centered percentage-width text blocks inside HTML-aligned table
  cells, including undecorated blocks, without changing their text alignment.
- Add `estimateHtmlDocumentInsets` for per-side estimates of existing document
  spacing using the CSS cascade and media-query width. Report unmeasurable sides
  as unknown instead of inventing zeroes; leave rendering and host margin policy
  unchanged.
- Render literal `var()` color fallbacks in email design tokens, keep Helvetica
  text sans-serif on other platforms, and preserve table cell backgrounds and
  borders across the full row height. Honor individual shorthand corner radii.
- Separate the demo app into `example/` so the renderer no longer depends on
  `file_picker` or `desktop_drop`.
- Treat table heights as minimums so zero-height email sections grow around
  their content; preserve single-row vertical alignment and divider backgrounds.
- Remove internal email collection and comparison utilities and agent notes
  from the public source tree.
- Use English regression examples and replace personal details with synthetic
  placeholders while preserving character-encoding coverage.
- Build nested inline/block content once and preserve percentage columns,
  linked columns, and direct text in lists.
- Correct shorthand/longhand and `!important` precedence for spacing and
  borders, relative text lengths, and explicit CSS resets.
- Preserve row-group styles and hidden groups, and apply computed RTL
  direction to native, wrapping, and spanning tables.
- Refresh custom handlers when inherited Flutter state changes; memoize
  inherited styles, selector declarations, and table content classification.
- Reuse inline image providers within a bounded document cache and decode
  binary percent-encoded image data correctly.
- Block demo remote images until consent, bound file reads before decoding,
  and perform MIME decoding and Android file I/O off the UI thread.
- Add regression tests and Android input tests and pin the CI Flutter SDK.

## 0.1.2

### Rendering
- Hardened CSS parsing and selector support for email-specific styles,
  including `!important`, `:not()`, `nth-child()` forms, CDO/CDC comments,
  color parsing, and safer URL handling.
- Improved table, percentage sizing, list, rule, linked-image, and CTA button
  layouts across Sentry, GitHub, DocuSign, LinkedIn, Microsoft, Google Cloud,
  Twitch, and ride-share style emails.
- Fixed repeated background rendering performance by painting tiled backgrounds
  with a shader-backed path and freezing animated repeated backgrounds after the
  first frame.
- Added LinkedIn card/button alignment fixes and more robust auto-button sizing
  for inline and table-based CTA patterns.

### Parsing & safety
- Added Windows-1251/RFC 2231 EML decoding coverage and bounded multipart
  parsing depth for malformed or deeply nested email input.
- Strengthened sanitizer coverage for malformed comments, URL schemes, and CSS
  edge cases.

### Tooling
- Added plain text measurement helpers for targeted layout fixes.
- Expanded regression coverage for render hardening, LinkedIn card layouts,
  linked images, repeated backgrounds, and sanitizer behavior.

## 0.1.1

### Rendering
- Improved responsive email table behavior, fixed-width/mobile adaptation, and
  `fitToWidth` regressions.
- Added support for dashed/dotted/double CSS border painting and fixed-height
  table-cell vertical centering.
- Hardened background image handling, repeated email card backgrounds, CTA
  sizing, overlay media tables, percentage chart bars, and common email
  button/card layouts.

### Demo & tooling
- Added `.eml` drag-and-drop/opening improvements for the demo app.
- Kept `file_picker` pinned to the latest Android-compatible 10.x line while
  Flutter tooling still disables Built-in Kotlin for plugin compatibility.

## 0.1.0

First release of `flutter_native_html` — a native (no-WebView, no-JavaScript)
Flutter widget that renders HTML email bodies into a real widget tree.

### Rendering
- HTML → native Flutter widgets / `InlineSpan`s (`RichText`, `Column`,
  `Table`), no WebView and no remote code execution.
- Tables via Flutter's `Table` with a Row-based fallback, including
  `colspan`/`rowspan` (CSS-grid-style cell occupancy).
- Inline `style=""` **and** `<style>` CSS with a real cascade (specificity +
  source order).
- Images: inline `data:`/`cid:` render; remote images are **blocked by
  default** (privacy) and opt-in via the resolver. `max-width:100%`,
  decoded-dimension caps.
- Links are never auto-opened — taps are surfaced via `onLinkTap`. Gmail-style
  auto-linkification of bare emails/URLs (http/https only).
- `fitToWidth`: legacy fixed-width mail is scaled to fit a narrow viewport;
  responsive `@media` is applied first, and a readability floor reflows extreme
  layouts instead of painting unreachable content.

### CSS (email subset)
- Selectors: type / `.class` / `#id`, descendant & child, adjacent (`+`) and
  general (`~`) siblings, attribute selectors, `:first/last/nth-child`, `:not()`.
- `@media (min/max-width)` with px and em breakpoints.
- Box model with `box-sizing`, `min`/`max` width & height, per-corner
  `border-radius`, `border`/`border-spacing`, `white-space` modes, `visibility`,
  `overflow:hidden`, `opacity`, backgrounds & sprites, `sub`/`sup`, RTL.
- Quote- and comment-aware parsing (commas/braces inside strings & `url()` no
  longer break rules).

### Safety & robustness
- Sanitizer strips `<script>`/forms/plugins, `on*` handlers, and non-allowlisted
  link schemes (`http`/`https`/`mailto`/`tel`/`sms`).
- Untrusted input is bounded by `maxHtmlCharacters`, `maxDomNodes`,
  `maxCssCharacters`, `maxCssRules`, with a graceful "too large to render"
  fallback. The default image resolver caps encoded payload and decode size.

### Demo
- Example app: browse sample emails, open `.eml`/`.html` from disk, and — on
  Android — open `.eml` files shared / "opened with" from other apps.
