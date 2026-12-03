import 'dart:convert' show utf8;

import 'package:flutter/foundation.dart';

/// The parts of a `mailto:` link (RFC 6068): the recipients, the subject,
/// the body and any other header fields the link pre-fills.
///
/// Read it from `HtmlLinkInfo.mailto` to open the app's own composer
/// instead of handing the URL to the platform:
///
/// ```dart
/// onTap: (link) {
///   final mail = link.mailto;
///   if (mail != null) {
///     openComposer(to: mail.to, cc: mail.cc, subject: mail.subject);
///   }
/// }
/// ```
///
/// Security (RFC 6068 §7): a message can put anything into a `mailto:` link.
/// Show every recipient, [bcc] included, to the user before sending, and
/// never act on the `attach`, `attachment`, `from`, `sender` or `reply-to`
/// fields, or any other unknown header in [headers], without the user's
/// explicit confirmation.
@immutable
class HtmlMailtoInfo {
  /// Creates a `mailto:` description.
  const HtmlMailtoInfo({
    this.to = const [],
    this.cc = const [],
    this.bcc = const [],
    this.subject,
    this.body,
    this.headers = const {},
  });

  /// The primary recipients: the addresses before the `?`, then those of
  /// every `to=` field.
  final List<String> to;

  /// The `cc=` recipients.
  final List<String> cc;

  /// The `bcc=` recipients. Show them to the user before sending.
  final List<String> bcc;

  /// The first `subject=` field, decoded.
  final String? subject;

  /// The first `body=` field, decoded (line breaks are `\r\n`).
  final String? body;

  /// The other header fields, with lower-case names; the first occurrence
  /// of a name wins. Never act on them without the user's confirmation.
  final Map<String, String> headers;

  /// The parts of [uri], or null when it is not a `mailto:` URI. Never
  /// throws.
  ///
  /// Addresses are split on `,`; `to`, `cc` and `bcc` field names are
  /// matched case-insensitively. Percent escapes are decoded as UTF-8 (an
  /// invalid sequence is kept literally) and `+` is not a space. Entries are
  /// trimmed and empty ones dropped.
  static HtmlMailtoInfo? tryParse(Uri uri) {
    try {
      if (uri.scheme.toLowerCase() != 'mailto') return null;
      final to = <String>[];
      final cc = <String>[];
      final bcc = <String>[];
      String? subject;
      String? body;
      final headers = <String, String>{};

      void addAddresses(List<String> into, String raw) {
        for (final part in raw.split(',')) {
          final address = percentDecodeLenient(part).trim();
          if (address.isNotEmpty) into.add(address);
        }
      }

      addAddresses(to, uri.path);
      if (uri.hasQuery) {
        for (final field in uri.query.split('&')) {
          if (field.isEmpty) continue;
          final equals = field.indexOf('=');
          final rawName = equals < 0 ? field : field.substring(0, equals);
          final rawValue = equals < 0 ? '' : field.substring(equals + 1);
          final name = percentDecodeLenient(rawName).trim().toLowerCase();
          if (name.isEmpty) continue;
          switch (name) {
            case 'to':
              addAddresses(to, rawValue);
            case 'cc':
              addAddresses(cc, rawValue);
            case 'bcc':
              addAddresses(bcc, rawValue);
            case 'subject':
              subject ??= percentDecodeLenient(rawValue);
            case 'body':
              body ??= percentDecodeLenient(rawValue);
            default:
              headers.putIfAbsent(name, () => percentDecodeLenient(rawValue));
          }
        }
      }
      return HtmlMailtoInfo(
        to: List.unmodifiable(to),
        cc: List.unmodifiable(cc),
        bcc: List.unmodifiable(bcc),
        subject: subject,
        body: body,
        headers: Map.unmodifiable(headers),
      );
    } catch (_) {
      return null;
    }
  }

  @override
  bool operator ==(Object other) =>
      other is HtmlMailtoInfo &&
      listEquals(other.to, to) &&
      listEquals(other.cc, cc) &&
      listEquals(other.bcc, bcc) &&
      other.subject == subject &&
      other.body == body &&
      mapEquals(other.headers, headers);

  @override
  int get hashCode => Object.hash(
    Object.hashAll(to),
    Object.hashAll(cc),
    Object.hashAll(bcc),
    subject,
    body,
    Object.hashAll(headers.keys),
  );

  /// Describes the recipients, the subject and the header names; the body
  /// is left out.
  @override
  String toString() =>
      'HtmlMailtoInfo(to: $to'
      '${cc.isEmpty ? '' : ', cc: $cc'}'
      '${bcc.isEmpty ? '' : ', bcc: $bcc'}'
      '${subject == null ? '' : ', subject: "$subject"'}'
      '${headers.isEmpty ? '' : ', headers: ${headers.keys.toList()}'})';
}

/// The parts of a `tel:` link (RFC 3966): the number to dial and its
/// extension.
///
/// ```dart
/// final tel = link.tel; // tel:+1-201-555-0123;ext=1234
/// tel?.number;    // '+12015550123'
/// tel?.extension; // '1234'
/// ```
@immutable
class HtmlTelInfo {
  /// Creates a `tel:` description.
  const HtmlTelInfo({required this.number, this.extension});

  /// The number without visual separators: an optional leading `+`, then
  /// digits, `*`, `#` and upper-case letters (vanity numbers such as
  /// `1800FLOWERS` keep their letters).
  final String number;

  /// The `;ext=` parameter, cleaned like [number]; null when absent.
  final String? extension;

  /// Whether [number] is a global number (it starts with `+`).
  bool get isGlobal => number.startsWith('+');

  /// The parts of [uri], or null when it is not a `tel:` URI or its number
  /// has no digit. Never throws.
  ///
  /// `tel://`, spaces and percent-encoded separators are tolerated. The
  /// separators `-`, `.`, `(`, `)` and spaces are dropped; parameters other
  /// than `ext` are ignored.
  static HtmlTelInfo? tryParse(Uri uri) {
    try {
      if (uri.scheme.toLowerCase() != 'tel') return null;
      final text = uri.toString();
      var rest = text.substring(text.indexOf(':') + 1);
      while (rest.startsWith('/')) {
        rest = rest.substring(1);
      }
      final parts = percentDecodeLenient(rest).split(';');
      final number = _clean(parts.first, allowPlus: true);
      if (!number.contains(_digit)) return null;
      String? extension;
      for (final parameter in parts.skip(1)) {
        final equals = parameter.indexOf('=');
        if (equals < 0) continue;
        final name = parameter.substring(0, equals).trim().toLowerCase();
        if (name != 'ext') continue;
        final value = _clean(parameter.substring(equals + 1), allowPlus: false);
        if (value.isNotEmpty) extension = value;
        break;
      }
      return HtmlTelInfo(number: number, extension: extension);
    } catch (_) {
      return null;
    }
  }

  static final RegExp _digit = RegExp('[0-9]');

  static String _clean(String raw, {required bool allowPlus}) {
    final out = StringBuffer();
    final text = raw.trim();
    for (var i = 0; i < text.length; i++) {
      final c = text.codeUnitAt(i);
      if (c >= 0x30 && c <= 0x39 || c == 0x2a || c == 0x23) {
        out.writeCharCode(c);
      } else if (c >= 0x61 && c <= 0x7a) {
        out.writeCharCode(c - 0x20);
      } else if (c >= 0x41 && c <= 0x5a) {
        out.writeCharCode(c);
      } else if (c == 0x2b && allowPlus && out.isEmpty) {
        out.writeCharCode(c);
      }
    }
    return out.toString();
  }

  @override
  bool operator ==(Object other) =>
      other is HtmlTelInfo &&
      other.number == number &&
      other.extension == extension;

  @override
  int get hashCode => Object.hash(number, extension);

  @override
  String toString() =>
      'HtmlTelInfo($number${extension == null ? '' : ';ext=$extension'})';
}

/// Decodes the percent escapes of [text] as UTF-8, keeping an escape that is
/// not part of a valid UTF-8 sequence (or not an escape at all) literally.
/// `+` stays `+`.
@internal
String percentDecodeLenient(String text) {
  if (!text.contains('%')) return text;
  final out = StringBuffer();
  var i = 0;
  int hexValue(int c) => c >= 0x30 && c <= 0x39
      ? c - 0x30
      : c >= 0x41 && c <= 0x46
      ? c - 0x37
      : c >= 0x61 && c <= 0x66
      ? c - 0x57
      : -1;
  int? byteAt(int index) {
    if (index + 3 > text.length || text.codeUnitAt(index) != 0x25) {
      return null;
    }
    final high = hexValue(text.codeUnitAt(index + 1));
    final low = hexValue(text.codeUnitAt(index + 2));
    return high < 0 || low < 0 ? null : high * 16 + low;
  }

  while (i < text.length) {
    final lead = text.codeUnitAt(i) == 0x25 ? byteAt(i) : null;
    if (lead == null) {
      out.writeCharCode(text.codeUnitAt(i));
      i++;
      continue;
    }
    final length = lead < 0x80
        ? 1
        : lead >= 0xc2 && lead <= 0xdf
        ? 2
        : lead >= 0xe0 && lead <= 0xef
        ? 3
        : lead >= 0xf0 && lead <= 0xf4
        ? 4
        : 0;
    if (length == 0) {
      out.write(text.substring(i, i + 3));
      i += 3;
      continue;
    }
    final bytes = <int>[lead];
    var j = i + 3;
    while (bytes.length < length) {
      final next = j < text.length ? byteAt(j) : null;
      if (next == null || next < 0x80 || next > 0xbf) break;
      bytes.add(next);
      j += 3;
    }
    String? decoded;
    if (bytes.length == length) {
      try {
        decoded = utf8.decode(bytes);
      } on FormatException {
        decoded = null;
      }
    }
    if (decoded == null) {
      // Keep the lead escape literally; the next ones are tried again.
      out.write(text.substring(i, i + 3));
      i += 3;
    } else {
      out.write(decoded);
      i = j;
    }
  }
  return out.toString();
}
