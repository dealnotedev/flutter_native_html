### Message analysis

- **New:** `analyzeHtmlEmail(html, config:, options:)` analyses a message
  without rendering it and returns an `HtmlEmailAnalysis`: plain, immutable
  data (no DOM references, unmodifiable collections, value equality) that
  can be cached, compared or returned from an isolate.
  `analyzeParsedEmail(document, ...)` analyses an already parsed message
  without parsing it again, and `analyzeHtmlEmailInIsolate(html, ...)` runs
  the analysis through `Isolate.run` (in a microtask on the web). Only the
  rendering inputs of the config are read (sanitizer, parse limits,
  selector budget, base font size, auto-linking, media features, document
  direction), so callbacks that close over unsendable objects never cross
  isolates and the result does not depend on the image consent. The
  analysis never throws: a message over a parse limit gives `rejectedBy`
  with a bounded plain-text fallback, and an unexpected error is reported
  and gives `failure`.
- **New:** `HtmlEmailAnalysis.resources` lists every image-like reference
  (`<img>`, `background` attributes, CSS backgrounds from inline styles and
  matching stylesheet rules, `list-style-image`, `@font-face` sources) as an
  `HtmlResourceReference` with its kind, origin (remote, inline data,
  `cid:` attachment, relative), visibility, declared size, alt text,
  enclosing link and Content-ID; `data:` payloads are never copied.
  `hasRemoteContent` says when to show a "show images" banner,
  `likelyTrackerCount` how many distinct tracking pixels a privacy notice
  can mention, and `referencedContentIds` which attachments are inline.
- **New:** `HtmlTrackerHeuristics` is the package's one tracking-pixel
  heuristic: `classify(uri, declaredWidth:, declaredHeight:, hidden:,
  trackerHosts:)` gives `HtmlTrackerSignal`s for tracking-pixel-sized
  (`isTrackerSize`: every declared side at most 2px) or hidden images,
  open-tracking URL paths (a small, documented list matched without regular
  expressions; logo-like names never match) and the host's own tracker
  domains (no list ships with the package).
- **New:** `HtmlEmailAnalysis.links` lists the authored links and, with
  `autoLinkify`, the auto-detected ones as `HtmlEmailLink`s whose
  `HtmlLinkInfo` equals what `links.onTap` receives, plus the URL resolved
  against the document base (the message's `<base href>` resolved against
  `HtmlRenderConfig.baseUri`, or that URL), whether the link is hidden,
  wraps an image or sits in quoted history. `deceptiveLinks` collects links
  whose text shows another host.
- **New:** `preheader` (the hidden inbox teaser, with zero-width spam runs
  removed), `previewText` (the preheader or the start of the text without
  quotes, cut at a word boundary), `title`, and `colorScheme`
  (`HtmlAuthorColorScheme`: the declared `color-scheme`, dark support, `only
  light`, dark-only media rules and Outlook.com dark selectors — the same
  facts `onColorDecision` reports).
- **New:** `extractHtmlPlainText(document, config:, options:, width:)` and
  `HtmlEmailAnalysis.plainText` follow Chrome's `innerText`: hidden content
  is skipped, `white-space` and `text-transform` are honoured, paragraphs
  get blank lines, table cells tabs, and invisible filler runs collapse
  while emoji ZWJ sequences and Persian ZWNJ words survive.
  `HtmlPlainTextOptions` adds list markers, `[alt]` for images, ` <url>`
  after links, `> ` quote prefixes for replies, and a `maxLength` that stops
  extraction early.
- **New:** quoted history, forwarded messages and signatures are detected
  in the DOM. `detectHtmlSections(root)` returns `HtmlDetectedSection`s
  (live DOM ranges) found by `HtmlQuoteDetector.defaults` (Gmail, Outlook on
  the web, Outlook for Windows, Apple Mail, Thunderbird, Yahoo, Proton, cite
  blockquotes and plain-text attributions in many languages, including
  Outlook's `x_` and Yahoo's `yiv` re-quote prefixes) and
  `HtmlSignatureDetector.defaults` (Gmail, Apple Mail, Outlook, Thunderbird,
  Proton and the RFC 3676 `-- ` delimiter). Custom detectors implement
  `matchElement` or `matchLines`. The analysis reports them as
  `quotedSections` and `signatures` with index-path ranges that survive a
  re-parse, plain-text ranges, `isTrailing`, `hasContentBefore` and
  `isForward`; `plainTextWithoutQuotes` drops the quotes. The recommended
  collapse rule is `isTrailing && hasContentBefore && !isForward`.
  `HtmlQuotedSection.fromDetected` converts a build-time section.
- **New:** `HtmlQuoteText` has the line helpers for text/plain bodies:
  quote depth, marker stripping, signature delimiters, attributions
  (including Gmail's wrapped two-line form), forward and original-message
  separators and header blocks. Every check is linear.
- **New:** `ParsedEmail.facts` (`HtmlDocumentFacts`) records what the parser
  saw before sanitization: title, `<base href>` (and an absolute http(s)
  `baseUri`, never fetched), language, direction, declared charset, Outlook
  conditional comments, VML and Word markup, the node count, the elements,
  event handlers and URLs the sanitizer removed, `<link rel=stylesheet>`
  elements, and the CSS the renderer ignores (`HtmlUnsupportedFeature`:
  unknown properties, rejected values, ineffective at-rules; vendor, `mso-`
  and custom properties are left out). The analysis adds the `style`
  attributes and reports `warnings` (`HtmlAnalysisWarning`: deceptive or
  hidden links, removed unsafe content or form controls, ignored remote
  stylesheets and fonts, relative URLs without a base, truncated lists,
  failed detectors) and `limitsApplied`.
- **New:** `HtmlEmailParser.fromConfig(config)` parses exactly as the view
  does, so one parse can serve the analysis and
  `HtmlEmailView.document`.

### Render reports

- **New:** `HtmlRenderConfig.onRenderReport` receives an `HtmlRenderReport`
  after the frame that shows the message: the outcome (rendered, rejected,
  failed), the laid-out content size (after fit-to-width, without the
  fallback padding), the layout width, the fit-to-width scale and natural
  width, the content limits applied, the limit exception or error, the
  unsupported stylesheet features, the node count, the colour decision and
  parse/build/layout timings. Reports are delivered after the first layout
  of every build, again when an image changes the message's size, and once
  for a rejected or failed message; equal reports are not repeated. The
  callback is compared by presence; without it nothing is recorded.

### Changed

- A message rejected by a parse limit is now also passed to
  `HtmlRenderConfig.onError` as its `HtmlContentLimitException` (without
  `FlutterError.reportError`).
- Without a `contentLimitBuilder`, the content-limit notice is followed by
  the message's plain text (a bounded tag-stripping extraction of at most
  `maxHtmlCharacters` characters), selectable like the message. The
  extraction is linear in its input, `&`-dense text included. The text
  is laid out in pieces (whole lines, a long line cut after a space, a
  run without break opportunities every 1,024 characters) that copy as
  the text, so 2 MiB of `&` no longer freezes the frame for minutes. The
  error fallback (`errorBuilder` unset) shows its plain text the same way.
- Section detection (`detectHtmlSections`, the analysis, plain-text quote
  prefixes and the view's quote folds) is linear in the lines of a block:
  a `<pre>` or `<br>`-separated body with many thousands of lines no
  longer costs seconds. It is also linear in the sections of one block or
  text node: a plain-text thread in one `<pre>` with thousands of
  attribution and quote pairs no longer reads the rest of the node at
  every section (25 s for the first frame with `quotedText` at 8,000
  pairs, now well under a second).
- The view's copy of a message rendered without its author CSS (after an
  exhausted selector budget) keeps the message's limits and facts.

### Breaking changes

- `HtmlContentLimit` has new values; see the one note in
  `w4-async-sliver.md` (`boxNesting`, `layoutNesting`, `preparationTime`).
- `HtmlRenderConfig.onError` now also receives parse-limit rejections
  (`HtmlContentLimitException`); hosts that treat every `onError` call as a
  crash should check the type.
- `HtmlEmailLink.info` equals what `links.onTap` receives for any link
  content (inline-blocks, blocks, tables, lists, filler characters): the
  view and the analysis describe a link's text by one rule (see the links
  notes), so `deceptiveLinks` and its warning agree with the view.
- `HtmlEmailAnalysis.resources` lists what the view loads: a relative image,
  background, list marker or font URL is reported resolved against the
  document base (`<base href>` or `HtmlRenderConfig.baseUri`, then the
  default resolver's `baseUri`) with origin `remote`, an image's source is
  the one the view chooses from its `<picture>` sources or `srcset` (for
  the analysis width and the configured pixel ratio), and `linkHref` is
  resolved like `HtmlImageInfo.linkHref`. `hasRemoteContent`,
  `remoteResourceCount` and `likelyTrackerCount` therefore agree with the
  view's `HtmlImageReport` for such messages (a "show images" banner was
  missing for them).
