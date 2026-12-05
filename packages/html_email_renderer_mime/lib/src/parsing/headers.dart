part of 'mime_email.dart';

/// One unfolded header as name and value.
@immutable
final class MimeEmailHeader {
  /// Creates an unfolded field.
  const MimeEmailHeader(this.name, this.value);

  /// Field name, in source case.
  final String name;

  /// Raw, unfolded value.
  final String value;

  @override
  bool operator ==(Object other) =>
      other is MimeEmailHeader && other.name == name && other.value == value;

  @override
  int get hashCode => Object.hash(name, value);

  @override
  String toString() => 'MimeEmailHeader(${value.length} units)';
}

/// The ordered header list, preserving repeated names.
@immutable
final class MimeEmailHeaders {
  MimeEmailHeaders._(List<MimeEmailHeader> fields, [this._decoded = const {}])
    : list = List.unmodifiable(fields);

  /// Headers in source order.
  final List<MimeEmailHeader> list;
  final Map<String, String> _decoded;

  late final _byName = <String, List<String>>{}..addEntries(_group());

  Iterable<MapEntry<String, List<String>>> _group() {
    final grouped = <String, List<String>>{};
    for (final field in list) {
      (grouped[field.name.toLowerCase()] ??= []).add(field.value);
    }
    return grouped.entries;
  }

  /// The first raw value, matching the name case insensitively.
  String? operator [](String name) => _byName[name.toLowerCase()]?.first;

  /// All the raw values with this name, in their original order.
  List<String> all(String name) =>
      List.unmodifiable(_byName[name.toLowerCase()] ?? const <String>[]);

  /// The first field decoded as a one-line RFC 2047 header.
  String? decoded(String name) {
    final raw = this[name];
    return raw == null
        ? null
        : _decoded[name.toLowerCase()] ?? decodeMimeEmailHeader(raw);
  }

  /// Whether the name is present.
  bool contains(String name) => _byName.containsKey(name.toLowerCase());

  /// The number of fields, including repeated fields.
  int get length => list.length;

  @override
  bool operator ==(Object other) =>
      other is MimeEmailHeaders &&
      listEquals(list, other.list) &&
      mapEquals(_decoded, other._decoded);

  @override
  int get hashCode => Object.hash(Object.hashAll(list), _mapHash(_decoded));

  @override
  String toString() => 'MimeEmailHeaders($length fields)';
}

String _oneLine(String value) {
  final out = StringBuffer();
  for (final unit in value.codeUnits) {
    out.writeCharCode(unit < 32 || unit == 127 ? 32 : unit);
  }
  return out.toString().trim();
}

typedef _Warning =
    void Function(MimeEmailWarningKind kind, {MimeEmailLimit? limit});

(MimeEmailHeaders, int) _headers(
  Uint8List source,
  int start,
  int end,
  MimeEmailParseOptions options,
  _Warning warn,
  void Function(int) scan,
) {
  final fields = <MimeEmailHeader>[];
  final decoded = <String, String>{};
  final value = BytesBuilder();
  String? name;
  void save() {
    final field = name;
    if (field == null) return;
    final bytes = value.takeBytes();
    final raw = _decodeText(
      bytes,
      null,
      options.fallbackCharset,
      options.charsets,
    ).$1.trim();
    fields.add(MimeEmailHeader(field, raw));
    decoded.putIfAbsent(
      field.toLowerCase(),
      () => decodeMimeEmailHeader(
        raw,
        fallbackCharset: options.fallbackCharset,
        charsets: options.charsets,
      ),
    );
    name = null;
  }

  var cursor = start;
  MimeEmailLimit? limit;
  while (cursor < end) {
    final line = cursor;
    while (cursor < end && source[cursor] != 10) {
      cursor++;
    }
    var stop = cursor;
    if (cursor < end) cursor++;
    scan(cursor - line);
    if (stop > line && source[stop - 1] == 13) stop--;
    if (stop == line) break;
    if (limit != null) continue;
    if (stop - start > options.maxHeaderBytes) {
      limit = MimeEmailLimit.headerBytes;
      continue;
    }
    if (_white(source[line])) {
      if (name == null) {
        warn(MimeEmailWarningKind.malformedHeader);
      } else {
        value.add(Uint8List.sublistView(source, line, stop));
      }
      continue;
    }
    save();
    if (fields.length >= options.maxHeaders) {
      limit = MimeEmailLimit.headers;
      continue;
    }
    if (line == start &&
        stop - line > 5 &&
        source[line] == 70 &&
        source[line + 1] == 114 &&
        source[line + 2] == 111 &&
        source[line + 3] == 109 &&
        source[line + 4] == 32 &&
        !_mboxHasHeaderColon(source, line + 5, stop)) {
      continue;
    }
    var colon = line;
    while (colon < stop && source[colon] != 58) {
      colon++;
    }
    if (colon == line || colon == stop) {
      warn(MimeEmailWarningKind.malformedHeader);
      continue;
    }
    final field = String.fromCharCodes(source, line, colon).trim();
    if (field.isEmpty ||
        !field.codeUnits.every((unit) => unit > 32 && unit < 127)) {
      warn(MimeEmailWarningKind.malformedHeader);
      continue;
    }
    name = field;
    value.add(Uint8List.sublistView(source, colon + 1, stop));
  }
  save();
  if (limit != null) warn(MimeEmailWarningKind.limitReached, limit: limit);
  return (MimeEmailHeaders._(fields, Map.unmodifiable(decoded)), cursor);
}

bool _mboxHasHeaderColon(Uint8List bytes, int start, int end) {
  for (var index = start; index < end && !_white(bytes[index]); index++) {
    if (bytes[index] == 58) return true;
  }
  return false;
}

/// Decodes RFC 2047 words in a header, including adjacent encoded words.
String decodeMimeEmailHeader(
  String value, {
  String fallbackCharset = 'windows-1252',
  MimeEmailCharsets charsets = const MimeEmailCharsets(),
}) {
  final out = StringBuffer();
  final pending = BytesBuilder();
  String? previousCharset;
  void flush() {
    if (previousCharset case final label?) {
      out.write(
        _decodeText(pending.takeBytes(), label, fallbackCharset, charsets).$1,
      );
      previousCharset = null;
    }
  }

  var cursor = 0;
  while (cursor < value.length) {
    final search = value.indexOf('=?', cursor);
    if (search < 0) break;
    final parsed = _encodedWord(value, search);
    if (parsed == null) {
      flush();
      out.write(value.substring(cursor, search + 2));
      cursor = search + 2;
      continue;
    }
    final (end, encoding, bytes) = parsed;
    final between = value.substring(cursor, search);
    if (previousCharset == null || !between.codeUnits.every(_space)) {
      flush();
      out.write(between);
    }
    if (previousCharset != encoding) flush();
    previousCharset = encoding;
    pending.add(bytes);
    cursor = end;
  }
  flush();
  out.write(value.substring(cursor));
  return _oneLine(out.toString());
}

(int, String, Uint8List)? _encodedWord(String text, int start) {
  final limit = start + 256 < text.length ? start + 256 : text.length;
  var labelEnd = start + 2;
  while (labelEnd < limit) {
    final unit = text.codeUnitAt(labelEnd);
    if (unit == 63 || _space(unit)) break;
    labelEnd++;
  }
  if (labelEnd == start + 2 ||
      labelEnd + 3 >= limit ||
      text.codeUnitAt(labelEnd) != 63 ||
      text.codeUnitAt(labelEnd + 2) != 63) {
    return null;
  }
  final kind = _lower(text.codeUnitAt(labelEnd + 1));
  if (kind != 98 && kind != 113) return null;
  final dataStart = labelEnd + 3;
  var end = dataStart;
  while (end + 1 < limit &&
      !(text.codeUnitAt(end) == 63 && text.codeUnitAt(end + 1) == 61)) {
    end++;
  }
  if (end + 1 >= limit) return null;
  final label = MimeEmailCharsets.normalizeLabel(
    text.substring(start + 2, labelEnd),
  );
  final data = text.substring(dataStart, end).codeUnits;
  final (decoded, malformed) = kind == 98
      ? _decodeBase64(data)
      : _quotedPrintable(data, header: true);
  return malformed ? null : (end + 2, label, decoded);
}
