part of 'mime_email.dart';

/// The resource whose configured limit was reached.
enum MimeEmailLimit {
  /// Bytes of the entire message.
  messageBytes,

  /// Bytes of one header block.
  headerBytes,

  /// Number of fields in one header block.
  headers,

  /// Number of parts in the message.
  parts,

  /// Nesting depth of a part.
  depth,

  /// Number of RFC 2231 sections of one parameter.
  parameterSections,

  /// Decoded bytes returned by a single attachment read.
  attachmentBytes,
}

/// A message or an attachment could not be read within its byte limit.
final class MimeEmailLimitException implements Exception {
  /// Records the limit and the measured and permitted quantities.
  const MimeEmailLimitException(
    this.limit, {
    required this.observed,
    required this.allowed,
  });

  /// The limit that was reached.
  final MimeEmailLimit limit;

  /// The quantity observed before the read was stopped.
  final int observed;

  /// The maximum permitted quantity.
  final int allowed;

  @override
  bool operator ==(Object other) =>
      other is MimeEmailLimitException &&
      other.limit == limit &&
      other.observed == observed &&
      other.allowed == allowed;

  @override
  int get hashCode => Object.hash(limit, observed, allowed);

  @override
  String toString() =>
      'MimeEmailLimitException(${limit.name}, $observed/$allowed)';
}

/// Limits and decoding options for one parse.
@immutable
class MimeEmailParseOptions {
  /// Defines positive limits for reading the message.
  const MimeEmailParseOptions({
    this.maxMessageBytes = defaultMaxMessageBytes,
    this.maxHeaderBytes = 256 * 1024,
    this.maxHeaders = 1000,
    this.maxParts = 1000,
    this.maxDepth = 32,
    this.maxParameterSections = 64,
    this.decodeAttachments = true,
    this.retainAttachmentSource = false,
    this.fallbackCharset = 'windows-1252',
    this.charsets = const MimeEmailCharsets(),
  }) : assert(maxMessageBytes > 0),
       assert(maxHeaderBytes > 0),
       assert(maxHeaders > 0),
       assert(maxParts > 0),
       assert(maxDepth > 0),
       assert(maxParameterSections > 0);

  /// The default byte limit, 32 MiB.
  static const defaultMaxMessageBytes = 32 * 1024 * 1024;

  /// Maximum number of input bytes.
  final int maxMessageBytes;

  /// Maximum size of one header block.
  final int maxHeaderBytes;

  /// Maximum header count for one part.
  final int maxHeaders;

  /// Maximum total part count.
  final int maxParts;

  /// Maximum parsed multipart depth.
  final int maxDepth;

  /// Maximum number of RFC 2231 continuation sections per parameter.
  final int maxParameterSections;

  /// Whether to keep the decoded bytes of attachments.
  final bool decodeAttachments;

  /// Whether to keep a copy of each attachment's encoded bytes for explicit
  /// reads through [MimeEmailAttachment.readBytes]. Applies only when
  /// [decodeAttachments] is false. Inline resources have their own storage.
  final bool retainAttachmentSource;

  /// Charset used when neither the declared label nor UTF-8 can decode bytes.
  final String fallbackCharset;

  /// Charset decoder registry for the parse.
  final MimeEmailCharsets charsets;

  /// Copies these options, changing the specified values.
  MimeEmailParseOptions copyWith({
    int? maxMessageBytes,
    int? maxHeaderBytes,
    int? maxHeaders,
    int? maxParts,
    int? maxDepth,
    int? maxParameterSections,
    bool? decodeAttachments,
    bool? retainAttachmentSource,
    String? fallbackCharset,
    MimeEmailCharsets? charsets,
  }) => MimeEmailParseOptions(
    maxMessageBytes: maxMessageBytes ?? this.maxMessageBytes,
    maxHeaderBytes: maxHeaderBytes ?? this.maxHeaderBytes,
    maxHeaders: maxHeaders ?? this.maxHeaders,
    maxParts: maxParts ?? this.maxParts,
    maxDepth: maxDepth ?? this.maxDepth,
    maxParameterSections: maxParameterSections ?? this.maxParameterSections,
    decodeAttachments: decodeAttachments ?? this.decodeAttachments,
    retainAttachmentSource:
        retainAttachmentSource ?? this.retainAttachmentSource,
    fallbackCharset: fallbackCharset ?? this.fallbackCharset,
    charsets: charsets ?? this.charsets,
  );

  Object get _key => (
    maxMessageBytes,
    maxHeaderBytes,
    maxHeaders,
    maxParts,
    maxDepth,
    maxParameterSections,
    decodeAttachments,
    retainAttachmentSource,
    fallbackCharset,
    charsets,
  );

  @override
  bool operator ==(Object other) =>
      other is MimeEmailParseOptions && other._key == _key;

  @override
  int get hashCode => _key.hashCode;

  @override
  String toString() =>
      'MimeEmailParseOptions(messageBytes: $maxMessageBytes, parts: $maxParts)';
}

/// Which body to present first.
enum MimeEmailBodyKind {
  /// An HTML or composed body.
  html,

  /// A plain-text body.
  plainText,

  /// No displayable part.
  none,
}

/// How to describe an attachment to a reader.
enum MimeEmailAttachmentKind {
  /// An ordinary file.
  file,

  /// An attached email message.
  message,

  /// A calendar invitation or event.
  calendar,

  /// A detached MIME signature.
  signature,
}

/// A recoverable issue encountered while reading a message.
enum MimeEmailWarningKind {
  /// A malformed header or field value.
  malformedHeader,

  /// A nonfatal parsing limit was reached.
  limitReached,

  /// A multipart boundary was missing or unusable.
  missingBoundary,

  /// Multipart parsing reached the end before a closing boundary.
  unterminatedMultipart,

  /// A known transfer encoding was invalid for the data.
  invalidTransferEncoding,

  /// A transfer encoding was unknown.
  unknownTransferEncoding,

  /// A charset label was unknown.
  unknownCharset,

  /// Some bytes were invalid for the declared charset.
  invalidCharsetBytes,

  /// The text was detected as UTF-8 despite its legacy charset label.
  charsetMismatch,

  /// The requested root of a related group did not exist.
  missingRelatedRoot,

  /// A Content-ID was repeated.
  duplicateContentId,

  /// A decoded HTML body was empty.
  emptyHtmlBody,

  /// The parser did not open encrypted MIME content.
  encrypted,
}

/// Diagnostic with a part path and a message-content-free reason.
@immutable
final class MimeEmailWarning {
  const MimeEmailWarning._(this.kind, this.partPath, {this.limit, this.detail});

  /// The issue encountered.
  final MimeEmailWarningKind kind;

  /// The IMAP section number of the affected part.
  final String partPath;

  /// The limit reached, if any.
  final MimeEmailLimit? limit;

  /// A diagnostic that contains no message data.
  final String? detail;

  Object get _key => (kind, partPath, limit, detail);

  @override
  bool operator ==(Object other) =>
      other is MimeEmailWarning && other._key == _key;

  @override
  int get hashCode => _key.hashCode;

  @override
  String toString() =>
      'MimeEmailWarning(${kind.name}, $partPath, ${limit?.name})';
}

/// The plain-text body of a message, including its own flowing parameters.
@immutable
final class MimeEmailPlainText {
  const MimeEmailPlainText._(
    this.text,
    this.format,
    this.delSp,
    this.charset,
    this.partPath,
  );

  /// The decoded text.
  final String text;

  /// How lines in the part should be treated.
  final HtmlPlainTextFormat format;

  /// Whether to remove the soft-break space when joining flowed lines.
  final bool delSp;

  /// The part's declared charset label.
  final String? charset;

  /// The part's IMAP section number.
  final String partPath;

  Object get _key => (text, format, delSp, charset, partPath);

  @override
  bool operator ==(Object other) =>
      other is MimeEmailPlainText && other._key == _key;

  @override
  int get hashCode => _key.hashCode;

  @override
  String toString() => 'MimeEmailPlainText($partPath, ${text.length} units)';
}

/// Metadata for one MIME part.
@immutable
final class MimeEmailPart {
  const MimeEmailPart._({
    required this.path,
    required this.headers,
    required this.contentType,
    required this.contentId,
    required this.contentLocation,
    required this.disposition,
    required this.fileName,
    required this.transferEncoding,
    required this.encodedLength,
    required this.children,
  });

  /// IMAP section number. The multipart root has the empty path.
  final String path;

  /// The part's unfolded headers.
  final MimeEmailHeaders headers;

  /// MIME type and parameters.
  final MimeEmailContentType contentType;

  /// The Content-ID without angle brackets.
  final String? contentId;

  /// The Content-Location, with folding whitespace removed.
  final String? contentLocation;

  /// The content disposition, if any.
  final String? disposition;

  /// The decoded attachment name, when present.
  final String? fileName;

  /// The transfer encoding, defaulting to seven-bit.
  final String transferEncoding;

  /// The encoded body's size in bytes.
  final int encodedLength;

  /// The parts under this multipart.
  final List<MimeEmailPart> children;

  /// Whether the content type is multipart.
  bool get isMultipart => contentType.type == 'multipart';

  Object get _key => (
    path,
    headers,
    contentType,
    contentId,
    contentLocation,
    disposition,
    fileName,
    transferEncoding,
    encodedLength,
  );

  @override
  bool operator ==(Object other) =>
      other is MimeEmailPart &&
      other._key == _key &&
      listEquals(other.children, children);

  @override
  int get hashCode => Object.hash(_key, Object.hashAll(children));

  @override
  String toString() =>
      'MimeEmailPart($path, ${contentType.mediaType}, $encodedLength bytes)';
}

/// A decoded part available to the body through CID or Content-Location.
@immutable
final class MimeEmailInlinePart {
  const MimeEmailInlinePart._({
    required this.partPath,
    required this.contentId,
    this.scopedContentId,
    required this.contentLocation,
    required this.mediaType,
    required this.fileName,
    required this.bytes,
    required this.isReferenced,
  });

  /// The part's IMAP section number.
  final String partPath;

  /// The identifier, without angle brackets.
  final String? contentId;

  /// The CID used in the composed HTML for this resource, without angle
  /// brackets. A mixed document gives each related resource a distinct
  /// identifier so its local reference survives composition.
  final String? scopedContentId;

  /// The location, when declared.
  final String? contentLocation;

  /// The MIME media type.
  final String mediaType;

  /// The decoded filename, if any.
  final String? fileName;

  /// The part's transfer-decoded bytes.
  final Uint8List bytes;

  /// A bounded basename suitable for offering as a save name.
  String get safeFileName => _safeFileName(fileName);

  /// Whether the selected body refers to this part by CID.
  final bool isReferenced;

  Object get _key => (
    partPath,
    contentId,
    scopedContentId,
    contentLocation,
    mediaType,
    fileName,
    isReferenced,
  );

  @override
  bool operator ==(Object other) =>
      other is MimeEmailInlinePart &&
      other._key == _key &&
      listEquals(other.bytes, bytes);

  @override
  int get hashCode => Object.hash(_key, bytes.length);

  @override
  String toString() =>
      'MimeEmailInlinePart($partPath, $mediaType, ${bytes.length} bytes)';
}

/// A part the host can offer outside the message body.
@immutable
final class MimeEmailAttachment {
  const MimeEmailAttachment._(
    this._source, {
    required this.partPath,
    required this.fileName,
    required this.mediaType,
    required this.size,
    required this.bytes,
    required this.contentId,
    required this.isInline,
    required this.kind,
  });

  final ({Uint8List bytes, String encoding})? _source;

  /// The part's IMAP section number.
  final String partPath;

  /// The decoded name as supplied by the message.
  final String? fileName;

  /// A bounded basename suitable for offering as a save name.
  String get safeFileName => _safeFileName(fileName);

  /// The declared MIME media type.
  final String mediaType;

  /// The decoded size, or an estimate if decoding was skipped.
  final int size;

  /// Eagerly decoded bytes, null when attachment decoding is disabled.
  final Uint8List? bytes;

  /// Whether [readBytes] can return this attachment's contents.
  bool get canReadBytes => bytes != null || _source != null;

  /// Returns the decoded contents as read-only bytes, or null when the parse
  /// retained only metadata. An on-demand decode is synchronous and does not
  /// keep the result in the message.
  ///
  /// A nonnegative [maxDecodedBytes] bounds the output buffer for the decode
  /// and throws [MimeEmailLimitException] with [MimeEmailLimit.attachmentBytes]
  /// when the decoded size exceeds it. The message byte limit bounds the
  /// encoded input. This method performs no file or network access.
  Uint8List? readBytes({int? maxDecodedBytes}) {
    if (maxDecodedBytes != null) {
      RangeError.checkNotNegative(maxDecodedBytes, 'maxDecodedBytes');
    }
    if (bytes case final eager?) {
      _checkAttachmentSize(eager.length, maxDecodedBytes);
      return eager;
    }
    final source = _source;
    if (source == null) return null;
    return _transfer(
      source.bytes,
      source.encoding,
      maxDecodedBytes: maxDecodedBytes,
    ).$1.asUnmodifiableView();
  }

  /// The normalized identifier, if declared.
  final String? contentId;

  /// Whether the part was inlined or in a related group.
  final bool isInline;

  /// The attachment's role.
  final MimeEmailAttachmentKind kind;

  Object get _key =>
      (partPath, fileName, mediaType, size, contentId, isInline, kind);

  @override
  bool operator ==(Object other) =>
      other is MimeEmailAttachment &&
      other._key == _key &&
      listEquals(other.bytes, bytes) &&
      other._source?.encoding == _source?.encoding &&
      listEquals(other._source?.bytes, _source?.bytes);

  @override
  int get hashCode => Object.hash(
    _key,
    bytes?.length,
    _source?.encoding,
    _source?.bytes.length,
  );

  @override
  String toString() =>
      'MimeEmailAttachment($partPath, $mediaType, ${kind.name}, $size bytes)';
}

String _safeFileName(String? name) {
  if (name == null) return 'attachment';
  final index = name.lastIndexOf('/') > name.lastIndexOf(r'\')
      ? name.lastIndexOf('/')
      : name.lastIndexOf(r'\');
  var basename = name.substring(index + 1);
  if (basename.length >= 2 && basename.codeUnitAt(1) == 58) {
    basename = basename.substring(2);
  }
  final safe = StringBuffer();
  for (final rune in basename.runes) {
    if (rune < 32 ||
        (rune >= 127 && rune <= 159) ||
        rune == 0x061c ||
        rune == 0x200e ||
        rune == 0x200f ||
        (rune >= 0x202a && rune <= 0x202e) ||
        (rune >= 0x2066 && rune <= 0x2069) ||
        '<>:"|?*'.codeUnits.contains(rune)) {
      continue;
    }
    safe.writeCharCode(rune);
  }
  basename = safe.toString().trim();
  var end = basename.length;
  while (end > 0 &&
      (basename.codeUnitAt(end - 1) == 46 ||
          basename.codeUnitAt(end - 1) == 32)) {
    end--;
  }
  basename = basename.substring(0, end);
  if (basename.isEmpty) return 'attachment';
  final device = basename.split('.').first.toUpperCase();
  if (const {'CON', 'PRN', 'AUX', 'NUL'}.contains(device) ||
      (device.length == 4 &&
          (device.startsWith('COM') || device.startsWith('LPT')) &&
          device.codeUnitAt(3) >= 49 &&
          device.codeUnitAt(3) <= 57)) {
    basename = '_$basename';
  }
  if (basename.length <= 128) return basename;
  final dot = basename.lastIndexOf('.');
  final extension = dot > 0 && basename.length - dot <= 32
      ? basename.substring(dot)
      : '';
  var cut = 128 - extension.length;
  final before = basename.codeUnitAt(cut - 1);
  if (before >= 0xd800 && before <= 0xdbff) cut--;
  return '${basename.substring(0, cut)}$extension';
}

/// A message with decoded display bodies, related resources and metadata.
@immutable
final class MimeEmail {
  const MimeEmail._({
    required this.headers,
    required this.subject,
    required this.from,
    required this.replyTo,
    required this.to,
    required this.cc,
    required this.bcc,
    required this.sender,
    required this.date,
    required this.messageId,
    required this.inReplyTo,
    required this.references,
    required this.listUnsubscribe,
    required this.listUnsubscribeOneClick,
    required this.bodyKind,
    required this.html,
    required this.plainText,
    required this.isComposedBody,
    required this.htmlLocation,
    required this.inlineParts,
    required this.attachments,
    required this.isSigned,
    required this.isEncrypted,
    required this.root,
    required this.warnings,
  });

  /// Wraps display bodies and CID data that a host has already decoded.
  factory MimeEmail.fromBodies({
    String? html,
    String? plainText,
    HtmlPlainTextFormat plainTextFormat = HtmlPlainTextFormat.fixed,
    bool plainTextDelSp = false,
    Map<String, Uint8List> inlineImages = const {},
    String? subject,
  }) {
    final kind = html == null
        ? plainText == null
              ? MimeEmailBodyKind.none
              : MimeEmailBodyKind.plainText
        : MimeEmailBodyKind.html;
    final headers = MimeEmailHeaders._(const []);
    return MimeEmail._(
      headers: headers,
      subject: subject == null ? null : _oneLine(subject),
      from: const [],
      replyTo: const [],
      to: const [],
      cc: const [],
      bcc: const [],
      sender: null,
      date: null,
      messageId: null,
      inReplyTo: const [],
      references: const [],
      listUnsubscribe: const [],
      listUnsubscribeOneClick: false,
      bodyKind: kind,
      html: html,
      plainText: plainText == null
          ? null
          : MimeEmailPlainText._(
              plainText,
              plainTextFormat,
              plainTextDelSp,
              null,
              '1',
            ),
      isComposedBody: false,
      htmlLocation: null,
      inlineParts: List.unmodifiable([
        for (final entry in inlineImages.entries)
          MimeEmailInlinePart._(
            partPath: '1',
            contentId: _contentId(entry.key),
            contentLocation: null,
            mediaType: 'application/octet-stream',
            fileName: null,
            bytes: Uint8List.fromList(entry.value).asUnmodifiableView(),
            isReferenced: true,
          ),
      ]),
      attachments: const [],
      isSigned: false,
      isEncrypted: false,
      root: MimeEmailPart._(
        path: '1',
        headers: headers,
        contentType: MimeEmailContentType.parse(
          kind == MimeEmailBodyKind.html ? 'text/html' : 'text/plain',
        ),
        contentId: null,
        contentLocation: null,
        disposition: null,
        fileName: null,
        transferEncoding: '8bit',
        encodedLength: (html ?? plainText ?? '').length,
        children: const [],
      ),
      warnings: const [],
    );
  }

  /// The original top-level header fields, unfolded.
  final MimeEmailHeaders headers;

  /// The decoded one-line subject.
  final String? subject;

  /// The addresses in From.
  final List<MimeEmailAddress> from;

  /// The addresses in Reply-To.
  final List<MimeEmailAddress> replyTo;

  /// The addresses in To.
  final List<MimeEmailAddress> to;

  /// The addresses in Cc.
  final List<MimeEmailAddress> cc;

  /// The addresses in Bcc.
  final List<MimeEmailAddress> bcc;

  /// The address in Sender.
  final MimeEmailAddress? sender;

  /// The message date as UTC.
  final DateTime? date;

  /// The first Message-ID without angle brackets.
  final String? messageId;

  /// Identifiers of the messages being replied to.
  final List<String> inReplyTo;

  /// The message identifiers in References.
  final List<String> references;

  /// The mailto, HTTP or HTTPS unsubscribe endpoints, if present.
  final List<Uri> listUnsubscribe;

  /// Whether the message declares the one-click unsubscribe convention.
  final bool listUnsubscribeOneClick;

  /// The preferred display body.
  final MimeEmailBodyKind bodyKind;

  /// The selected HTML body, if any.
  final String? html;

  /// The selected plain-text body or alternative.
  final MimeEmailPlainText? plainText;

  /// Whether multiple parts were assembled into the HTML body.
  final bool isComposedBody;

  /// An absolute HTTP or HTTPS base for the selected HTML part. In a composed
  /// body the separate part bases are already applied to their URLs, and this
  /// is the common enclosing base, when present.
  final Uri? htmlLocation;

  /// Related resources available to the selected body.
  final List<MimeEmailInlinePart> inlineParts;

  /// Parts available outside the body.
  final List<MimeEmailAttachment> attachments;

  /// Whether the message carried a detached MIME signature.
  final bool isSigned;

  /// Whether displayable content was encrypted.
  final bool isEncrypted;

  /// The MIME part tree.
  final MimeEmailPart root;

  /// Recoverable issues, without message content.
  final List<MimeEmailWarning> warnings;

  /// Whether the message has an HTML body.
  bool get hasHtml => html != null;

  /// Whether the message has a plain-text body or alternative.
  bool get hasPlainText => plainText != null;

  Object get _key => (
    headers,
    subject,
    sender,
    date,
    messageId,
    listUnsubscribeOneClick,
    bodyKind,
    html,
    plainText,
    isComposedBody,
    htmlLocation,
    isSigned,
    isEncrypted,
    root,
  );

  @override
  bool operator ==(Object other) =>
      other is MimeEmail &&
      other._key == _key &&
      listEquals(other.from, from) &&
      listEquals(other.replyTo, replyTo) &&
      listEquals(other.to, to) &&
      listEquals(other.cc, cc) &&
      listEquals(other.bcc, bcc) &&
      listEquals(other.inReplyTo, inReplyTo) &&
      listEquals(other.references, references) &&
      listEquals(other.listUnsubscribe, listUnsubscribe) &&
      listEquals(other.inlineParts, inlineParts) &&
      listEquals(other.attachments, attachments) &&
      listEquals(other.warnings, warnings);

  @override
  int get hashCode => Object.hash(
    _key,
    Object.hashAll(from),
    Object.hashAll(replyTo),
    Object.hashAll(to),
    Object.hashAll(cc),
    Object.hashAll(bcc),
    Object.hashAll(inReplyTo),
    Object.hashAll(references),
    Object.hashAll(listUnsubscribe),
    Object.hashAll(inlineParts),
    Object.hashAll(attachments),
    Object.hashAll(warnings),
  );

  @override
  String toString() =>
      'MimeEmail(${bodyKind.name}, ${attachments.length} attachments, '
      '${warnings.length} warnings)';
}
