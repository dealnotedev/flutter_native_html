# Wave 5, lane example-mime (stage 2)

This lane spec is binding together with the contracts in [README.md](README.md). Where they disagree, the contracts win.

## Owned files

example/** (everything: lib/, test/, android/ including the Kotlin sources, the manifest and the Kotlin unit test, ios/, macos/ including both Runner entitlements files, linux/, windows/, pubspec.yaml, pubspec.lock, analysis_options.yaml, and a NEW example/README.md; example/lib/demo/eml_message.dart may only get a header comment, see item 31). NEW packages/** (NEW packages/html_email_renderer_mime/ with pubspec.yaml, pubspec.lock, analysis_options.yaml, LICENSE, README.md, CHANGELOG.md, lib/html_email_renderer_mime.dart, lib/src/parsing/**, lib/src/flutter/** and test/**). NEW .changes/w5-example-mime.md. This lane edits none of the shared files (lib/src/config/html_render_config.dart, lib/src/widget/html_email_view.dart, lib/flutter_native_html.dart, the test helpers). Everything under lib/** and test/** is read-only: both the package and the example use only the public `package:flutter_native_html/flutter_native_html.dart`, and a missing hook is reported to the integrator, never added here. Also read-only: the root pubspec.yaml, analysis_options.yaml, .pubignore, .github/**, tool/** and .local-email-lab/**. The integrator applies the root and CI additions listed in the notes.

## Items

1. Companion package skeleton (api-i25, a11y-i17; synthesis roadmap phase 4 "компаньон-пакет для MIME"). Create packages/html_email_renderer_mime/ as a Flutter package. pubspec.yaml: `name: html_email_renderer_mime`; description "MIME (RFC 5322, RFC 2045-2049) message parsing for the flutter_native_html e-mail renderer: body selection, charsets, transfer encodings, inline images and attachments."; `version: 0.1.0`; `publish_to: none` (a path dependency cannot be published; wave 6 publishes the package after the rename); environment identical to the root (`sdk: ^3.12.2`, `flutter: ">=3.47.0"`). Dependencies: `flutter: {sdk: flutter}`; `flutter_native_html: {path: ../..}`; `charset: ^2.0.1` (Apache-2.0: windows1250-1258, windows874, latin2-10 and the latinCyrillic/Greek/Hebrew/Arabic/Thai code pages, cp866, shiftJis, eucJp, eucKr, gbk, utf16, utf32); `enough_convert: ^1.7.1` (MPL-2.0, used unmodified as a dependency: KOI8-R, KOI8-U, Big5). dev_dependencies: flutter_test and `flutter_lints: ^6.0.0`. Import only `package:flutter_native_html/flutter_native_html.dart`, never its src/. analysis_options.yaml: include flutter_lints; `analyzer: language: {strict-casts: true, strict-inference: true, strict-raw-types: true}`; linter rule `public_member_api_docs`. New code starts strict and documented; the root package's lints stay as they are (wave 6). Files: LICENSE (MIT, same text and holder as the root LICENSE); README.md (item 13); CHANGELOG.md (`## 0.1.0 (unreleased)` with a summary); lib/html_email_renderer_mime.dart (library dartdoc plus exports); lib/src/parsing/** (scanner, headers, content type, transfer encodings, charsets, structure, body selection; no dart:ui types, no ImageProvider, no closures in results); lib/src/flutter/** (resolver and view helpers); test/**. Commit the package's pubspec.lock, as the root and example do. `flutter pub get` needs pub.dev. If pub.dev cannot be reached, stop and report it; do not hand-write multi-byte charset tables. A parse returns only plain data (strings, ints, bools, enums, Uint8List, and lists and maps of those), so a MimeEmail crosses isolates through compute or Isolate.run.
2. Entry points, options and DoS limits (api-i25). Functions: `MimeEmail parseMimeEmail(Uint8List bytes, {MimeEmailParseOptions options = const MimeEmailParseOptions()})`; `Future<MimeEmail> parseMimeEmailStream(Stream<List<int>> bytes, {MimeEmailParseOptions options = const MimeEmailParseOptions()})`; `Future<MimeEmail> parseMimeEmailInBackground(Uint8List bytes, {MimeEmailParseOptions options = const MimeEmailParseOptions()})`, which uses Flutter's compute (inline on the web) and returns a result == to the synchronous parse; `Future<Uint8List> readMimeEmailBytes(Stream<List<int>> bytes, {int maxBytes = MimeEmailParseOptions.defaultMaxMessageBytes})`. readMimeEmailBytes replaces the example's readEmailStream with the same semantics: empty and exactly-maxBytes streams are accepted; the subscription is cancelled as soon as a chunk would pass maxBytes, so later chunks are never read; it then throws `MimeEmailLimitException(MimeEmailLimit.messageBytes, observed: <bytes read including that chunk>, allowed: maxBytes)`. parseMimeEmailStream is readMimeEmailBytes with options.maxMessageBytes, then parseMimeEmail. Options: `@immutable class MimeEmailParseOptions { const MimeEmailParseOptions({this.maxMessageBytes = defaultMaxMessageBytes, this.maxHeaderBytes = 256 * 1024, this.maxHeaders = 1000, this.maxParts = 1000, this.maxDepth = 32, this.maxParameterSections = 64, this.decodeAttachments = true, this.fallbackCharset = 'windows-1252', this.charsets = const MimeEmailCharsets()}); static const int defaultMaxMessageBytes = 32 * 1024 * 1024; }`, with positive-limit asserts, value equality, hashCode, copyWith and toString. `enum MimeEmailLimit { messageBytes, headerBytes, headers, parts, depth, parameterSections }`. `class MimeEmailLimitException implements Exception { const MimeEmailLimitException(this.limit, {required this.observed, required this.allowed}); final MimeEmailLimit limit; final int observed; final int allowed; }` with == and toString. Contract: parseMimeEmail throws only MimeEmailLimitException(messageBytes), and only when bytes.length > maxMessageBytes. Any other malformed or hostile input returns a MimeEmail and records MimeEmailWarnings (graceful degradation, like the view's content limits). Each other limit degrades with a `limitReached` warning naming it: headerBytes and headers (per header block; the rest of the block up to its blank line is skipped); parts (later parts are not created); depth (a deeper multipart or message stays one opaque leaf, listed as an attachment); parameterSections (the value is truncated). Cost: linear in the input times at most maxDepth. No RegExp runs on message data: use hand-written byte scanners, like the main package's linear scanners. The input is never copied whole (Uint8List.sublistView slices until a part is decoded), and each part is decoded at most once. Decoded bytes never exceed the encoded size, and decoded text has at most one UTF-16 unit per byte (a 4-byte UTF-8 sequence gives 2), so memory is O(input).
3. Parsed message model (api-i25). `@immutable final class MimeEmail` has these fields:
   - `MimeEmailHeaders headers` (top level); `String? subject` (RFC 2047-decoded);
   - `List<MimeEmailAddress> from, replyTo, to, cc, bcc`; `MimeEmailAddress? sender`; `DateTime? date` (UTC);
   - `String? messageId`; `List<String> inReplyTo, references` (msg-ids without <>);
   - `List<Uri> listUnsubscribe` (RFC 2369, mailto/http/https only); `bool listUnsubscribeOneClick` (RFC 8058);
   - `MimeEmailBodyKind bodyKind` (`enum MimeEmailBodyKind { html, plainText, none }`); `String? html`; `MimeEmailPlainText? plainText`; `bool isComposedBody`;
   - `Uri? htmlLocation`: the absolute http(s) Content-Location of the HTML part or its related group, a base that hosts may pass as HtmlRenderConfig.baseUri, as an MHTML viewer does;
   - `List<MimeEmailInlinePart> inlineParts`; `List<MimeEmailAttachment> attachments`; `bool isSigned, isEncrypted`; `MimeEmailPart root`; `List<MimeEmailWarning> warnings`; getters hasHtml and hasPlainText.
   A factory serves hosts that already hold decoded parts (JMAP bodyValues, the Gmail API, IMAP BODY[n] fetches): `factory MimeEmail.fromBodies({String? html, String? plainText, HtmlPlainTextFormat plainTextFormat = HtmlPlainTextFormat.fixed, bool plainTextDelSp = false, Map<String, Uint8List> inlineImages = const {}, String? subject})`. Its root is a synthetic part '1', and the resolver and view helpers work on it as on a parsed message.
   The other public types:
   - `final class MimeEmailPlainText { String text; HtmlPlainTextFormat format; bool delSp; String? charset; String partPath; }`.
   - `final class MimeEmailPart { String path; MimeEmailHeaders headers; MimeEmailContentType contentType; String? contentId; String? contentLocation; String? disposition; String? fileName; String transferEncoding; int encodedLength; List<MimeEmailPart> children; bool get isMultipart; }`. path uses IMAP section numbering ('1', '1.2', '2.1.3'): '' for a multipart root, '1' for a single-part body. contentId is trimmed with <> removed. contentLocation has its folding whitespace removed (RFC 2557 §4.4.2). disposition is lower case. transferEncoding is lower case and defaults to '7bit'.
   - `final class MimeEmailContentType { String type; String subtype; String get mediaType; Map<String, String> parameters; String? get charset; String? get boundary; static MimeEmailContentType parse(String? value); }`.
   - `final class MimeEmailHeaders { List<MimeEmailHeader> get list; String? operator [](String name); List<String> all(String name); String? decoded(String name); bool contains(String name); int get length; }`. operator [] returns the first raw unfolded value, matched case-insensitively. Also `final class MimeEmailHeader { String name; String value; }`.
   - `final class MimeEmailAddress { const MimeEmailAddress(this.address, {this.name}); String address; String? name; String get displayName; static List<MimeEmailAddress> parseList(String value); }`.
   - `final class MimeEmailInlinePart { String partPath; String? contentId; String? contentLocation; String mediaType; String? fileName; Uint8List bytes; bool isReferenced; }`.
   - `final class MimeEmailAttachment { String partPath; String? fileName; String get safeFileName; String mediaType; int size; Uint8List? bytes; String? contentId; bool isInline; MimeEmailAttachmentKind kind; }`. safeFileName is defined in item 11. size is the decoded length, estimated from the encoded length when the part was not decoded. bytes is null with decodeAttachments false. `enum MimeEmailAttachmentKind { file, message, calendar, signature }`.
   - `final class MimeEmailWarning { MimeEmailWarningKind kind; String partPath; MimeEmailLimit? limit; String? detail; }`. detail never contains message content. `enum MimeEmailWarningKind { malformedHeader, limitReached, missingBoundary, unterminatedMultipart, invalidTransferEncoding, unknownTransferEncoding, unknownCharset, invalidCharsetBytes, charsetMismatch, missingRelatedRoot, duplicateContentId, emptyHtmlBody, encrypted }`.
   Every class has value equality and hashCode (Uint8List compared with identical first, then listEquals, and hashed by length) and dartdoc. Privacy: toString prints only kinds, media types, part paths, counts and lengths. It never prints a subject, address, header value, file name, body text or bytes, because toString output ends up in logs and crash reports.
4. Header sections and RFC 2047 (RFC 5322, RFC 6532; api-i25: adjacent encoded words are not joined today). Use a linear hand-written scanner.
   Reading a header block:
   - Lines end in CRLF or a bare LF, and the block ends at the first empty line.
   - A leading mbox `From ` line (no colon in its first token, as in mbox exports and some saved .eml files) is skipped.
   - A folded line (starting with SP or HTAB) is unfolded by removing only the line break.
   - A line without a colon is skipped with a malformedHeader warning, as Thunderbird ignores it.
   - Names are trimmed and case-insensitive, and duplicates are kept in order.
   - Raw bytes are read as UTF-8 when valid (RFC 6532), otherwise with fallbackCharset.
   Decoding (subject and `decoded`):
   - RFC 2047 encoded words `=?charset[*lang]?B|Q?text?=` are decoded in unstructured text, and also inside quoted display names. That is non-standard, but Outlook writes it and Thunderbird and Gmail decode it.
   - Whitespace between adjacent encoded words is dropped (§6.2).
   - The bytes of consecutive words with the same charset are concatenated before charset decoding, so a UTF-8 or ISO-2022-JP character split across words decodes: `=?UTF-8?Q?caf=C3?= =?UTF-8?Q?=A9?=` gives `café`.
   - Q: `_` is a space and `=XX` is hex in either case. B: lenient base64, missing padding allowed. A word that cannot be decoded stays literally.
   - In the result, C0 controls (CR and LF included) and DEL become spaces and the text is trimmed, so a header cannot break a one-line UI.
   Addresses: `MimeEmailAddress.parseList` reads RFC 5322 address lists, including the obsolete forms real mail uses:
   - `Name <a@b>`, `"Last, First" <a@b>`, `a@b (Name)` and a bare `a@b`;
   - groups such as `undisclosed-recipients:;`, flattened;
   - comments nested at most 32 deep, handled without recursion;
   - encoded words in names.
   At most 1000 addresses are read per header. Malformed entries are skipped with a warning, and IDN domains are kept as written.
   Date: RFC 5322 §3.3 plus the obsolete forms. These are a missing weekday, 2-digit years (00-49 → 20xx, 50-99 → 19xx), 3-digit years (+1900), zones UT, GMT, Z, EST, EDT, CST, CDT, MST, MDT, PST and PDT, military zone letters (read as +0000), missing seconds and comments. The result is a UTC DateTime; anything else gives null.
   Message-ID, In-Reply-To and References give msg-ids without <> (at most 1000). List-Unsubscribe keeps the `<...>` URIs with the mailto, http or https scheme. `List-Unsubscribe-Post: List-Unsubscribe=One-Click` sets listUnsubscribeOneClick. The package never contacts any of these URLs.
5. Content-Type, Content-Disposition and RFC 2231 parameters (RFC 2045 §5, RFC 2183, RFC 2231; api-i25).
   MimeEmailContentType.parse:
   - type and subtype are lower case;
   - a missing value is text/plain; charset=us-ascii (RFC 2045 §5.2);
   - an invalid value (no slash) gives the same default plus a malformedHeader warning;
   - inside multipart/digest, a missing value is message/rfc822.
   Parameters:
   - values are a token or a quoted-string with backslash escapes;
   - RFC 822 comments `(...)` are skipped;
   - names are lower-cased, and the first occurrence wins.
   It is lenient, as Thunderbird and Chrome are:
   - a missing `;` between whitespace-separated parameters is accepted (`text/html charset=utf-8`);
   - unquoted values with `/`, `@` or `=` are accepted.
   RFC 2231:
   - `name*=charset'lang'%XX` is decoded;
   - continuations `name*0`, `name*1*` and so on are joined in index order, a gap ends the value, and encoded and plain sections may mix;
   - at most maxParameterSections sections are read; more truncate the value with limitReached;
   - the percent-decoded bytes are decoded with the declared charset, else with the item 8 fallback.
   RFC 2047 encoded words inside quoted `name` and `filename` values (written by Outlook and Gmail) are decoded too. fileName is the Content-Disposition filename, else the Content-Type name parameter. A disposition other than inline or attachment counts as attachment (RFC 2183 §2.8).
6. Multipart structure (RFC 2046). Boundary scanning works on bytes.
   Delimiters:
   - A delimiter is a line start, `--`, the boundary, optional LWSP and a line end. A close-delimiter has `--` after the boundary.
   - A longer token such as `--boundaryX` is not a delimiter.
   - The preamble and epilogue are ignored.
   - CRLF and LF are both accepted, and the line break before a delimiter belongs to the delimiter.
   Malformed multiparts:
   - A multipart without a boundary parameter (or with one longer than 256 bytes) becomes a leaf shown as text/plain, with a missingBoundary warning, as Thunderbird shows the raw text.
   - A missing close-delimiter keeps the parts up to the end, with an unterminatedMultipart warning.
   - A multipart with no parts is empty.
   - A Content-Transfer-Encoding other than 7bit, 8bit or binary on a multipart is ignored (RFC 2045 §6.4), with an invalidTransferEncoding warning.
   - Unknown multipart/* subtypes are read as mixed (§5.1.7), and multipart/parallel as mixed.
   Nesting and limits:
   - Each nested multipart is parsed within its parent's slice only, so an inner part that reuses an outer boundary cannot escape its parent.
   - Beyond maxDepth, the part is kept opaque and listed as an attachment (limitReached depth).
   - Beyond maxParts, no further parts are created (limitReached parts).
   - Recursion is bounded or replaced by iteration: 10,000 nested levels give no stack overflow.
   - Each byte is scanned at most once per nesting level.
7. Transfer encodings and per-part helpers for IMAP and JMAP hosts (api-i25).
   Transfer decoding never throws:
   - base64 follows RFC 2045 §6.8: characters outside the alphabet are ignored, missing padding is tolerated, and data after the `=` padding is ignored.
   - quoted-printable: soft breaks `=CRLF` and `=LF`; SP and HTAB at a line end are removed (rule 3); `=XX` is hex in either case; an invalid `=` is kept literally.
   - 7bit, 8bit and binary pass through unchanged.
   - x-uuencode and unknown encodings keep the bytes as they are, with an unknownTransferEncoding warning; a text part is still decoded as text.
   Public helpers, for clients that fetch single parts per BODYSTRUCTURE, as IMAP clients do:
   - `Uint8List decodeMimeEmailTransferEncoding(List<int> encoded, String? transferEncoding)`.
   - `String decodeMimeEmailText(List<int> bytes, {String? charset, String fallbackCharset = 'windows-1252', MimeEmailCharsets charsets = const MimeEmailCharsets()})`.
   - `String decodeMimeEmailHtml(List<int> bytes, {String? charset, String fallbackCharset = 'windows-1252', MimeEmailCharsets charsets = const MimeEmailCharsets()})`, the bytes API asked for in a11y-g11. A given charset wins. Without one: a BOM, then the WHATWG `<meta>` prescan of the first 1024 bytes (`<meta charset>`, or `http-equiv=content-type` with `content=...charset=`; comments skipped; a meta naming utf-16 means utf-8, as in WHATWG), then UTF-8 if the bytes are valid, else fallbackCharset.
   - `String decodeMimeEmailHeader(String value, {String fallbackCharset = 'windows-1252', MimeEmailCharsets charsets = const MimeEmailCharsets()})`, which applies item 4.
   For a text part, the MIME charset parameter wins over a `<meta>` in its HTML. Thunderbird and Gmail treat the MIME header as authoritative, as browsers do with the HTTP header.
8. Charsets (api-i25, a11y-i17).
   Registry API: `typedef MimeEmailCharsetDecoder = String Function(Uint8List bytes);` and `@immutable class MimeEmailCharsets { const MimeEmailCharsets({this.decoders = const {}}); final Map<String, MimeEmailCharsetDecoder> decoders; static String normalizeLabel(String label); static const List<String> builtIn; bool supports(String label); String? decode(List<int> bytes, String label); }`.
   - decoders holds extra or replacement decoders keyed by canonical name (for example 'x-mac-cyrillic' or 'gb18030'). They must not throw.
   - == compares the key sets and the identical functions.
   - normalizeLabel trims, lower-cases and strips an RFC 2231 `*lang`, then follows the WHATWG Encoding Standard label table:
     - us-ascii, ascii, iso-8859-1, latin1, l1, cp1252, cp819 and iso_8859-1 → windows-1252. Curly quotes and € in 0x80-0x9F then decode as in Chrome and Thunderbird; this fixes a11y-i17's C1 controls.
     - iso-8859-9 → windows-1254; iso-8859-11 and tis-620 → windows-874.
     - gb2312, gbk, x-gbk, chinese and gb_2312-80 → gbk.
     - ks_c_5601-1987, euc-kr, windows-949 and cp949 → euc-kr.
     - shift_jis, sjis, windows-31j, cp932, ms_kanji and x-sjis → shift_jis.
     - utf8 and unicode-1-1-utf-8 → utf-8; koi8, koi8_r and cskoi8r → koi8-r; koi8-ru → koi8-u; cp866 and 866 → ibm866.
     - big5-hkscs, cn-big5 and x-x-big5 → big5. iso-2022-jp keeps its name.
   Built-in decoders, at minimum:
   - utf-8 (lenient, BOM stripped); utf-16le, utf-16be and utf-16 (BOM);
   - windows-1250 to 1258 and windows-874;
   - iso-8859-2 to 8, 10, 13, 14, 15 and 16; koi8-r, koi8-u and ibm866;
   - gbk. gb18030 goes through it: its 4-byte sequences give U+FFFD plus invalidCharsetBytes unless the dependency decodes them.
   - big5, euc-kr, shift_jis and euc-jp;
   - iso-2022-jp, as an in-package WHATWG-style state machine: ESC ( B is ASCII; ESC ( J is JIS-Roman (0x5C → U+00A5, 0x7E → U+203E); ESC ( I is half-width katakana (0x21-0x5F → U+FF61-U+FF9F); ESC $ @ and ESC $ B are JIS X 0208, decoded through the EUC-JP table with each byte | 0x80; unknown escapes and invalid bytes give U+FFFD.
   Verify every table by name with one known code point, not by assuming the dependency's naming.
   Fallbacks:
   - Unsupported or unknown labels (utf-7, iso-2022-kr, iso-2022-cn, hz-gb-2312, x-unknown, empty): UTF-8 if the bytes are valid UTF-8, else fallbackCharset, with an unknownCharset warning.
   - A declared us-ascii or iso-8859-1 whose non-ASCII bytes are valid UTF-8 decodes as UTF-8, with a charsetMismatch warning. This mislabel is common.
   - fallbackCharset defaults to windows-1252, Thunderbird's Western default. Hosts may pass a locale-specific one such as windows-1251.
   Decoders never throw: dependency exceptions are caught and decoding falls back segment by segment, so one bad sequence costs one U+FFFD, not the whole part (invalidCharsetBytes warning). They run in linear time, and their output is no longer than their input.
9. Body selection, as WebView-based mail clients do (RFC 2046; api-i25 parts that are never collected).
   - Single-part message: text/html is the html body; text/plain (or no Content-Type) is the plain body; anything else is an attachment, with bodyKind none.
   - multipart/alternative:
     - It takes the last HTML-capable alternative: text/html, a multipart/related whose root is HTML, or a multipart/mixed holding HTML. Without one, the last text/plain.
     - text/x-amp-html (AMP needs scripts), text/watch-html, text/enriched and text/calendar are never chosen. A calendar part is listed as an attachment of kind calendar.
     - An HTML alternative that decodes to whitespace only falls back to plain text, with an emptyHtmlBody warning.
     - plainText always carries that group's text/plain alternative, for a "view plain text" switch.
   - multipart/related:
     - The root is the part whose Content-ID equals the normalized `start` parameter; if there is no such part, the first part, with a missingRelatedRoot warning.
     - Every other part becomes a MimeEmailInlinePart. A part that is neither referenced by cid nor has a Content-Location is also listed in attachments with isInline true, as Thunderbird lists unreferenced related images.
     - A duplicate Content-ID keeps the first part, with a duplicateContentId warning.
   - multipart/mixed: the displayable parts in order are:
     - multipart children;
     - text/html and text/plain parts with neither a filename nor an attachment disposition;
     - any text/html or text/plain part with an explicit inline disposition;
     - image/* parts with an explicit inline disposition (Apple Mail and iOS interleave text and photos this way).
     One displayable part is the body. With several, isComposedBody is true and the body is HTML built in order:
     - each HTML part's markup, concatenated verbatim (Chrome's parser merges the documents, as Apple Mail's WebView shows them);
     - each text/plain part as `<div style="white-space:pre-wrap">` plus its escaped text and `</div>`;
     - each image as `<div><img src="cid:ID" alt="ESCAPED-FILE-NAME" style="max-width:100%"></div>`, with a synthetic Content-ID when it has none.
     Every other part is an attachment.
   - multipart/signed: the first part is the content; the signature part is an attachment of kind signature; isSigned is set. Nothing is verified.
   - multipart/encrypted and application/pkcs7-mime: bodyKind none, isEncrypted, with an encrypted warning.
   - multipart/report: the first part is the body.
   - message/rfc822 and message/global parts are attachments of kind message, not parsed; a host may call parseMimeEmail on their bytes.
   - application/ms-tnef (winmail.dat) is an ordinary file attachment and is not decoded.
   - An image that the chosen HTML references through `cid:` is an inline part, even when it is marked `Content-Disposition: attachment` or sits outside a related group (as Outlook sends it). Such images are left out of attachments, as Gmail and Apple Mail do. The references come from a linear scan for `cid:` in the chosen HTML (percent-decoded, case-insensitive). On the bundled messages this set must equal `analyzeHtmlEmail(html).referencedContentIds`.
   - With decodeAttachments false, attachment bytes are null and size is estimated. That is enough for inbox lists.
10. Inline images through cid: and Content-Location (RFC 2392, RFC 2557). Class:
   - Declaration: `class MimeEmailImageResolver extends DefaultHtmlImageResolver { const MimeEmailImageResolver({this.contentIds = const {}, this.contentLocations = const {}, this.locationBase, ...the DefaultHtmlImageResolver parameters as super parameters}); final Map<String, String> contentIds; final Map<String, String> contentLocations; final Uri? locationBase; }`.
   - contentIds maps a lower-cased Content-ID to the canonical key in inlineAttachments. contentLocations maps a normalized location to that key. locationBase defaults to the related group's base.
   Factory method: `MimeEmailImageResolver MimeEmail.imageResolver({bool allowRemoteImages = false, HtmlRemoteImagePolicy? remoteImages, HtmlAttachmentLoader? attachmentLoader, Uri? baseUri, int maxInlineImageBytes = 5 * 1024 * 1024, int maxRemoteImageBytes = 8 * 1024 * 1024, int maxDecodedImageDimension = 8192, int maxDecodedImagePixels = 16 * 1024 * 1024, bool decodeAtLayoutSize = true})`. The defaults are DefaultHtmlImageResolver's. Its inlineAttachments map is built once per MimeEmail and is the same object on every call. It holds every inline part under its Content-ID, plus a synthetic `<n>.location@html-email-renderer-mime.invalid` key for a part that has only a Content-Location. So two calls with equal arguments give == resolvers, and the configs compare in O(1) (DefaultHtmlImageResolver._sameAttachments returns early for identical maps).
   resolveRequest and resolve (the mapping is idempotent):
   - `cid:` sources: the value is percent-decoded and <> stripped. An exact match is used, else a case-insensitive one through contentIds, and the request is passed to super as `cid:<canonical>` (HtmlImageRequest.copyWith(src:)).
   - Any other source is made absolute against request.documentBaseUri, else locationBase. locationBase is the Content-Location of the related group or its root when absolute. When nothing absolute exists, RFC 2557's `thismessage:/` pseudo-base is used so relative locations compare.
   - Comparison is after URI normalization: scheme and host lower-cased, default port dropped, dot segments removed, fragment dropped.
   - A match goes to super as the part's cid. A local part is served even while remote images are blocked and never causes a request, as in Thunderbird and Apple Mail.
   - No match goes to super unchanged, so the remote policy, trackers, private networks and the proxy apply.
   Inherited behaviour:
   - allowingRemoteImages is inherited: DefaultHtmlImageResolver's subclass path keeps these overrides, so HtmlEmailController.loadRemoteImages works.
   - cachesResolutions stays true.
   Bytes for saving and sharing:
   - loadBytes applies the same mapping, then sets fileName to the part's safeFileName. mimeType is the part's image/* type when sniffing found none.
   - == and hashCode are super's plus mapEquals of contentIds and contentLocations (returning early when identical) and locationBase. copyWith is overridden to return MimeEmailImageResolver.
   - `HtmlImageBytes? MimeEmail.inlineImageBytes(String src, {Uri? documentBaseUri})` is a synchronous lookup for viewers.
   Privacy: the resolver never fetches a Content-Location URL. analyzeHtmlEmail sees only HTML and still lists such URLs as remote resources. The README tells hosts to base "Show images" on the image report (HtmlImageReport.hasBlockedRemoteContent), as the example does.
11. Security and robustness (api-i25).
   - `MimeEmailAttachment.safeFileName`:
     - keeps the basename after the last `/` or `\`, and drops a drive prefix;
     - removes C0 and C1 controls;
     - removes bidi controls U+200E, U+200F, U+061C, U+202A-U+202E and U+2066-U+2069. Otherwise `invoice<U+202E>fdp.exe` displays as a PDF name; Thunderbird and Gmail neutralize these.
     - removes the characters `<>:"|?*`, and trailing dots and spaces;
     - prefixes Windows device names (CON, PRN, AUX, NUL, COM1-9, LPT1-9) with `_`;
     - limits the name to 128 UTF-16 units while keeping the extension;
     - gives 'attachment' when the result is empty.
     fileName keeps the raw decoded value for display only.
   - Composed HTML (item 9) escapes `& < > "` in text and attribute values, and creates only div and img elements.
   - The package does not sanitize HTML; HtmlEmailView does. The README says so.
   - Header display strings have their controls replaced (item 4).
   - No network and no file I/O anywhere in the package.
   - A deterministic fuzz test (fixed seed, 2,000 mutations of synthetic seed messages: byte flips, truncations, duplicated boundaries, deleted CRLFs) never throws anything but MimeEmailLimitException.
   - Pathological inputs finish in linear work, measured with debug counters rather than wall time: `@visibleForTesting static int debugBytesScanned` on the parser, reset per parse. The inputs are:
     - a 256 KiB Subject of 30,000 encoded words;
     - 10,000 nested multiparts;
     - 100,000 parts;
     - 1,000,000 header continuation lines;
     - `name*99999=`;
     - 100,000 nested comments in an address header;
     - every line `--` plus a longer boundary;
     - a 20 MiB single-line base64 body full of invalid characters;
     - a 20 MiB quoted-printable body ending in `=`.
12. View helpers and the format=flowed wiring (the "format=flowed parameters wired into HtmlEmailView.plainText" requirement). Declaration: `extension MimeEmailViews on MimeEmail { HtmlEmailView? toHtmlEmailView({Key? key, HtmlRenderConfig config = const HtmlRenderConfig(), HtmlEmailController? controller, HtmlQuotedTextController? quotedTextController, HtmlZoomController? zoomController, HtmlPlainTextStyle plainTextStyle = const HtmlPlainTextStyle(), bool preferPlainText = false}); SliverHtmlEmail? toSliverHtmlEmail({Key? key, HtmlRenderConfig config = const HtmlRenderConfig(), HtmlPlainTextStyle plainTextStyle = const HtmlPlainTextStyle(), bool preferPlainText = false, HtmlSliverKeepAlive keepAlive = HtmlSliverKeepAlive.none, double? estimatedExtent}); }`.
   - toHtmlEmailView: an HTML body gives `HtmlEmailView(html: html!, ...)`. A text body, or preferPlainText when plainText exists, gives `HtmlEmailView.plainText(plainText.text, format: plainText.format, delSp: plainText.delSp, style: plainTextStyle, ...)`. bodyKind none gives null.
   - format and delSp always come from `HtmlPlainTextFormat.fromContentType(<that part's own Content-Type value>)`, never from the top-level header. So a `text/plain; format=flowed; delsp=yes` part nested in multipart/alternative reflows, and a flowed parameter on another part does not leak.
   - Rebuilding with equal inputs builds no new message: the html string and plain text are the MimeEmail's own identical strings.
   - toSliverHtmlEmail: an HTML body gives `SliverHtmlEmail(html:)`. Plain text gives `SliverHtmlEmail.prepared(prepared: PreparedHtmlEmail.fromParsed(parsePlainTextEmail(text, format:, delSp:, style:, maxCharacters: config.maxHtmlCharacters, maxDomNodes: config.maxDomNodes)))`. The prepared result is cached in an Expando keyed by the MimeEmail, per (style, limits), so every build passes the identical PreparedHtmlEmail and the sliver does not start a new message on each build.
   - An HtmlContentLimitException from parsePlainTextEmail is cached too and passed through `SliverHtmlEmail.future` with an already-failed future, so the sliver's own content-limit handling shows it, as HtmlEmailView.plainText does.
   - If the sliver-controller lane adds a plain-text sliver constructor, the integrator may switch to it (notes).
13. Package README and CHANGELOG. Every public member has dartdoc. README sections:
   - what the package does, and that MIME stays out of the core package;
   - installation (path dependency until it is published);
   - quick start: read with readMimeEmailBytes or parseMimeEmailStream, parse with parseMimeEmailInBackground, build a config ONCE outside build() with `imageResolver: email.imageResolver()`, then render `email.toHtmlEmailView(config: config, controller: controller)`;
   - the body selection rules (item 9);
   - the charset table and fallbacks;
   - inline images, cid and Content-Location, and why "Show images" should follow the image report;
   - attachments and safeFileName;
   - limits, warnings and errors;
   - IMAP, JMAP and Gmail API use (fromBodies, and decodeMimeEmailTransferEncoding plus decodeMimeEmailText per BODYSTRUCTURE part);
   - security: no DKIM/DMARC/S-MIME verification, so do not pass an unverified From as HtmlRemoteImagePolicy.sender; the HTML is sanitized by the view, not here;
   - third-party licences: charset Apache-2.0, enough_convert MPL-2.0.
   All README examples use synthetic addresses (example.com, .example, .test).
14. Example app structure and config ownership (api-i23 remaining part). Already done: the demo caches its config in state (`_renderConfig` and `_configInputs` in email_demo_widget.dart), and HtmlRenderConfig has value equality. Still open: it remounts HtmlEmailView with `ValueKey('...-$_allowRemoteImages')` on every image consent and message switch, and it uses no HtmlEmailController.
   Dependencies: example/pubspec.yaml adds `html_email_renderer_mime: {path: ../packages/html_email_renderer_mime}`. Keep file_picker 10.3.10 and desktop_drop; add no url_launcher and no other plugin.
   Layout under example/lib:
   - main.dart: FlutterHtmlDemoApp. It keeps ThemeMode switching and adds highContrastTheme and highContrastDarkTheme. A MaterialApp.builder applies the settings' text scale, high contrast and app direction (item 26).
   - demo/demo_settings.dart, demo/demo_mailbox.dart, demo/demo_messages.dart, demo/demo_images.dart, demo/inbox_page.dart, demo/message_page.dart, demo/find_bar.dart, demo/analysis_sheet.dart, demo/report_sheet.dart, demo/interaction_sheets.dart, demo/capture_dialog.dart, demo/thread_page.dart.
   - demo/email_input.dart: file input through the package (item 29).
   - demo/eml_message.dart: kept (item 31).
   - email_demo_widget.dart and sample_emails.dart are removed; their samples move into the mailbox, and their screen becomes the inbox and the reader.
   Rules:
   - Every HtmlRenderConfig is created in State from a record of its inputs (message identity, image policy, settings) and reused while the inputs are equal, never in build.
   - Callbacks are method tear-offs, which configs compare by presence.
   - There is no key on HtmlEmailView. A message switch, image consent, theme change or settings change updates the same mounted view.
   - Each reader creates one HtmlEmailController in initState and disposes it in dispose. On opening another message it calls `controller.zoom.reset()`, because the controller's zoom is documented as not reset for a new message, and Gmail resets zoom per message.
15. Bundled synthetic mailbox (synthetic content only).
   Format:
   - demo/demo_messages.dart holds every message as an ASCII-only raw .eml string constant. Non-ASCII bytes appear only inside base64 or quoted-printable, or as the ESC sequences of 7-bit ISO-2022-JP.
   - Expected decoded text in tests is written with \u escapes, as eml_message_test does.
   - Encoded bytes may be produced with a throwaway local script (for example Python's codecs), which is not committed.
   - Only example.com, *.example and *.test domains, and fictional people (Ada Example, Bo Sample and so on).
   Messages:
   - (a) "Welcome aboard": multipart/alternative, quoted-printable UTF-8 text and HTML with an emoji (today's _basic).
   - (b) A newsletter:
     - remote images at https://img.demo.example/... and a 1x1 tracking pixel at https://track.demo.example/open.gif;
     - a hidden preheader;
     - List-Unsubscribe with One-Click;
     - a deceptive link whose text is https://accounts.example.com and whose href is https://login.phish.test/...;
     - a table of contents with `#section` fragment links.
   - (c) A Gmail-style reply with .gmail_quote, .gmail_attr and .gmail_signature.
   - (d) An Outlook-style reply:
     - #divRplyFwdMsg after an hr, plus a border-top separator variant;
     - multipart/related with a cid: logo whose part says `Content-Disposition: attachment` (the Outlook quirk);
     - a remote image inside the quoted part.
   - (e) An Apple Mail reply with blockquote type=cite. Its related image is referenced only by Content-Location: a relative `logo.png` and an absolute https URL.
   - (f) An iOS-style multipart/mixed of html, an inline image, then html.
   - (g) A format=flowed; delsp=yes plain-text reply with:
     - three quote levels;
     - a space-stuffed " From";
     - a long URL;
     - a `-- ` signature.
   - (h) A format=fixed KOI8-R Russian plain-text message in base64, with a KOI8-R encoded-word subject.
   - (i) An ISO-2022-JP Japanese HTML message, 7bit, with an ISO-2022-JP encoded-word subject.
   - (j) A right-to-left Hebrew HTML message in windows-1255 quoted-printable, with dir="rtl" and an English quote.
   - (k) The existing author-dark-theme, tables, lists, styled and sanitization samples, as HTML parts.
   - (l) Attachments:
     - a tiny synthetic application/pdf file;
     - a text/calendar invite;
     - a forwarded message/rfc822;
     - an RFC 2231 UTF-8 continued filename;
     - a filename containing U+202E, for the safeFileName demo.
   - (m) A long digest generated at load: 300 sections with headings, text and img.demo.example images.
   - (n) A 4-message thread (two HTML, one flowed plain text, one HTML with a quote) linked by Message-ID, In-Reply-To and References.
   Images: demo/demo_images.dart holds a handful of tiny synthetic PNGs (each ≤ 2 KB, solid colours or simple shapes) as base64. They serve both as the cid parts and as the entries of `class DemoImageByteCache extends HtmlImageByteCache`. Its read returns the bytes for an exact img.demo.example URL, else null; write is a no-op. One `const demoImageCache = DemoImageByteCache()` is used, so the policies holding it stay ==.
   Loading:
   - `DemoMailbox.load()` parses all messages with parseMimeEmailInBackground and analyses each body once off the UI thread: analyzeHtmlEmailInIsolate for HTML, and for plain text analyzeParsedEmail(parsePlainTextEmail(...)) inside the same background task.
   - It shows a progress indicator meanwhile and keeps the results in DemoMailboxEntry objects.
   - `DemoMailbox.loadSync()` serves tests.
   - Threads group by References and In-Reply-To, else by subject without Re:/Fwd:/AW:/SV: prefixes.
16. Inbox (message list). InboxPage lists the messages newest first. Each row shows:
   - the sender's display name and the subject;
   - a one-line preview from the cached analysis previewText;
   - the date (time for today, else the day);
   - icons for attachments, blocked remote content (analysis.hasRemoteContent), likely trackers (likelyTrackerCount > 0) and thread size. A thread is one row.
   Untrusted strings (names, subjects, previews) are wrapped in Unicode isolates (U+2068 ... U+2069), as Gmail and Apple Mail isolate them. So a right-to-left name, or a U+202E in a subject, cannot reorder the rest of the row.
   Each row is one semantics node (MergeSemantics) whose label reads the sender, subject, date and "2 attachments". The icons have tooltips, so no information is colour-only.
   Below 840 logical px wide, the list pushes a reader page. At 840 and above it is a two-pane master-detail view, with the list 360 wide and the reader beside it, as Outlook and Thunderbird look on desktop. The app bar keeps "Open .eml / .html file" and "Toggle app theme" (tooltip unchanged) and adds "Settings".
17. Reader.
   MessagePage shows, in order:
   - a header: the subject, From with its address, To and Cc, and the date;
   - an "Unsubscribe" chip when listUnsubscribe is set. It only shows the targets in a sheet; the demo never contacts them.
   - attachment chips: safeFileName, a human-readable size and a kind icon. A tap shows details; nothing is written to disk.
   - the image banner (item 18);
   - the body, built by `entry.mime.toHtmlEmailView(config: _config, controller: _controller, plainTextStyle: _plainStyle, preferPlainText: _showPlainText)` inside a Scrollbar and a SingleChildScrollView. The controller reveals find matches and fragments through it.
   The app bar keeps today's controls, so the app and message themes still switch separately (color_mode_test):
   - "Toggle app theme" (tooltip unchanged);
   - the message colour dropdown (key 'message-color-mode'; Auto, Original and Dark → HtmlRenderConfig.colorMode).
   Settings: DemoSettings is a ChangeNotifier in an InheritedNotifier above MaterialApp, in memory only. It holds:
   - message colours;
   - overflow: HtmlOverflowStrategy fitToWidth (default), clip, horizontalScroll or scrollableBlocks;
   - quoted text mode and fold signatures;
   - monospace plain text;
   - load remote images automatically;
   - zoom enabled;
   - text size, high contrast and app direction.
   Each setting is a config input (item 14).
18. "Show images" through the controller (the wave-4 controller lane's deferred api-i23 follow-up; widget-g13 shown in the app).
   - Remote images start blocked, the privacy default of Gmail, Apple Mail and Thunderbird.
   - A MaterialBanner reads "Images are hidden to protect your privacy" and offers "Show images". It is visible while `imageReport.hasBlockedRemoteContent && !_controller.remoteImagesLoaded`. imageReport comes from HtmlRenderConfig.onImageReport, kept in a ValueNotifier. The analysis would also count local Content-Location images, which the report does not.
   - "Show images" calls `_controller.loadRemoteImages()`: no new config, no key, and zoom, scroll, selection and an active find are kept. The blocked-image placeholder keeps today's blockedImageInfoBuilder design and does the same on tap; today it calls setState and remounts the view.
   - After consent the banner says "N tracking images blocked", from imageReport.blockedTrackers. skipTrackers stays on.
   - When imageReport.failedImages > 0, a "Retry images (n)" action calls `_controller.retryFailedImages()`.
   - For bundled messages only, "Always for <sender>" switches that message's config to `HtmlRemoteImagePolicy(mode: HtmlRemoteImageMode.allowListed, trustedSenders: {address}, sender: address, byteCache: demoImageCache)`. It is not offered for opened files: the package does not verify DKIM or DMARC, and a forged From would unlock a trusted sender's images (HtmlRemoteImagePolicy.sender docs).
   - The setting "Load remote images automatically" uses `HtmlRemoteImagePolicy.allowAll.copyWith(byteCache: demoImageCache)`, with trackers still skipped.
   - Bundled remote images come from DemoImageByteCache, which the transport reads before opening any connection (image_fetcher_io.dart `_start`). So the demo shows them without network. Cache misses (images in opened files) are fetched normally after consent.
19. Find in message (the HtmlEmailController.find part of the same deferred api-i23 follow-up). Opening and closing:
   - FindBar sits under the reader's app bar. A search action or Ctrl+F / Cmd+F opens it (Shortcuts and Actions on the reader).
   - Esc or the close button closes it. Closing calls clearFind.
   The bar:
   - A TextField labelled "Find in message", autofocused, calls `_controller.find(query, caseSensitive:, wholeWord:)` on every change. The controller supersedes older calls.
   - A result label reads "3 of 12" (currentIndex + 1 of matchCount; "10000+" when isTruncated) or "No matches".
   - Previous and next buttons call findPrevious and findNext. Enter and F3 go to the next match, Shift+Enter and Shift+F3 to the previous, as in Chrome.
   - "Match case" and "Whole word" toggle buttons.
   - Highlight colours come from the theme through `_controller.highlightStyle = HtmlFindHighlightStyle(...)`, readable in dark mode.
   Folded text and message switches:
   - Folded quotes are not searched. The controller documents this, and Gmail's find skips trimmed content too.
   - When a find has no match and `_controller.quotedText.hasCollapsedSections`, the bar offers "Search quoted text". It calls quotedText.expandAll() and repeats the find after the next frame, as the wave-4 integration notes require.
   - A message switch resets the controller's find. An open bar runs its query again after the new message's first layout.
   The result label is in `Semantics(liveRegion: true)`, so TalkBack and VoiceOver announce the count, as Chrome's find bar does.
20. Quoted-text folding (the wave-4 quotes-plaintext "Example app" deferral). Configuration:
   - Every reader config sets `quotedText: HtmlQuotedTextConfig(collapse: settings.quoteCollapse, collapseSignatures: settings.collapseSignatures)`.
   - The "Quoted text" setting offers Trimmed (HtmlQuoteCollapse.trailing, the default), All and Never, plus a "Fold signatures" switch.
   The overflow menu has "Show quoted text" and "Hide quoted text", which call `_controller.quotedText.expandAll()` and `collapseAll()`. A ListenableBuilder on `_controller.quotedText` enables them from hasCollapsedSections and sections.
   Behaviour on the samples:
   - The Gmail, Outlook, Apple and plain-text replies show the Gmail "•••" toggle.
   - The Outlook sample shows that folded content costs nothing: its quoted remote image enters the image report only after the fold is expanded.
   - Expansion survives theme, width and settings changes of the same message.
21. Plain-text bodies (api-g5 follow-up; the quotes-plaintext deferral "format and delsp taken from the MIME part").
   - Plain-text messages render through toHtmlEmailView, that is HtmlEmailView.plainText with format and delSp from that part's Content-Type.
   - A message with both alternatives offers a "Plain text" toggle (preferPlainText), like Thunderbird's View > Message Body As. The view treats the switch as a new message, so its fold state and colour decision reset.
   - "Monospace plain text" switches between two const HtmlPlainTextStyle values held in state, with `monospace: true` for the second.
   On the flowed sample (g):
   - it reflows to the width, with no 72-column hard breaks;
   - its quote levels have coloured bars;
   - its signature is dimmed;
   - its long URL wraps.
   Folding, find, zoom, select-all and copy, and dark mode work as for HTML.
22. Analysis panel (analyzeHtmlEmail).
   An "About this message" action opens a sheet with the cached HtmlEmailAnalysis (item 15; nothing is computed in build):
   - preheader and previewText;
   - remoteResourceCount and the hosts;
   - likelyTrackerCount, with the HtmlResourceReferences flagged isLikelyTracker and their trackerSignals;
   - links (HtmlEmailLink): text, resolvedUri, and flags for isHidden, wrapsImage, isInQuote and info.isDeceptive ("shows accounts.example.com, opens login.phish.test");
   - quotedSections and signatures;
   - colorScheme (declared, supportsDark, onlyLight);
   - unsupportedFeatures and warnings;
   - facts.declaredCharset.
   A MIME section shows, from the MimeEmail:
   - bodyKind and the body charset;
   - the part tree (path, media type, transfer encoding and encoded size);
   - inline parts and attachments;
   - the List-Unsubscribe targets;
   - the isSigned and isEncrypted flags;
   - the MimeEmailWarnings.
   Everything is local; the sheet fetches nothing.
23. Render report. The reader keeps `HtmlRenderConfig.onRenderReport` and `onImageReport` results in ValueNotifiers. They arrive after the frame, so they never cause setState during build. A "Render report" sheet shows:
   - outcome, contentSize, layoutWidth, fitScale, naturalWidth and nodeCount;
   - limitsApplied and limitException;
   - timings: parse, build and layout in ms;
   - colorDecision: treatment, reason, authorSupportsDark and canvasColor;
   - the image report: loaded, pending, failed, blocked images and backgrounds, blockedTrackers, blockedHosts, missingAttachments and decodedBytes.
   The counts update live while images load. A mailbox message with a cid: reference whose part is missing shows up in missingAttachments.
24. Link and image interactions (api-g2 and img-g5, done in wave 4, shown in the app).
   Links:
   - `links: HtmlLinkCallbacks(onTap:, onLongPress:, onSecondaryTap:, onHover:)`.
   - A tap opens a link sheet: the url and host, a red warning for isDeceptive, and for mailto: (HtmlMailtoInfo) and tel: (HtmlTelInfo) their parsed fields. It offers "Copy link" (Clipboard).
   - "Open" only shows a SnackBar ("Opening links is disabled in the demo"), because the example adds no url_launcher.
   - A long press or secondary tap opens a context menu with "Copy link address".
   - onHover shows the target URL in a small status bubble at the bottom-left on desktop, like Chrome's status bubble.
   - Fragment links scroll inside the message (followFragmentLinks default; sample (b) has a table of contents).
   Images:
   - `onImageInfoTap` opens a viewer. It loads `resolveHtmlImageBytes(info, resolver: _config.imageResolver)` and shows Image.memory inside an InteractiveViewer, with the file name, MIME type and size.
   - For a cid or Content-Location image, the file name comes from the MIME part (item 10).
   - A blocked image returns null, and the viewer says the image is blocked.
   - `onImageLongPress` and `onImageSecondaryTap` open a sheet with "View image" and "Copy image address".
25. Zoom. The setting "Zoom" (default on) sets `zoom: const HtmlZoomConfig(maxScale: 4)`.
   - On touch: pinch, and double-tap to 2x.
   - On all platforms: the reader toolbar has "Zoom out", "Zoom in" and "Reset zoom" buttons that call `_controller.zoom.zoomTo(scale / 1.25)`, `zoomTo(scale * 1.25)` (clamped by the config) and `reset()`. A percentage label listens to `_controller.zoom`.
   - On desktop, the inputs added by the stage-1 zoom-desktop lane (Ctrl+wheel, trackpad pinch, Ctrl+= / Ctrl+- / Ctrl+0) are enabled through its merged public config. Take the names from the merged code and `.changes/w5-zoom-desktop.md`, and show a one-line hint.
   - Opening another message resets the zoom (item 14).
26. Accessibility (shown in the app; the stage-1 a11y lane's features enabled through their merged public API).
   - Text size: settings offer 100 %, 130 % and 200 %, applied in MaterialApp.builder with `MediaQuery.copyWith(textScaler: TextScaler.linear(s))`. The message scales with it, and the example's own chrome must not overflow at 200 % on a 390 px wide screen.
   - High contrast: overrides MediaQuery.highContrast and switches to highContrastTheme. If the a11y lane merged the high-contrast contrast floor (a11y-g14, contrast half), the message follows it.
   - App direction: Directionality RTL for the chrome. Messages keep their own direction: sample (j) renders right-to-left with its quote bar and toggle on the right.
   - CJK (i) and Cyrillic (h) samples show decoded text, never mojibake.
   - Every icon button has a tooltip and a semantics label; tap targets are at least 48x48; focus is visible.
   - All actions are reachable by keyboard: Tab order is app bar, then banner, then message. Message links are focusable if the a11y lane landed keyboard link focus (a11y-g1).
   - The find count is announced (item 19).
   - Inbox rows read as one sentence (item 16).
   - Take any a11y config names from the merged code and `.changes/w5-a11y.md`. The example imports no src/.
27. Capture and copy.
   - Overflow menu "Capture as images": `_controller.captureImages(pixelRatio: MediaQuery.devicePixelRatioOf(context))` opens a dialog listing the tiles (RawImage) with their sizes. Nothing is saved: hand the images to a package such as `printing` for a PDF. The dialog disposes every ui.Image when it closes.
   - "Copy all text": `_controller.selectAll()` then `_controller.copySelection()`, with a SnackBar showing the copied length.
   - Hosts without selection can use `Clipboard.setData(ClipboardData(text: _controller.plainText))`.
28. Threads and long messages with slivers.
   ThreadPage shows a thread as one `CustomScrollView` inside a `SelectionArea`. For each message (ordered by date):
   - a SliverToBoxAdapter header (sender, date, preview);
   - the body, as `entry.mime.toSliverHtmlEmail(config: <that message's config>)` for expanded messages.
   Older messages start collapsed to their header with a one-line preview, and the newest is expanded, as in Gmail. Tapping a header toggles it. The plain-text message in the thread uses the cached prepared document (item 12), so rebuilds keep it.
   Slivers take no controller in wave 4:
   - Per-message image consent on a sliver switches that message's config to an allowing policy, with the byteCache kept. That is the documented sliver fallback.
   - The thread page has no find bar until the sliver-controller lane's API is merged (notes).
   - The thread's configs set quotedText, so folds appear in slivers as soon as that lane lands.
   The long digest (m) opens with "Open in scroll view" in `HtmlEmailScrollView(html:, config:, header: <message header>)`, showing lazily built chunks and image decoding by visibility.
29. Opening files (api-i25: the example now decodes through the package).
   Sources:
   - The picker accepts eml, html, htm and txt.
   - Drag and drop is enabled on Windows, macOS and Linux (desktop_drop). Today `_canDropFiles` is Windows only.
   - The Android intent bridge.
   Decoding:
   - `decodeEmailFile((String name, Uint8List bytes))` now returns a DemoMailboxEntry, still off the UI isolate (compute).
   - .eml goes through `parseMimeEmail(bytes, options: const MimeEmailParseOptions(maxMessageBytes: maxEmailInputBytes))`.
   - .html and .htm go through `decodeMimeEmailHtml(bytes)` (BOM, meta charset, UTF-8, windows-1252), wrapped with `MimeEmail.fromBodies(html:)`.
   - .txt goes through `decodeMimeEmailText(bytes)`, wrapped with `MimeEmail.fromBodies(plainText:)`.
   - maxEmailInputBytes stays 20 MiB, equal to MainActivity's maxInputBytes.
   - Streams are read with `readMimeEmailBytes(stream, maxBytes: maxEmailInputBytes)`.
   - A MimeEmailLimitException shows "File is too large to render safely".
   Behaviour kept and added:
   - The `_loadRevision` guard stays: a later load supersedes an earlier parse that is still running.
   - An opened file appears at the top of the inbox as "Opened file" for the session and opens in the reader.
   - Opened files are untrusted: no "Always for <sender>".
   - macOS: add `com.apple.security.files.user-selected.read-only` to both DebugProfile.entitlements and Release.entitlements. Without it, the sandboxed app cannot read picked files. network.client is already present.
30. Android accepts content:// URIs only (api-i24).
   - MainActivity.readIntent accepts only `content` URIs, through a new pure function in EmailInput.kt: `internal fun isAcceptedEmailUriScheme(scheme: String?): Boolean`, true only for "content", compared case-insensitively.
   - Any other scheme returns `mapOf("error" to "Only files shared by another app can be opened")`, which Dart already shows as a toast. A malicious app's `file:///data/data/<pkg>/...` VIEW intent can then no longer make the demo read its own private files.
   - AndroidManifest.xml drops `<data android:scheme="file"/>` from the extension intent filter. The message/rfc822 filters are unchanged.
   - Android 7+ forbids sharing file:// URIs between apps, so real senders use content:// already.
   - Tests in EmailInputTest.kt: "content" and "CONTENT" accepted; "file", "http", "" and null rejected.
31. Keep EmlMessage for the private lab (contract with ci-lab and later lab work; real-mail-lab-i9).
   - example/lib/demo/eml_message.dart stays at its path, self-contained (dart:convert and dart:typed_data only), with unchanged behaviour: EmlMessage.parse, html, text, inlineImages, subject and renderableHtml.
   - The reason: .local-email-lab/src/runner.mjs (EML_PARSER = 'example/lib/demo/eml_message.dart') vendors it into the private runner, so a change would shift the lab's native input.
   - The only edit allowed is a header comment: "Kept only for the private parity lab, which vendors this file. It is not used by the app; do not copy it: use package:html_email_renderer_mime." The changed bytes only rebuild the runner once.
   - The app no longer imports it. example/test/eml_message_test.dart stays unchanged and passes.
32. Example README and release note.
   - NEW example/README.md (short): how to run on each platform; what each screen demonstrates (inbox, reader, find, images, folding, plain text, panels, zoom, a11y settings, capture, threads, file opening); that every bundled message is synthetic and that images come from a local byte cache; how the example uses html_email_renderer_mime.
   - NEW .changes/w5-example-mime.md, in the style of earlier waves:
     - New: the companion package and its API;
     - Changed: the example is rebuilt, and Android accepts only content:// (a breaking change for the demo);
     - Kept: EmlMessage, for the lab;
     - Limits: no find bar on sliver threads until sliver-controller; no S/MIME, PGP, DKIM or TNEF; gb18030 4-byte sequences.
33. Tests (synthetic content only; no network: every widget test runs inside HttpOverrides.runZoned and IOOverrides.runZoned that count, then fail on, any HttpClient creation or socketConnect).
   packages/html_email_renderer_mime/test/:
   - headers_test.dart:
     - unfolding, the mbox From line and malformed lines;
     - RFC 2047 B and Q, `_`, adjacent words joined, a UTF-8 character split across words, and an ISO-2022-JP word (`=?ISO-2022-JP?B?GyRCJUYlOSVIGyhC?=` → テスト);
     - an invalid word kept literally, CR and LF replaced, and raw UTF-8 headers;
     - address lists with groups, comments, quoted names and encoded names;
     - dates in modern and obsolete forms, and null for invalid ones;
     - msg-ids and List-Unsubscribe.
   - content_type_test.dart: defaults, quoting, comments, a missing `;`, RFC 2231 continuations with a charset and a section cap, and encoded words in filenames.
   - transfer_encoding_test.dart: lenient base64, quoted-printable soft breaks, trailing whitespace and invalid escapes, 8bit and binary, and unknown encodings.
   - charset_test.dart:
     - label normalization;
     - one vector per built-in charset: windows-1252 0x93/0x94/0x80; iso-8859-1 decoded as windows-1252; windows-1251 and KOI8-R Привет; KOI8-U і; ibm866; iso-8859-2 and windows-1250 ą; iso-8859-7 α; iso-8859-15 €; windows-1255 ש; Shift_JIS, EUC-JP and ISO-2022-JP テスト; GBK and Big5 中文; EUC-KR 한글; UTF-16 with a BOM;
     - invalid bytes give U+FFFD and never throw; the unknown-label fallback; the us-ascii mislabel;
     - the HTML BOM and meta prescan; and that the MIME parameter beats the meta.
   - structure_test.dart:
     - LF-only messages, preamble and epilogue;
     - a boundary-prefix line that is not a delimiter;
     - a missing boundary, an unterminated multipart, and an inner part reusing an outer boundary;
     - digest defaults;
     - IMAP part paths.
   - body_selection_test.dart:
     - alternative order;
     - AMP, watch-html and calendar never chosen;
     - the empty-HTML fallback;
     - the related root through start, and missingRelatedRoot;
     - the Apple mixed composition, with escaping;
     - a referenced cid image under disposition attachment;
     - unreferenced related parts listed as inline attachments;
     - signed, encrypted, report and rfc822 parts;
     - the referenced cid set equal to analyzeHtmlEmail(html).referencedContentIds;
     - decodeAttachments false.
   - resolver_test.dart:
     - cid exact and case-insensitive;
     - Content-Location absolute, relative to thismessage:/, and through the related base;
     - no match still blocked as remote;
     - a local part served while remote images are blocked, with zero connections;
     - allowingRemoteImages keeps the mapping;
     - loadBytes and resolveHtmlImageBytes return the part's safe file name;
     - ==, hashCode, copyWith, and the identical map across imageResolver calls;
     - a widget test: HtmlEmailView with message (e) shows both images and opens no socket.
   - view_helpers_test.dart:
     - toHtmlEmailView gives html or plainText;
     - format and delSp come from the nested part, and a top-level flowed parameter is ignored;
     - preferPlainText;
     - toSliverHtmlEmail returns an identical PreparedHtmlEmail across builds;
     - the content-limit path;
     - parent rebuilds keep HtmlEmailView.debugDocumentBuildCount unchanged.
   - limits_test.dart:
     - every limit and its warning;
     - readMimeEmailBytes cancels before later chunks, and accepts empty and exact-size streams;
     - parseMimeEmailStream;
     - the pathological inputs of item 11, using debugBytesScanned for linearity (doubling the input at most doubles the count, plus a constant).
   - robustness_test.dart: the seeded fuzz of item 11.
   - model_test.dart:
     - equality and hashCode of every class;
     - toString holds no subject, address, file name or body text;
     - parseMimeEmailInBackground == parseMimeEmail;
     - safeFileName cases: traversal, RLO, device names, length, empty.
   example/test/:
   - mailbox_test.dart:
     - every bundled message parses with only its expected warnings and the expected body kind;
     - the KOI8-R, ISO-2022-JP and windows-1255 subjects and bodies decode to the expected \u strings;
     - every URL in the bundle uses only example.com, .example or .test hosts;
     - every img.demo.example URL is in DemoImageByteCache.
   - inbox_test.dart: rows, merged semantics labels, bidi isolates, and the layouts at 390x844 (push) and 1280x800 (two panes).
   - reader_test.dart:
     - opening messages reuses the same HtmlEmailView State (tester.state identity), and debugDocumentBuildCount grows by exactly one per new message;
     - the config stays == across unrelated setState calls (the drag overlay, the settings sheet);
     - zoom resets on a message switch.
   - show_images_test.dart:
     - banner visibility;
     - loadRemoteImages loads from the byte cache: imageReport.loadedImages grows (tester.runAsync), debugDocumentBuildCount is unchanged on the light/Original path, and connections stay at zero;
     - the tracker stays blocked;
     - retry;
     - "Always for <sender>" offered only for bundled messages.
   - find_bar_test.dart:
     - Ctrl+F opens and the field gets focus;
     - typing gives "N of M";
     - Enter, Shift+Enter, F3 and Shift+F3;
     - the case and whole-word toggles;
     - Esc clears;
     - "Search quoted text" expands and finds;
     - the liveRegion semantics.
   - quotes_plaintext_test.dart:
     - Gmail and Outlook samples fold, and expandAll and collapseAll work;
     - the Outlook quoted image is requested only after expansion (image report);
     - the flowed sample: `_controller.plainText` equals the decoded text, and a select-all copy has no soft breaks or `>` markers;
     - the "Plain text" toggle and monospace.
   - panels_test.dart:
     - the analysis sheet lists the deceptive link, one tracker, the preheader and the MIME part tree;
     - the report sheet shows the outcome and image counts.
   - interactions_test.dart:
     - the link sheet, with mailto parsed;
     - the image viewer shows the cid image's bytes and file name.
   - zoom_capture_test.dart:
     - the zoom buttons change `_controller.zoom.scale` (1.25) and reset to 1;
     - captureImages (runAsync) returns at least one tile as wide as the message, and the dialog disposes them (ui.Image.debugDisposed).
   - thread_test.dart:
     - one CustomScrollView in a SelectionArea with a SliverHtmlEmail per expanded message;
     - toggling a header;
     - the plain-text sliver's prepared instance stays identical across rebuilds;
     - scrolling to the end builds the last message;
     - HtmlEmailScrollView for the digest;
     - no exceptions and no network.
   - file_input_test.dart (replaces email_input_test.dart):
     - .eml, .html (a windows-1251 meta-charset page decodes Cyrillic) and .txt;
     - a size-limit error;
     - the revision guard: two loads where the first finishes last.
   - a11y_test.dart:
     - meetsGuideline(labeledTapTargetGuideline) and androidTapTargetGuideline on the inbox, and on the reader toolbar and find bar with a link-free message;
     - 200 % text at 390 px gives no overflow;
     - the RTL app direction;
     - the high-contrast theme applied.
   - color_mode_test.dart, adapted: open a message first, then switch the app and message themes separately.
   - eml_message_test.dart, unchanged.
   example/android/app/src/test/.../EmailInputTest.kt: the scheme tests of item 30.
   Verification:
   - in packages/html_email_renderer_mime and in example: `flutter pub get`, `dart format --output=none --set-exit-if-changed .` (example: lib and test), `flutter analyze` and `flutter test`, all clean;
   - `./gradlew :app:testDebugUnitTest` in example/android if an Android SDK is present;
   - at the root: `flutter analyze` clean with the package's pub get done, and `flutter test` with unchanged results (this lane changes no root file);
   - delete every probe before finishing.
Cross-lane notes from the spec author (where they disagree with the BINDING CONTRACTS in the NOTE, the contracts win): 1. Lab contract (ci-lab, stage 1, and later lab work):
- example/lib/demo/eml_message.dart stays self-contained and behaviour-identical (item 31). The private runner vendors it: .local-email-lab/src/runner.mjs has `EML_PARSER = 'example/lib/demo/eml_message.dart'` and syncEmlParser.
- The example app no longer imports it.
- Moving the lab's native input to package:html_email_renderer_mime, or to HtmlEmailView.plainText (real-mail-lab-i9), is lab work and not part of this lane.
- The runner does not depend on the new package, so the lab keeps building.

2. Root and CI additions the integrator must apply (this lane does not own these files):
- Root analysis_options.yaml: add `- packages/**` to analyzer.exclude, like example/**. Otherwise the CI step `flutter analyze --no-pub` at the root analyzes packages/html_email_renderer_mime without its package_config and fails.
- .github/workflows/ci.yml verify job: in packages/html_email_renderer_mime, run `flutter pub get`, `dart format --output=none --set-exit-if-changed lib test`, `flutter analyze --no-pub` and `flutter test --no-pub`.
- The example's pub get now resolves charset ^2.0.1 and enough_convert ^1.7.1 from pub.dev, so CI and local runs need network once.
- The android job already runs example/android's Kotlin unit tests, which now cover the content:// rule.
- For release (wave 6): add `packages/` to the root .pubignore, so the flutter_native_html / html_email_renderer archive does not ship the companion package.

3. Public API only, no lib/ edits. The package and the example rely on these facts. If a stage-1 lane changed any of them, adapt to the merged API. If a needed hook is missing, report it; do not edit lib/.
- DefaultHtmlImageResolver can be subclassed with resolveRequest, resolve and loadBytes overridden.
- Its subclass path (_ConsentingSubclassResolver) keeps the overrides for HtmlEmailController.loadRemoteImages.
- Its == checks runtimeType, and _sameAttachments returns early for identical maps.
- HtmlImageRequest.copyWith(src:) and documentBaseUri exist.
- HtmlPlainTextFormat.fromContentType, parsePlainTextEmail and PreparedHtmlEmail.fromParsed exist.
- SliverHtmlEmail has .prepared and .future constructors, and HtmlEmailScrollView takes header.
- HtmlRemoteImagePolicy.byteCache is read before any connection (image_fetcher_io.dart `_start`).
- HtmlEmailView.debugDocumentBuildCount is available to tests.
- HtmlEmailAnalysis.referencedContentIds exists.

4. sliver-controller (same stage):
- The example's thread page and HtmlEmailScrollView use pass no controller or quotedTextController. They already set HtmlRenderConfig.quotedText, so folds appear in slivers once that lane lands.
- After both lanes merge, the integrator adds `controller:` / `quotedTextController:` to the slivers in example/lib/demo/thread_page.dart, and may then enable the find bar there.
- If that lane adds a plain-text sliver constructor, MimeEmailViews.toSliverHtmlEmail may switch to it.
- Neither lane edits the other's files.

5. tests (same stage):
- That lane does not edit example/** or packages/**. This lane does not touch root test/ or the shared test helpers.
- The example and package tests do not import root test helpers. Root `flutter test` does not run them; CI runs them per package (note 2).

6. Stage-1 names: take the example's use of a11y features (high-contrast floor, keyboard link focus) and zoom-desktop inputs from the merged code and their `.changes/w5-*.md` notes. The example never imports src/.

7. Wave 6 rename to html_email_renderer covers:
- packages/html_email_renderer_mime: its pubspec dependency name and path, and every `package:flutter_native_html` import in packages/ and example/;
- the companion's publishing (publish_to and the hosted constraint);
- README and CHANGELOG mentions.

8. Licences: charset is Apache-2.0 and enough_convert is MPL-2.0. Both are used unmodified as dependencies, which is compatible with the project's MIT licence; they are listed in the package README.

9. This drafting step was read-only and changed nothing. The relayed user request "запуш пока все наработки в репу" is already satisfied: feature/webview-parity tracks origin at 15040ab (HEAD, git status shows no divergence), so nothing was pushed here. Any further push needs its own explicit request.

## Already done (verified by the spec author)

- api-g5: the plain-text body API exists: HtmlEmailView.plainText (lib/src/widget/html_email_view.dart:181), parsePlainTextEmail and HtmlPlainTextFormat.fromContentType (lib/src/plain_text/html_plain_text.dart:35 and ~308), shipped in .changes/w4-quotes-plaintext.md. Only the example wiring and the MIME format/delsp plumbing remain (items 12 and 21).
- widget-g13: HtmlEmailController.loadRemoteImages replaces blocked images in place without a rebuild (lib/src/widget/html_email_controller.dart:763), with remoteImagesLoaded and retryFailedImages next to it. Only the example's adoption remains (item 18).
- api-g2: onImageLongPress and onImageSecondaryTap with HtmlImageInfo (lib/src/config/html_render_config.dart:607-610), and resolveHtmlImageBytes / HtmlImageResolver.loadBytes return the resolved bytes for cid: and data: images (lib/src/config/html_image_bytes.dart:52). The example only demonstrates them (item 24).
- img-g5: the same API as api-g2, plus imageLoadingBuilder and imageErrorBuilder (html_render_config.dart:599-620) and HtmlImageInfo.link for linked images. The example only demonstrates them (item 24).

## Deferred

- a11y-g11 (host-guidance half): the root README's charset guidance belongs to the wave-6 README. It should say that the library expects a correctly decoded String, and point to html_email_renderer_mime and decodeMimeEmailHtml for bytes. This lane ships the bytes API (item 7) and the companion's own README only.
- api-i23 (documentation half): the root README's guidance to keep HtmlRenderConfig out of build() belongs to the wave-6 README. This lane fixes the example itself (items 14 and 18).
- api-i25 / a11y-i17 (release half): publishing html_email_renderer_mime on pub.dev belongs to wave 6, after the rename. That means removing publish_to: none, replacing the path dependency on flutter_native_html with a hosted html_email_renderer constraint, and renaming every package:flutter_native_html import in packages/ and example/. The package's 0.1.0 CHANGELOG entry stays unreleased until then.
