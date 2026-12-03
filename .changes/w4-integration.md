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
