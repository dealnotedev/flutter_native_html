### Wave 4 integration (analysis, inline leftovers, images, links and handlers)

- **New:** `HtmlRenderReport.images` is the view's `HtmlImageReport` (blocked
  images and backgrounds, blocked trackers, blocked hosts, missing
  attachments, loading state and decoded bytes) when the report is made;
  null unless the message rendered. Images keep loading after the first
  layout, so its loading counts are a snapshot: `onImageReport` follows
  every change. It takes part in the report's equality, `hashCode` and
  `toString`.
- **New:** `HtmlTrackerHeuristics.isTrackerSize(declaredWidth:,
  declaredHeight:)` is the one tracking-pixel size rule: at least one side
  declared and every declared side at most `maxTrackerSide` (2px).
  `HtmlImageRequest.looksLikeTracker` (the image policy's `skipTrackers`
  and the image report's tracker count) and `HtmlTrackerSignal.tinyImage`
  of the message analysis both use it, so `likelyTrackerCount` and
  `HtmlImageReport.blockedTrackers` agree on the same message.
- **Changed:** one document base URL for the whole message. The view
  computes it once: the message's `<base href>` (now read from
  `ParsedEmail.facts.baseHref`, so a `<base>` in the body counts, as in
  Chrome) resolved against `HtmlRenderConfig.baseUri`, or that URL alone;
  absolute `http`/`https` URLs the sanitizer allows on links only. Links
  resolve against it, and every image request carries it as
  `HtmlImageRequest.documentBaseUri` (relative `<img>` sources and CSS
  images, also in the dark-mode background probe).
- **Changed:** the message analysis describes links exactly as the view
  reports them. `HtmlEmailLink.info` is resolved against the document base
  above (the analysis now reads `HtmlRenderConfig.baseUri`, also in
  `analyzeHtmlEmailInIsolate`) and carries `fragment` and
  `hasFragmentTarget`; `resolvedUri` uses the same base. Detected links
  follow `HtmlSanitizer.allowsLinkUrl`, and bare domains inside code are
  skipped for default detectors inside an `HtmlCompositeLinkDetector` too.
  `relativeUrlsWithoutBase` counts relative URLs only when there is no
  document base at all.
- **Changed:** `HtmlImageInfo.link`, `HtmlImageInfo.linkHref` and the links
  of image map areas are described like the anchors themselves
  (`HtmlRenderContext.linkInfo`): resolved against the document base, with
  their fragment target.
- **Changed:** `HtmlDocumentFacts.removedElements` (and the
  `unsupportedFeatures` built from it) also counts an inline `<svg>` the
  sanitizer removes, a `<source>` outside `<picture>`, `<video>` and
  `<audio>`, and a `<video>`, `<audio>` or `<canvas>` replaced by its
  fallback content.

#### Breaking changes

- `HtmlTrackerSignal.tinyImage` follows the image policy's rule: a spacer
  or a rule larger along its other side (`2x40`, `600x1`) is no longer a
  tracking pixel for the analysis. The analysis still ignores such images
  as content.
- Of the media tags, only `track` stays in
  `HtmlSanitizer.defaultForbiddenTags`: `<source>` is kept inside
  `<picture>`, `<video>` and `<audio>`, and `<audio>` and `<canvas>` render
  their fallback content (see the image and link notes).

### Wave 4 integration, stage 2 (controller, quoted text and plain text, preparation and slivers)

- **New:** `HtmlEmailController.quotedText` is an `HtmlQuotedTextController`
  the controller creates and disposes unless one is passed
  (`HtmlEmailController(quotedText: ...)`). A view driven by the controller
  folds through it when `HtmlEmailView.quotedTextController` is null, so
  one controller drives finds and folds. Like a host quoted-text
  controller it keeps its state for the document shown and drops it for
  another one. Finds and fragment navigation see only the sections shown:
  `expand` a section and wait a frame (its first expansion builds the
  message again) before finding text in it.
- **New:** every `HtmlEmailView` constructor (`html`, `.document`,
  `.plainText`, `.prepared`, `.future`) takes `controller` and
  `quotedTextController`. One new-message check covers every source (new
  HTML; a new `text/plain` text, format, `delSp` or style; another
  document, prepared message or future, compared by identity): it resets
  the controller's message state (the find, the image consent, the
  fragment targets), the view's own zoom and fold state, the colour
  decision and the render report.
- **New:** links into the message scroll a `SliverHtmlEmail` too: the
  chunk that builds the target is brought to the top of the viewport (the
  top of the message for `#` and `#top`). As in the view, such links get a
  tap target without host link callbacks, do not reach `links.onTap` or
  `onLinkTap`, and `followFragmentLinks: false` leaves them to the host.
- **New:** `SliverHtmlEmail` supports `HtmlOverflowStrategy.scrollableBlocks`
  (built as one chunk, like the view).
- **Changed:** the "•••" toggles of folded sections, and the widgets a
  `toggleBuilder` returns, are not searched by `HtmlEmailController.find`.
- **Changed:** for an `HtmlEmailView.plainText` view,
  `HtmlEmailController.plainText` is the text as passed (it was the text
  extracted from the generated document).
- **Changed:** the images of chunks a sliver keeps alive off screen
  (`HtmlSliverKeepAlive.visited`) count as far away: with deferred decoding
  they give their bitmaps back and decode again when their chunk is shown
  (they used to keep their decode state).
- **Changed:** a `text/plain` view never prepares in the background
  (`HtmlRenderConfig.preparation` applies to HTML only).
- **Changed:** the clip the view puts around the message under `clip` and
  `fitToWidth` (it lets the ink of padded inline boxes reach past the top
  and bottom edges) is now a `RenderClipRect`, so render-tree probes that
  look for clips by type find it. Paint, layout and hit testing are
  unchanged.
- `SliverHtmlEmail` limits: it takes no `HtmlEmailController` (find,
  highlights, select all, remote-image consent, retry and capture need
  `HtmlEmailView`), folds nothing for `HtmlRenderConfig.quotedText` (every
  section is shown), and does not call `onContentSizeChanged` or
  `onRenderReport`. A `text/plain` body renders in a sliver through
  `SliverHtmlEmail.prepared(prepared:
  PreparedHtmlEmail.fromParsed(parsePlainTextEmail(text)))`, and in a view
  through `HtmlEmailView.prepared` the same way, with folding.
- The `HtmlContentLimit` values of wave 4 (`boxNesting`, `layoutNesting`,
  `preparationTime`) share one breaking note, in `w4-async-sliver.md`.

