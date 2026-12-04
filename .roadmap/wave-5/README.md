# Wave 5 specification

Wave 5 of the WebView-parity programme of this package. It covers accessibility, zoom and desktop input, CI hardening and the lab tooling, the test infrastructure, the example app and a MIME companion package, and every item that wave 4 left open.

Read-only agents drafted these specs from the audit findings and the code at 15040ab, and a coverage review checked them against all 435 audit findings. Each lane is implemented in its own git worktree; the lanes of a stage run in parallel, and an integrator merges them in the order below. Independent verifiers, the real-mail lab and up to two fix rounds follow.

## Stages and lanes

| Stage | Merge order | Lane | Spec |
|---|---|---|---|
| 1 | 1 | w4-leftovers | [w4-leftovers.md](w4-leftovers.md) |
| 1 | 2 | a11y | [a11y.md](a11y.md) |
| 1 | 3 | zoom-desktop | [zoom-desktop.md](zoom-desktop.md) |
| 1 | 4 | ci-lab | [ci-lab.md](ci-lab.md) |
| 2 | 1 | sliver-controller | [sliver-controller.md](sliver-controller.md) |
| 2 | 2 | example-mime | [example-mime.md](example-mime.md) |
| 2 | 3 | tests | [tests.md](tests.md) |

## Binding cross-lane contracts

Wave 5 covers accessibility, zoom and desktop input, CI hardening and the lab tooling, the test infrastructure, the example app and a MIME companion package, and every wave-4 leftover.
Real-mail lab: the default native capture passes HtmlRenderConfig.defaultLineHeight 1.35, matching the Chrome reference. The LAST lab baseline (wave-4 final, 93.2% near-parity, 423/454) is the reference for regressions. Only the ci-lab lane may change the lab (see K11). Every other lane: do not change lab source or lab settings.
Read-only agents drafted the lane specs against 15040ab, and a coverage review cross-checked them against all 435 audit findings. The following cross-lane contracts are BINDING. They override anything in a lane spec or its notes that disagrees.
STAGE 1 (merge order: w4-leftovers, a11y, zoom-desktop, ci-lab):
K1 Images and backgrounds: w4-leftovers owns lib/src/images/** and lib/src/rendering/paint/css_box_decoration.dart. Reduced motion: w4-leftovers adds `bool animationsPaused` (default false) to HtmlImageViewScope (image_view_scope.dart) and makes _CssBoxPainter stop listening for new frames while it is true (it keeps showing the current frame). a11y sets that flag from MediaQuery.disableAnimations (and its config) and handles <img> animation itself; a11y adds the same field declaration in its worktree if it needs it, and the integrator keeps one. a11y does not edit _CssBoxPainter.
K2 Shared renderer files in stage 1, separate regions, additive where possible: paragraph_builder.dart, float_text_wrap.dart, inline_flow.dart, tree_walk.dart, build_session.dart, image_handler.dart.
- w4-leftovers' silent zero-width break runs must stay out of semantics, find and plain text. The integrator makes a11y's semantics assembly skip them, with a test.
- InlineFlow.buildText: w4-leftovers adds the named parameter `dom.Text? node`. If a11y needs the text node at auto-link creation, it adds the parameter with exactly that name and type. The integrator keeps one.
- tree_walk.dart and build_session.dart: w4-leftovers adds the containing-block definite height (push/pop around child builds plus one field); a11y adds its annotator call, accessibility module, document order and id index.
- image_handler.dart: a11y edits the semantics parts; w4-leftovers edits only the sizing lines (percentage max-width).
K3 Text scaling (a11y item 16a): a11y may make minimal per-run scaling edits in files no stage-1 lane owns (tab_stops.dart, inline_text_indent.dart, inline_box_fragments.dart, inline_vertical_align.dart, shifted_text.dart, paragraph_min_width.dart) and minimal hunks in w4-leftovers' break_handler.dart, final_line_break_trim.dart and paragraph_builder.dart, all listed in touched_outside. The integrator reconciles them with w4-leftovers' changes and keeps both lanes' tests green.
K4 html_email_view.dart failure path: w4-leftovers' two sanctioned non-additive edits (_PlainTextLimitFailure.plainText uses htmlSafePrefix; _plainTextOfSource delegates to plainTextOfHtmlSource) and a11y's wraps (HtmlDocumentAccessibility around the failure widgets, the localized content-limit notice) all land. The integrator reconciles them. Everything else in html_email_view.dart is additive.
K5 fit_to_width.dart is owned by zoom-desktop. a11y adds only its additive textScaleFactor parameter. sliver_html_email.dart is shared-additive in stage 1: zoom-desktop adds HtmlEmailScrollView.keyboardScrolling and the HtmlKeyboardScrolling / HtmlTextCursorRegion wraps; w4-leftovers adds at most one call-site argument (the font rebuild callback).
K6 Semantics: the message has exactly ONE semantics container, a11y's HtmlDocumentSemantics (label, textDirection). The zoom semantics (increase/decrease actions and the zoom value) belong on that same node. zoom-desktop implements them on its own wrapper in its worktree; the integrator moves them onto a11y's container (for example through an internal scope that the container reads) and adds a semantics test asserting a single container with both the document label/direction and the zoom actions.
K7 Keyboard precedence: Tab/Shift+Tab move link focus (a11y); Enter and Space activate the focused link; Ctrl/Cmd +, -, 0 zoom (zoom-desktop). Arrow keys pan a zoomed view first, only while the zoom viewport has focus and can still pan in that direction; otherwise they fall through to WidgetsApp's DirectionalFocusIntent, which a11y's traversal policy uses. Both lanes document this order and test their half; the integrator adds one test for the fall-through.
K8 Test knobs (ci-lab, tests, w4-leftovers): every knob is a --dart-define read with String.fromEnvironment / bool.fromEnvironment / int.fromEnvironment, so it works on the VM and on the web:
- FNH_PERF_BUDGET_SCALE (double, default 1.0; CI sets 2.0 on shared runners);
- FNH_LEAK_TRACKING (bool, default false; the CI leak job sets true, and then leak tracking is on for every test through test/flutter_test_config.dart);
- FNH_FUZZ_SEEDS (int, default 50; the nightly fuzz job sets 2000);
- FNH_PERF_REPORT (path, default empty = no report; CI sets build/perf/report.json and uploads build/perf/**).
Tags, declared in dart_test.yaml: perf (timeout 4x), fuzz, leak, golden, web. ci-lab creates dart_test.yaml in stage 1; the tests lane adds entries in stage 2. The CI matrix legs run with --exclude-tags perf,fuzz,golden; dedicated jobs run perf (ubuntu), golden (ubuntu, goldens are platform-specific), the nightly fuzz job and the leak job. A plain local `flutter test` still runs everything, and must pass with the defaults.
Every wall-clock budget test in any lane is tagged perf and scales its budget with FNH_PERF_BUDGET_SCALE. w4-leftovers creates test/support/perf_budget.dart with `Duration perfBudget(Duration base)` and `const String perfTag = 'perf'`. The tests lane folds it into its HtmlTestEnvironment and keeps those two names working.
K9 ci-lab owns these root files: analysis_options.yaml (root), .pubignore, .gitattributes, dart_test.yaml, .github/**, tool/**. In stage 1 it excludes packages/** from the root analyzer and adds packages/ to .pubignore, so the stage-2 MIME package is analysed and tested by its own CI step (which runs only when packages/html_email_renderer_mime exists). ci-lab creates example/web/** with `<meta name="referrer" content="no-referrer">` (sec-i13) and the web entry in example/.metadata; it does not touch example/lib. CI timeouts measured at the stage-1 head are re-measured by the stage-2 integrator after the tests lane lands.
K10 Public harness: tool/email_corpus/** is ci-lab's. It imports only the public library; nothing in lib/ is changed for it in wave 5.
K11 The private lab (.local-email-lab) is not in git and holds the owner's real mail. Only ci-lab edits it, IN PLACE in the main checkout. Before the first edit, ci-lab copies src/, package.json, README.md and every config file it will change into .local-email-lab/backup-before-w5/. New behaviour is opt-in (profiles such as line-height-normal, mobile 375, images-blocked, dark; new metrics such as box paint and categories): the default run keeps its widths, line height, scoring and output format, and ci-lab proves it by running the default run and comparing it with the wave-4 final baseline (aggregates must match within noise). PRIVACY: never print, log, commit or quote mail content: no subjects, addresses, bodies, URLs or images; hash prefixes and aggregates only.
STAGE 2 (merge order: sliver-controller, example-mime, tests). These specs were drafted against the pre-stage-1 code: rebase on the merged stage-1 API.
K12 sliver-controller owns sliver_html_email.dart in stage 2 and keeps every stage-1 addition there (keyboardScrolling, HtmlKeyboardScrolling and HtmlTextCursorRegion wraps, the font rebuild callback) when it turns HtmlEmailScrollView into a StatefulWidget. It reuses a11y's building blocks for semantics and link traversal across chunks.
K13 The tests lane merges LAST. Its render-class registry, its updateRenderObject source check and its privacy entry-point matrix are written against its own base; the integrator extends them for sliver-controller's new render objects, widgets and entry points (zoom render sliver, chunk focus policy, offscreen capture, sliver consent and capture, SliverHtmlEmail.plainText), or exempts each one with a reason.
K14 example-mime keeps example/web/** and the referrer meta from ci-lab. The MIME package is packages/html_email_renderer_mime (that name now; the main package is renamed in wave 6). It depends on the root package by path, keeps its MIME parsing layer free of dart:ui, has its own analysis_options.yaml, and is excluded from the root analyzer and from the root package (K9).
K15 Not in wave 5: running preparation and analysis in pure Dart without Flutter (api-g13/perf-g1). Wave 6 records it in the API policy as a non-goal for 0.2.0.

## Coverage review

Read-only completeness pass over all 435 findings, wave4-remaining 'remaining' (5 missing and 2 regressions) and 'deferredFromWave4' (35), checked against the code at 15040ab. I did not push anything: this workflow step is strictly read-only, so the relayed request to push the work to the repo still has to be done by the main session.

How the 435 findings fall out:
- 139 ids are referenced by the seven wave-5 drafts, about 60 of them listed by the drafts as already done.
- 266 were handled in waves 1-4 (the ids are in the wave 2-4 specs, or wave 1 dropped them from remaining.txt). I spot-checked about 40, for example @supports/@layer, the media features, the link detector, the Bloom filter, captureImages and loadRemoteImages, fontFamilyFallback, the foster-parented table text, maxDomDepth, the error builders, the dark-mode suite and the internal HtmlTreeBuilder constructor.
- Of the 30 ids referenced by no wave spec, most are done: css-g14, widget-g3, every dark-mode-quality item (w3-dark-mode.md), memory-cache-lifecycle-i7 and g4, and contradictions-reconcile i5 and g2-g6.
- api-i22 and api-i9 belong to wave 6 (CHANGELOG/README, API policy).

Every wave4-remaining item maps to a lane: the surrogate cut and CJK pieces, the var() image-set leak, TLS and single-label hosts, both regressions (R1 child-list scans, R2 final-break trim) and the fixed-height/percent-height item go to w4-leftovers; the sliver controller and folding go to sliver-controller. All deferredFromWave4 items are covered or legitimately wave 6, except #14 (pure-Dart use outside Flutter), which has no home.

What is uncovered and still open:
- The public harness (tool/email_corpus) metric bugs: tests-i2, i3, i4, i7 (partly fixed), i16, and tests-g23 (non-text paint parity). tests-i3 is worse than at audit time: package backgrounds are CssBoxDecoration layers, so the dumper sees none of them.
- The tests-g24 package-defaults remainder, the real-mail-lab-g2 dark-scheme profile, and tests-g25 / tests-g10 corpus remainders. All of these belong to ci-lab.
- Sliver frame-border anti-aliasing at chunk boundaries (fix-round 'also found'), for sliver-controller.
- Small renderer leftovers, all low, mostly documented limitations proposed for w4-leftovers: inline position:relative offsets, percentage max-width on images, the user-stylesheet @media rebuild, @container, and the legend placement.
- The example web index.html lacks the no-referrer meta that the package docs tell web hosts to set.

Ownership problems: stage 1 has real overlaps between w4-leftovers and a11y. The worst is css_box_decoration.dart, where both rewrite _CssBoxPainter's stream handling. The others are image_view_scope.dart, paragraph_builder.dart, float_text_wrap.dart, inline_flow.dart, tree_walk.dart and build_session.dart. w4-leftovers and zoom-desktop overlap on sliver_html_email.dart. a11y's text-scale audit reaches files it does not own. There are also cross-lane contract mismatches:
- ci-lab and tests disagree on how the perf and leak settings reach the tests (--dart-define versus environment variables), on their values, and on where perf JSON goes; the fuzz nightly has no CI job.
- w4-leftovers' timing tests are untagged.
- No lane owns the root analysis_options.yaml and .pubignore entries that example-mime's packages/ needs.
- zoom-desktop and a11y must agree on how the message's semantics container nests and which of them gets the arrow keys first.

Side note, no finding id: HtmlStyle.fontStretch is computed but never rendered, and HtmlFontRequest has no stretch descriptor. Worth a line in the w4-leftovers font-loader limitations.

### Items the review found uncovered, and where they went

- **tests-i3** (CSS backgrounds are invisible to the public harness dumper): assigned as a coverage addition (A-item) to the lane named in the review's proposal.
- **tests-i2** (Asymmetric horizontal-overflow metric in the public harness): assigned as a coverage addition (A-item) to the lane named in the review's proposal.
- **tests-i4** (Line segmentation breaks for RTL and CJK in compare.mjs): assigned as a coverage addition (A-item) to the lane named in the review's proposal.
- **tests-i7** (Font-alias shard conflicts make harness results depend on corpus composition): assigned as a coverage addition (A-item) to the lane named in the review's proposal.
- **tests-i16** ('Supported CSS' inventory counts any quoted token): assigned as a coverage addition (A-item) to the lane named in the review's proposal.
- **tests-g23** (Non-text paint parity (backgrounds, borders, buttons, dividers) is never compared against a browser): assigned as a coverage addition (A-item) to the lane named in the review's proposal.
- **tests-g24 (remainder)** (Public harness still renders with non-default settings): assigned as a coverage addition (A-item) to the lane named in the review's proposal.
- **real-mail-lab-g2 (remainder)** (Dark-scheme parity never measured in the lab): assigned as a coverage addition (A-item) to the lane named in the review's proposal.
- **tests-g25 (remainder)** (Public harness corpus representativeness and per-category scores): assigned as a coverage addition (A-item) to the lane named in the review's proposal.
- **deferredFromWave4#22 / tests-g10 (corpus half)** (No replies or forwards are added to the parity corpus): assigned as a coverage addition (A-item) to the lane named in the review's proposal.
- **deferredFromWave4#14 (api-g13/perf-g1 pure-Dart part)** (Preparation and analysis cannot run in pure Dart (server or CLI)): wave 6 records it as a non-goal for 0.2.0 (K15).
- **wave4 fix-round 'also found' (no id)** (Bordered frames in a sliver anti-alias their side borders differently at chunk boundaries): assigned as a coverage addition (A-item) to the lane named in the review's proposal.
- **table-g11 (remainder)** (position:relative offsets of inline text are not drawn): assigned as a coverage addition (A-item) to the lane named in the review's proposal.
- **no id (w4-links-handlers known limitation)** (Percentage max-width on images is not resolved): assigned as a coverage addition (A-item) to the lane named in the review's proposal.
- **no id (w4-links-handlers known limitation)** (A user style sheet with any @media rule rebuilds the message at every width change): assigned as a coverage addition (A-item) to the lane named in the review's proposal.
- **css-g7 (remainder)** (@container queries never match): assigned as a coverage addition (A-item) to the lane named in the review's proposal.
- **sec-i13 (remainder)** (Example web host does not set the no-referrer policy the package tells hosts to set): assigned as a coverage addition (A-item) to the lane named in the review's proposal.
- **sec-g3 (remainder)** (<legend> is not drawn over the fieldset's top border): assigned as a coverage addition (A-item) to the lane named in the review's proposal.

### Ownership conflicts the review found

All of them are settled by the contracts K1 to K14 above.

- STAGE 1, real conflict: lib/src/rendering/paint/css_box_decoration.dart. w4-leftovers item 7 rewrites _CssBoxPainter's slot contract (decodedBytes, defersDecode, setReleased, re-resolve from pinned bytes). a11y item 17 also changes _CssBoxPainter's stream listening to pause animated backgrounds under reduced motion. Both change the same listen and release logic. Give the file to w4-leftovers, and have a11y supply only the animation decision (through HtmlImageViewScope) for w4-leftovers to honour, or sequence the lanes.
- STAGE 1: lib/src/images/image_view_scope.dart. w4-leftovers owns lib/src/images/** and names image_view_scope.dart explicitly. a11y lists it as an EXCLUSIVE existing file ('additive animation decision'). Make it additive-shared, or give a11y's field to w4-leftovers.
- STAGE 1: lib/src/rendering/builder/paragraph_builder.dart. w4-leftovers item 2 adds a pass that inserts silent zero-width runs before styled forced breaks (and keeps them out of find, semantics and plainText). a11y item 4 puts RenderHtmlParagraphSemantics directly around Text.rich and rebuilds the paragraph's semantics infos. Both are claimed as owned regions. The zero-width run must also be skipped by a11y's new semantics assembly.
- STAGE 1: lib/src/rendering/layout/float_text_wrap.dart. w4-leftovers (trim and break-strut call sites) and a11y (semantics wrapper around its Text.rich segments) both edit it.
- STAGE 1: lib/src/rendering/builder/inline_flow.dart. w4-leftovers item 1 changes buildText's signature (a dom.Text node parameter) and _continuesWord. a11y item 6 passes the text node and match offset when an auto-detected link target is created, in the same text-building path.
- STAGE 1: lib/src/rendering/builder/tree_walk.dart is not on the official shared list. w4-leftovers marks it ADDITIVE-shared (push and pop of the containing-block definite height around child builds). a11y lists it as EXCLUSIVE (an annotator call in buildNode). Declare it shared-additive for both, or give it to one lane.
- STAGE 1: lib/src/rendering/builder/build_session.dart. w4-leftovers adds a containing-block-height field. a11y lists the file as exclusive (additive accessibility module, document order, id index). Both edits are additive, but the file is not on the shared list.
- STAGE 1: lib/src/widget/sliver_html_email.dart is not on the shared list. zoom-desktop edits class HtmlEmailScrollView (keyboardScrolling parameter on three constructors, plus the keyboard-scrolling and cursor wraps). w4-leftovers may add a call-site argument (a font rebuild callback for HtmlDocumentEngine).
- STAGE 1 ownership gap: a11y item 16(a), the text-scale audit, requires per-run scaling in code a11y does not own. break_handler.dart (blank <br> lines), final_line_break_trim.dart and paragraph_builder.dart belong to w4-leftovers. tab_stops.dart, inline_text_indent.dart, inline_box_fragments.dart, inline_vertical_align.dart/shifted_text.dart and paragraph_min_width.dart belong to no lane. Say whether a11y may edit the unowned files and only report defects in w4-leftovers' files, or move those fixes to w4-leftovers.
- STAGE 1, shared file: lib/src/widget/html_email_view.dart. w4-leftovers' two sanctioned non-additive edits (_PlainTextLimitFailure.plainText, _plainTextOfSource) and a11y's edits (HtmlDocumentAccessibility around the failure widgets, the localized content-limit notice) touch the same failure path. The integrator must reconcile them explicitly.
- STAGE 1, attribution only (no overlap): lib/src/widget/fit_to_width.dart. a11y adds the textScaleFactor parameter. w4-leftovers' NOT-TOUCHED list says zoom-desktop owns it, but zoom-desktop declares it unchanged. Correct the w4-leftovers note.
- CONTRACT ci-lab vs tests: ci-lab passes FNH_PERF_BUDGET_SCALE=2.0 and FNH_LEAK_TRACKING=true as --dart-define, and its contract says perf tests read String.fromEnvironment. The tests lane reads process environment variables through HtmlTestEnvironment, and its leak mode value is 'all'. ci-lab uploads build/perf/**, but the tests lane writes JSON only to the FNH_PERF_REPORT path. Pick one transport, value and output path.
- CONTRACT ci-lab vs tests: the tests lane adds a `fuzz` tag and 'nightly runs raise FNH_FUZZ_SEEDS', but ci-lab's scheduled.yml has no fuzz job (only platform-builds and parity-calibration, weekly). The tests lane also wants `timeout: 4x` on ci-lab's perf entry, which goes beyond adding tag entries. CI job timeouts measured at the stage-1 head need re-measuring after stage 2, which adds about 5 minutes, goldens and fuzz.
- CONTRACT ci-lab vs w4-leftovers: w4-leftovers' wall-clock budgets (child_list_scan_performance_test: 2.5 s and 150 ms; text_well_formedness_test: 1.5 s and 200 ms) are untagged. They would run on the macOS, Windows and min-SDK legs and under --coverage on ubuntu. Tag them `perf` and scale them by FNH_PERF_BUDGET_SCALE, or make them count-based.
- OWNERSHIP GAP ci-lab and example-mime vs root files: example-mime adds packages/html_email_renderer_mime (strict lints, public_member_api_docs). Root `flutter analyze`, which ci-lab's analyze job runs, will analyse packages/** unless the root analysis_options.yaml excludes it, and the root .pubignore does not exclude packages/ for ci-lab's blocking publish dry-run. ci-lab never touches analysis_options.yaml or .pubignore, and example-mime treats them as read-only. Assign these root edits to the integrator or to ci-lab explicitly.
- CROSS-STAGE ci-lab to example-mime: ci-lab creates example/web/** and the web entry in example/.metadata in stage 1. example-mime owns example/** and rebuilds the app in stage 2, so it must keep both, plus the referrer meta proposed above.
- CONTRACT zoom-desktop vs a11y: zoom-desktop item 11 puts Semantics(container: true) around the zoom child and adds a zoom-control node. a11y item 3 makes HtmlDocumentSemantics the single message container with the document direction. Define the nesting (the a11y container should be the zoom child's container) so the message is not two nested containers. Arrow keys: zoom's ArrowLeft/ArrowRight pan (zoomed) is reached before WidgetsApp's DirectionalFocusIntent that a11y's traversal policy relies on. Document that precedence.
- STAGE 2 contract tests vs sliver-controller: the tests lane's render-class registry (item 12), the updateRenderObject source check (item 13) and the privacy matrix's kPrivacyEntryPoints (item 8) are written against the stage-2 base. sliver-controller's new render objects and widgets (zoom render sliver, chunk focus policy, offscreen capture), its sliver consent and capture paths, and SliverHtmlEmail.plainText must be added, or exempted with reasons, when the integrator merges.
- STAGE 2 contract sliver-controller vs zoom-desktop: sliver-controller item 12 turns HtmlEmailScrollView into a StatefulWidget. It must keep zoom-desktop's keyboardScrolling parameter and the HtmlKeyboardScrolling and HtmlTextCursorRegion wraps added in stage 1.
