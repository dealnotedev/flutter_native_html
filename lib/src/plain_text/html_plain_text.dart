import 'package:flutter/foundation.dart' show immutable, listEquals;
import 'package:flutter/painting.dart' show Color;

import '../parsing/html_email_parser.dart';
import '../parsing/utf16.dart';
import 'plain_text_decoder.dart';
import 'plain_text_document.dart';
import 'plain_text_sections.dart';

/// The `format` parameter of a `text/plain` body (RFC 3676).
enum HtmlPlainTextFormat {
  /// `format=fixed`, the default: every line is shown as sent.
  fixed,

  /// `format=flowed`: lines ending in a space are soft line breaks, and
  /// paragraphs reflow to the view's width (RFC 3676).
  flowed;

  /// The format and `DelSp` of a MIME `Content-Type` value such as
  /// `text/plain; charset="utf-8"; format=flowed; delsp=yes`.
  ///
  /// Parameter names and values are case-insensitive, and values may be
  /// quoted. A missing or unparsable value, another media type than
  /// `text/plain`, or a format other than `flowed` gives
  /// [HtmlPlainTextFormat.fixed] and `delSp: false`; `delsp=yes` counts
  /// only for `format=flowed`. Parsing the MIME message itself (and
  /// decoding its charset and transfer encoding) stays with the host:
  /// pass the body part's own `Content-Type`.
  ///
  /// ```dart
  /// final (:format, :delSp) = HtmlPlainTextFormat.fromContentType(
  ///   part.contentType,
  /// );
  /// HtmlEmailView.plainText(part.text, format: format, delSp: delSp);
  /// ```
  static ({HtmlPlainTextFormat format, bool delSp}) fromContentType(
    String? contentType,
  ) {
    const fixed = (format: HtmlPlainTextFormat.fixed, delSp: false);
    if (contentType == null) return fixed;
    final parameters = _contentTypeParameters(contentType);
    if (parameters == null) return fixed;
    if (parameters['format'] != 'flowed') return fixed;
    return (
      format: HtmlPlainTextFormat.flowed,
      delSp: parameters['delsp'] == 'yes',
    );
  }
}

/// The lower-case parameters of a `Content-Type` value, or null when its
/// media type is not `text/plain` (a value without a media type is read
/// for its parameters alone).
Map<String, String>? _contentTypeParameters(String value) {
  var i = 0;
  final length = value.length;
  bool isSpace(int c) => c == 0x20 || c == 0x09 || c == 0x0d || c == 0x0a;
  void skipSpaces() {
    while (i < length && isSpace(value.codeUnitAt(i))) {
      i++;
    }
  }

  skipSpaces();
  // The media type, up to the first `;`.
  final semicolon = value.indexOf(';', i);
  final typeEnd = semicolon < 0 ? length : semicolon;
  final type = value.substring(i, typeEnd).trim().toLowerCase();
  if (type.isNotEmpty && !type.contains('=') && type != 'text/plain') {
    return null;
  }
  i = type.contains('=') ? i : typeEnd;
  final parameters = <String, String>{};
  while (i < length) {
    if (value.codeUnitAt(i) == 0x3b) i++;
    skipSpaces();
    final nameStart = i;
    while (i < length) {
      final c = value.codeUnitAt(i);
      if (c == 0x3d || c == 0x3b) break;
      i++;
    }
    final name = value.substring(nameStart, i).trim().toLowerCase();
    if (i >= length || value.codeUnitAt(i) != 0x3d) {
      continue;
    }
    i++; // `=`
    skipSpaces();
    final buffer = StringBuffer();
    if (i < length && value.codeUnitAt(i) == 0x22) {
      // A quoted string with backslash escapes.
      i++;
      while (i < length) {
        final c = value.codeUnitAt(i);
        if (c == 0x5c && i + 1 < length) {
          buffer.writeCharCode(value.codeUnitAt(i + 1));
          i += 2;
          continue;
        }
        if (c == 0x22) {
          i++;
          break;
        }
        buffer.writeCharCode(c);
        i++;
      }
      while (i < length && value.codeUnitAt(i) != 0x3b) {
        i++;
      }
    } else {
      final start = i;
      while (i < length && value.codeUnitAt(i) != 0x3b) {
        i++;
      }
      buffer.write(value.substring(start, i).trim());
    }
    if (name.isNotEmpty) {
      parameters.putIfAbsent(name, () => buffer.toString().toLowerCase());
    }
  }
  return parameters;
}

/// How [HtmlEmailView.plainText] and [parsePlainTextEmail] present a
/// `text/plain` body.
///
/// Quote levels are drawn the way Thunderbird draws them: an indented
/// block with a coloured bar on its start side (the right side for a
/// right-to-left quote), the bar colour cycling through [quoteBarColors]
/// (or [darkQuoteBarColors] in dark mode) by level. Signatures are dimmed
/// to [signatureOpacity].
///
/// Value equality over every field (colour lists by [listEquals]), so a
/// style created inline in `build` does not convert the text again.
@immutable
class HtmlPlainTextStyle {
  /// Creates a plain-text presentation.
  ///
  /// The colour lists must not be empty (an empty list falls back to the
  /// default palette); [quoteBarWidth] and [quoteIndent] are at least 0,
  /// [maxQuoteDepth] is between 1 and 32, [signatureOpacity] between 0 and
  /// 1, and [tabSize] at least 1.
  const HtmlPlainTextStyle({
    this.monospace = false,
    this.monospaceFontFamily,
    this.softWrap = true,
    this.quoteBarColors = defaultQuoteBarColors,
    this.darkQuoteBarColors = defaultDarkQuoteBarColors,
    this.quoteBarWidth = 2,
    this.quoteIndent = 8,
    this.maxQuoteDepth = 10,
    this.signatureOpacity = 0.6,
    this.tabSize = 8,
  }) : assert(quoteBarWidth >= 0 && quoteBarWidth < double.infinity),
       assert(quoteIndent >= 0 && quoteIndent < double.infinity),
       assert(maxQuoteDepth >= 1 && maxQuoteDepth <= 32),
       assert(signatureOpacity >= 0 && signatureOpacity <= 1),
       assert(tabSize >= 1);

  /// The bar colours of quote levels 1, 2, 3, … on a light canvas, reused
  /// in turn for deeper levels: blue, green, orange, purple and red.
  static const List<Color> defaultQuoteBarColors = [
    Color(0xFF1A73E8),
    Color(0xFF188038),
    Color(0xFFE37400),
    Color(0xFF9334E6),
    Color(0xFFD93025),
  ];

  /// The bar colours of quote levels on a dark canvas: lighter tones of
  /// [defaultQuoteBarColors].
  static const List<Color> defaultDarkQuoteBarColors = [
    Color(0xFF8AB4F8),
    Color(0xFF81C995),
    Color(0xFFFDD663),
    Color(0xFFC58AF9),
    Color(0xFFF28B82),
  ];

  /// Whether the text is set in a monospace font, as a terminal mail
  /// client shows it. False (the default) uses the view's font.
  final bool monospace;

  /// The monospace font family to use with [monospace]; null uses the
  /// platform's generic `monospace` family.
  final String? monospaceFontFamily;

  /// Whether long lines wrap at the view's width (the default). False keeps
  /// every line on one line, as sent (combine with
  /// [HtmlOverflowStrategy.horizontalScroll] to pan across them).
  final bool softWrap;

  /// The bar colours of quote levels on a light canvas, cycled by level.
  final List<Color> quoteBarColors;

  /// The bar colours of quote levels on a dark canvas, cycled by level.
  final List<Color> darkQuoteBarColors;

  /// The width of a quote level's bar, in logical pixels.
  final double quoteBarWidth;

  /// The space between a quote level's bar and its text, in logical
  /// pixels.
  final double quoteIndent;

  /// The deepest quote level drawn; deeper lines join this level.
  final int maxQuoteDepth;

  /// The opacity of a signature (its `-- ` separator included).
  final double signatureOpacity;

  /// The distance between tab stops, in spaces.
  final int tabSize;

  /// Returns a copy with the given fields replaced. Set
  /// [clearMonospaceFontFamily] to reset [monospaceFontFamily] to null.
  HtmlPlainTextStyle copyWith({
    bool? monospace,
    String? monospaceFontFamily,
    bool clearMonospaceFontFamily = false,
    bool? softWrap,
    List<Color>? quoteBarColors,
    List<Color>? darkQuoteBarColors,
    double? quoteBarWidth,
    double? quoteIndent,
    int? maxQuoteDepth,
    double? signatureOpacity,
    int? tabSize,
  }) => HtmlPlainTextStyle(
    monospace: monospace ?? this.monospace,
    monospaceFontFamily: clearMonospaceFontFamily
        ? null
        : monospaceFontFamily ?? this.monospaceFontFamily,
    softWrap: softWrap ?? this.softWrap,
    quoteBarColors: quoteBarColors ?? this.quoteBarColors,
    darkQuoteBarColors: darkQuoteBarColors ?? this.darkQuoteBarColors,
    quoteBarWidth: quoteBarWidth ?? this.quoteBarWidth,
    quoteIndent: quoteIndent ?? this.quoteIndent,
    maxQuoteDepth: maxQuoteDepth ?? this.maxQuoteDepth,
    signatureOpacity: signatureOpacity ?? this.signatureOpacity,
    tabSize: tabSize ?? this.tabSize,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is HtmlPlainTextStyle &&
          other.monospace == monospace &&
          other.monospaceFontFamily == monospaceFontFamily &&
          other.softWrap == softWrap &&
          listEquals(other.quoteBarColors, quoteBarColors) &&
          listEquals(other.darkQuoteBarColors, darkQuoteBarColors) &&
          other.quoteBarWidth == quoteBarWidth &&
          other.quoteIndent == quoteIndent &&
          other.maxQuoteDepth == maxQuoteDepth &&
          other.signatureOpacity == signatureOpacity &&
          other.tabSize == tabSize;

  @override
  int get hashCode => Object.hash(
    monospace,
    monospaceFontFamily,
    softWrap,
    Object.hashAll(quoteBarColors),
    Object.hashAll(darkQuoteBarColors),
    quoteBarWidth,
    quoteIndent,
    maxQuoteDepth,
    signatureOpacity,
    tabSize,
  );

  @override
  String toString() =>
      'HtmlPlainTextStyle(monospace: $monospace, softWrap: $softWrap, '
      'maxQuoteDepth: $maxQuoteDepth)';
}

/// Normalizes decoded `text/plain` for composition with other text parts.
///
/// Converts line breaks to LF, removes control characters and a final line
/// break, and joins flowed lines according to [format] and [delSp]. Quoted
/// lines keep their depth as `>` prefixes in the returned fixed text. Unlike
/// [parsePlainTextEmail], this function creates no parse tree.
String normalizeHtmlPlainText(
  String text, {
  HtmlPlainTextFormat format = HtmlPlainTextFormat.fixed,
  bool delSp = false,
}) {
  final source = htmlWellFormed(text);
  if (format == HtmlPlainTextFormat.fixed) {
    return normalizePlainTextBody(source);
  }
  final lines = decodePlainText(
    source,
    flowed: true,
    delSp: delSp,
    maxDepth: source.length,
  );
  final result = StringBuffer();
  for (final (index, line) in lines.indexed) {
    if (index > 0) result.writeln();
    if (line.depth > 0) {
      result.write('>' * line.depth);
      if (line.text.isNotEmpty) result.write(' ');
    }
    result.write(line.text);
  }
  return result.toString();
}

/// Converts a `text/plain` body into a document [HtmlEmailView.document]
/// (and [HtmlEmailView.plainText], which calls it) renders.
///
/// [text] is decoded Unicode: MIME, charset and transfer decoding stay
/// with the host. Line breaks are normalized (CRLF and CR become LF, a
/// leading byte order mark and the final line break are removed, control
/// characters other than TAB, LF and form feed are dropped). [format] and
/// [delSp] follow the part's `Content-Type` (see
/// [HtmlPlainTextFormat.fromContentType]): `format=flowed` paragraphs
/// reflow per RFC 3676, fixed lines are kept as sent.
///
/// The text only ever becomes DOM text nodes, never markup, so no input
/// can create elements, attributes or CSS. `>` quote levels become nested
/// `blockquote[type=cite]` with a coloured bar ([HtmlPlainTextStyle]), the
/// signature (from its `-- ` line) is dimmed, attribution and separator
/// lines stay ordinary text, and URLs, e-mail addresses and bare domains
/// are linked by the view's auto-linking. A select-all copy gives the
/// decoded text exactly: no `>` markers, stuffing or soft breaks, blank
/// lines kept.
///
/// The document records its quoted, forwarded and signature sections
/// exactly, so [HtmlRenderConfig.quotedText] folds them without heuristics:
/// a reply such as `Thanks!\n\nOn … wrote:\n> …` shows `Thanks!` and a
/// toggle. Keep the returned instance: a copy into another [ParsedEmail]
/// loses those sections.
///
/// Pure Dart with no Flutter binding, so it may run in `Isolate.run`.
/// Linear in the length of [text]. Throws an [HtmlContentLimitException]
/// with [HtmlContentLimit.htmlCharacters] when [text] is longer than
/// [maxCharacters], or with [HtmlContentLimit.domNodes] when the document
/// would need more than [maxDomNodes] nodes.
ParsedEmail parsePlainTextEmail(
  String text, {
  HtmlPlainTextFormat format = HtmlPlainTextFormat.fixed,
  bool delSp = false,
  HtmlPlainTextStyle style = const HtmlPlainTextStyle(),
  int maxCharacters = 2 * 1024 * 1024,
  int maxDomNodes = 50000,
}) {
  if (text.length > maxCharacters) {
    throw HtmlContentLimitException(
      HtmlContentLimit.htmlCharacters,
      observed: text.length,
      allowed: maxCharacters,
    );
  }
  final flowed = format == HtmlPlainTextFormat.flowed;
  final lines = decodePlainText(
    htmlWellFormed(text),
    flowed: flowed,
    delSp: flowed && delSp,
    maxDepth: style.maxQuoteDepth,
  );
  final structure = findPlainTextStructure(lines, flowed: flowed);
  return buildPlainTextDocument(
    lines,
    structure,
    style,
    maxDomNodes: maxDomNodes,
  );
}
