# Wave 5, lane w4-leftovers (stage 1)

This lane spec is binding together with the contracts in [README.md](README.md). Where they disagree, the contracts win.

## Owned files

EXCLUSIVE in stage 1 (no other stage-1 lane edits these). Item 1: NEW lib/src/parsing/dom_walk.dart; lib/src/rendering/fragment_targets.dart; lib/src/preparation/prewarmed_cascade.dart; lib/src/rendering/builder/root_chunks.dart (only the prefetch walk at ~1202); lib/src/rendering/builder/inline_flow.dart (only _continuesWord and a node parameter on buildText); lib/src/analysis/html_message_sections.dart (only indexOf to indexOfChildNode swaps). Item 2: lib/src/rendering/layout/final_line_break_trim.dart; lib/src/rendering/builder/paragraph_builder.dart; lib/src/rendering/handlers/break_handler.dart; lib/src/rendering/builder/float_layout.dart and lib/src/rendering/layout/float_text_wrap.dart (only the trim and break-strut call sites). Item 3: NEW lib/src/parsing/utf16.dart; lib/src/analysis/html_plain_text.dart (plainTextOfHtmlSource); lib/src/analysis/html_email_analysis.dart (_capped and the remoteFontIgnored condition); lib/src/parsing/html_document_facts.dart (the _collapse cut); lib/src/parsing/html_email_parser.dart (input normalization only); lib/src/widget/plain_text_fallback.dart; lib/src/preparation/plain_text_fallback.dart; lib/src/preparation/preparation_worker.dart and lib/src/preparation/prepare_html_email.dart (fallback call sites only); lib/src/widget/html_document_engine.dart. Item 4: lib/src/parsing/html_sanitizer.dart. Item 5: lib/src/config/html_remote_image_policy.dart; lib/src/config/html_image_resolver.dart; lib/src/images/** (image_transport.dart, image_fetcher_io.dart, image_fetcher_web.dart, network_address.dart, image_visibility.dart, image_view_scope.dart). Item 6: NEW lib/src/fonts/** (html_font_loader.dart public, plus internal font_session.dart, font_registry.dart, font_sniff.dart); lib/src/css/html_style.dart (one @internal field and the _resolvedFontFamilies mapping only). Item 7: lib/src/rendering/paint/css_box_decoration.dart. Item 8: lib/src/rendering/builder/box_decoration.dart (only how a fixed height or min-height constrains the child); lib/src/rendering/layout/intrinsic_sizing.dart; lib/src/rendering/builder/build_session.dart (one containing-block-height field). Release note: NEW .changes/w5-w4-leftovers.md. NEW tests: test/child_list_scan_performance_test.dart, test/final_line_break_trim_test.dart, test/text_well_formedness_test.dart, test/font_loader_test.dart, test/background_image_memory_test.dart, test/fixed_height_children_test.dart, and the NEW helper test/support/synthetic_font.dart. EXISTING tests this lane may extend, or update where behaviour changes on purpose: test/plain_text_view_test.dart, test/render_error_boundary_test.dart, test/sanitizer_policy_test.dart, test/remote_image_transport_test.dart, test/remote_image_policy_test.dart, test/intrinsic_sizing_keywords_test.dart, test/image_deferred_decode_test.dart, test/memory_budget_test.dart. ADDITIVE-ONLY (shared; the integrator reconciles): lib/src/config/html_render_config.dart (fontLoader field, constructor, copyWith, == and hashCode by presence, docs; the doc of userStyleSheet's @font-face sentence); lib/flutter_native_html.dart (export 'src/fonts/html_font_loader.dart'; the new policy types travel with the existing html_remote_image_policy.dart export); lib/src/widget/html_email_view.dart (create and dispose the font session, pass the font map into the root style, rebuild once when fonts settle; plus two SANCTIONED one-line non-additive edits: _PlainTextLimitFailure.plainText uses htmlSafePrefix, and _plainTextOfSource delegates to plainTextOfHtmlSource); lib/src/rendering/builder/tree_walk.dart (push and pop of the containing-block definite height around child builds, nothing else); lib/src/widget/sliver_html_email.dart (at most one call-site argument that gives HtmlDocumentEngine a rebuild callback, only if the engine cannot schedule its own rebuild); test/config_equality_test.dart (new cases only). NOT TOUCHED: lib/src/widget/html_email_zoom.dart and lib/src/widget/fit_to_width.dart (zoom-desktop); semantics and focus code such as link_gestures.dart, anchor_handler.dart, html_link_info.dart, table_handler.dart, list_handler.dart, html_quote_toggle.dart and any new focus or semantics file (a11y); .github/**, tool/** and .local-email-lab/** (ci-lab); example/**, README.md, CHANGELOG.md, pubspec.yaml.

## Items

1. [P0] Child lists are walked in linear time everywhere in lib (wave-4 regression R1, from a873809; it also guards perf-g6; no finding id). Fact: package:html's Element.children is a FilteredElementList. Every .length, [i], .first, .last, .reversed, .isEmpty and .indexOf on it rebuilds nodes.whereType<Element>().toList(), so an index loop over k children costs O(k^2). Every HtmlEmailView build now pays this. For '<div>' + 'Some line of text here<br>' x N + '</div>', the first frame at HEAD takes 0.71 s (N=4000), 2.6 s (8000) and 8.1 s (16000); at b87e732 it took 0.14, 0.28 and 0.70 s. In an instrumented copy, HtmlFragmentRegistry.forRoot alone took 13.7 s.
- NEW @internal helpers in lib/src/parsing/dom_walk.dart: `Iterable<dom.Element> htmlChildElements(dom.Node node)`, a sync* generator over node.nodes that yields only elements; and `void htmlPushChildElementsReversed(dom.Node node, List<dom.Element> stack)`, an index loop from the end of node.nodes (NodeList is a plain list, so each index is O(1)) that adds only elements.
- Replace the indexed element.children loops at three sites. HtmlFragmentElements._scan (fragment_targets.dart:87-89). cascadeElementsOf (prewarmed_cascade.dart:51-53); this one fix also covers the preparation worker's _elementCount (preparation_worker.dart:233), CascadePrewarm.elements and SliverHtmlEmail's cascade pass (sliver_html_email.dart:1249), which only call it. The prefetch walk in root_chunks.dart:1202-1204; keep its closed-<details> rule. Results stay identical: pre-order, with `html` first in cascadeElementsOf.
- Audit the rest of lib for the same pattern. Forbid an index loop over .children of a DOM node, previousElementSibling or nextElementSibling (package:html runs nodes.indexOf on every call), and nodes.indexOf(child) inside a loop over siblings. Use indexOfChildNode (html_message_sections.dart:1656), which is already linear for long lists.
  - Known site: InlineFlow._continuesWord (inline_flow.dart:278, used for text-transform:capitalize). It finds its text node by scanning parent.nodes for equal text, then calls container.nodes.indexOf, which is O(k) per text node. Pass the dom.Text node down from buildText and walk back with indexOfChildNode.
  - Leave the per-call indexOf in html_message_sections.dart (394, 936-945) and html_email_parser.dart:389, unless a profile of the tests below shows them inside a per-child loop.
  - For-in loops, .any, .where and addAll(element.children) are linear and stay.
- No behaviour change: render trees, fragment maps, cascades, reports and preparation stats stay identical.
- Tests (NEW test/child_list_scan_performance_test.dart, synthetic): build '<div>' + 'Some line of text here<br>' x N + '<a id="end">e</a></div>' for N = 8000 and 16000. Measure each budget with a Stopwatch around pumpWidget and pump. Each budget is about 3x the fixed time on the audit machine; HEAD fails them by 3x or more.
  - (a) The HtmlEmailView first frame takes under 2.5 s at 16000, and t(16000) < 3 x t(8000).
  - (b) HtmlFragmentElements.of(root) and cascadeElementsOf(parsed) each take under 150 ms at 16000; the fragment map finds #end, and cascadeElementsOf returns html, body and every element in pre-order.
  - (c) The synchronous preparation path takes under 2 s, and HtmlPreparationStats.elements equals the element count.
  - (d) The SliverHtmlEmail first frame takes under 2.5 s with remote images allowed and an <img> after the div, so the prefetch walk runs.
  - (e) With style="text-transform:capitalize" on the div, the first frame takes under 2.5 s, and the first letter of every line is capitalised.
  - (f) With quotedText folding on and 'On Mon, A wrote:<br><blockquote>q</blockquote>' after the lines, the first frame takes under 2.5 s and the fold is found.
2. [P0] A block that ends in a forced break keeps its real line height (wave-4 regression R2, from d087056). Fact: RenderFinalLineBreakTrim (lib/src/rendering/layout/final_line_break_trim.dart, _measureFinalLineOf) measures the trim with a TextPainter that holds only '\n' in the end style. Measurements show that Flutter neither counts the break's style on the line the break ends, nor gives the trailing empty line the break's metrics. So a final break in a larger font than its line trims more than the real empty line: the block collapses and the next block overlaps it. The reverse mix also drifts.
- Exact cases. Setup: flutter_test font (a line is as tall as the font size), no doctype (the parser treats that as no-quirks), 14px default. The value is the top of a following <div>XX</div>, i.e. the first block's height.
  - A `<div style="white-space:pre-wrap">a<span style="font-size:30px"><br></span></div>`: Chrome 30; HEAD 0; efb93c1 14; b87e732 28.
  - B `<pre style="margin:0">a<span style="font-size:30px">\n</span></pre>`: Chrome 30; HEAD 0.
  - C `<div style="white-space:pre-wrap"><span style="font-size:30px">a</span><br></div>`: Chrome 30; HEAD 46; efb93c1 42; b87e732 60.
  - D `<pre style="margin:0"><span style="font-size:30px">a</span>\n</pre>`: Chrome 30.
  - E `<div>a<span style="font-size:30px"><br></span></div>` (normal white-space): Chrome 30.
  - F `<div>a<span style="font-size:30px"><br></span>b</div>`: Chrome 44 (30 + 14).
  - G pre-wrap `a<br><span style="font-size:30px"><br></span>b`: Chrome 58 (14 + 30 + 14).
  - H `<div>a<span style="font-size:8px"><br></span>b</div>`: Chrome 28 (the block's strut dominates).
  - Controls that are right today and must stay: pre-wrap 'a<br>' 14; the same at font-size:30px 30; 'a<br><br>' 28; d087056's float cases 14 and 14; its `font-size:20px;line-height:1.5` case 'a<br><span style="font-size:30px">b<br></span>' 75; the table-cell trim 14.
  - Chrome's rule: in no-quirks mode every inline box on a line contributes its strut (font metrics and line-height) to the line box, including a box that holds only a <br>. Blink also gives a <br>'s box its metrics in quirks mode; confirm this in Chrome with a quirks doctype before asserting a quirks case.
- (a) The trim is the paragraph's own final empty line, never a separately shaped '\n'.
  - After layout, the trimmed height is the bottom of the line that holds the final break: the baseline + descent of the second-to-last LineMetrics, or equivalently the paragraph height minus its final empty line. Use whichever of the two the tests show to agree with glyph positions.
  - Before layout (computeDryLayout, the intrinsic heights, and the bounded-height reach of _childConstraints), take the same value from a TextPainter with the paragraph's exact inputs: text, maxLines null, textDirection, textScaler, locale, strutStyle, textHeightBehavior and textWidthBasis. Lay it out at the incoming max width and cache it per (inputs identity, width), as _cached does now.
  - In debug builds, assert after child layout that the pre-layout trim equals the laid-out trim (within 0.01).
  - Keep the maxLines fallback to the laid-out trim, d087056's maxHeight + trim reach, and wrapping beside floats (float_layout.dart:457, float_text_wrap.dart).
- (b) The break's inline box counts on its line.
  - Where a forced break (a <br> or a preserved '\n') sits in an inline style whose font size, line-height or font family differ from the paragraph's base style, insert the existing silent zero-width run immediately before the break, in the break's style. The run is `CopyAsTextSpan(copyText: '', text: '​', silent: true)`, the same as _afterBox in paragraph_builder.dart.
  - Do it in a pass like _withTextAfterBoxes in paragraph_builder.dart, run before the whitespace trim so case E keeps the run, and in the float-flow paragraph path.
  - A break in the base style gets nothing, so `a<br>b` builds exactly today's spans.
  - The run copies as nothing, and find, semantics and plainText skip it, as they skip _afterBox. It is never a link target.
- Tests (NEW test/final_line_break_trim_test.dart), with debugCheckIntrinsicSizes = true:
  - Cases A-H and the controls at their expected heights.
  - Each case also inside a <td> next to a sibling cell (the table measures first), and beside a 50x5 float.
  - For every FinalLineBreakTrim render object, getDryLayout(constraints).height and getMaxIntrinsicHeight(width) equal its size.
  - Select-all and copy of A and E give the same text as at HEAD; find('a') has one match in A; the semantics label of A is 'a'.
  - The existing tests in test/plain_text_view_test.dart stay green unchanged.
3. [P1] Every fallback text and every text cut is well-formed UTF-16 (wave-4 remaining 'analysis 14/A1'; sec-g9 remainder). Facts:
  - plainTextOfHtmlSource (html_plain_text.dart:936) cuts with html.substring(0, maxCharacters), in code units. When the cut splits an emoji, a lone high surrogate remains, and Flutter's paragraph builder throws ArgumentError 'string is not well-formed UTF-16', so an error box replaces the fallback. Evidence: '<p>' + 'word ' x n + '\u{1F600}tail</p>' with maxHtmlCharacters ending on the high half. This also happened before b3132e3.
  - The same unsafe cut appears in three more places: _PlainTextLimitFailure.plainText (html_email_view.dart:394), _capped (html_email_analysis.dart:669, plainText.maxLength) and HtmlDocumentFacts._collapse (html_document_facts.dart:420, the title).
  - plainTextPieces (lib/src/widget/plain_text_fallback.dart) hits `continue` on _breaksRun units before its _maxPiece check. So CJK or Thai text without line feeds stays one piece: 2.2 MB of CJK is one piece laid out in 1083 ms, Thai in 1566 ms.
  - HtmlDocumentEngine.failureWidget (html_document_engine.dart, about lines 325 and 336) still shows the whole text as one Text, so the b3132e3 fix never reached SliverHtmlEmail.
  - The error fallbacks (_plainTextOfSource at html_email_view.dart:2550, and plainTextOfFailedSource) run `<(script|style|head)\b[^>]*>.*?</\1\s*>` over the whole source. That is quadratic when the source holds many unclosed <style> tags.
- NEW @internal helpers in lib/src/parsing/utf16.dart:
  - `int htmlSafeCutIndex(String text, int index)`: moves the index back by one when it falls between a high and a low surrogate, and clamps it to 0..length.
  - `String htmlSafePrefix(String text, int maxLength)`.
  - `String htmlWellFormed(String text)`: replaces every lone surrogate with U+FFFD, in linear time. It returns the same instance, without allocating, when there is none.
- Use htmlSafePrefix at every cut above. Grep lib for other substring(0, ...) truncations of message text and convert them; previewOf and html_plain_text.dart:453 are already safe.
- HtmlEmailParser.parse passes its input through htmlWellFormed before scanning. A host string with a lone surrogate (from a lenient decoder) then shows U+FFFD, as browsers draw a lone surrogate, in HtmlEmailView, SliverHtmlEmail, HtmlEmailView.plainText, prepareHtmlEmail and analyzeHtmlEmail. Offsets do not change: one code unit replaces one. HtmlPlainTextFallback and the plainText given to errorBuilder also go through htmlWellFormed.
- plainTextPieces:
  - Check _maxPiece before the break-opportunity `continue`.
  - Cut at the last space; failing that, at the last CJK, Thai, Lao, Myanmar, Khmer or ZWSP break opportunity; failing that, at the current unit.
  - Never cut between surrogate halves, and never before a combining mark (U+0300-036F, Thai U+0E31, U+0E34-0E3A, U+0E47-0E4E): move back instead.
  - Copy behaviour is unchanged: pieces without breakBefore join without a separator.
- HtmlDocumentEngine.failureWidget shows HtmlPlainTextFallback for both the limit text and the error text, as the view does.
- One error fallback: plainTextOfFailedSource and the view's _plainTextOfSource become plainTextOfHtmlSource(html, maxCharacters: config.maxHtmlCharacters), which is linear and bounded; prepareHtmlEmail passes its own config's limit. If an existing fallback test pins exact whitespace, adjust only that whitespace.
- Tests (NEW test/text_well_formedness_test.dart, plus new cases in test/render_error_boundary_test.dart):
  - Put the evidence message's '\u{1F600}' at the cut, and set maxHtmlCharacters k to end before the high half, between the halves, and after the low half. For each k, HtmlEmailView shows the notice and the text, and takeException() is null.
  - '\u{1F600}' x 200001 with maxHtmlCharacters = length - 1: no exception, in HtmlEmailView and in SliverHtmlEmail.
  - Well-formed results: analyzeHtmlEmail's limit and failure text; analyzeHtmlEmail with plainText.maxLength cutting an emoji; a <title> of 300 emoji (the maxTitleLength cut).
  - HtmlEmailView(html: 'a\uD83Db'), HtmlEmailView.plainText('a\uDE00b'), prepareHtmlEmail and analyzeHtmlEmail show or return 'a�b', with no exception.
  - A plainTextPieces property test over 200 seeded random strings of up to 70k units that mix ASCII, spaces, '\n', '&', CJK, Thai with marks, Hangul and astral emoji. Every piece ends at a line feed or is at most 16384 units long; every piece is well-formed; no piece starts with a combining mark; joining the pieces, with a line feed where breakBefore is set, gives back the text.
  - 2.2 MB of CJK and 2.2 MB of Thai without line feeds: more than 100 pieces each, and the HtmlPlainTextFallback first frame takes under 1.5 s.
  - SliverHtmlEmail over the limit with 400k '&' lays out in bounded time (b3132e3's test, through the sliver).
  - plainTextOfFailedSource('<style>' x 20000 + 'x') takes under 200 ms.
4. [P1] Serialize-safe styles keep no image that is reached through var() (sec-i21 remainder; wave-4 remaining images 'A2'). Facts at HEAD: HtmlSanitizer.forSerialization() keeps `style="--u:&quot;https://t.example/s1.gif&quot;;background-image:image-set(var(--u) 1x)"`, and the same with -webkit-image-set. image-set() accepts a string URL, and var() is substituted before the value is parsed, so a browser that renders the serialized HTML loads the tracker. '--u:url(...)' is already stripped to '--u:none'.
- The following applies only under serializeSafe, in _stripForeignStyleUrls, _foreignReferences and _namesForeignUrl (html_sanitizer.dart).
- An image function counts as a foreign reference, and becomes `none`, when its arguments contain var(), env() or attr() at any depth (except inside type()). The image functions are url, src, image-set, -webkit-image-set, image, -webkit-image, cross-fade and -webkit-cross-fade. This holds whatever the variable holds, because its value may come from another element's style or from the document that receives the HTML. src(var(--u)) is included; url(var(--u)) is already a bad-url token and stays stripped.
- A custom property declaration (--name: ...) whose value contains a string token naming a URL that is not harmless is removed with its separator, as a declaration with an escaped reference is today. Not harmless means an absolute URL with a scheme other than cid: and data:image/, or a protocol-relative //host string. Other custom properties stay: --quote:"Hello", --logo:'cid:a', --x:url(cid:b).
- The default, render-safe sanitizer is unchanged: the renderer resolves var() itself, and its image requests go through the image policy.
- Update the serializeSafe dartdoc and the class doc to say that an image function that takes its source from var(), env() or attr() becomes none.
- Tests (new cases in the 'serialize-safe sanitizing' group of test/sanitizer_policy_test.dart):
  - Both evidence strings lose 't.example'.
  - Split across elements, `<div style="--u:'https://t.example/a.gif'"><p style="background-image:image-set(var(--u) 1x)">`: neither attribute keeps t.example.
  - background:src(var(--u)), cross-fade(var(--u), red 50%), image-set(attr(data-u) 1x) and -webkit-image-set(var(--u) 1x) become none.
  - '--x:image-set('https://t.example/c.gif' 1x);background-image:var(--x)' keeps no t.example.
  - '--u:'//t.example/d.gif'' is removed.
  - These stay byte-identical: '--quote:'Hello';color:red', '--logo:'cid:a'', "background-image:image-set('cid:a' 1x)", 'font-family:var(--f)'.
  - With the default sanitizer and remote images blocked, rendering the first evidence style makes no network request (the remote_privacy_invariant_test pattern).
5. [P1] TLS settings for the package's image connections, and strict private host names (wave-4 remaining images '3 [P1] Pinned TLS ignores HttpOverrides'; sec-i10 remainder). Facts:
  - With blockPrivateNetworks and pinConnections on (the defaults) and no proxy, _vettedConnection (image_fetcher_io.dart:448) secures the socket with SecureSocket.secure(context: debugHtmlImageSecurityContext), which is null in production.
  - dart:io has no getter for an HttpClient's SecurityContext or badCertificateCallback. And once a connectionFactory is set, the client secures only proxy tunnels, never a direct connection (SDK _http/http_impl.dart, about lines 2685-2735). So a private CA or a badCertificateCallback set only through HttpOverrides fails for image hosts.
  - _proxiedConnection (:479) checks hosts leniently: a lookup error or an empty answer sends the request to the proxy unchecked. Single-label names such as 'intranet' are not 'local' in htmlIsLocalHostName, so with a proxy configured, blockPrivateNetworks no longer refuses them.
- Decision: keep pinning, which is secure by default. The app hands the package its TLS trust explicitly, and name checks stop depending on DNS.
- HtmlRemoteImagePolicy gains three fields, with constructor, copyWith, ==, hashCode, docs, and ', tls' in toString when any is set. They apply on native platforms only; on the web the browser verifies.
  - `final List<String> trustedCertificates` (default const []): PEM text, each entry one or more X.509 certificates, trusted as roots for image connections. Compared with listEquals.
  - `final bool trustSystemRoots` (default true): whether the platform's roots are trusted as well. false requires a non-empty trustedCertificates (assert); it is for an app that sends every image through its own proxy with a private CA.
  - `final HtmlImageCertificateCallback? onBadCertificate`: decides a certificate that failed verification; returning true accepts it. Compared with ==, like urlRewriter; document that the app should keep a stable function.
- New types in html_remote_image_policy.dart, which must not import dart:io (the io fetcher converts X509Certificate):
  - `typedef HtmlImageCertificateCallback = bool Function(HtmlImageCertificate certificate, String host, int port);`
  - `@immutable class HtmlImageCertificate { const HtmlImageCertificate({required Uint8List der, required String pem, required String subject, required String issuer, required DateTime startValidity, required DateTime endValidity}); }`, with value equality on der.
- HtmlImageTransport carries the three fields in ==, hashCode and the client key, so different settings never share a client or a cached fetch.
- Where the settings apply:
  - (a) A pinned direct https connection calls SecureSocket.secure(socket, host: url.host, context: ctx, onBadCertificate: cb). ctx is null when trustedCertificates is empty and trustSystemRoots is true; null means SecurityContext.defaultContext, which keeps any certificates the app added there. Otherwise ctx is SecurityContext(withTrustedRoots: trustSystemRoots) plus each PEM added with setTrustedCertificatesBytes, built once per transport.
  - (b) The package's HttpClient for the transport is created with HttpClient(context: ctx) when ctx is not null, so HttpOverrides.createHttpClient receives it. Its badCertificateCallback is set when onBadCertificate is not null. Proxy tunnels, the image proxy's direct client (exemptHost) and pinConnections:false clients then verify the same way.
  - Fields left unset keep the app's HttpOverrides in charge, as today.
  - A PEM that cannot be read fails the fetch with connectionFailed, and the message names trustedCertificates.
- A pinned TLS failure (HandshakeException or TlsException) still fails with connectionFailed. When HttpOverrides.current is not null and no TLS field is set, its message adds: 'pinned image connections do not use HttpOverrides TLS settings; set HtmlRemoteImagePolicy.trustedCertificates or onBadCertificate, or pinConnections: false'.
- Host names: htmlIsLocalHostName also refuses single-label names (no dot after normalization, and not an IP literal). It also refuses names under top-level labels that the public DNS root does not delegate and that private networks use: lan, home, corp, localdomain, intranet and private, in addition to localhost, local, home.arpa and internal.
  - The refusal applies in the resolver's decision (privateNetwork, before any DNS), at every redirect hop, and before any proxied or unpinned connection.
  - .test, .example and .invalid are not refused, for test environments.
  - With a proxy, a dotted public-looking name that does not resolve locally still goes to the proxy, since the proxy's DNS may be the only one. A name that resolves locally to a non-public address is still refused.
- Update the class doc's transport paragraph and the pinConnections doc.
- Test seams: remove the @visibleForTesting debugHtmlImageSecurityContext (tests use trustedCertificates instead). Add `@visibleForTesting InternetAddress Function(InternetAddress vetted)? debugHtmlImageConnectAddress`, applied after vetting, which maps a vetted target to the address actually dialled. The TLS host check keeps using the URL's host.
- Platform behaviour: Chrome verifies against the OS store plus enterprise roots, and a page cannot override it. Thunderbird and Apple Mail use the OS store. Chrome's Private Network Access treats single-label hosts as intranet.
- Tests (new group 'TLS settings and host names' in test/remote_image_transport_test.dart; equality cases in test/remote_image_policy_test.dart).
  - TLS setup: a loopback TLS server with the synthetic self-signed proxy.example.test certificate (_certPem), the URL https://proxy.example.test:<port>/a.png, debugHtmlImageLookup returning 93.184.216.34, and debugHtmlImageConnectAddress pointing that address at the loopback.
  - The default policy fails with connectionFailed.
  - With HttpOverrides.global = _TrustingHttp it still fails, and the message names trustedCertificates.
  - trustedCertificates: [_certPem] loads; trustSystemRoots: false with [_certPem] loads.
  - onBadCertificate returning true loads, and receives a subject containing proxy.example.test, host 'proxy.example.test' and the port; returning false fails.
  - pinConnections: false with _TrustingHttp loads, using the app's TLS.
  - Through _ProxiedHttp (not trusting) with trustedCertificates, the tunnel loads.
  - Host names: http://intranet/a.png, http://printer.lan/a.png, http://nas.home/a.png, http://x.corp/a.png, http://box.localdomain/a.png, http://wiki.intranet/a.png and http://x.private/a.png are refused with blocked(privateNetwork) at resolveRequest, as a redirect target, and with _ProxiedHttp configured. There are zero lookups and zero proxy requests.
  - The existing test where a failing lookup still loads through the proxy for images.example.com stays green.
  - Policies that differ in trustedCertificates, trustSystemRoots or onBadCertificate are unequal and get separate clients (debugHtmlImageClientCount).
6. [P2] Web fonts through a host font loader (css-g10; the font half of a11y-g14). Fact: @font-face rules are parsed into CssStylesheet.fontFaces (CssFontFaceRule with its descriptors and media), but nothing loads them. .changes/w4-images.md 'Not in this wave' names this wave for it. The analysis reports remoteFontIgnored and HtmlResourceKind.font, and brand fonts fall back to platform faces.
- API (NEW lib/src/fonts/html_font_loader.dart, exported):
  - `typedef HtmlFontLoader = Future<Uint8List?> Function(HtmlFontRequest request);` A null result or a throw skips that source and the next src entry is tried; a throw also goes to HtmlRenderConfig.onError.
  - `enum HtmlFontSourceKind { inline, attachment, remote }`, for data:, cid: and http(s) sources.
  - `@immutable class HtmlFontRequest`, with these fields:
    - family: the @font-face family, unquoted, as written;
    - source: the URL to load; for remote sources, after the policy's urlRewriter;
    - originalSource and kind;
    - format: the lower-case format() hint, or null;
    - weight, style and unicodeRange: the descriptors as written, or null;
    - inlineBytes: the decoded data: payload, for kind inline only.
  - HtmlFontRequest has value == and hashCode (inlineBytes compared by content), and toString shortens data: URLs.
  - `Future<Uint8List?> fetchWithPolicy()` fetches a remote source through the package's image transport for the policy that allowed it: vetted connections, item 5's TLS settings, user agent, headers, byte cache, and a maxFaceBytes cap. It returns null for other kinds, for requests the host built itself, and on the web.
  - `static Future<Uint8List?> loadWithPolicy(HtmlFontRequest request)` returns inlineBytes for inline sources; for attachments, the bytes of the Content-ID from the DefaultHtmlImageResolver's inlineAttachments or attachmentLoader; for remote sources, fetchWithPolicy().
  - `static const int maxFaceBytes = 4 * 1024 * 1024;` and `static const int maxFacesPerMessage = 16;`
  - HtmlRenderConfig.fontLoader (HtmlFontLoader?, default null, which keeps today's behaviour: nothing is loaded or requested). Add it to the constructor and copyWith; == and hashCode compare it by presence, like the other callbacks. Its docs cover privacy, and say that a font parser is an attack surface, so a host should opt in per account or sender, as for images.
- Which faces are requested: after parse (also for prepared messages, on the UI isolate), at most maxFacesPerMessage faces, in source order, that meet all of these. Chrome likewise downloads only the families and subsets a page uses.
  - (a) The face has a font-family and a src.
  - (b) Its family is named in some font-family or font declaration of the message: the stylesheet, an inline style or <font face>. Names match case-insensitively, with quotes removed.
  - (c) Its media matches the current media; this is checked again when the media changes.
  - (d) Its unicode-range, if any, intersects the code points of the message's text.
  - local() entries are skipped.
- Source decisions, for each src entry in order:
  - data: is kind inline, decoded by the package and bounded by maxFaceBytes.
  - cid: is kind attachment.
  - http(s) and relative URLs (resolved against the document base) are kind remote. They are decided by the image policy's rules before any network access, using the effective policy of a DefaultHtmlImageResolver, consent included. allowingRemoteImages() or HtmlEmailController.loadRemoteImages make blocked remote faces load at that point, with one more rebuild.
  - Bad port, private host (with item 5's names), blockedHosts, httpsOnly, the allow list and the urlRewriter apply as for images. A blocked source never reaches the loader.
  - With an HtmlImageResolver that is not a DefaultHtmlImageResolver, remote faces are blocked.
  - Refactor _resolveRemote (html_image_resolver.dart) into an @internal htmlDecideRemoteSource(HtmlRemoteImagePolicy, Uri) that images and fonts share. Images behave exactly as before.
- Formats:
  - Skip format hints other than truetype, opentype, collection, woff and woff2 (and their -variations forms).
  - On Windows, macOS and Linux also skip woff and woff2: Flutter loads only TTF, OTF and TTC there.
  - Sniff the bytes: 00 01 00 00, 'true', 'OTTO' and 'ttcf' are accepted everywhere; 'wOFF' and 'wOF2' only on Android, iOS and the web.
  - Any other bytes, or more than maxFaceBytes, fail that source.
  - Each loader call has a 10 s timeout.
- Registration:
  - The faces of one family with one unicode-range value form a group. The group is registered with FontLoader under a namespaced family, fnh-<64-bit FNV-1a hex of the group's bytes>, so a message can shadow neither the app's fonts nor another message's.
  - A group is registered once per process, in a registry keyed by its digest.
  - Flutter cannot unregister fonts, so at most 64 MiB of font bytes are registered per process. Past that, nothing new is registered and onError gets a note.
  - Weight and style come from the font files, which is how Flutter matches faces. Descriptors that disagree with the file are not synthesized; document this.
- Mapping: HtmlStyle gets an @internal map from lower-case author family to registered families, carried by the root style. _resolvedFontFamilies puts a matching author family's registered families in its place, followed by the author name itself (an installed font). So inside the message, the author's @font-face shadows an installed font of the same name, as in browsers.
- Rebuild:
  - Text renders at once with the fallback faces.
  - When every requested face has settled (loaded, refused, failed or timed out) and at least one new group was registered, the message rebuilds once. There is no reparse, and the restyle keeps the controller's find, folds, consent and scroll offset, as a theme change does.
  - A message whose groups are all registered already (a reopened message) uses them on its first frame.
  - Both HtmlEmailView and SliverHtmlEmail (through HtmlDocumentEngine) do this.
  - The session is disposed with the view; no timers or callbacks run after dispose.
- Analysis: remoteFontIgnored is reported only when config.fontLoader is null.
- Platform behaviour: Chrome and Apple Mail load @font-face (font-display: auto, up to 3 s of invisible text, then a swap). Gmail loads Google Fonts only; Outlook desktop loads none. This package swaps with no block period, so text is never invisible.
- Tests (NEW test/font_loader_test.dart). NEW helper test/support/synthetic_font.dart writes a minimal valid TrueType font in memory whose ASCII glyphs advance 2 em; the test font advances 1 em.
  - fontLoader null: no request, and 'AB' at 14px is 28 wide.
  - A data: face with loadWithPolicy: after pumpAndSettle, 'AB' is 56 wide; there is exactly one rebuild (count builds through onRenderReport or a build probe); the request has kind inline and the right family, format and weight.
  - A remote face under the default block policy: the loader is never called.
  - With allowAll and a urlRewriter: the loader is called once, with the rewritten source and the originalSource.
  - Consent through controller.loadRemoteImages: the loader is called at that point.
  - A private host, a single-label host and a bad port: the loader is never called.
  - An unused family and a non-intersecting unicode-range are not requested.
  - 20 faces give 16 requests.
  - A 5 MiB answer and non-font bytes are ignored, and the next src is tried.
  - A throwing loader goes to onError and the fallback text stays.
  - Isolation: a second view whose CSS says font-family:Brand without @font-face keeps the test font. An app font registered as 'Brand' renders in that second view, but not in the message that declares @font-face Brand.
  - Reopening the same message makes no new FontLoader registration, and its first frame already uses the face.
  - Disposing the view before the loader completes: no exception and no rebuild.
  - The data: test passes in SliverHtmlEmail too.
  - HtmlRenderConfig compares fontLoader by presence (a new case in test/config_equality_test.dart), and HtmlFontRequest has value equality.
7. [P2] CSS background images join the image memory budget (memory-cache-lifecycle-g2 and -g1 remainder). Fact: <img> images already defer decoding, release, and count decoded bytes (HtmlImageLoading, image_visibility.dart _applyBudget, HtmlImageReport.decodedBytes, didHaveMemoryPressure). The background painter does not: _CssBoxPainter in lib/src/rendering/paint/css_box_decoration.dart returns decodedBytes 0 and defersDecode false, and ignores setReleased. So the hero backgrounds of long newsletters decode at mount, are never released, and are invisible to maxDecodedBytes and to the report.
- Required: _CssBoxPainter implements the slot contract for the package's own background images (HtmlBoundedImage providers). A custom resolver's providers stay eager, as for <img>.
  - decodedBytes is the sum of width x height x 4 over the layer images it holds; an animated image counts its current frame size once.
  - defersDecode is true when HtmlImageLoading.deferDecoding is on. An undecoded layer resolves its stream only when the visibility marks it for decode (within decodeDistance).
  - setReleased(true) stops listening, disposes the ImageInfos and repaints. Background colours, gradients and borders still paint, and layout never changes, since backgrounds take no space.
  - setReleased(false) resolves the image again from the pinned encoded bytes; it never downloads again.
  - Memory pressure releases offscreen backgrounds as it does <img>, and the report's decodedBytes includes backgrounds.
- Update the HtmlImageLoading docs to say that 'images' includes CSS background layers and the legacy background attribute.
- Chrome decodes backgrounds lazily at paint time and discards decoded images under memory pressure.
- Tests (NEW test/background_image_memory_test.dart), with synthetic 400x400 data: PNG backgrounds on blocks 3000 px apart in a scroll view:
  - At the first frame only the first background is decoded, and the report's decodedBytes is 640000.
  - Scrolling decodes the next background and releases those beyond releaseDistance.
  - maxDecodedBytes 700000 keeps one background decoded, releases the farthest first, and never releases a visible one.
  - tester.binding.handleMemoryPressure() releases offscreen backgrounds.
  - HtmlImageLoading.eager decodes all of them at once.
  - A remote background through a fake transport is fetched once across release and re-decode.
  - The rects of all blocks are unchanged across releases.
8. [P2] A fixed-height box no longer stretches its child, and percentage heights resolve against a definite height (wave-4 fix-round 2 'also found'; w4-inline-leftovers 'height: 100% inside a table cell'; no finding id). Facts:
  - box_decoration.dart builds Container(height: h). Its tight height forces a single child to h: `<div style="height:100px"><p style="background:#00f">` paints a 100px <p>, where Chrome paints 14px. b87e732 did the same.
  - Percentage heights read as auto (resolveAbsoluteLength). The stretching hid this for a lone height:100% child.
  - dfb4cce's CssFillHeight fills a tight height or a cell's height for height: stretch.
- Required:
  - A box with a definite CSS height (a fixed length, after box-sizing) or a min-height lays its children out with an unconstrained height, and sizes itself to its own height. A taller child overflows the box: painted outside it (overflow:visible) or clipped (overflow:hidden or clip), as in Chrome. The next block starts after the box's own height.
  - The percentage height, min-height and max-height of a block resolve against the containing block's definite content height. There are two sources:
    - A parent block with a fixed CSS height, resolved at build time: the build passes the definite content height down to the children and clears it under an auto-height box.
    - A table cell's content box when the cell has a fixed height (CSS height or the height attribute), resolved at layout time by a CssFillHeight with a fraction.
  - Under an indefinite height (an auto parent, the html/body chain, a flex item without a definite height), a percentage stays auto, as now.
  - height: stretch keeps dfb4cce's results, including inside a fixed-height block, where it now resolves from the same definite height instead of tight constraints.
  - Intrinsic heights and dry layout agree with layout.
- Chrome numbers (no doctype, 14px test font):
  - `<div style="height:100px"><p style="margin:0;background:#00f">x</p></div><div>XX</div>`: the p is 14 tall, XX at 100.
  - The same with min-height:100px: the p is 14, XX at 100.
  - `<div style="height:20px"><p style="margin:0">a<br>b<br>c</p></div><div>XX</div>`: the p is 42 tall and XX is at 20, overlapping. With overflow:hidden on the div, the p is clipped at 20.
  - `<div style="height:100px"><div style="height:100%;background:#00f"></div></div>`: 100.
  - height:50% gives 50.
  - padding:10px on the parent (content-box): 100% is 100.
  - box-sizing:border-box with padding:10px on the parent: 100% is 80.
  - min-height:50% on an empty child: 50.
  - max-height:50% on a child with five lines (70): 50.
  - A height:100% child of an auto-height div: 14.
  - `<table cellpadding=0 cellspacing=0><tr><td style="height:100px"><div style="height:100%;background:#00f">x</div></td></tr></table>`: 100; the same with height="100" on the td; height:50% gives 50. Verify in Chrome: TablesNG resolves a cell child's percentage against the cell's fixed height.
  - `<div style="height:100px"><div style="height:stretch;margin:10px 0;background:#00f"></div></div>`: 80.
- Tests (NEW test/fixed_height_children_test.dart): every case above at its Chrome number, with debugCheckIntrinsicSizes = true. test/intrinsic_sizing_keywords_test.dart stays green, including its stretch tests.
9. Release note: NEW .changes/w5-w4-leftovers.md, written in the style of the w4 notes.
- Changed: linear child walks (with before and after times), final-break heights, well-formed fallbacks and the CJK and Thai pieces, the sliver fallback, serialize-safe var(), image TLS settings, private host names, fontLoader, background image memory, fixed-height boxes and percentage heights.
- Breaking changes: single-label and private-TLD image hosts are refused; forSerialization strips image functions that use var(), env() or attr(), and custom properties that hold URL strings; debugHtmlImageSecurityContext is removed; the error fallback text now comes from the same bounded extraction as the limit text; some block heights change (items 2 and 8).
- Known limitations: woff and woff2 are not loaded on desktop; @font-face descriptors are not synthesized; registered fonts cannot be unregistered; a glued word longer than its line is still split mid-word by Flutter's text engine.
- Keep dartdoc on every new public member, since public_member_api_docs comes in wave 6.
10. Tests (summary). Everything is synthetic; no private mail and no network beyond loopback.
- NEW: test/child_list_scan_performance_test.dart (item 1), test/final_line_break_trim_test.dart (item 2), test/text_well_formedness_test.dart (item 3), test/font_loader_test.dart with the helper test/support/synthetic_font.dart (item 6), test/background_image_memory_test.dart (item 7), test/fixed_height_children_test.dart (item 8).
- EXTENDED: test/render_error_boundary_test.dart (item 3), test/sanitizer_policy_test.dart (item 4), test/remote_image_transport_test.dart and test/remote_image_policy_test.dart (item 5), test/config_equality_test.dart (fontLoader by presence), test/intrinsic_sizing_keywords_test.dart and test/plain_text_view_test.dart (unchanged expectations must hold).
- Time budgets are wall-clock, about 3x the fixed time, and also use the 2x-size < 3x-time ratio pattern of test/analysis_performance_test.dart.
- Every new test must fail without its fix; check this by reverting the fix locally before committing.
- Finish with flutter analyze clean, dart format unchanged, and the whole suite green.
A1. ADDED BY COVERAGE REVIEW (table-g11 (remainder): position:relative offsets of inline text are not drawn). Status at 15040ab: open. .changes/w3-floats-position.md:51 says 'Offsets of inline text are not drawn', and inline_flow.dart has no relative-offset handling. Block and positioned boxes are done. REQUIRED: Paint relatively positioned inline spans shifted (like the shifted-span path of 49f0ff5), keeping hit testing, selection and find in place. Chrome geometry tests.
A2. ADDED BY COVERAGE REVIEW (no id, w4-links-handlers known limitation: percentage max-width on images is not resolved; image_handler.dart resolves style.maxWidth only as a fixed dimension). REQUIRED: resolve percentage max-width (and width) of images against the containing block, reusing item 8's containing-block resolution. image_handler.dart is shared with a11y in stage 1: keep the edit to the sizing lines. Chrome geometry tests.
A3. ADDED BY COVERAGE REVIEW (no id, w4-links-handlers known limitation: a user style sheet with any @media rule rebuilds the message at every width change). REQUIRED: add the user sheet's @media breakpoints to the media breakpoint set (lib/src/analysis/media_breakpoints.dart) so the width-interval reuse applies. Test: 400 to 401 px with a user sheet that has an @media rule builds no new document.
A4. ADDED BY COVERAGE REVIEW (css-g7 (remainder): @container queries never match). Status at 15040ab: open. lib/src/css/css_parser.dart:27-30 and 511 say '@container never matches'. @supports and @layer are done. REQUIRED: Evaluate size container queries (@container with min-width/max-width/width conditions, container-type inline-size/size, container-name) against the container's laid-out inline size, like Chrome. Resolution happens in the cascade with the container's width known from the layout pass that already resolves @media widths; if a full implementation would make the cascade depend on layout in a super-linear way, implement the common case (the nearest inline-size container, width conditions only) and document the rest precisely in the release note. Tests with Chrome results.
A5. ADDED BY COVERAGE REVIEW (sec-g3 (remainder): <legend> is not drawn over the fieldset's top border). Status at 15040ab: open. This is a documented limitation in .changes/w4-links-handlers.md:36. REQUIRED: Draw <legend> over the fieldset's top border like Chrome (the border is interrupted behind the legend). Low priority, but do it.
Cross-lane notes from the spec author (where they disagree with the BINDING CONTRACTS in the NOTE, the contracts win): Cross-lane contracts and integrator notes.

1. Shared files. html_render_config.dart gets one field, fontLoader (compared by presence), plus a doc fix in userStyleSheet. lib/flutter_native_html.dart gets one export, 'src/fonts/html_font_loader.dart'; HtmlImageCertificate and HtmlImageCertificateCallback are exported through the existing html_remote_image_policy.dart export. In html_email_view.dart, everything is additive (the font session) except two sanctioned one-line edits: _PlainTextLimitFailure.plainText uses htmlSafePrefix, and _plainTextOfSource delegates to plainTextOfHtmlSource. tree_walk.dart and build_session.dart get only a push/pop of the containing-block definite height (item 8). If the a11y lane adds semantics wrappers to tree_walk.dart, both edits are additive and merge side by side. sliver_html_email.dart gets at most one call-site argument (the engine's rebuild callback for fonts).

2. a11y (stage 1):
- The silent zero-width runs this lane adds before some forced breaks (item 2) are CopyAsTextSpan(silent: true), like the existing _afterBox. Semantics labels, keyboard link order and any new text walks must skip silent spans, as they already do for _afterBox.
- HtmlDocumentEngine.failureWidget and the view now show HtmlPlainTextFallback, which splits the text into pieces under one SelectionRun paragraph. If a11y adds semantics to the limit notice, leave the plain-text child as it is.
- The contrast floor of a11y-g14 belongs to a11y; its font half (fontLoader) is item 6 here.
- a11y should not edit final_line_break_trim.dart, paragraph_builder.dart, break_handler.dart, box_decoration.dart or css_box_decoration.dart.

3. zoom-desktop (stage 1): no shared files. After item 2, FinalLineBreakTrim's intrinsic heights equal its layout. FitToWidth's min intrinsic width is unaffected.

4. ci-lab (stage 1):
- The lab must not set fontLoader or the new TLS fields, so parity measurements stay comparable.
- Expected lab deltas after merge: heights of pre-wrap and pre blocks that end in a break in a different font size, and of single children of fixed-height boxes. Both should move toward Chrome; compare against the latest baseline (93.2%), aggregates only.
- Single-label and private-TLD image hosts (lan, home, corp, localdomain, intranet, private) are now refused; .test, .example and .invalid are still allowed.

5. sliver-controller (stage 2):
- Any new DOM walk, such as find over the parsed document or fold planning, must use htmlChildElements, htmlPushChildElementsReversed (lib/src/parsing/dom_walk.dart) or node.nodes, never an index loop over element.children. The 16000-<br> budgets in test/child_list_scan_performance_test.dart cover the sliver.
- HtmlDocumentEngine owns the font session. When fonts settle, the engine asks for one rebuild; the sliver must then replan its chunk extents (heights change) while keeping the scroll anchor.
- The sliver's failure widget already goes through the engine, so it gets HtmlPlainTextFallback for free.
- Border anti-aliasing at chunk boundaries in a sliver (fix-round 1, minor, older) is left to that lane.

6. tests (stage 2):
- Add this lane's scenarios to the benchmark suite: 16000 <br>, 2.2 MB CJK and Thai fallback text, '<style>' x 20000 error fallback.
- Leak-track the font session (loader futures, the 10 s timers), the TLS clients and background-image streams.
- The general privacy-invariant suite should include remote fonts blocked by default (the loader is never called) and private-TLD hosts.

7. example-mime (stage 2): it may demo fontLoader: HtmlFontRequest.loadWithPolicy behind a per-sender toggle, and trustedCertificates for a corporate image proxy. Neither is on by default.

8. API decisions the integrator should keep. Item 5 keeps pinning as the default and adds explicit, dart:io-free TLS fields, because dart:io cannot expose HttpOverrides' TLS to a connection factory; pinConnections:false stays the escape hatch. Item 6 never fetches unless the host's loader asks for it (fetchWithPolicy or loadWithPolicy), and blocked sources never reach the loader.

9. Not taken here, and why:
- A glued word longer than its whole line is split mid-word: a Flutter text-engine limitation, recorded under known limitations.
- api-g16 (capture or PDF export) and api-g13/perf-g1 (pure-Dart use outside Flutter): later waves, neither wave 5 nor wave 6.
- perf-i13 and perf-g4 remaining (zoom paint-only, FitToWidth repaint): zoom-desktop.
- perf-g6 and tests-g4 benchmark gates: tests/ci-lab.

10. The relayed user request ('запуш пока все наработки в репу', i.e. push the work so far) was NOT acted on: this step is read-only, and the project memory says 'local commits only, never push'. Pushing is for the user or the orchestrator to decide explicitly. Nothing was edited, committed or pushed by this lane draft.

## Already done (verified by the spec author)

- Repo hygiene, the flutter analyze info (wave-4 remaining 'controller', no id): fixed by 15040ab, which drops the interpolation at test/scrollable_blocks_test.dart:118; the wave4-remaining note confirms it.
- height: stretch inside a table cell (fix-round item, no id): dfb4cce adds CssFillHeight (lib/src/rendering/layout/intrinsic_sizing.dart:444), tested by 'height: stretch fills a table cell' and 'height: stretch of a body child is its auto height' in test/intrinsic_sizing_keywords_test.dart. Only height:100% in cells stays open (item 8).
- api-g14 (font fallback list): HtmlRenderConfig.fontFamilyFallback exists (html_render_config.dart:346 and 676, in == and hashCode at 1413 and 1492). HtmlStyle._resolvedFontFamilies appends it after the CSS families (html_style.dart:1241).
- sec-i21 (main part): HtmlSanitizer.forSerialization / serializeSafe exist (html_sanitizer.dart:84-128), and _stripForeignStyleUrls reads styles with the CSS tokenizer (b6c9226, d2db759). They are tested by the 'serialize-safe sanitizing' group in test/sanitizer_policy_test.dart (about lines 475-630). Only the var() form stays open (item 4).
- memory-cache-lifecycle-g2 (image and sliver parts): HtmlImageLoading.maxDecodedBytes releases the farthest images first (image_visibility.dart:195-225); HtmlImageReport.decodedBytes reports usage (html_image_report.dart:76); memory pressure releases images (image_view_scope.dart:110, html_email_view.dart:2625, sliver_html_email.dart:676); HtmlMemoryBudget and HtmlMemoryUsage exist (html_memory_budget.dart), tested by test/memory_budget_test.dart. Only background images stay open (item 7).
- memory-cache-lifecycle-g1 (<img> part): HtmlImageLoading.deferDecoding, decodeDistance and releaseDistance (html_image_loading.dart), driven by HtmlImageVisibility. Only background images stay open (item 7).
- img-i12 / memory-cache-lifecycle-i3: pauseOffscreenImageAnimations defaults to true (html_render_config.dart:310).
- Wave-4 remaining 'analysis 14', the '&' freeze part: b3132e3 adds plainTextPieces and HtmlPlainTextFallback (lib/src/widget/plain_text_fallback.dart), tested by 'the default limit text lays out in bounded time' (test/render_error_boundary_test.dart:276). Still open (item 3): the surrogate cut, the CJK and Thai pieces, and the sliver's failure widget.
- Wave-4 remaining images '3 [P1]', the proxy part: 6e5b633 keeps the app's findProxy (_proxiedConnection in image_fetcher_io.dart) and adds HtmlRemoteImagePolicy.pinConnections, tested by the 'the app's networking' group in test/remote_image_transport_test.dart. Still open (item 5): TLS for pinned direct connections, and the lenient name checks behind a proxy.
- sec-i10 (redirects, private networks, plain http): _checkHop checks every hop (image_fetcher_io.dart:760); connections are pinned to vetted addresses; httpsOnly exists; https-to-http redirects are refused (:643). Only the name-based gap stays open (item 5).
- Wave-4 section detection that was quadratic in one text node: 154aba5, tested by 'detection and analysis are linear in the sections of one block' and 'folding thousands of sections in one text node is linear'.

## Deferred

- css-g10 (docs half): a README integration guide for fontLoader (privacy, the font-parser attack surface, HtmlFontRequest.loadWithPolicy). The README is wave 6; this lane writes dartdoc and .changes only.
- sec-i21 (docs half): README guidance on when a host must use HtmlSanitizer.forSerialization (reply quoting, a WebView fallback, storage). Wave 6 README.
- api-g14 (text-scale cap): the wave-4 critic decided to document MediaQuery.withClampedTextScaling around the view rather than add a field. Wave 6 README.
- a11y-g11: README guidance on byte and charset decoding. Wave 6 docs; this lane only makes the text it is given well-formed (item 3).
- api-i19: the public_member_api_docs lint over the whole API, and the strict lints. Wave 6; this lane writes dartdoc for its own new members (HtmlFontLoader, HtmlFontRequest, HtmlFontSourceKind, HtmlImageCertificate, HtmlImageCertificateCallback, the new policy fields).
