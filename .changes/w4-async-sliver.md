### Preparing messages ahead and long messages as slivers

- **New:** `prepareHtmlEmail(html, config:, hints:, timeout:, cancelToken:)`
  parses, sanitizes and limits a message exactly as `HtmlEmailView` does,
  on a background isolate, and returns a `PreparedHtmlEmail`.
  `prepareHtmlEmailSync` does the same on the calling isolate. Only plain
  data crosses the isolate boundary (the HTML, the sanitizer, the limits,
  the resolved media environment, the selector budget and the colour
  mode): callbacks, builders, handlers and the image resolver never leave
  the calling isolate. The result comes back without copying. The length
  check runs before any isolate starts and fails with
  `HtmlContentLimitException` as the view does.
- **New:** `PreparedHtmlEmail` (`email`, `hints`, `stats`, `analysis`,
  `hasPrewarmedCascade`, `PreparedHtmlEmail.fromParsed`) has identity
  semantics and `ParsedEmail`'s immutability contract: cache it and show it
  in several views at once. Its DOM, stylesheet, colour scheme and limits
  equal a synchronous `HtmlEmailParser.fromConfig(config).parse(html)`.
- **New:** `HtmlPreparationHints` (`width`, `brightness`, `media`,
  `platform`; `HtmlPreparationHints.of(context, config:)` reads them as the
  view would) let the worker also compute the message's complete author
  cascade for every colour variant the view may build (light; for a dark
  appearance the dark scheme, the adapted variant and, in auto mode,
  light). A view whose `@media` interval and appearance match adopts it and
  matches no selector in its first frame; any other build matches
  selectors as before, so the output is identical either way. A cascade
  pass that exhausts `maxCssMatchVisits` is discarded, never shipped
  partially. A `customStylesBuilder` closure disables the prewarm; a
  `userStyleSheet` string is included.
- **New:** `prepareHtmlEmail(analyze: true, analysisOptions:)` also runs
  the message analysis in the worker (`PreparedHtmlEmail.analysis`, equal
  to `analyzeParsedEmail`).
- **New:** jobs run on at most `max(1, min(3, processors - 1))` isolates
  at once, in FIFO order. `timeout` (10 s by default, null for none)
  counts from the moment a worker starts the job; on expiry the isolate is
  killed and the future fails with `HtmlContentLimitException`
  (`HtmlContentLimit.preparationTime`, in milliseconds).
  `HtmlPreparationCancelToken.cancel()` drops queued jobs and kills running
  ones (`HtmlPreparationCancelledException`); one token may cover several
  jobs. Other failures arrive as `HtmlPreparationException` with the
  original error and the message's plain text for a fallback. On the web,
  for a sanitizer that cannot be sent (a subclass holding a port, say) and
  for a result that cannot be sent back, the job runs on the calling
  isolate in phases that yield to the event loop and check the deadline
  and the token between them (one HTML5 parse cannot be interrupted).
  `HtmlPreparationStats` reports the queue, parse and cascade times, the
  element and rule counts, the prewarmed cascades and where the job ran.
  Jobs show up in the DevTools timeline as `HtmlEmail prepare` with `parse`
  and `cascade` spans; slivers add `HtmlEmail plan` and `HtmlEmail chunk`.
- **New:** `HtmlEmailView.prepared(prepared:)` renders a prepared message
  like `HtmlEmailView.document` (compared by identity, no second
  sanitization), adopting its cascade. `HtmlEmailView.future(future:,
  placeholderBuilder:)` behaves like a `FutureBuilder`: it shows the
  placeholder (nothing by default) while pending, renders a
  `SynchronousFuture` in the first frame, shows the placeholder again for a
  new future (compared by identity: create it outside `build`) and ignores
  superseded or late results. A content limit shows the limit notice, an
  `HtmlPreparationException` goes to `onError` and the error builder with
  its plain text, and a cancellation keeps the placeholder.
- **New:** `HtmlRenderConfig.preparation` (`HtmlPreparationConfig`:
  `timeout`, `minCharacters` = 32 KiB, `placeholderBuilder`) prepares the
  messages of `HtmlEmailView(html:)` and `SliverHtmlEmail(html:)` of at
  least `minCharacters` characters in the background, with the view's own
  hints and a cancel token the view owns: a new message or a parse setting
  change restarts the job, disposing the view cancels it. Shorter and
  over-limit messages are handled synchronously as before. Null (the
  default) changes nothing.
- **New:** `SliverHtmlEmail` (`html`, `.prepared`, `.future`) renders a
  message as a sliver of a `CustomScrollView` (or a `NestedScrollView`
  body) scrolling down. The body is split into chunks (runs of its blocks,
  inside the boxes around them) that are built as they come near the
  viewport, so a very long message opens as fast as its first screen and
  scrolling builds only what it shows; every line, image and box sits where
  `HtmlEmailView` puts it, at any width, light or dark, with the same
  extent and the same copied text. Messages with floats, positioned boxes,
  negative margins, `fitToWidth` or `horizontalScroll`, fallback gutters
  that need the laid-out text to decide, or an exhausted selector budget
  are one chunk built exactly like the view. Built chunk widgets are remembered (LRU) and their link recognizers
  disposed when they are dropped; `keepAlive: HtmlSliverKeepAlive.visited`
  keeps shown chunks laid out. A chunk holding part of the selection or the
  focus stays alive. `HtmlRenderConfig.zoom` and `onRenderReport` are not
  used by the sliver; chunks that are not built are not in the semantics
  tree yet.
- **New:** in a thread (one `SliverHtmlEmail` per message), a message far
  beyond the cache region is neither parsed nor planned: it reports
  `estimatedExtent` (or an estimate from its text and the width), starts
  preparing one viewport before the cache region and builds when it enters
  it. When its real extent replaces the estimate above the viewport, the
  scroll offset is corrected so the visible text does not move.
- **New:** `HtmlEmailScrollView` (`html`, `.prepared`, `.future`, with
  `scrollController`, `header` and `footer`) is a self-scrolling drop-in for
  one message, like a WebView: a `SliverHtmlEmail` in a `CustomScrollView`
  inside the selection area `HtmlEmailView` builds.
- **New:** `HtmlRenderConfig.memoryBudget` (`HtmlMemoryBudget`:
  `maxCachedChunks` = 128, `maxAliveChunks` = 32,
  `releaseOnMemoryPressure`, `onUsage`) bounds what a sliver keeps built;
  `onUsage` reports an `HtmlMemoryUsage` (chunks, built, cached and alive
  chunks) after a frame in which it changed. Memory pressure drops the
  chunks off screen and the sliver's style caches (it plans again from the
  message's cascade). Image memory keeps its own budget,
  `HtmlRenderConfig.imageLoading`, which a sliver's images follow as a
  view's do.
- Defaults differ: a `SliverHtmlEmail` uses `HtmlMemoryBudget()` when
  `memoryBudget` is null; `HtmlEmailView` builds a message in one piece and
  uses no memory budget. Both decode images as `imageLoading` says (decoding
  near the viewport by default).
- Privacy: remote image requests never depend on scrolling inside a
  message. The view requests a message's remote images when it builds it;
  a sliver requests every remote image of the whole message (`<img>`,
  `<video poster>`, CSS backgrounds of rendered boxes, `list-style-image`
  markers) when it plans it,
  through the package's image pipeline, once per URL, and its chunks decode
  from those bytes. Messages of a thread that are never reached make no
  request at all. The providers of a custom `HtmlImageResolver` cannot be
  fetched ahead: they are requested as their chunks are built (prefetch them
  in the host or through a proxy to keep scrolling private).

#### Breaking changes

- `HtmlContentLimit` has three new values: `boxNesting` and `layoutNesting`
  (reported in `HtmlRenderReport.limitsApplied` when boxes were rendered
  flat or layout containers as block flow, never thrown) and
  `preparationTime` (thrown by a background preparation that runs out of
  time, with `observed` and `allowed` in milliseconds; its message is
  "Preparation time limit exceeded"). Exhaustive `switch`es over
  `HtmlContentLimit` need three more cases.

#### Fixed after integration

- A preparation without `analyze` sends none of the analysis inputs
  (`linkDetector`, `autoLinkify`, `baseUri` and the rest) to the worker: a
  host link detector holding unsendable state no longer moves every
  preparation to the calling isolate.
- A plan walks the message for the images to fetch ahead (resolving every
  element's style, most of a plan's time) only when it may fetch one: not
  for a message that references no image (no `<img>`, no `background`
  attribute, no `url()` or `image-set()` in its CSS, the user style sheet
  or a style hook), nor when the package's resolver blocks every remote
  image, the default. A 4,000-paragraph prepared message opens in about a
  sixth of the time.
- The estimate of the chunks not laid out yet keeps the sums of the
  laid-out extents instead of adding them up for each such chunk: a frame
  midway through the first pass over a long message no longer costs time
  in proportion to the chunks laid out times the chunks left (18 ms a
  frame at 3,000 paragraphs in debug, now about 1 ms).
- The hints a view or sliver starts its own background preparation with
  are read without depending on the `MediaQuery` aspects they hold: a
  viewport height or pixel ratio change that the stylesheet ignores no
  longer plans a prepared sliver again and rebuilds all its chunks.
  `HtmlPreparationHints.of` itself still depends on them (documented).
- Turning `HtmlRenderConfig.preparation` on or off for the message shown,
  or a `minCharacters` change that moves it across the threshold, parses
  nothing again, in `HtmlEmailView` and `SliverHtmlEmail`: a message parsed
  in the frame stays shown (no placeholder, no background job), and a
  message prepared in the background stays when preparation is turned off.
  A new message or a parse setting change prepares or parses as before.
- `fallbackHorizontalPadding` no longer makes a sliver one chunk: when the
  stylesheet decides the gutters alone (both sides of the content known,
  as for text messages), they are sliver padding around the chunks,
  painted in the canvas colour, exactly where `HtmlEmailView` puts them,
  and the message stays lazy. Only gutters that need the laid-out text (a
  fixed-width or spanning table) keep the message one chunk. The sliver's
  gutter estimate is also made again for a new message, config or media
  environment (it kept the first message's).
- A frame's plain background colour (the body's, a wrapper's) is painted
  once by the sliver's chunk list, behind the content of every chunk, as
  the view paints it: ink that overflows a chunk (a glyph below a tight
  line box) stays visible instead of being covered by the next chunk's
  background. A view and a sliver of such messages are pixel-identical.
  Frames with background images, gradients, shadows, rounded corners,
  opacity or percentage padding still paint their background per chunk.
- Scrolling up through a thread after a jump keeps the visible text in
  place also when its messages differ in length: a message wholly above
  the viewport corrects the scroll offset for every change of its extent
  (its chunk list starting at another chunk, its estimates refined as
  chunk extents become known), not only when it is first built; and a
  message's first chunk, placed by estimates, moves to the start together
  with the chunks after it, with the scroll offset corrected by the same
  distance (the list moved it alone, or corrected by the scroll offset).
  A jump past a message's estimated end still lands inside it. When the
  chunks inserted before the first one laid out leave room at the
  message's start, the list lays them out from the start again; the scroll
  offset is now corrected by the distance the chunk that was first moved,
  so the text no longer jumps by the estimates' error (2 to 37 px, at
  most scroll steps other than the one the first test used).
