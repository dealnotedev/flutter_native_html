part of 'mime_email.dart';

/// Parses a single message with a bounded-depth MIME part scan.
final class MimeEmailParser {
  /// Creates a parser for a fresh message.
  MimeEmailParser(this.options);

  /// The options used for this parse.
  final MimeEmailParseOptions options;

  /// Scanner work in bytes during the most recent parse on this isolate.
  @visibleForTesting
  static int debugBytesScanned = 0;

  static const _stackLimit = 128;
  late Uint8List _source;
  final _warnings = <MimeEmailWarning>[];
  final _parts = <_RawPart>[];
  bool _partsReported = false;

  void _scan(int count) => debugBytesScanned += count;

  void _warning(
    MimeEmailWarningKind kind,
    String path, {
    MimeEmailLimit? limit,
  }) {
    // A malformed line may produce one warning. Bound log data independently
    // of the size of the bounded body or header block.
    if (_warnings.length < 4096) {
      _warnings.add(
        MimeEmailWarning._(kind, path, limit: limit, detail: limit?.name),
      );
    }
  }

  /// Reads one message. Only the overall byte limit is a fatal parse error.
  MimeEmail parse(Uint8List source) {
    if (source.length > options.maxMessageBytes) {
      throw MimeEmailLimitException(
        MimeEmailLimit.messageBytes,
        observed: source.length,
        allowed: options.maxMessageBytes,
      );
    }
    debugBytesScanned = 0;
    _source = source;
    _partsReported = false;
    _parts.clear();
    _warnings.clear();
    final root = _part(0, source.length, '', 0);
    final chosen = _select(root, allowAttachedBody: true);
    final chosenInline = <_RawPart, _InlineReference>{
      for (final resource in chosen.allInline)
        if (resource.part.isExportable &&
            !chosen.used.contains(resource.part) &&
            !chosen.discarded.contains(resource.part))
          resource.part: resource,
    };
    final htmlParts = chosen.htmlParts.take(2).toList();
    final scopesUrls = htmlParts.length > 1;
    final composer = chosen.composed
        ? _MixedHtml(_parts, chosenInline, scopesUrls)
        : null;
    final html = composer?.compose(chosen) ?? chosen.html;
    final plain = chosen.plain ?? _plainComposition(chosen.composition);
    final references = html == null ? const <String>{} : _cidReferences(html);
    final referenceImages = references.isEmpty
        ? const <_RawPart>{}
        : _cidFallbackImages(root);
    final inline = <MimeEmailInlinePart>[];
    final attachments = <MimeEmailAttachment>[];
    final seen = <String>{};
    final chosenIds = {
      if (!scopesUrls)
        for (final resource in chosenInline.values)
          if (resource.id case final id?) id.toLowerCase(),
    };

    for (final part in _parts) {
      if (!part.isExportable ||
          chosen.used.contains(part) ||
          chosen.discarded.contains(part)) {
        continue;
      }
      final resource = chosenInline[part];
      final related = resource != null;
      final id = related ? resource.id : part.id;
      final scopedId = composer?.aliases[part];
      final key = (scopedId ?? id)?.toLowerCase();
      final referenced = key != null && references.contains(key);
      final fallback =
          referenced &&
          referenceImages.contains(part) &&
          !chosenIds.contains(key);
      if (related || fallback) {
        if (key != null && !seen.add(key)) {
          _warning(MimeEmailWarningKind.duplicateContentId, part.path);
          continue;
        }
        inline.add(
          MimeEmailInlinePart._(
            partPath: part.path,
            contentId: id,
            scopedContentId: scopedId,
            contentLocation: part.location,
            mediaType: part.mediaType,
            fileName: part.fileName,
            bytes: _decodedCopy(part),
            isReferenced: referenced,
          ),
        );
        if (referenced || part.location != null || id != part.id) continue;
      }
      if (chosen.encrypted && identical(part, root)) {
        continue;
      }
      final decoded = options.decodeAttachments ? _decodedCopy(part) : null;
      final retained =
          !options.decodeAttachments && options.retainAttachmentSource
          ? (
              bytes: Uint8List.fromList(
                Uint8List.sublistView(source, part.start, part.end),
              ).asUnmodifiableView(),
              encoding: part.encoding,
            )
          : null;
      attachments.add(
        MimeEmailAttachment._(
          retained,
          partPath: part.path,
          fileName: part.fileName,
          mediaType: part.mediaType,
          size: decoded?.length ?? _estimate(part),
          bytes: decoded,
          contentId: part.id,
          isInline: related || part.disposition == 'inline',
          kind: _attachmentKind(part),
        ),
      );
    }

    final headers = root.headers;
    List<MimeEmailAddress> addresses(String field) {
      final values = headers.all(field);
      if (values.isEmpty) return const [];
      return _addresses(
        values.join(','),
        options,
        (kind, {limit}) => _warning(kind, root.path, limit: limit),
      );
    }

    final kind = html != null
        ? MimeEmailBodyKind.html
        : plain != null
        ? MimeEmailBodyKind.plainText
        : MimeEmailBodyKind.none;
    final unsubscribe = [
      for (final value in _angleValues(headers['list-unsubscribe']).take(1000))
        if (Uri.tryParse(value) case final uri?
            when const {'http', 'https', 'mailto'}.contains(uri.scheme))
          uri,
    ];
    return MimeEmail._(
      headers: headers,
      subject: headers.decoded('subject'),
      from: addresses('from'),
      replyTo: addresses('reply-to'),
      to: addresses('to'),
      cc: addresses('cc'),
      bcc: addresses('bcc'),
      sender: addresses('sender').firstOrNull,
      date: _mimeDate(headers['date']),
      messageId: _messageIds(headers['message-id']).firstOrNull,
      inReplyTo: _messageIds(headers['in-reply-to']),
      references: _messageIds(headers['references']),
      listUnsubscribe: List.unmodifiable(unsubscribe),
      listUnsubscribeOneClick:
          headers['list-unsubscribe-post']?.trim().toLowerCase() ==
          'list-unsubscribe=one-click',
      bodyKind: kind,
      html: html,
      plainText: plain,
      isComposedBody: chosen.composed,
      htmlLocation: htmlParts.length == 1
          ? htmlParts.single.location ?? chosen.location
          : chosen.location,
      inlineParts: List.unmodifiable(inline),
      attachments: List.unmodifiable(attachments),
      isSigned: chosen.signed,
      isEncrypted: chosen.encrypted,
      root: root.metadata(),
      warnings: List.unmodifiable(_warnings),
    );
  }

  _RawPart _part(
    int start,
    int end,
    String path,
    int depth, {
    bool digest = false,
  }) {
    final warnings = <(MimeEmailWarningKind, MimeEmailLimit?)>[];
    void report(MimeEmailWarningKind kind, {MimeEmailLimit? limit}) {
      if (warnings.length < 4096) warnings.add((kind, limit));
    }

    final (headers, startBody) = _headers(
      _source,
      start,
      end,
      options,
      report,
      _scan,
    );
    var type = _parseContentType(
      headers['content-type'],
      options,
      report,
      digest: digest,
    );
    final (rawDisposition, dispositionParams) = _parameters(
      headers['content-disposition'] ?? '',
      options,
      report,
    );
    final disposition = _nonEmpty(rawDisposition.toLowerCase());
    final id = _contentId(headers['content-id']);
    final rawLocation = headers['content-location'];
    final location = rawLocation == null
        ? null
        : _nonEmpty(
            String.fromCharCodes(
              rawLocation.codeUnits.where((unit) => !_space(unit)),
            ),
          );
    final encoding =
        _nonEmpty(headers['content-transfer-encoding']?.trim().toLowerCase()) ??
        '7bit';
    final isMultipart = type.type == 'multipart';
    final boundary = type.boundary;
    final boundaryBytes =
        boundary == null || boundary.isEmpty || boundary.length > 256
        ? null
        : utf8.encode(boundary);
    final usable = boundaryBytes != null && boundaryBytes.length <= 256;
    if (isMultipart && !usable) {
      report(MimeEmailWarningKind.missingBoundary);
      type = _defaultContentType;
    }
    if (type.type != 'multipart' && path.isEmpty) path = '1';
    for (final (kind, limit) in warnings) {
      _warning(kind, path, limit: limit);
    }
    final opaque =
        type.type == 'multipart' &&
        (depth >= options.maxDepth || depth >= _stackLimit);
    final part = _RawPart(
      path,
      headers,
      type,
      id,
      location,
      disposition,
      dispositionParams['filename'] ?? type.parameters['name'],
      encoding,
      startBody,
      end,
      opaque,
    );
    _parts.add(part);
    if (opaque) {
      _warning(
        MimeEmailWarningKind.limitReached,
        path,
        limit: MimeEmailLimit.depth,
      );
    } else if (type.type == 'multipart' && usable) {
      if (!const {'7bit', '8bit', 'binary'}.contains(encoding)) {
        _warning(MimeEmailWarningKind.invalidTransferEncoding, path);
      }
      var number = 1;
      for (final (first, last) in _ranges(
        startBody,
        end,
        boundaryBytes,
        path,
      )) {
        if (_parts.length >= options.maxParts) {
          if (!_partsReported) {
            _partsReported = true;
            _warning(
              MimeEmailWarningKind.limitReached,
              path,
              limit: MimeEmailLimit.parts,
            );
          }
          break;
        }
        final id = path.isEmpty ? '$number' : '$path.$number';
        number++;
        part.children.add(
          _part(first, last, id, depth + 1, digest: type.subtype == 'digest'),
        );
      }
    }
    return part;
  }

  Iterable<(int, int)> _ranges(
    int from,
    int end,
    List<int> boundary,
    String path,
  ) sync* {
    int? first;
    var cursor = from;
    var found = false;
    while (cursor < end) {
      final line = cursor;
      while (cursor < end && _source[cursor] != 10) {
        cursor++;
      }
      var stop = cursor;
      if (cursor < end) cursor++;
      _scan(cursor - line);
      if (stop > line && _source[stop - 1] == 13) stop--;
      if (stop - line < boundary.length + 2 ||
          _source[line] != 45 ||
          _source[line + 1] != 45) {
        continue;
      }
      var at = line + 2;
      for (final byte in boundary) {
        if (_source[at] != byte) break;
        at++;
      }
      if (at != line + boundary.length + 2) continue;
      final closes =
          at + 1 < stop && _source[at] == 45 && _source[at + 1] == 45;
      if (closes) at += 2;
      while (at < stop && _white(_source[at])) {
        at++;
      }
      if (at != stop) continue;
      found = true;
      if (first != null) {
        var last = line;
        if (last > first && _source[last - 1] == 10) last--;
        if (last > first && _source[last - 1] == 13) last--;
        yield (first, last);
      }
      if (closes) return;
      first = cursor;
    }
    if (found || from < end) {
      _warning(MimeEmailWarningKind.unterminatedMultipart, path);
    }
    if (first != null && first < end) yield (first, end);
  }

  Uint8List _decoded(_RawPart part) {
    if (part.decoded case final existing?) return existing;
    if (part.encoding == 'base64' || part.encoding == 'quoted-printable') {
      _scan(part.end - part.start);
    }
    final (bytes, warning) = _transfer(
      Uint8List.sublistView(_source, part.start, part.end),
      part.encoding,
    );
    if (warning != null) _warning(warning, part.path);
    return part.decoded = bytes;
  }

  Uint8List _decodedCopy(_RawPart part) =>
      part.exported ??= Uint8List.fromList(_decoded(part)).asUnmodifiableView();

  int _estimate(_RawPart part) => part.encoding == 'base64'
      ? (part.end - part.start) * 3 ~/ 4
      : part.end - part.start;

  String _text(_RawPart part, {bool html = false}) {
    final bytes = _decoded(part);
    final (text, reason) = _decodeText(
      bytes,
      part.type.charset ?? (html ? _htmlCharset(bytes) : null),
      options.fallbackCharset,
      options.charsets,
    );
    if (reason != null) _warning(reason, part.path);
    return text;
  }

  _Choice _select(
    _RawPart part, {
    bool allowAttachedBody = false,
    Uri? enclosingLocation,
  }) {
    if (part.opaque) return _Choice();
    final location =
        _httpLocation(part.location, enclosingLocation) ?? enclosingLocation;
    final mediaType = part.mediaType;
    if (mediaType == 'multipart/encrypted' ||
        mediaType == 'application/pkcs7-mime' ||
        mediaType == 'application/x-pkcs7-mime') {
      _warning(MimeEmailWarningKind.encrypted, part.path);
      return _Choice()
        ..encrypted = true
        ..used.add(part);
    }
    if (part.type.type != 'multipart') {
      if (!allowAttachedBody &&
          part.disposition != 'inline' &&
          (part.fileName != null || part.disposition != null)) {
        return _Choice();
      }
      switch (mediaType) {
        case 'text/html':
          final html = _text(part, html: true);
          if (html.trim().isEmpty) {
            _warning(MimeEmailWarningKind.emptyHtmlBody, part.path);
            return _Choice()..used.add(part);
          }
          return _Choice()
            ..html = html
            ..htmlPath = part.path
            ..location = location
            ..used.add(part);
        case 'text/plain':
          final format = HtmlPlainTextFormat.fromContentType(
            part.headers['content-type'],
          );
          return _Choice()
            ..plain = MimeEmailPlainText._(
              _text(part),
              format.format,
              format.delSp,
              part.type.charset,
              part.path,
            )
            ..used.add(part);
      }
      return _Choice();
    }
    final subtype = part.type.subtype;
    if (part.children.isEmpty) return _Choice()..signed = subtype == 'signed';
    switch (subtype) {
      case 'alternative':
        final result = _Choice();
        for (final child in part.children) {
          final next = _select(child, enclosingLocation: location);
          result
            ..plain = next.plain ?? result.plain
            ..signed |= next.signed
            ..encrypted |= next.encrypted
            ..used.addAll(next.used)
            ..discarded.addAll(next.discarded);
          if (next.hasHtml) {
            part.selectedChild = child;
            result.discarded.addAll(
              result.allInline.map((entry) => entry.part),
            );
            result
              ..html = next.html
              ..htmlPath = next.htmlPath
              ..location = next.location
              ..composition = next.composition
              ..inline.clear()
              ..inline.addAll(next.inline);
          }
        }
        return result;
      case 'related':
        final cid = _contentId(part.type.parameters['start'])?.toLowerCase();
        final root = cid == null
            ? null
            : part.children
                  .where((child) => child.id?.toLowerCase() == cid)
                  .firstOrNull;
        if (root == null && cid != null) {
          _warning(MimeEmailWarningKind.missingRelatedRoot, part.path);
        }
        final selected = root ?? part.children.first;
        part.selectedChild = selected;
        final result = _select(
          selected,
          allowAttachedBody: true,
          enclosingLocation: location,
        );
        for (final child in part.children) {
          if (!identical(child, selected)) {
            result.inline.add(
              _InlineReference(child, child.id, location ?? result.location),
            );
          }
        }
        return result;
      case 'signed' || 'report':
        final result = _select(
          part.children.first,
          allowAttachedBody: true,
          enclosingLocation: location,
        );
        if (subtype == 'signed') {
          result.signed = true;
          if (part.children.length > 1) {
            part.children[1].detachedSignature = true;
          }
        }
        return result;
      default:
        return _mixed(part, location);
    }
  }

  _Choice _mixed(_RawPart part, Uri? location) {
    final result = _Choice()..location = location;
    final displays = <_Choice>[];
    for (final child in part.children) {
      final _Choice choice;
      if (child.disposition == 'inline' &&
          child.mediaType.startsWith('image/')) {
        final id =
            child.id ?? '${child.path}.inline@html-email-renderer-mime.invalid';
        final name = _escape(child.fileName ?? '');
        result.inline.add(_InlineReference(child, id, location));
        choice = _Choice()
          ..html =
              '<div><img src="cid:${_escape(id)}" alt="$name" style="max-width:100%"></div>'
          ..htmlPath = child.path;
      } else {
        choice = _select(child, enclosingLocation: location);
      }
      result
        ..used.addAll(choice.used)
        ..discarded.addAll(choice.discarded)
        ..signed |= choice.signed
        ..encrypted |= choice.encrypted;
      if (choice.hasHtml || choice.plain != null) {
        displays.add(choice);
      } else {
        result.inline.addAll(choice.inline);
      }
    }
    if (displays.length == 1) {
      final selected = displays.single;
      result
        ..html = selected.html
        ..htmlPath = selected.htmlPath
        ..plain = selected.plain
        ..location = selected.location ?? location
        ..composition = selected.composition
        ..inline.addAll(selected.inline);
    } else if (displays.length > 1) {
      result.composition = displays;
    }
    return result;
  }
}

// Preserve loose CID attachments in mixed messages without admitting images
// from a different MIME representation. Related siblings are indexed from
// the selected related group and take precedence over loose attachments.
Set<_RawPart> _cidFallbackImages(_RawPart root) {
  final images = <_RawPart>{};
  final pending = [root];
  while (pending.isNotEmpty) {
    final part = pending.removeLast();
    if (part.mediaType.startsWith('image/')) images.add(part);
    if (part.children.isEmpty) continue;
    switch (part.type.subtype) {
      case 'alternative' || 'related':
        if (part.selectedChild case final child?) pending.add(child);
      case 'signed' || 'report':
        pending.add(part.children.first);
      case 'encrypted':
        break;
      default:
        pending.addAll(part.children);
    }
  }
  return images;
}

MimeEmailPlainText? _plainComposition(List<_Choice> parts) {
  final body = StringBuffer();
  String? firstPath;

  void append(String text, String path) {
    if (text.isEmpty) return;
    if (body.isNotEmpty) body.writeln();
    body.write(text);
    firstPath ??= path;
  }

  void collect(_Choice part) {
    if (part.plain case final authored? when authored.text.isNotEmpty) {
      append(part.fixedPlain!, authored.partPath);
    } else if (part.composed) {
      part.composition.forEach(collect);
    } else if ((part.html, part.htmlPath) case (final source?, final path?)) {
      final text = analyzeHtmlEmail(
        source,
        config: HtmlRenderConfig(baseUri: part.location, autoLinkify: false),
        options: const HtmlAnalysisOptions(
          plainText: HtmlPlainTextOptions(
            listMarkers: true,
            imageAlt: true,
            linkTargets: true,
            quotePrefixes: true,
          ),
          previewLength: 0,
          maxResources: 0,
          maxLinks: 0,
          inlineCssDiagnostics: false,
        ),
      ).plainText;
      append(text, path);
    }
  }

  parts.forEach(collect);
  final path = firstPath;
  return path == null
      ? null
      : MimeEmailPlainText._(
          body.toString(),
          HtmlPlainTextFormat.fixed,
          false,
          null,
          path,
        );
}

class _RawPart {
  _RawPart(
    this.path,
    this.headers,
    this.type,
    this.id,
    this.location,
    this.disposition,
    this.fileName,
    this.encoding,
    this.start,
    this.end,
    this.opaque,
  );
  final String path;
  final MimeEmailHeaders headers;
  final MimeEmailContentType type;
  final String? id;
  final String? location;
  final String? disposition;
  final String? fileName;
  final String encoding;
  final int start;
  final int end;
  final bool opaque;
  final children = <_RawPart>[];
  _RawPart? selectedChild;
  Uint8List? decoded;
  Uint8List? exported;
  bool detachedSignature = false;

  String get mediaType => type.mediaType;

  bool get isExportable =>
      children.isEmpty && (type.type != 'multipart' || opaque);

  MimeEmailPart metadata() => MimeEmailPart._(
    path: path,
    headers: headers,
    contentType: type,
    contentId: id,
    contentLocation: location,
    disposition: disposition,
    fileName: fileName,
    transferEncoding: encoding,
    encodedLength: end - start,
    children: List.unmodifiable(children.map((child) => child.metadata())),
  );
}

class _Choice {
  String? html;
  String? htmlPath;
  MimeEmailPlainText? plain;
  Uri? location;
  List<_Choice> composition = const [];
  bool signed = false;
  bool encrypted = false;
  final used = <_RawPart>{};
  final discarded = <_RawPart>{};
  final inline = <_InlineReference>[];

  bool get composed => composition.isNotEmpty;

  bool get hasHtml => html != null || composed;

  Iterable<_Choice> get htmlParts sync* {
    if (html != null) yield this;
    for (final part in composition) {
      yield* part.htmlParts;
    }
  }

  Iterable<_InlineReference> get allInline sync* {
    for (final part in composition) {
      yield* part.allInline;
    }
    yield* inline;
  }

  late final String? fixedPlain = switch (plain) {
    final body? => normalizeHtmlPlainText(
      body.text,
      format: body.format,
      delSp: body.delSp,
    ),
    null => null,
  };
}

MimeEmailAttachmentKind _attachmentKind(_RawPart part) =>
    switch (part.mediaType) {
      _ when part.detachedSignature => MimeEmailAttachmentKind.signature,
      'message/rfc822' || 'message/global' => MimeEmailAttachmentKind.message,
      'text/calendar' => MimeEmailAttachmentKind.calendar,
      'application/pgp-signature' ||
      'application/pkcs7-signature' ||
      'application/x-pkcs7-signature' => MimeEmailAttachmentKind.signature,
      _ => MimeEmailAttachmentKind.file,
    };

Uri? _httpLocation(String? value, Uri? enclosingLocation) {
  if (value == null) return null;
  var url = HtmlNormalizedUrl.parse(value);
  if (url.isEmpty || url.isFragment) return null;
  if (enclosingLocation != null) url = url.resolveAgainst(enclosingLocation);
  final uri = url.uri;
  return uri != null &&
          uri.host.isNotEmpty &&
          (uri.scheme == 'https' || uri.scheme == 'http')
      ? uri
      : null;
}

final _htmlEscape = HtmlEscape(HtmlEscapeMode.attribute);

String _escape(String value) => _htmlEscape.convert(value);

Set<String> _cidReferences(String html) {
  final result = <String>{};
  for (var index = 0; index + 4 < html.length; index++) {
    if (_lower(html.codeUnitAt(index)) != 99 ||
        _lower(html.codeUnitAt(index + 1)) != 105 ||
        _lower(html.codeUnitAt(index + 2)) != 100 ||
        html.codeUnitAt(index + 3) != 58) {
      continue;
    }
    final start = index + 4;
    var stop = start;
    while (stop < html.length) {
      final unit = html.codeUnitAt(stop);
      if (_space(unit) ||
          unit == 34 ||
          unit == 39 ||
          unit == 60 ||
          unit == 62 ||
          unit == 41 ||
          unit == 59 ||
          unit == 44) {
        break;
      }
      stop++;
    }
    var value = html.substring(start, stop);
    try {
      value = Uri.decodeComponent(value);
    } on FormatException {
      // An invalid encoding remains literal.
    } on ArgumentError {
      // An invalid percent escape remains literal.
    }
    if (_contentId(value) case final id?) result.add(id.toLowerCase());
    index = stop - 1;
  }
  return result;
}
