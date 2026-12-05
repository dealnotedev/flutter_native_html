part of 'mime_email.dart';

/// A part's media type and decoded MIME parameters.
@immutable
final class MimeEmailContentType {
  const MimeEmailContentType._(this.type, this.subtype, this.parameters);

  /// Leading type such as text or multipart.
  final String type;

  /// The media subtype.
  final String subtype;

  /// The combined type and subtype.
  String get mediaType => '$type/$subtype';

  /// The parameters, with names normalized to lowercase.
  final Map<String, String> parameters;

  /// The declared charset, when present.
  String? get charset => parameters['charset'];

  /// The multipart boundary, when present.
  String? get boundary => parameters['boundary'];

  /// Parses a Content-Type value, defaulting to plain text with US ASCII.
  static MimeEmailContentType parse(String? value) =>
      _parseContentType(value, const MimeEmailParseOptions(), (_, {limit}) {});

  @override
  bool operator ==(Object other) =>
      other is MimeEmailContentType &&
      other.type == type &&
      other.subtype == subtype &&
      mapEquals(other.parameters, parameters);

  @override
  int get hashCode => Object.hash(type, subtype, _mapHash(parameters));

  @override
  String toString() =>
      'MimeEmailContentType($mediaType, ${parameters.length} parameters)';
}

const _defaultContentType = MimeEmailContentType._('text', 'plain', {
  'charset': 'us-ascii',
});
const _digestContentType = MimeEmailContentType._('message', 'rfc822', {});

MimeEmailContentType _parseContentType(
  String? value,
  MimeEmailParseOptions options,
  _Warning warn, {
  bool digest = false,
}) {
  if (value == null) return digest ? _digestContentType : _defaultContentType;
  final (main, params) = _parameters(value, options, warn);
  final slash = main.indexOf('/');
  if (slash < 1 ||
      slash == main.length - 1 ||
      !_mediaToken(main.substring(0, slash)) ||
      !_mediaToken(main.substring(slash + 1))) {
    warn(MimeEmailWarningKind.malformedHeader);
    return _defaultContentType;
  }
  return MimeEmailContentType._(
    main.substring(0, slash).toLowerCase(),
    main.substring(slash + 1).toLowerCase(),
    params,
  );
}

bool _mediaToken(String value) =>
    value.isNotEmpty &&
    value.codeUnits.every(
      (unit) =>
          unit > 32 &&
          unit < 127 &&
          !'()<>@,;:\\"/[]?='.codeUnits.contains(unit),
    );

void _skipMimeComment(_FieldScanner scanner) {
  var depth = 0;
  do {
    final unit = scanner.take();
    if (unit == 40) depth++;
    if (unit == 41) depth--;
    if (unit == 92 && scanner.more) scanner.index++;
  } while (scanner.more && depth > 0);
}

class _FieldScanner {
  _FieldScanner(this.text);
  final String text;
  int index = 0;
  bool get more => index < text.length;
  int get code => more ? text.codeUnitAt(index) : -1;
  int take() => more ? text.codeUnitAt(index++) : -1;

  void skip() {
    while (more) {
      if (_space(code) || code == 59) {
        index++;
      } else if (code == 40) {
        _skipMimeComment(this);
      } else {
        return;
      }
    }
  }

  String scan(bool Function(int) stop) {
    final start = index;
    while (more && !stop(code)) {
      index++;
    }
    return text.substring(start, index);
  }

  String value() {
    if (code != 34) {
      return scan((unit) => _space(unit) || unit == 59 || unit == 40);
    }
    index++;
    final out = StringBuffer();
    while (more && code != 34) {
      final unit = take();
      out.writeCharCode(unit == 92 && more ? take() : unit);
    }
    if (more) index++;
    return out.toString();
  }
}

(String, Map<String, String>) _parameters(
  String value,
  MimeEmailParseOptions options,
  _Warning warn,
) {
  final scanner = _FieldScanner(value);
  scanner.skip();
  final main = scanner.scan((unit) => _space(unit) || unit == 59 || unit == 40);
  final plain = <String, String>{};
  final extended = <String, String>{};
  final continuations = <String, Map<int, (String, bool)>>{};
  var truncated = false;
  while (scanner.more) {
    scanner.skip();
    if (!scanner.more) break;
    final name = scanner
        .scan((unit) => _space(unit) || unit == 61 || unit == 59 || unit == 40)
        .toLowerCase();
    while (_space(scanner.code)) {
      scanner.index++;
    }
    if (scanner.code != 61) {
      if (name.isEmpty && scanner.more) scanner.index++;
      continue;
    }
    scanner.index++;
    while (_space(scanner.code)) {
      scanner.index++;
    }
    final raw = scanner.value();
    final star = name.indexOf('*');
    if (star < 0) {
      if (name.isNotEmpty) {
        plain.putIfAbsent(
          name,
          () => decodeMimeEmailHeader(
            raw,
            fallbackCharset: options.fallbackCharset,
            charsets: options.charsets,
          ),
        );
      }
      continue;
    }
    if (star == 0) continue;
    final key = name.substring(0, star);
    final suffix = name.substring(star + 1);
    if (suffix.isEmpty) {
      extended.putIfAbsent(key, () => _decodeParameter([(raw, true)], options));
      continue;
    }
    final encoded = suffix.endsWith('*');
    final number = encoded ? suffix.substring(0, suffix.length - 1) : suffix;
    final index = int.tryParse(number);
    if (index == null || index < 0) continue;
    if (index >= options.maxParameterSections) {
      truncated = true;
      continue;
    }
    (continuations[key] ??= {}).putIfAbsent(index, () => (raw, encoded));
  }
  if (truncated) {
    warn(
      MimeEmailWarningKind.limitReached,
      limit: MimeEmailLimit.parameterSections,
    );
  }
  for (final entry in continuations.entries) {
    final sections = <(String, bool)>[];
    for (var index = 0; index < entry.value.length; index++) {
      final section = entry.value[index];
      if (section == null) break;
      sections.add(section);
    }
    if (sections.isNotEmpty) {
      extended.putIfAbsent(
        entry.key,
        () => _decodeParameter(sections, options),
      );
    }
  }
  return (main, Map.unmodifiable({...plain, ...extended}));
}

String _decodeParameter(
  List<(String, bool)> sections,
  MimeEmailParseOptions options,
) {
  final out = BytesBuilder();
  String? label;
  for (var index = 0; index < sections.length; index++) {
    var (value, encoded) = sections[index];
    if (index == 0 && encoded) {
      final a = value.indexOf("'");
      final b = a < 0 ? -1 : value.indexOf("'", a + 1);
      if (b >= 0) {
        label = value.substring(0, a);
        value = value.substring(b + 1);
      }
    }
    for (var at = 0; at < value.length; at++) {
      final unit = value.codeUnitAt(at);
      if (encoded && unit == 37 && at + 2 < value.length) {
        final a = _hex(value.codeUnitAt(at + 1));
        final b = _hex(value.codeUnitAt(at + 2));
        if (a >= 0 && b >= 0) {
          out.addByte(a * 16 + b);
          at += 2;
          continue;
        }
      }
      if (unit <= 255) {
        out.addByte(unit);
      } else {
        var end = at + 1;
        if (unit >= 0xd800 && unit <= 0xdbff && end < value.length) end++;
        out.add(utf8.encode(value.substring(at, end)));
        at = end - 1;
      }
    }
  }
  return _decodeText(
    out.takeBytes(),
    label,
    options.fallbackCharset,
    options.charsets,
  ).$1;
}
