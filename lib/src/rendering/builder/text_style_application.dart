/// Applies computed styles to Flutter text: the paragraph's base
/// [TextStyle], its [StrutStyle] line-height floor, `text-transform`, and
/// the metrics of an empty line.
library;

import 'package:flutter/painting.dart';

import '../../css/html_style.dart';

/// The base [TextStyle] of a paragraph laid out in a block with
/// [containerStyle].
///
/// `font-size:0` collapses the line so a box hugs its inline content — the
/// trick for a round icon button (a 12px icon must not sit in a ~20px line
/// from the default 14px font metrics). Setting the rich-text base font to a
/// ~1px line shrinks the empty-line metrics to nothing; an inline placeholder
/// (the icon) still grows the line to its own height. (A literal 0 would make
/// the inline-widget scaler divide by zero and lay out with NaN.)
///
/// The base style has no background colour: the block's background is
/// painted once by its box. The text engine hands a run's unset style
/// fields down from the base style, so a background here would be painted
/// again behind every line, doubling a translucent colour.
TextStyle paragraphBaseStyle(HtmlStyle containerStyle) =>
    containerStyle.resolvedFontSize <= 0
    ? const TextStyle(fontSize: 1, height: 1)
    : containerStyle.backgroundColor == null
    ? containerStyle.toTextStyle()
    : containerStyle
          .merge(const HtmlStyle(resets: {'background-color'}))
          .toTextStyle();

/// The container's line-height as a [StrutStyle] floor for a [TextSpan]
/// paragraph, so an inline child with a smaller line-height can't collapse
/// the line box (matches CSS: the line box is at least the block's
/// line-height, the "strut"). For `line-height: normal` the floor is the
/// height of the block's font from its metrics.
StrutStyle? strutFor(HtmlStyle style, TextLeadingDistribution distribution) {
  final fontSize = style.resolvedFontSize;
  if (fontSize <= 0) return null;
  final double? height;
  if (style.lineHeightPx != null) {
    height = style.lineHeightPx! / fontSize;
  } else if (style.lineHeight != null) {
    height = style.lineHeight;
  } else {
    // `normal`: the font's own ascent, descent and line gap.
    height = null;
  }
  final font = style.toTextStyle();
  return StrutStyle(
    fontFamily: font.fontFamily,
    fontFamilyFallback: font.fontFamilyFallback,
    fontWeight: font.fontWeight,
    fontStyle: font.fontStyle,
    fontSize: fontSize,
    height: flutterLineHeight(height),
    leadingDistribution: distribution,
    forceStrutHeight: false, // floor only; taller inline content can exceed
  );
}

/// The height of one empty line in a block with [containerStyle] (the
/// height a `<br>`-only line takes).
double emptyLineHeight(
  HtmlStyle containerStyle,
  TextStyle baseStyle, {
  TextScaler textScaler = TextScaler.noScaling,
}) {
  if ((containerStyle.lineHeightPx ?? containerStyle.lineHeight) == 0) {
    return 0;
  }
  final strut = strutFor(containerStyle, TextLeadingDistribution.even);
  final direction = containerStyle.textDirection ?? TextDirection.ltr;
  final key = (baseStyle, strut, direction, textScaler);
  final known = _emptyLineHeights[key];
  if (known != null) return known;
  if (!_listeningToFonts) {
    _listeningToFonts = true;
    // A font that loads later changes the metrics.
    PaintingBinding.instance.systemFonts.addListener(_emptyLineHeights.clear);
  }
  final probe = TextPainter(
    text: TextSpan(text: ' ', style: baseStyle),
    textDirection: direction,
    textScaler: textScaler,
    strutStyle: strut,
    textHeightBehavior: const TextHeightBehavior(
      leadingDistribution: TextLeadingDistribution.even,
    ),
  )..layout();
  final height = probe.height;
  probe.dispose();
  if (_emptyLineHeights.length > 256) _emptyLineHeights.clear();
  return _emptyLineHeights[key] = height;
}

/// Measured empty-line heights: a message has few distinct block styles,
/// and every blank line of one is as tall.
final Map<(TextStyle, StrutStyle?, TextDirection, TextScaler), double>
_emptyLineHeights = {};
bool _listeningToFonts = false;

/// The distance from the baseline to the bottom of a line of text in a
/// block with [style]: the font's descent plus half the extra leading.
double fontDescent(
  HtmlStyle style, [
  TextScaler scaler = TextScaler.noScaling,
]) {
  final base = _scaleFont(paragraphBaseStyle(style), scaler);
  final known = _fontDescents[base];
  if (known != null) return known;
  final probe = TextPainter(
    text: TextSpan(text: 'x', style: base),
    textDirection: TextDirection.ltr,
    textHeightBehavior: const TextHeightBehavior(
      leadingDistribution: TextLeadingDistribution.even,
    ),
  )..layout();
  final descent =
      probe.height -
      probe.computeDistanceToActualBaseline(TextBaseline.alphabetic);
  probe.dispose();
  if (_fontDescents.length > 256) _fontDescents.clear();
  return _fontDescents[base] = descent;
}

final Map<TextStyle, double> _fontDescents = {};

/// The share of a text run's content area with [style] (its font's ascent
/// and descent) above the baseline.
double ascentShare(TextStyle style) {
  final known = _ascentShares[style];
  if (known != null) return known;
  final probe = TextPainter(
    text: TextSpan(text: 'x', style: style.copyWith(height: 1)),
    textDirection: TextDirection.ltr,
  )..layout();
  final boxes = probe.getBoxesForSelection(
    const TextSelection(baseOffset: 0, extentOffset: 1),
  );
  final baseline = probe.computeDistanceToActualBaseline(
    TextBaseline.alphabetic,
  );
  final share = boxes.isEmpty || boxes.first.bottom <= boxes.first.top
      ? 0.8
      : ((baseline - boxes.first.top) / (boxes.first.bottom - boxes.first.top))
            .clamp(0.0, 1.0);
  probe.dispose();
  if (_ascentShares.length > 256) _ascentShares.clear();
  return _ascentShares[style] = share;
}

final Map<TextStyle, double> _ascentShares = {};

/// The ascent and descent, in px, of a line of text with [style] laid out
/// with even leading: with its line height (`height`), the box CSS gives
/// an inline element (half the leading above, half below); without one,
/// the font's own content area.
({double ascent, double descent}) lineMetrics(
  TextStyle style, [
  TextScaler scaler = TextScaler.noScaling,
]) {
  style = _scaleFont(style, scaler);
  final known = _lineMetrics[style];
  if (known != null) return known;
  final probe = TextPainter(
    text: TextSpan(text: 'x', style: style),
    textDirection: TextDirection.ltr,
    textHeightBehavior: const TextHeightBehavior(
      leadingDistribution: TextLeadingDistribution.even,
    ),
  )..layout();
  final ascent = probe.computeDistanceToActualBaseline(TextBaseline.alphabetic);
  final metrics = (ascent: ascent, descent: probe.height - ascent);
  probe.dispose();
  if (_lineMetrics.length > 256) _lineMetrics.clear();
  return _lineMetrics[style] = metrics;
}

final Map<TextStyle, ({double ascent, double descent})> _lineMetrics = {};

TextStyle _scaleFont(TextStyle style, TextScaler scaler) {
  final size = style.fontSize;
  if (size == null || scaler == TextScaler.noScaling) return style;
  return style.copyWith(fontSize: scaler.scale(size));
}

/// Whether every run in [span] has the font metrics of [base] (so the
/// paragraph needs no separate strut).
bool hasUniformTextMetrics(
  InlineSpan span,
  TextStyle inherited,
  TextStyle base,
) {
  if (span is! TextSpan) return false;
  final style = inherited.merge(span.style);
  if (style.fontSize != base.fontSize ||
      style.height != base.height ||
      style.fontFamily != base.fontFamily ||
      (style.fontWeight ?? FontWeight.normal) !=
          (base.fontWeight ?? FontWeight.normal) ||
      (style.fontStyle ?? FontStyle.normal) !=
          (base.fontStyle ?? FontStyle.normal) ||
      style.fontFamilyFallback?.join('\u0000') !=
          base.fontFamilyFallback?.join('\u0000')) {
    return false;
  }
  return span.children?.every(
        (child) => hasUniformTextMetrics(child, style, base),
      ) ??
      true;
}

final RegExp _letter = RegExp(r'^\p{L}', unicode: true);
final RegExp _wordPart = RegExp(r'^[\p{L}\p{M}\p{N}]', unicode: true);

/// Whether [char] (one code point) is a letter.
bool _isLetter(String char) {
  final unit = char.codeUnitAt(0);
  if (unit < 0x80) {
    return (unit >= 0x41 && unit <= 0x5a) || (unit >= 0x61 && unit <= 0x7a);
  }
  return _letter.hasMatch(char);
}

/// Whether [char] (one code point) belongs to a word: a letter, a mark or
/// a number.
bool _isWordPart(String char) {
  final unit = char.codeUnitAt(0);
  if (unit < 0x80) {
    return (unit >= 0x30 && unit <= 0x39) ||
        (unit >= 0x41 && unit <= 0x5a) ||
        (unit >= 0x61 && unit <= 0x7a);
  }
  return _wordPart.hasMatch(char);
}

/// Whether [char] joins the letters on either side into one word for
/// `capitalize` (an apostrophe, as in "don't"). Chrome starts a new word
/// after a full stop ("a.b.c" is "A.B.C").
bool _isMidWord(String char) =>
    char == "'" || char == '\u2019' || char == '\u00b7';

/// Whether [char] is case-ignorable around a Greek sigma (Unicode's
/// Final_Sigma context): a full stop, an apostrophe, a colon, a middle dot
/// or a mark.
bool _isCaseIgnorable(String char) =>
    char == '.' ||
    char == "'" ||
    char == '\u2019' ||
    char == ':' ||
    char == '\u00b7' ||
    _mark.hasMatch(char);

final RegExp _mark = RegExp(r'^\p{M}', unicode: true);

/// Full upper-case mappings (Unicode SpecialCasing) that `toUpperCase`
/// leaves alone: Latin ligatures and letters without a single upper-case
/// form.
const Map<String, String> _specialUpper = {
  '\u00df': 'SS',
  '\ufb00': 'FF',
  '\ufb01': 'FI',
  '\ufb02': 'FL',
  '\ufb03': 'FFI',
  '\ufb04': 'FFL',
  '\ufb05': 'ST',
  '\ufb06': 'ST',
  '\u0149': '\u02bcN',
  '\u01f0': 'J\u030c',
  '\u0587': '\u0535\u0552',
};

/// Title-case mappings that differ from the upper-case ones: the Latin
/// digraph letters and ligatures (`capitalize`).
const Map<String, String> _specialTitle = {
  '\u01c4': '\u01c5',
  '\u01c5': '\u01c5',
  '\u01c6': '\u01c5',
  '\u01c7': '\u01c8',
  '\u01c8': '\u01c8',
  '\u01c9': '\u01c8',
  '\u01ca': '\u01cb',
  '\u01cb': '\u01cb',
  '\u01cc': '\u01cb',
  '\u01f1': '\u01f2',
  '\u01f2': '\u01f2',
  '\u01f3': '\u01f2',
  '\u00df': 'Ss',
  '\ufb00': 'Ff',
  '\ufb01': 'Fi',
  '\ufb02': 'Fl',
  '\ufb03': 'Ffi',
  '\ufb04': 'Ffl',
  '\ufb05': 'St',
  '\ufb06': 'St',
  '\u0149': '\u02bcN',
};

/// Whether [locale] uses the Turkish and Azeri dotted and dotless `i`.
bool _turkic(Locale? locale) =>
    locale != null &&
    (locale.languageCode == 'tr' || locale.languageCode == 'az');

String _upper(String text, Locale? locale) {
  if (_turkic(locale)) text = text.replaceAll('i', '\u0130');
  final upper = text.toUpperCase();
  // Letters without a single upper-case letter (German sharp s, Latin
  // ligatures; Unicode SpecialCasing).
  if (!upper.runes.any((rune) => rune == 0xdf || rune >= 0x149)) return upper;
  final buffer = StringBuffer();
  for (final rune in upper.runes) {
    final char = String.fromCharCode(rune);
    buffer.write(_specialUpper[char] ?? char);
  }
  return buffer.toString();
}

/// The title case of [char], one letter (`capitalize`).
String _title(String char, Locale? locale) =>
    _specialTitle[char] ?? _upper(char, locale);

String _lower(String text, Locale? locale) {
  if (_turkic(locale)) {
    text = text.replaceAll('I', '\u0131').replaceAll('\u0130', 'i');
  } else if (text.contains('\u0130')) {
    // Capital I with dot above keeps its dot: i and a combining dot.
    text = text.replaceAll('\u0130', 'i\u0307');
  }
  final lower = text.toLowerCase();
  if (!text.contains('\u03a3')) return lower;
  // Greek capital sigma at the end of a word is the final sigma (Unicode
  // Final_Sigma: a cased letter before it and none after it, skipping
  // case-ignorable characters such as a full stop).
  final chars = lower.runes.toList();
  final original = text.runes.toList();
  if (chars.length != original.length) return lower;
  bool letterAt(int i, int step) {
    for (var j = i + step; j >= 0 && j < original.length; j += step) {
      final char = String.fromCharCode(original[j]);
      if (_isCaseIgnorable(char)) continue;
      return _isLetter(char);
    }
    return false;
  }

  for (var i = 0; i < chars.length; i++) {
    if (original[i] != 0x03a3) continue;
    if (letterAt(i, -1) && !letterAt(i, 1)) chars[i] = 0x03c2;
  }
  return String.fromCharCodes(chars);
}

/// [text] with the first letter of each word in upper case. A word that
/// [continuesWord] started in text before this run (a word split by an
/// inline element, like `wo<b>rd</b>`) is not capitalized again.
String _capitalize(String text, Locale? locale, bool continuesWord) {
  final buffer = StringBuffer();
  var inWord = continuesWord;
  // A mid-word character after a letter: whether the word goes on.
  var pendingJoin = false;
  for (final rune in text.runes) {
    final char = String.fromCharCode(rune);
    // An underscore joins the word (Unicode ExtendNumLet): "x_y" is one.
    if (_isWordPart(char) || (inWord && char == '_')) {
      if (!inWord && !pendingJoin && _isLetter(char)) {
        buffer.write(_title(char, locale));
        inWord = true;
        pendingJoin = false;
        continue;
      }
      inWord = true;
      pendingJoin = false;
      buffer.write(char);
      continue;
    }
    if (inWord && _isMidWord(char)) {
      // "don't": the apostrophe keeps the word open for a letter.
      pendingJoin = true;
      inWord = false;
      buffer.write(char);
      continue;
    }
    inWord = false;
    pendingJoin = false;
    buffer.write(char);
  }
  return buffer.toString();
}

String _fullWidth(String text) {
  final buffer = StringBuffer();
  for (final unit in text.codeUnits) {
    if (unit == 0x20) {
      buffer.writeCharCode(0x3000);
    } else if (unit >= 0x21 && unit <= 0x7e) {
      buffer.writeCharCode(unit + 0xfee0);
    } else {
      buffer.writeCharCode(unit);
    }
  }
  return buffer.toString();
}

/// Applies CSS `text-transform` to [text], with the special casing of
/// [locale] (the element's `lang`). [continuesWord] tells `capitalize`
/// that the text before this run ended inside a word.
String transformText(
  String text,
  CssTextTransform? transform, {
  Locale? locale,
  bool continuesWord = false,
}) {
  switch (transform) {
    case CssTextTransform.uppercase:
      return _upper(text, locale);
    case CssTextTransform.lowercase:
      return _lower(text, locale);
    case CssTextTransform.capitalize:
      return _capitalize(text, locale, continuesWord);
    case CssTextTransform.fullWidth:
      return _fullWidth(text);
    case CssTextTransform.none:
    case null:
      return text;
  }
}

/// Whether [text] ends inside a word: its last character is a letter, a
/// mark or a number, so `capitalize` does not start a word in the text
/// that follows it directly.
bool endsInWord(String text) {
  if (text.isEmpty) return false;
  final last = String.fromCharCode(text.runes.last);
  return _isWordPart(last);
}
