part of 'mime_email.dart';

/// Decodes bytes in a host-supplied charset.
typedef MimeEmailCharsetDecoder = String Function(Uint8List bytes);

/// The built-in charset registry plus any host-supplied decoders.
@immutable
class MimeEmailCharsets {
  /// Adds or overrides decoders by their canonical names.
  const MimeEmailCharsets({this.decoders = const {}});

  /// Extra or replacement charset decoders.
  final Map<String, MimeEmailCharsetDecoder> decoders;

  /// Canonical names handled by the built-in registry.
  static const List<String> builtIn = [
    'utf-8',
    'utf-16',
    'utf-16le',
    'utf-16be',
    'windows-1250',
    'windows-1251',
    'windows-1252',
    'windows-1253',
    'windows-1254',
    'windows-1255',
    'windows-1256',
    'windows-1257',
    'windows-1258',
    'windows-874',
    'iso-8859-2',
    'iso-8859-3',
    'iso-8859-4',
    'iso-8859-5',
    'iso-8859-6',
    'iso-8859-7',
    'iso-8859-8',
    'iso-8859-10',
    'iso-8859-13',
    'iso-8859-14',
    'iso-8859-15',
    'iso-8859-16',
    'ibm866',
    'koi8-r',
    'koi8-u',
    'gbk',
    'gb18030',
    'big5',
    'euc-kr',
    'euc-jp',
    'shift_jis',
    'iso-2022-jp',
  ];

  /// Normalizes common charset aliases and removes an RFC 2231 language.
  static String normalizeLabel(String label) {
    final raw = label.split('*').first.trim().toLowerCase();
    if (raw.length == 6 && raw.startsWith('cp125')) {
      return 'windows-${raw.substring(2)}';
    }
    return switch (raw) {
      'us-ascii' ||
      'ascii' ||
      'iso-8859-1' ||
      'iso_8859-1' ||
      'latin1' ||
      'l1' ||
      'cp819' => 'windows-1252',
      'iso-8859-9' => 'windows-1254',
      'iso-8859-11' || 'tis-620' => 'windows-874',
      'gb2312' || 'x-gbk' || 'chinese' || 'gb_2312-80' => 'gbk',
      'ks_c_5601-1987' || 'windows-949' || 'cp949' => 'euc-kr',
      'shift-jis' ||
      'sjis' ||
      'windows-31j' ||
      'cp932' ||
      'ms_kanji' ||
      'x-sjis' => 'shift_jis',
      'utf8' || 'unicode-1-1-utf-8' => 'utf-8',
      'koi8' || 'koi8_r' || 'cskoi8r' => 'koi8-r',
      'koi8-ru' => 'koi8-u',
      'cp866' || '866' => 'ibm866',
      'big5-hkscs' || 'cn-big5' || 'x-x-big5' => 'big5',
      _ => raw,
    };
  }

  /// Whether the registry recognizes [label].
  bool supports(String label) {
    final name = normalizeLabel(label);
    return decoders.containsKey(name) || builtIn.contains(name);
  }

  /// Decodes [bytes] for a recognized label. Unknown labels return null.
  String? decode(List<int> bytes, String label) {
    final name = normalizeLabel(label);
    final custom = decoders[name];
    if (custom != null) {
      try {
        return custom(_asBytes(bytes));
      } catch (_) {
        return null;
      }
    }
    switch (name) {
      case 'utf-8':
        return const Utf8Decoder(allowMalformed: true).convert(bytes);
      case 'utf-16' || 'utf-16le' || 'utf-16be':
        return _utf16(bytes, name);
      case 'iso-2022-jp':
        return _iso2022(bytes);
      case 'gb18030':
        return _readLegacy(bytes, charset.gbk, name);
    }
    final decoder = _legacy[name];
    if (decoder == null) return null;
    try {
      return decoder.decode(bytes);
    } catch (_) {
      return _readLegacy(bytes, decoder, name);
    }
  }

  @override
  bool operator ==(Object other) =>
      other is MimeEmailCharsets &&
      mapEquals(other.decoders, decoders) &&
      decoders.entries.every(
        (entry) => identical(other.decoders[entry.key], entry.value),
      );

  @override
  int get hashCode => _mapHash(decoders);

  @override
  String toString() => 'MimeEmailCharsets(${decoders.length} custom decoders)';
}

final Map<String, Encoding> _legacy = {
  'windows-1250': charset.windows1250,
  'windows-1251': charset.windows1251,
  'windows-1252': charset.windows1252,
  'windows-1253': charset.windows1253,
  'windows-1254': charset.windows1254,
  'windows-1255': charset.windows1255,
  'windows-1256': charset.windows1256,
  'windows-1257': charset.windows1257,
  'windows-1258': charset.windows1258,
  'windows-874': charset.windows874,
  'iso-8859-2': charset.latin2,
  'iso-8859-3': charset.latin3,
  'iso-8859-4': charset.latin4,
  'iso-8859-5': charset.latinCyrillic,
  'iso-8859-6': charset.latinArabic,
  'iso-8859-7': charset.latinGreek,
  'iso-8859-8': charset.latinHebrew,
  'iso-8859-10': charset.latin6,
  'iso-8859-13': charset.latin7,
  'iso-8859-14': charset.latin8,
  'iso-8859-15': charset.latin9,
  'iso-8859-16': charset.latin10,
  'ibm866': charset.cp866,
  'koi8-r': const enough.Koi8rCodec(),
  'koi8-u': const enough.Koi8uCodec(),
  'gbk': charset.gbk,
  'big5': enough.big5,
  // charset 2.0.1 decodes some common Hangul syllables to unrelated codepoints.
  'euc-kr': korean.cp949,
  'euc-jp': charset.eucJp,
  'shift_jis': charset.shiftJis,
};

String _utf16(List<int> bytes, String name) {
  final out = StringBuffer();
  var little = name == 'utf-16le';
  var index = 0;
  if (bytes.length >= 2) {
    if (bytes[0] == 255 && bytes[1] == 254 && name != 'utf-16be') {
      little = true;
      index = 2;
    } else if (bytes[0] == 254 && bytes[1] == 255 && name != 'utf-16le') {
      little = false;
      index = 2;
    }
  }
  int unit(int at) => little
      ? bytes[at] | (bytes[at + 1] << 8)
      : (bytes[at] << 8) | bytes[at + 1];
  while (index + 1 < bytes.length) {
    final current = unit(index);
    index += 2;
    if (current >= 0xd800 && current <= 0xdbff && index + 1 < bytes.length) {
      final next = unit(index);
      if (next >= 0xdc00 && next <= 0xdfff) {
        out.writeCharCode(0x10000 + ((current - 0xd800) << 10) + next - 0xdc00);
        index += 2;
        continue;
      }
    }
    out.writeCharCode(
      current >= 0xd800 && current <= 0xdfff ? 0xfffd : current,
    );
  }
  if (index < bytes.length) out.writeCharCode(0xfffd);
  return out.toString();
}

String _readLegacy(List<int> bytes, Encoding decoder, String name) {
  final out = StringBuffer();
  for (var index = 0; index < bytes.length;) {
    final byte = bytes[index];
    var length = 1;
    if (byte >= 128) {
      length = switch (name) {
        'euc-jp' => byte == 0x8f ? 3 : 2,
        'shift_jis' => byte >= 0xa1 && byte <= 0xdf ? 1 : 2,
        'euc-kr' || 'big5' || 'gbk' || 'gb18030' => 2,
        _ => 1,
      };
    }
    if (name == 'gb18030' &&
        length == 2 &&
        index + 3 < bytes.length &&
        bytes[index + 1] >= 48 &&
        bytes[index + 1] <= 57 &&
        bytes[index + 2] >= 0x81 &&
        bytes[index + 2] <= 0xfe &&
        bytes[index + 3] >= 48 &&
        bytes[index + 3] <= 57) {
      out.writeCharCode(0xfffd);
      index += 4;
      continue;
    }
    if (index + length > bytes.length) {
      out.writeCharCode(0xfffd);
      break;
    }
    try {
      out.write(decoder.decode(bytes.sublist(index, index + length)));
      index += length;
    } catch (_) {
      out.writeCharCode(0xfffd);
      index++;
    }
  }
  return out.toString();
}

String _iso2022(List<int> bytes) {
  final out = StringBuffer();
  var state = 0;
  for (var index = 0; index < bytes.length; index++) {
    final current = bytes[index];
    if (current == 27) {
      if (index + 2 >= bytes.length) {
        out.writeCharCode(0xfffd);
        break;
      }
      final next = (bytes[index + 1], bytes[index + 2]);
      state = switch (next) {
        (40, 66) => 0,
        (40, 74) => 1,
        (40, 73) => 2,
        (36, 64) || (36, 66) => 3,
        _ => -1,
      };
      index += 2;
      if (state == -1) {
        out.writeCharCode(0xfffd);
        state = 0;
      }
    } else if (state == 3 &&
        current >= 0x21 &&
        current <= 0x7e &&
        index + 1 < bytes.length &&
        bytes[index + 1] >= 0x21 &&
        bytes[index + 1] <= 0x7e) {
      try {
        out.write(
          charset.eucJp.decode([current | 0x80, bytes[++index] | 0x80]),
        );
      } catch (_) {
        out.writeCharCode(0xfffd);
      }
    } else {
      out.writeCharCode(switch (state) {
        0 when current < 128 => current,
        1 when current == 92 => 0xa5,
        1 when current == 126 => 0x203e,
        1 when current < 128 => current,
        2 when current >= 0x21 && current <= 0x5f => 0xff61 + current - 0x21,
        _ => 0xfffd,
      });
    }
  }
  return out.toString();
}

String? _validUtf8(List<int> bytes) {
  try {
    return utf8.decode(bytes);
  } on FormatException {
    return null;
  }
}

/// Decodes a textual MIME body, using UTF-8 and then the configured fallback
/// when no supported label is supplied.
String decodeMimeEmailText(
  List<int> bytes, {
  String? charset,
  String fallbackCharset = 'windows-1252',
  MimeEmailCharsets charsets = const MimeEmailCharsets(),
}) => _decodeText(bytes, charset, fallbackCharset, charsets).$1;

/// Decodes HTML with the explicit charset, BOM, early HTML meta charset,
/// UTF-8 or the configured fallback, in that order.
String decodeMimeEmailHtml(
  List<int> bytes, {
  String? charset,
  String fallbackCharset = 'windows-1252',
  MimeEmailCharsets charsets = const MimeEmailCharsets(),
}) => _decodeText(
  bytes,
  charset ?? _htmlCharset(bytes),
  fallbackCharset,
  charsets,
).$1;

(String, MimeEmailWarningKind?) _decodeText(
  List<int> bytes,
  String? label,
  String fallback,
  MimeEmailCharsets registry,
) {
  final raw = label?.trim().toLowerCase();
  if (raw == 'us-ascii' || raw == 'iso-8859-1' || raw == 'ascii') {
    if (bytes.any((byte) => byte >= 128)) {
      if (_validUtf8(bytes) case final unicode?) {
        return (unicode, MimeEmailWarningKind.charsetMismatch);
      }
    }
  }
  if (raw != null && registry.supports(raw)) {
    final decoded = registry.decode(bytes, raw);
    if (decoded != null) {
      return (
        decoded,
        decoded.contains('\ufffd')
            ? MimeEmailWarningKind.invalidCharsetBytes
            : null,
      );
    }
  }
  final decoded =
      _validUtf8(bytes) ??
      registry.decode(bytes, fallback) ??
      const Utf8Decoder(allowMalformed: true).convert(bytes);
  return (decoded, raw == null ? null : MimeEmailWarningKind.unknownCharset);
}

String? _htmlCharset(List<int> bytes) {
  if (bytes.length >= 2) {
    if (bytes[0] == 0xff && bytes[1] == 0xfe) return 'utf-16le';
    if (bytes[0] == 0xfe && bytes[1] == 0xff) return 'utf-16be';
  }
  if (bytes.length >= 3 &&
      bytes[0] == 0xef &&
      bytes[1] == 0xbb &&
      bytes[2] == 0xbf) {
    return 'utf-8';
  }
  final end = bytes.length < 1024 ? bytes.length : 1024;
  final ascii = String.fromCharCodes(bytes.take(end).map(_lower));
  for (var index = 0; index < ascii.length;) {
    final open = ascii.indexOf('<', index);
    if (open < 0) return null;
    if (ascii.startsWith('<!--', open)) {
      final close = ascii.indexOf('-->', open + 4);
      if (close < 0) return null;
      index = close + 3;
      continue;
    }
    final close = ascii.indexOf('>', open + 1);
    if (close < 0) return null;
    index = close + 1;
    if (!ascii.startsWith('meta', open + 1) ||
        open + 5 >= close ||
        !_space(ascii.codeUnitAt(open + 5))) {
      continue;
    }
    final attrs = _readAttributes(ascii, open + 5, close);
    var label = attrs['charset'];
    if (label == null && attrs['http-equiv'] == 'content-type') {
      final content = attrs['content'];
      if (content != null) {
        final at = content.indexOf('charset');
        if (at >= 0) {
          label = _readAttributes(content, at, content.length)['charset'];
        }
      }
    }
    if (label != null && label.isNotEmpty) {
      final name = MimeEmailCharsets.normalizeLabel(label);
      return name.startsWith('utf-16') ? 'utf-8' : name;
    }
  }
  return null;
}

bool _space(int unit) => _white(unit) || unit == 10 || unit == 13 || unit == 12;

Map<String, String> _readAttributes(String text, int index, int end) {
  final attrs = <String, String>{};
  while (index < end) {
    while (index < end && _space(text.codeUnitAt(index))) {
      index++;
    }
    final start = index;
    while (index < end &&
        text.codeUnitAt(index) != 61 &&
        !_space(text.codeUnitAt(index))) {
      index++;
    }
    final name = text.substring(start, index);
    while (index < end && _space(text.codeUnitAt(index))) {
      index++;
    }
    if (index >= end) break;
    if (text.codeUnitAt(index) != 61) continue;
    index++;
    while (index < end && _space(text.codeUnitAt(index))) {
      index++;
    }
    final quote = index < end ? text.codeUnitAt(index) : 0;
    final quoted = quote == 34 || quote == 39;
    if (quoted) index++;
    final valueStart = index;
    while (index < end &&
        (quoted
            ? text.codeUnitAt(index) != quote
            : !_space(text.codeUnitAt(index)) &&
                  text.codeUnitAt(index) != 59)) {
      index++;
    }
    if (name.isNotEmpty) {
      attrs.putIfAbsent(name, () => text.substring(valueStart, index));
    }
    if (index < end && (quoted || text.codeUnitAt(index) == 59)) index++;
  }
  return attrs;
}
