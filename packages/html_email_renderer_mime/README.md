# HTML Email Renderer MIME

This companion package parses RFC 5322 messages and MIME parts for
`flutter_native_html`. It selects the display body, decodes legacy charsets
and transfer encodings, and exposes inline resources and attachments. The core
renderer accepts HTML or plain text independently of the mail transport.

## Install

Use a path dependency until the package is published.

```yaml
dependencies:
  html_email_renderer_mime:
    path: ../flutter_native_html/packages/html_email_renderer_mime
```

## Render an EML message

Read the file or response stream within the message size limit. Parse when the
message changes, then reuse the result and controller across widget builds.

```dart
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:html_email_renderer_mime/html_email_renderer_mime.dart';

final bytes = await readMimeEmailBytes(messageStream);
final email = await parseMimeEmailInBackground(bytes);
final controller = HtmlEmailController();

// In build(): the view is null when no displayable body is available.
final view = email.toHtmlEmailView(controller: controller);
```

Use `parseMimeEmailStream` to read and parse a stream directly. Background parsing
uses Flutter's `compute`, which runs on the current event loop on the web.
Dispose the controller when its owner is disposed. `toSliverHtmlEmail` provides
the corresponding view for a `CustomScrollView`.

Both helpers use the message location as a default base URI and replace the
stock image resolver with a MIME resolver when the message carries inline
resources. They honor a supplied base URI and a configured or custom resolver.
To customize remote image loading while keeping local MIME lookups, create
`HtmlRenderConfig(imageResolver: email.imageResolver(remoteImages: policy))`.

## Body selection

For an alternative, the parser selects the last usable HTML variant, keeps an
authored plain-text variant for switching, and resolves related images from the
selected variant. For a related group it selects the `start` part or falls back
to the first part. In a mixed message it composes eligible body parts in message
order and keeps files as attachments. The plain-text composition uses authored
text where available and extracts readable text from each HTML-only body part.
It applies `format=flowed` and `delsp` to each authored part before joining the
text. For a single plain-text part, the view helpers carry those parameters to
the renderer. Signed messages expose their body and signature separately.
Encrypted messages are opaque.

When several HTML parts are displayed together, each part resolves its links
and image URLs using its own MIME Content-Location and any HTML base. Relative
MIME locations can inherit the enclosing part's location. When a part has no
base at either level, the host's `HtmlRenderConfig.baseUri` can resolve its
remaining relative URLs. The composed HTML shares a CSS cascade and a fragment
namespace. Use unique anchor IDs across the source parts for unambiguous
fragment navigation.

## Character encodings

| Family | Built-in support |
| --- | --- |
| Unicode | UTF-8, UTF-16LE, UTF-16BE, UTF-16 with BOM |
| Windows | Windows-1250–1258 and Windows-874 |
| ISO and legacy | ISO-8859-2–8, 10, 13–16, KOI8-R/U and IBM866 |
| East Asian | GBK, Big5, EUC-KR, Shift JIS, EUC-JP and ISO-2022-JP |

The declared MIME charset takes precedence. With no declared charset, HTML uses
the BOM, then a charset declared in its opening bytes, then valid UTF-8, then
the configured fallback. The fallback is Windows-1252 by default. Browser-style
aliases map ASCII and Latin-1 labels to Windows-1252 and GB2312 to GBK.
Applications can add decoders through `MimeEmailCharsets`.

## Inline images and attachments

The resolver satisfies `cid:` and matching Content-Location references from
local parts before applying the renderer's remote image policy. It also resolves
relative locations within their related group. In mixed HTML, matched images
use branch-specific CID aliases when the body is assembled. Read the authored
header in `contentId` and use `scopedContentId`, when present, with
`inlineImageBytes` for direct viewers. The direct bytes helper also accepts
an authored CID that identifies a single resource. The image report's
`hasBlockedRemoteContent` is the signal for a
**Show images** action, since HTML-only analysis also sees URLs fulfilled by MIME.

Each attachment exposes its media type, section path, optional bytes and
`safeFileName` for a proposed local filename. Apply your own collision handling
when saving it. Set `decodeAttachments: false` when listing message metadata
and estimated sizes. To keep the encoded bytes and decode only when someone
opens an attachment, enable `retainAttachmentSource` with eager decoding off.

```dart
final email = await parseMimeEmailInBackground(
  bytes,
  options: const MimeEmailParseOptions(
    decodeAttachments: false,
    retainAttachmentSource: true,
  ),
);
final attachment = email.attachments.first;
final content = attachment.readBytes(maxDecodedBytes: 8 * 1024 * 1024);
```

The parser copies the encoded attachment ranges so the caller can release the
original message buffer. `canReadBytes` identifies readable attachments.
`readBytes()` returns read-only content synchronously and does not cache a lazy
decode. The `maxDecodedBytes` limit caps its output buffer, and the message byte
limit bounds the encoded source. Local resources used to render the message
remain available in either attachment mode.

## Limits and warnings

The default message limit is 32 MiB. Exceeding it throws a
`MimeEmailLimitException`. Limits on headers, parts, nesting and parameter
sections produce warnings and retain the parts that could be read. Malformed or
unsupported content also produces warnings. Diagnostic strings omit bodies,
addresses, filenames and values.

## IMAP, JMAP and Gmail

Call `MimeEmail.fromBodies` if the server already returned decoded HTML, plain
text and inline image bytes, such as JMAP body values or the Gmail API. If IMAP
fetches a `BODYSTRUCTURE` part separately, pass the bytes to
`decodeMimeEmailTransferEncoding`, then use `decodeMimeEmailText` or
`decodeMimeEmailHtml` with the part's charset. `decodeMimeEmailHeader` decodes
RFC 2047 headers separately.

## Trust and licences

The renderer sanitizes HTML when it prepares the view. This package performs
no DKIM, DMARC or S/MIME verification. Use an independently verified sender for
`HtmlRemoteImagePolicy.sender`. Parsing a message never follows unsubscribe or
remote image URLs.

The package uses MIT. Its `charset` dependency uses Apache-2.0,
`enough_convert` uses MPL-2.0, and `cp949_codec` uses BSD-3-Clause for
EUC-KR and Windows-949 decoding.
