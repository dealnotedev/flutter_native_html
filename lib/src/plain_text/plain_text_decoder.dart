/// Decoding of `text/plain` message bodies into quote-levelled lines:
/// line-break and control-character normalization, `>` quote markers, and
/// RFC 3676 `format=flowed` (space stuffing, soft line breaks, `DelSp`).
///
/// The input is decoded Unicode: MIME, charset and transfer decoding are
/// the host's job. Internal to the package.
library;

import 'package:flutter/foundation.dart' show immutable, internal;

/// One decoded line of a plain-text body: what renders as one line (a
/// flowed paragraph is one line that wraps).
@internal
@immutable
final class PlainTextLine {
  /// A line of [text] at quote [depth], made of [physicalLines] lines of
  /// the source.
  const PlainTextLine(this.depth, this.text, {this.physicalLines = 1});

  /// The quote level, clamped to the decoder's maximum: 0 for new text.
  final int depth;

  /// The text without quote markers, space stuffing or soft line breaks.
  final String text;

  /// How many source lines were joined into this one (format=flowed).
  final int physicalLines;

  /// Whether the line has no characters at all.
  bool get isEmpty => text.isEmpty;

  @override
  bool operator ==(Object other) =>
      other is PlainTextLine &&
      other.depth == depth &&
      other.text == text &&
      other.physicalLines == physicalLines;

  @override
  int get hashCode => Object.hash(depth, text, physicalLines);

  @override
  String toString() =>
      'PlainTextLine($depth, "$text"'
      '${physicalLines == 1 ? '' : ', $physicalLines lines'})';
}

/// [text] with CRLF and CR turned into LF, a form feed into a line break, a
/// leading byte order mark removed, the other C0 control characters except
/// TAB and LF dropped, and the body's final line break removed. Linear in
/// the length of [text].
@internal
String normalizePlainTextBody(String text) {
  final buffer = StringBuffer();
  final length = text.length;
  var start = 0;
  if (length > 0 && text.codeUnitAt(0) == 0xfeff) start = 1;
  var runStart = start;
  void flush(int end) {
    if (end > runStart) buffer.write(text.substring(runStart, end));
  }

  for (var i = start; i < length; i++) {
    final c = text.codeUnitAt(i);
    if (c >= 0x20 || c == 0x09 || c == 0x0a) continue;
    flush(i);
    runStart = i + 1;
    if (c == 0x0d) {
      // CRLF becomes the LF that follows; a lone CR becomes LF.
      if (i + 1 < length && text.codeUnitAt(i + 1) == 0x0a) continue;
      buffer.writeCharCode(0x0a);
    } else if (c == 0x0c) {
      buffer.writeCharCode(0x0a);
    }
  }
  flush(length);
  final result = buffer.toString();
  return result.endsWith('\n')
      ? result.substring(0, result.length - 1)
      : result;
}

/// Decodes [text] into lines.
///
/// With [flowed] false (`format=fixed`, the default of `text/plain`), every
/// line is kept as sent. Its quote depth is the leading run of `>`, each
/// optionally followed by one space (`'>>> a'`, `'> > > a'` and
/// `'>> > a'` are all depth 3), and the space after the last `>` is
/// removed; an unquoted line is not unstuffed, its leading space is
/// indentation. [delSp] is ignored.
///
/// With [flowed] true (RFC 3676): the depth is the number of contiguous
/// leading `>`; one space after them is stuffing and is removed (also at
/// depth 0, which unstuffs `' From'` and `' >'`); a line ending in a space
/// is flowed (a soft line break), except the signature separator `'-- '`,
/// and joins the next line of the same depth into one paragraph (a
/// signature separator always starts a line of its own). With
/// [delSp] exactly one trailing space of each flowed line is deleted when
/// joining, so CJK text and long URLs rejoin without a space. A flowed line
/// followed by a line of another depth, or by the end of the body, is
/// treated as fixed; one followed by an empty line ends its paragraph with
/// that empty line, adding no blank line.
///
/// Depths above [maxDepth] are clamped to it. Linear in the length of
/// [text].
@internal
List<PlainTextLine> decodePlainText(
  String text, {
  bool flowed = false,
  bool delSp = false,
  int maxDepth = 10,
}) {
  final body = normalizePlainTextBody(text);
  if (body.isEmpty) return const [];
  final depths = <int>[];
  final contents = <String>[];
  var lineStart = 0;
  while (true) {
    var end = body.indexOf('\n', lineStart);
    if (end < 0) end = body.length;
    final (depth, content) = flowed
        ? _parseFlowedLine(body, lineStart, end)
        : _parseFixedLine(body, lineStart, end);
    depths.add(depth);
    contents.add(content);
    if (end >= body.length) break;
    lineStart = end + 1;
  }
  int clamp(int depth) => depth > maxDepth ? maxDepth : depth;
  if (!flowed) {
    return [
      for (var i = 0; i < contents.length; i++)
        PlainTextLine(clamp(depths[i]), contents[i]),
    ];
  }
  // Whether line [index] is flowed and continues on the next line: one of
  // the same depth that is not a signature separator (which always starts
  // a line of its own).
  bool joinsNext(int index) =>
      _isFlowed(contents[index]) &&
      index + 1 < contents.length &&
      depths[index + 1] == depths[index] &&
      contents[index + 1] != '-- ';
  final lines = <PlainTextLine>[];
  var i = 0;
  while (i < contents.length) {
    final depth = depths[i];
    var physical = 1;
    var current = contents[i];
    if (!joinsNext(i)) {
      lines.add(PlainTextLine(clamp(depth), current));
      i++;
      continue;
    }
    final paragraph = StringBuffer();
    while (true) {
      if (!joinsNext(i)) {
        paragraph.write(current);
        i++;
        break;
      }
      // A soft line break: the line continues on the next one.
      paragraph.write(
        delSp ? current.substring(0, current.length - 1) : current,
      );
      i++;
      physical++;
      current = contents[i];
    }
    lines.add(
      PlainTextLine(
        clamp(depth),
        paragraph.toString(),
        physicalLines: physical,
      ),
    );
  }
  return lines;
}

/// Whether a flowed-format line (after unstuffing) ends in a soft break.
bool _isFlowed(String content) => content.endsWith(' ') && content != '-- ';

/// The depth and content of the fixed-format line `body[start, end)`.
(int, String) _parseFixedLine(String body, int start, int end) {
  var i = start;
  var depth = 0;
  while (i < end && body.codeUnitAt(i) == 0x3e) {
    depth++;
    i++;
    if (i < end && body.codeUnitAt(i) == 0x20) i++;
  }
  return (depth, body.substring(i, end));
}

/// The depth and unstuffed content of the flowed-format line
/// `body[start, end)` (RFC 3676 §4.4 and §4.5).
(int, String) _parseFlowedLine(String body, int start, int end) {
  var i = start;
  var depth = 0;
  while (i < end && body.codeUnitAt(i) == 0x3e) {
    depth++;
    i++;
  }
  if (i < end && body.codeUnitAt(i) == 0x20) i++;
  return (depth, body.substring(i, end));
}
