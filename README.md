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

## Installation

Requires Flutter 3.47.0 and Dart 3.12.2 or newer within Dart 3.x.

```sh
flutter pub add flutter_native_html
```

The 0.2.0 public preview targets static email content. See the
[compatibility table](#compatibility) for CSS and layout coverage.

## Usage

Place `HtmlEmailView` inside a width-bounded parent such as a padded item in a
vertical `ListView`. It sizes itself to the message. Keep the configuration and
any controllers in the owning `State` when they depend on the message or host
callbacks. Reuse them across builds and dispose controllers when their owner
is removed.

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

### Decoded HTML, plain text, and `.eml`

Pass a correctly decoded Dart `String` to `HtmlEmailView(html: ...)`. If your
provider returns MIME part bytes, decode the transfer encoding before decoding
the charset. The [MIME companion](https://github.com/dealnotedev/flutter_native_html/blob/HEAD/packages/html_email_renderer_mime/README.md)
provides `decodeMimeEmailTransferEncoding`, `decodeMimeEmailHtml`, and
`decodeMimeEmailText`. It is available as a separate path dependency in the
source checkout.

For an `.eml`, parse the message once outside `build`. The MIME view helpers
use the message's base URL and local image resolver by default.

```dart
import 'package:html_email_renderer_mime/html_email_renderer_mime.dart';

final bytes = await readMimeEmailBytes(messageStream);
final message = await parseMimeEmailInBackground(bytes);
final view = message.toHtmlEmailView();
```

The MIME view helpers use the selected plain-text body's `format=flowed` and
`delsp` metadata when displaying it. Pass `preferPlainText: true` to offer a
text view when the message has both versions. For a decoded `text/plain` body
from another source, use `HtmlEmailView.plainText`, `HtmlEmailScrollView.plainText`
or `SliverHtmlEmail.plainText` and pass the format parameters yourself. The
MIME helper returns `null` when the message has no displayable body. To set a
custom remote image policy while keeping MIME images, use
`message.imageResolver(remoteImages: policy)` in `HtmlRenderConfig`.

### Message analysis and reports

`analyzeHtmlEmail(html, config: config)` (or `analyzeHtmlEmailInIsolate`)
inspects a message without rendering it: remote content and tracking
pixels, links as the view reports them, the preview text, quoted history
and signatures, and the plain text. `HtmlRenderConfig.onImageReport`
reports what the image policy blocked (for a "load images" banner and a
"trackers blocked" line) and how loading goes, and
`HtmlRenderConfig.onRenderReport` reports how each message rendered: its
size, the limits that changed it, its colour decision, its images and
timings. For a rendered sliver, `HtmlRenderReport.chunkCount` reports the
number of planned chunks, and `singleChunkReason` explains one-chunk plans.

### Long messages, threads, and preparation

Use `HtmlEmailScrollView` for one scrolling message with an optional `header`
and `footer`. Use a `SliverHtmlEmail` per message in a `CustomScrollView` for a
thread and wrap the scroll view in a `SelectionArea` when selection should span
messages. Give each message a stable key and its own `HtmlEmailController`.

```dart
// In State, create this future when the source or parse policy changes.
final pending = prepareHtmlEmail(emailBody, config: config, analyze: true);

// In build(), using the same future, configuration, and controller.
HtmlEmailScrollView.future(
  future: pending,
  config: config,
  controller: controller,
  placeholderBuilder: (_) => const LinearProgressIndicator(),
);
```

Pass the result to `.prepared` to reuse it after the future completes. For
synchronous parsing, `HtmlEmailParser().parse` gives a `ParsedEmail` for
`HtmlEmailView.document`. Treat a parsed or prepared document as immutable and
create a new one when the HTML or its parse policy changes. The widget uses the
sanitization and parse limits applied at preparation. For adaptive preparation
of raw HTML, configure `HtmlRenderConfig.preparation`. Native platforms can
use an isolate. Web preparation yields between phases on the calling isolate.

Slivers usually build chunks near the viewport. Layouts that cannot be split
safely, such as a message with floats, render in one chunk. Search spans the
message, including unbuilt chunks. Select-all covers the built chunks, so use
`HtmlEmailController.copyDocumentText()` to copy the full message as plain text.
Await `waitForLayout()` after attachment before layout-dependent actions. It
reports readiness for the current message or its fallback and returns `false`
when a pending wait is interrupted by detach, disposal or a different message.
Exact sliver content size becomes available once all chunks are measured. Use
`HtmlMemoryBudget` to tune retained chunks and `HtmlImageLoading` for decoded
bitmap memory.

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

`HtmlZoomConfig` also controls wheel and keyboard zoom, zoom stops, and the
optional accessible zoom control. `HtmlAccessibilityConfig` configures keyboard
traversal and can follow the host's high-contrast and reduced-motion settings.

### Capture and print

Use `HtmlEmailController.captureImageTiles()` to deliver tiles from top to
bottom at message scale 1. Encode each tile or pass it to a PDF or print
compositor inside the awaited callback. The controller disposes each image
when the callback completes. Clone the image if you need to retain it, then
dispose the clone yourself. Set `maxTileHeight` and `maxPixels` to bound the
output in physical pixels, and pass an `HtmlCaptureCancellationToken` to stop
the job. A `false` result can follow previously delivered tiles, so publish
the export only after a successful result.

For a small capture, `captureImages()` returns a list of images owned by the
caller. Sliver capture builds offscreen chunks and may invoke custom image
providers. Keep the message's resource policy in effect during capture.

## Privacy and resource limits

Remote content is blocked by default. Show the message's image-consent UI
when `HtmlImageReport.hasBlockedRemoteContent` is true. Use
`HtmlEmailController.loadRemoteImages()` for one-message consent, and
`retryFailedImages()` for retry. The image report reflects the resolver's
decisions, including `Content-Location` references satisfied locally by MIME.
For app-managed exceptions or an image proxy, configure `HtmlRemoteImagePolicy`
on `DefaultHtmlImageResolver`. Use an independently authenticated sender for
any sender-based exception. Custom resolvers and handlers control the resources
they load.

`HtmlRemoteImagePolicy.transport` reports the built-in resolver's transport on
the current platform.

| Platform | Remote image transport after consent |
| --- | --- |
| Android, iOS, Windows, macOS, Linux | The default resolver fetches through a bounded native client. The policy controls redirect rechecks, private-network filtering, request concurrency, timeouts, and the byte cache. The default response cap is 8 MiB per image. |
| Web | The browser fetches approved sources, including through an `<img>` fallback for some non-CORS images. Native DNS, redirect, header, byte-budget and byte-cache settings are unavailable. Set `<meta name="referrer" content="no-referrer">` in the host page. Use an app-controlled proxy to enforce bounds on the fetched resources when you require them on Web. |

HTML input size, DOM size and depth, stylesheet size and rule count, selector
work, and layout nesting have configurable limits in `HtmlRenderConfig`. The
default image resolver also bounds embedded payloads and decoded dimensions.
Use `onRenderReport` and `contentLimitBuilder` to surface degraded layouts and
rejected inputs in the host UI.

Use `HtmlSanitizer.forSerialization()` when parsing HTML that will be serialized
into a reply, stored as sanitized HTML, or handed to a WebView. This policy
restricts external URLs to anchor links and strips additional attributes and
resource references. The default sanitizer's contract covers rendering with
this package.

### Optional fonts

Leave `fontLoader` unset to use installed or app-bundled fonts. To opt in to
`@font-face` for trusted sources, delegate to `HtmlFontRequest.loadWithPolicy`
and use `HtmlFontRequest.kind` to choose which source kinds to accept. Remote
font requests require remote-content consent and the resource policy. The
bounded remote font loader is native-only. Font formats depend on the Flutter
runtime and platform, so provide a font-family fallback and test source formats
where your app runs.

## Appearance and layout

### Message color modes

```dart
HtmlEmailView(
  html: emailBody,
  config: const HtmlRenderConfig(
    colorMode: HtmlEmailColorMode.auto, // auto (default), original, dark
    darkBackgroundColor: Color(0xff262629), // match the host's dark surface
    // brightness: Brightness.dark,    // optional override of platform brightness
  ),
)
```

`auto` follows `MediaQuery.platformBrightnessOf(context)`. For an app with its
own theme setting, pass the app's theme brightness to `HtmlRenderConfig`.
In dark appearance it uses the author's `prefers-color-scheme` styles or
`color-scheme` declaration, including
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

### Detecting HTML without a page layout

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

The renderer passes a prepared document through a width-aware cascade and
builds Flutter paragraphs, layout boxes, and widgets. `HtmlDocumentEngine`
shares document processing, reporting, and resource and interaction handling
between `HtmlEmailView` and the sliver views.

```
HTML string
  │
  ├─▶ HtmlEmailParser            parse (package:html) → collect <style> CSS
  │     └─ HtmlSanitizer         strip <script>/forms/plugins, on* attrs, js: URLs
  │
  ├─▶ CssParser → CssStylesheet  in-tree CSS parser (email subset)
  │     └─ CssSelector           bounded selector matching
  │
  ├─▶ StyleResolver              cascade: inherited → UA defaults → presentational
  │     └─ CssDeclarationMapper    attrs → author <style> → inline style="" → HtmlStyle
  │
  └─▶ HtmlTreeBuilder            DOM → InlineSpan + widgets
        ├─ ElementRegistry       element → HtmlElementHandler  ← extension point
        └─ flow()                coalesce inline runs into paragraphs, stack blocks
           ├─ HtmlEmailView      width-bounded box using the shared document engine
           └─ SliverHtmlEmail    lazy chunks using the shared document engine
```

### Folder layout (`lib/src/`)

| Folder       | Responsibility |
|--------------|----------------|
| `parsing/`   | `HtmlEmailParser`, `HtmlSanitizer` |
| `css/`       | length/color value parsing, `HtmlStyle`, selector engine, CSS parser, cascade resolver |
| `config/`    | `HtmlRenderConfig`, `HtmlImageResolver` (loading policy) |
| `rendering/` | `HtmlTreeBuilder`, `ElementRegistry`, `HtmlRenderContext`, and per-tag `handlers/` |
| `analysis/`  | Extracted text, message sections, resource references, and layout estimates |
| `preparation/` | Background parsing, prewarmed cascade, and prepared documents |
| `widget/`    | `HtmlEmailView`, `HtmlEmailScrollView`, `SliverHtmlEmail`, and controllers |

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

Use `HtmlImageResolver` for custom loading or caching,
`HtmlRenderConfig.blockedImageInfoBuilder` for the blocked-image UI,
and `HtmlSanitizer` to configure sanitization.

## Compatibility

This renderer targets static email bodies. Verify representative messages at
your app's narrow and wide reader widths, theme, and text scale. Flutter and
browser text engines can choose different metrics and fallback fonts.

| Area | Support | Scope |
| --- | --- | --- |
| HTML and typography | Supported | Block and inline flow, headings and lists, links and automatic link detection, RTL, text selection, common white-space modes, and styled inline text. |
| Email tables | Supported | Fixed and automatic table layout, legacy attributes, captions, collapsed borders, `colspan`, and `rowspan`. Unusually complex tables can differ from browsers or hit layout limits. |
| CSS cascade | Supported | Inline styles, embedded `<style>` rules, user CSS, specificity, `!important`, cascade layers, inherited variables, common structural selectors, and `@supports` for features the renderer advertises. |
| Responsive layout | Supported | Width-based `@media` and `prefers-color-scheme`, stacked columns, floats and clearing, and `flex` and `inline-flex` with row and column directions, wrapping, alignment, order, and gaps. |
| Grid and container queries | Partial | Block grids with explicit column tracks and row-by-row placement. Named grid areas, manual placement, and auto-fill/auto-fit grids fall back to block flow. `@supports (display: grid)` remains false. Width-based `@container` rules work when the normal-flow container width can be resolved. |
| Positioning | Partial | Relative offsets and a subset of absolute positioning. Fixed boxes are anchored to the message and sticky boxes are treated as relative. |
| Images and paint | Supported | Raster images, `cid:` and `data:` sources, `picture` and `srcset`, `object-fit`, backgrounds, gradients, borders, and opacity. An optional `svgBuilder` draws sanitized inline SVG. |
| Web fonts | Opt-in | `@font-face` through a host `fontLoader`. See [optional fonts](#optional-fonts) for platform and resource policy limits. |
| Active and browser-specific features | Outside scope | JavaScript, forms, iframe and plugin execution, interactive CSS pseudo-classes, generated content, CSS animation, external stylesheets, print CSS, and Outlook-specific VML rendering. Where available, readable fallback content survives sanitization. |

`HtmlRenderReport.unsupportedFeatures` and `HtmlEmailAnalysis.unsupportedFeatures`
help identify unsupported declarations and markup in your corpus.

## Host themes and selection

`HtmlEmailView` and `HtmlEmailScrollView` use Flutter's `SelectableRegion`
with a built-in selection menu and drag handles. The menu reads labels and
reading direction from the `WidgetsLocalizations` around the reader, including
any `Localizations.override`. Apps can register Flutter's
`GlobalWidgetsLocalizations.delegate` with their supported locales. A host
with only Flutter's default delegate gets English labels. Apps can provide
their own controls and menu through `HtmlSelectionConfig.selectionControls`
and `contextMenuBuilder`. To use the app's theme brightness, pass it in
`HtmlRenderConfig.brightness`.

## Development

The root package contains the renderer and its synthetic regression tests.
Its runtime dependencies are Flutter and `html`. Tests use `material_ui`
and `cupertino_ui` to exercise different Flutter hosts.

The [standalone example](example/example.dart) uses Flutter, `material_ui`, and
this renderer. Copy it into `lib/main.dart` of a Flutter app with
`flutter_native_html` and `material_ui` in its dependencies. In the source
checkout, the demo supplies the platform runners, so you can also run
`flutter run -t example.dart` from `example/` after `flutter pub get`.

The full email reader demo runs from the source checkout. It has its own
platform projects, tests, and `pubspec.yaml`, and uses the MIME companion to
open `.eml` files as well as separate dependencies for file picking and desktop
drop. Its bundled messages are synthetic. See the [demo guide](https://github.com/dealnotedev/flutter_native_html/blob/HEAD/example/README.md).

The package requires Flutter 3.47.0 or newer and Dart 3.12.2 or later within the
3.x series. CI checks current stable Flutter and the minimum Flutter SDK from
`pubspec.yaml` with the lowest supported dependencies.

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
dart format --output=none --set-exit-if-changed \
  lib test example/example.dart example/lib example/test example/tool packages \
  tool/email_corpus/flutter_capture.dart tool/email_corpus/flutter_layout.dart .github/scripts
flutter analyze --no-pub --fatal-infos
flutter test --no-pub --exclude-tags 'perf || golden'
flutter test --no-pub --tags golden
flutter test --no-pub --tags perf

cd example
flutter pub get
flutter analyze --no-pub --fatal-infos
flutter test --no-pub
flutter build apk --debug --no-pub
```

The PNG goldens use the Ubuntu Flutter SDK version pinned in the `golden` CI
job. For intentional rendering changes, run
`flutter test --no-pub --tags golden --update-goldens` on Ubuntu with that SDK
and review the resulting image diffs.

CI runs `flutter test --no-pub --platform chrome test/web` on Ubuntu. Run
`flutter pub publish --dry-run` at the root to inspect the core package archive.
The PR calibration compares the repository's synthetic fixtures in Chromium
and Flutter at 375 and 680 logical pixels. It gates missing text, required decoded
images, renderer errors, and incomplete captures. Geometry scores and
screenshots are available in the workflow artifact for diagnosis.
The [mobile WebView corpus](https://github.com/dealnotedev/flutter_native_html/blob/HEAD/tool/email_corpus/native/README.md) compares the
same MIME fixtures in the platform WebView and Flutter at 390 and 1280 pixels.

Android input tests also run in CI with `./gradlew :app:testDebugUnitTest` from
the `example/android/` directory (`gradlew.bat` on Windows). Test inputs use
synthetic content and placeholder addresses. Keep personal email files,
credentials, and screenshots out of version control.
