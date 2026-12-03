# flutter_native_html

A **native (no-WebView) HTML renderer** for displaying **email bodies** in Flutter.
It parses HTML + CSS and builds a real Flutter widget tree (`RichText`, `Column`,
`Table`-style rows, inline images) — no `WebView`, no JavaScript, no remote code
execution.

Built for the constraints of email rendering:

- **No scripting.** `<script>`, `on*` handlers and `javascript:` URLs are stripped.
- **Privacy-first images.** Remote images are **blocked by default** (no tracking
  pixels); `data:` and `cid:` inline images render. The host opts into remote loads.
- **Links never auto-open.** Taps, long presses, right clicks and hovers are
  reported through `links: HtmlLinkCallbacks(...)` — the app decides.
- **Inline + `<style>` CSS** with a real cascade (specificity + source order).

## Usage

```dart
import 'package:flutter_native_html/flutter_native_html.dart';

HtmlEmailView(
  html: emailBody,
  config: HtmlRenderConfig(
    links: HtmlLinkCallbacks(
      onTap: (link) {
        // link.uri is the browser-normalized target (null if it is not a URL).
        final uri = link.uri;
        if (uri != null) launchUrl(uri);
      },
      onLongPress: (link) => showLinkMenu(link.url, link.globalRect),
    ),
    onImageInfoTap: (image) => openViewer(image.src),
    imageResolver: const DefaultHtmlImageResolver(
      allowRemoteImages: false,           // flip to true on user consent
      inlineAttachments: {/* cid -> bytes */},
    ),
  ),
)
```

Each link callback receives an `HtmlLinkInfo`: the authored `rawHref`, the
normalized `url` and parsed `uri` (whitespace, line breaks, `//host` and
Unicode hosts repaired as a browser would), the visible `text`,
`isAutoDetected`, `isDeceptive` (the text shows a different host than the
link opens) and the anchor's `attributes`. The older
`onLinkTap: (url, attrs) => ...` still works but is deprecated; it receives
the same normalized `url`.

- **Activation.** `HtmlLinkCallbacks.onActivate` replaces `onTap` for taps,
  clicks and screen-reader activations and returns (or completes with)
  whether the host handled the link. On `false` the link's in-message
  default runs: a fragment link (`HtmlLinkInfo.fragment`,
  `hasFragmentTarget`) scrolls to its target once the view can scroll.
- **`mailto:` and `tel:`.** `HtmlLinkInfo.mailto` (`HtmlMailtoInfo`: `to`,
  `cc`, `bcc`, `subject`, `body`) and `HtmlLinkInfo.tel` (`HtmlTelInfo`)
  parse them for a compose screen or a dialer. Show `bcc` recipients before
  sending.
- **Base URL.** `HtmlRenderConfig.baseUri` is the message's own URL (its
  MIME `Content-Location` or `Content-Base`). Relative links and images
  resolve against the message's `<base href>` resolved against it, or
  against it alone; only absolute `http`/`https` bases count. Nothing is
  fetched to resolve them.
- **Hit areas.** A link is hit in its border box, as in Chrome, not in its
  margins or the space beside a centred box. `linkHitArea:
  HtmlLinkHitArea.buttonCells` also makes a table cell whose only content is
  a link tappable across the whole cell, a larger touch target than a
  browser offers.

### Message analysis and reports

`analyzeHtmlEmail(html, config: config)` (or `analyzeHtmlEmailInIsolate`)
inspects a message without rendering it: remote content and tracking
pixels, links as the view reports them, the preview text, quoted history
and signatures, and the plain text. `HtmlRenderConfig.onImageReport`
reports what the image policy blocked (for a "load images" banner and a
"trackers blocked" line) and how loading goes, and
`HtmlRenderConfig.onRenderReport` reports how each message rendered: its
size, the limits that changed it, its colour decision, its images and
timings.

Place it inside a width-bounded parent (e.g. `ListView`/`Padding`); it sizes its
height to content. Run the demo with `cd example && flutter run` to browse sample
emails, or open a real `.eml`/`.html` file from disk (📂 in the app bar) — `.eml` files are
MIME-decoded to their HTML body (quoted-printable/base64 + inline `cid:` images).

For legacy fixed-width mail, enable `fitToWidth`. Responsive `@media` rules are
applied first; only a layout that remains oversized is scaled. The minimum
scale is a readability floor, after which extreme layouts reflow instead of
painting unreachable content beyond the viewport.

### Pinch-to-zoom

Off by default. Enable it with `zoom`; an optional controller reads or resets
the scale (a view without one resets it for each new message):

```dart
final zoom = HtmlZoomController();

HtmlEmailView(
  html: html,
  zoomController: zoom, // optional: zoom.scale, zoom.reset()
  config: const HtmlRenderConfig(
    zoom: HtmlZoomConfig(minScale: 1, maxScale: 3, doubleTapScale: 2),
  ),
)
```

The zoom is visual (the layout is not recomputed) and works inside the
host's scroll view: the body reports its scaled height, so one finger keeps
scrolling vertically, two fingers zoom around their focal point (the host's
vertical scroll is adjusted to keep it under the fingers), one finger pans
horizontally only while zoomed, and a double tap toggles between `minScale`
and `doubleTapScale`. Links and text selection keep working through the
transform. With double tap enabled, a single tap on a link fires after the
double-tap timeout; pass `doubleTapScale: null` to avoid that delay.

Untrusted inputs are bounded by `maxHtmlCharacters`, `maxDomNodes`,
`maxCssCharacters`, and `maxCssRules`. The default resolver also caps encoded
payloads and decoded image dimensions. On native platforms,
`DefaultHtmlImageResolver.maxRemoteImageBytes` limits each remote response to
8 MiB by default. The renderer also bounds total CSS selector work during each
layout and falls back to a row layout for spanning grids that exceed their
column or occupied-slot budget.

### Message color modes

```dart
HtmlEmailView(
  html: emailBody,
  config: const HtmlRenderConfig(
    colorMode: HtmlEmailColorMode.auto, // auto (default), original, dark
    darkBackgroundColor: Color(0xff262629), // match the host's dark surface
    // brightness: Brightness.dark,    // optional override; otherwise follows Theme
  ),
)
```

`auto` follows the application's appearance. In dark appearance it uses the
author's `prefers-color-scheme` styles or `color-scheme` declaration, including
the head meta hint. Without an author theme it adapts simple text mail with
neutral backgrounds. Tables, images, background images, saturated surfaces,
sized layouts, and custom handlers conservatively keep their original colors.
`color-scheme: only light` opts out of automatic adaptation.

`original` always evaluates light media queries and supplies a white canvas
with black default text, independently of the app theme. Author colors still
win. `dark` requests author dark styles even in a light app; without an author
theme it heuristically transforms surfaces, text, links, and borders. It aims
for readable local contrast without changing layout or image pixels. Bitmap
and gradient backdrops keep their source colors; transparent logos and unusual
designs can still require Original mode. Custom handlers own their widget colors.

The CSS subset supports `:root`, inherited, case-sensitive custom properties,
`var()` references and fallbacks for color tokens, `!important`, and combined
width/color-scheme media queries. Variable substitution and nested media are
bounded. This does not add a browser CSS engine or Outlook/Gmail-specific theme
attribute emulation. Switching modes never rewrites the source or prepared DOM.

Default text color now comes from the message's light/dark palette rather than
the ambient Flutter text color. Use `defaultColor` for an explicit host default.
For pre-layout analysis, pass the host's `brightness` to
`estimateHtmlDocumentInsets` / `hasNoHtmlPageLayout`, or set it in the config,
so theme-specific visibility and spacing match the rendered document.

The example app has separate app-theme and message-mode controls, plus an
author-themed sample using CSS variables.

`darkBackgroundColor` defaults to `#181818`. It sets the dark canvas and the
target for adapted light neutral surfaces, so nested white/gray HTML backgrounds
match the host instead of producing a separate dark rectangle. Source alpha is
preserved. Author-provided dark-theme backgrounds and bitmap backdrops retain
their own colors; Original mode continues to use the light canvas.

### Optional fallback side padding

```dart
HtmlEmailView(
  html: emailBody,
  config: const HtmlRenderConfig(
    fitToWidth: true,
    fallbackHorizontalPadding: 16,
  ),
)
```

`fallbackHorizontalPadding` defaults to **0 (disabled)**. When enabled, each
side without an authored text gutter receives the configured space. Existing
positive author insets are preserved, including values smaller than the
fallback. This is a fallback for absent gutters, not a minimum inset policy.

The renderer uses CSS inset estimates, then scaled text allocation for layouts
whose estimates are unknown, including fixed-width and spanning tables. Insets
within 0.5 logical pixels of zero are treated as missing. The padding surrounds
the whole document; `fitToWidth` uses the remaining width. A second layout checks
for responsive author spacing and cancels the fallback if it would be duplicated.
This is a layout heuristic, not a measurement of glyph ink or image transparency.

Image-only and empty content, rejected documents, and messages in which a
handler with `allowsFallbackPadding: false` renders a visible element keep
their existing layout. Hosts that already add outer gutters can leave this
option disabled. Both raw HTML and `HtmlEmailView.document` support it;
analysis does not mutate the prepared document or load additional resources.

### Estimate spacing already inside a document

```dart
final document = HtmlEmailParser().parse(emailBody);
final existing = estimateHtmlDocumentInsets(
  document,
  availableWidth: 360, // the same width the HTML renderer will receive
  config: const HtmlRenderConfig(baseFontSize: 16),
);

// Separate, nullable values in layout logical pixels:
print(existing.left);
print(existing.top);
print(existing.right);
print(existing.bottom);
final EdgeInsets? allSides = existing.insets;

// Reuse the same prepared document for rendering.
HtmlEmailView.document(
  document: document,
  config: const HtmlRenderConfig(baseFontSize: 16),
);
```

This estimates **existing** space, not recommended extra margins. The host owns
its minimum-gutter policy. Zero means no estimated inset; `null` means that the
side needs actual layout or image/text measurement, so it must not silently be
treated as a measured zero. Empty documents set `hasContent` to false.

The estimator reuses the renderer's CSS cascade and width-based media queries.
It accumulates nested block/single-column table spacing, includes `cellpadding`
and `cellspacing`, and does not mistake a button's local padding for a document
gutter. Short text is considered within its available line box; unused space
after the last word is not an authored right margin.

Estimates exclude host/fallback padding, safe areas, background paint, glyph/bitmap ink
bounds and the `fitToWidth` paint scale. Images, multi-column/spanning tables,
inline boxes, fractional widths, constrained heights, floats and custom handlers
can leave sides unknown. This function does not build widgets, fetch resources,
mutate the parsed document, or change rendering defaults. Recompute when the
document, available width or base font size changes.

## Detecting HTML without a page layout

```dart
final document = HtmlEmailParser().parse(emailBody);
const config = HtmlRenderConfig(baseFontSize: 16);
final needsHostPadding = hasNoHtmlPageLayout(
  document,
  availableWidth: 360,
  config: config,
);

// The host decides whether to add padding around HtmlEmailView.document.
```

This conservative heuristic identifies nonempty HTML with ordinary content
formatting but no detected page layout, such as a GitHub notification containing
an avatar, headings, lists and a data table. It uses the renderer's CSS cascade
and media queries. Root styles and block containers are checked for spacing,
backgrounds, borders, sizing and layout scaffolding. Layout signals must cover
at least half the visible content, without double-counting nested containers.
Content weight is non-whitespace text length plus 64 per image;
tracking pixels and hidden content are ignored. Local buttons, small avatars,
quotations, lists and semantic data tables do not by themselves define a page.

`false` means there is evidence of page layout **or** no safe recommendation
(empty content, or a visible element rendered by a custom handler). This is
not a measurement of existing gutters: an authored page may intentionally
have zero margins. Only supported
CSS is considered, and the content-weight rule is heuristic. Recompute at the
renderer width when the document, width or config changes. Analysis does not
mutate the document, load images, add padding or change rendering defaults.

## Architecture

A linear pipeline, each stage isolated and replaceable:

```
HTML string
  │
  ├─▶ HtmlEmailParser            parse (package:html) → collect <style> CSS
  │     └─ HtmlSanitizer         strip <script>/forms/plugins, on* attrs, js: URLs
  │
  ├─▶ CssParser → CssStylesheet  in-tree CSS parser (email subset)
  │     └─ CssSelector           selector matching (tag/.class/#id, descendant/child)
  │
  ├─▶ StyleResolver              cascade: inherited → UA defaults → presentational
  │     └─ CssDeclarationMapper    attrs → author <style> → inline style="" → HtmlStyle
  │
  └─▶ HtmlTreeBuilder            DOM → InlineSpan + widgets
        ├─ ElementRegistry       element → HtmlElementHandler  ← extension point
        └─ flow()                coalesce inline runs into paragraphs, stack blocks
```

### Folder layout (`lib/src/`)

| Folder       | Responsibility |
|--------------|----------------|
| `parsing/`   | `HtmlEmailParser`, `HtmlSanitizer` |
| `css/`       | length/color value parsing, `HtmlStyle`, selector engine, CSS parser, cascade resolver |
| `config/`    | `HtmlRenderConfig`, `HtmlImageResolver` (loading policy) |
| `rendering/` | `HtmlTreeBuilder`, `ElementRegistry`, `HtmlRenderContext`, and per-tag `handlers/` |
| `widget/`    | `HtmlEmailView` (the public widget) |

## Extending it

**Custom handlers.** Implement `HtmlElementHandler` and pass it in
`HtmlRenderConfig.handlers` — custom handlers win over built-ins for the
elements they match:

```dart
class CalloutHandler extends HtmlElementHandler {
  const CalloutHandler();
  @override
  Set<String> get tags => const {'callout'};

  @override
  List<HtmlBuildResult> build(dom.Element el, HtmlRenderContext ctx) {
    final body = ctx.builder.flow(ctx.buildChildren(el), ctx.style);
    return [BlockResult(DecoratedBox(/* ... */, child: body))];
  }
}

// HtmlRenderConfig(handlers: [const CalloutHandler()])
```

The context exposes `buildChildren`, `flow`, `decorate`, `contextFor`, the
resolved `style`, and the `imageResolver`.

A handler is chosen per element. `tags` names the tags it is offered
(`'*'` offers every element), and `matches(element)` lets it decline one,
which then goes to the next handler and finally to the built-in rendering.
`HtmlSelector` matches a CSS selector list with the renderer's selector
engine. To wrap the default rendering instead of replacing it,
`ctx.buildDefault(element)` builds the element as it renders without the
handler, and `BlockResult.mapBox` wraps a block's box while its margins
keep collapsing:

```dart
class QuoteHandler extends HtmlElementHandler {
  const QuoteHandler();
  static final _quote = HtmlSelector('div.gmail_quote, blockquote[type=cite]');

  @override
  Set<String> get tags => const {'div', 'blockquote'};

  @override
  bool matches(dom.Element element) => _quote.matches(element);

  @override
  List<HtmlBuildResult> build(dom.Element el, HtmlRenderContext ctx) => [
    for (final result in ctx.buildDefault(el))
      result is BlockResult
          ? result.mapBox((box) => CollapsedQuote(child: box))
          : result,
  ];
}
```

To restyle without a handler, `HtmlRenderConfig.userStyleSheet` adds CSS in
the cascade's user origin (below the message's own rules unless
`!important`), and `customStylesBuilder` adds declarations to single
elements as if appended to their `style` attribute.

**Other seams:**
- Custom image loading / caching → implement `HtmlImageResolver`.
- Custom blocked-image UI → `HtmlRenderConfig.blockedImageInfoBuilder`.
- Tighter/looser sanitization → custom `HtmlSanitizer`.
- The CSS parser is hidden behind `CssStylesheet`, so a fuller engine can replace
  `CssParser` without touching callers.

## Scope & limits

Supported: block/inline flow, headings, definition/ordered/unordered lists,
links and auto-links, selectable text, tables with `colspan` and `rowspan`,
responsive stacked columns, email-style floats, flex rows and columns, RTL,
inline and CSS background images, box sizing, visibility/opacity/overflow
clipping, white-space modes,
`object-fit`, attribute/structural/sibling selectors, `!important`, and
width-based `@media` rules using `px`, `em`, or `rem`, and
`prefers-color-scheme` queries with inherited CSS color tokens.

With `display:flex`, `flex-direction` supports `row` and `column`.
Horizontal rows support `justify-content`, `align-items`, `flex-wrap:wrap`,
and `flex` sizing through absolute or percentage `flex-basis`, `flex-grow`,
and `flex-shrink`. Percentage widths and width limits use the available row
width. Wrapped rows group items by their preferred widths and support start,
center, and end cross-axis alignment. Columns stack items
vertically and support start, center, end, and stretch cross-axis alignment.
Full Flexbox sizing, vertical wrapping, `gap`, `inline-flex`, CSS Grid, and
web-font downloads are outside the supported subset. The renderer ignores
unsupported declarations. Complex table column sizing uses email-specific
heuristics. JavaScript, forms, iframe/plugin content, arbitrary positioning,
generated content, animation, print CSS, and interactive pseudo-classes are
outside the renderer's scope.

For repeated rendering, prepare once with `HtmlEmailParser` and pass the result
to `HtmlEmailView.document`.
The parser applies that document's sanitization and resource limits; the view
does not apply the preparation settings from its config again. Treat the parsed
DOM as immutable and prepare a new document after changing HTML or its policy.
Default image resolution reuses providers and inline bytes within a rendering
document, with an LRU cache bounded to 10 MiB and 256 entries. Custom resolvers
keep their attribute-dependent behaviour. The demo starts with remote images
blocked; incoming Android EML reads are asynchronous and limited to 20 MiB.

## Development

The root package contains the renderer and its synthetic regression tests. Its
runtime dependencies are limited to the Flutter SDK and `html`.

The runnable demo is a separate app in `example/`, with its own platform projects,
tests, and `pubspec.yaml`. It depends on the renderer through `path: ../`;
`file_picker` and `desktop_drop` are dependencies of the example app only.

Use Flutter 3.47.7 (bundled Dart 3.13.5), matching the CI setup. The package
requires Dart 3.12.2 or later within the 3.x series.

```sh
flutter pub get --no-example
cd example
flutter pub get
flutter run
```

Run the same checks used by CI before submitting changes:

```sh
# From the repository root:
flutter pub get --no-example
dart format --output=none --set-exit-if-changed lib test example/lib example/test
flutter analyze --no-pub
flutter test --no-pub --coverage

cd example
flutter pub get
flutter analyze --no-pub
flutter test --no-pub --coverage
flutter build apk --debug --no-pub
```

Android input tests also run in CI with `./gradlew :app:testDebugUnitTest` from
the `example/android/` directory (`gradlew.bat` on Windows). Test inputs use
synthetic content and placeholder addresses. Keep personal email files,
credentials, and screenshots out of version control.
