import 'dart:convert';
import 'dart:typed_data';

import 'package:charset/charset.dart' as charset;
import 'package:cp949_codec/cp949_codec.dart' as korean;
import 'package:enough_convert/enough_convert.dart' as enough;
import 'package:flutter/foundation.dart'
    show compute, immutable, listEquals, mapEquals, visibleForTesting;
import 'package:flutter_native_html/flutter_native_html.dart'
    show
        HtmlAnalysisOptions,
        HtmlNormalizedUrl,
        HtmlPlainTextFormat,
        HtmlPlainTextOptions,
        HtmlRenderConfig,
        analyzeHtmlEmail,
        normalizeHtmlPlainText,
        rewriteHtmlPartUrls;

part 'address.dart';
part 'charset.dart';
part 'content_type.dart';
part 'headers.dart';
part 'mixed_html.dart';
part 'model.dart';
part 'parser.dart';
part 'transfer_encoding.dart';

/// Parses [bytes] without performing file or network I/O.
MimeEmail parseMimeEmail(
  Uint8List bytes, {
  MimeEmailParseOptions options = const MimeEmailParseOptions(),
}) => MimeEmailParser(options).parse(bytes);

/// Reads and parses a stream, stopping at the configured byte limit.
Future<MimeEmail> parseMimeEmailStream(
  Stream<List<int>> bytes, {
  MimeEmailParseOptions options = const MimeEmailParseOptions(),
}) async => parseMimeEmail(
  await readMimeEmailBytes(bytes, maxBytes: options.maxMessageBytes),
  options: options,
);

/// Parses on a worker isolate on native platforms.
Future<MimeEmail> parseMimeEmailInBackground(
  Uint8List bytes, {
  MimeEmailParseOptions options = const MimeEmailParseOptions(),
}) => compute(_parseJob, (bytes, options));

MimeEmail _parseJob((Uint8List, MimeEmailParseOptions) job) =>
    parseMimeEmail(job.$1, options: job.$2);

/// Collects the stream up to [maxBytes], cancelling on the first excess chunk.
Future<Uint8List> readMimeEmailBytes(
  Stream<List<int>> bytes, {
  int maxBytes = MimeEmailParseOptions.defaultMaxMessageBytes,
}) async {
  final buffer = BytesBuilder();
  await for (final chunk in bytes) {
    final length = buffer.length + chunk.length;
    if (length > maxBytes) {
      throw MimeEmailLimitException(
        MimeEmailLimit.messageBytes,
        observed: length,
        allowed: maxBytes,
      );
    }
    buffer.add(chunk);
  }
  return buffer.takeBytes();
}

bool _white(int ch) => ch == 9 || ch == 32;
int _lower(int ch) => ch >= 65 && ch <= 90 ? ch + 32 : ch;
int _hex(int ch) => switch (ch) {
  >= 48 && <= 57 => ch - 48,
  >= 65 && <= 70 => ch - 55,
  >= 97 && <= 102 => ch - 87,
  _ => -1,
};

String? _nonEmpty(String? value) =>
    value == null || value.isEmpty ? null : value;

String? _contentId(String? value) {
  if (value == null) return null;
  var id = value.trim();
  if (id.startsWith('<') && id.endsWith('>')) {
    id = id.substring(1, id.length - 1).trim();
  }
  return _nonEmpty(id);
}

int _mapHash<K, V>(Map<K, V> values) => Object.hashAllUnordered(
  values.entries.map((e) => Object.hash(e.key, e.value)),
);
