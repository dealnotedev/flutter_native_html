/// Typography that Flutter's text engine does not offer directly:
/// synthesized small capitals for fonts without them, and `word-break:
/// keep-all` for CJK and Hangul text.
library;

import 'package:flutter/painting.dart';
import 'package:flutter/widgets.dart';

import '../../css/html_style.dart';
import '../text_wrapping.dart';

final Map<(String?, String?, FontWeight?, FontStyle?), bool> _smallCaps = {};
bool _listening = false;

/// Whether [style]'s font has small capitals (the OpenType `smcp`
/// feature): whether turning the feature on changes the width of the
/// lower-case alphabet. Measured once per font and cached until the system
/// fonts change.
bool fontHasSmallCaps(TextStyle style) {
  if (!_listening) {
    _listening = true;
    PaintingBinding.instance.systemFonts.addListener(_smallCaps.clear);
  }
  final key = (
    style.fontFamily,
    style.fontFamilyFallback?.join(','),
    style.fontWeight,
    style.fontStyle,
  );
  return _smallCaps[key] ??= () {
    double width(List<FontFeature> features) {
      final painter = TextPainter(
        text: TextSpan(
          text: 'abcdefghijklmnopqrstuvwxyz',
          style: TextStyle(
            fontFamily: style.fontFamily,
            fontFamilyFallback: style.fontFamilyFallback,
            fontWeight: style.fontWeight,
            fontStyle: style.fontStyle,
            fontSize: 40,
            fontFeatures: features,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final result = painter.width;
      painter.dispose();
      return result;
    }

    return (width(const [FontFeature.enable('smcp')]) -
                width(const <FontFeature>[]))
            .abs() >
        0.01;
  }();
}

/// The size of synthesized small capitals relative to the font size
/// (Chrome draws them at 70%).
const smallCapsScale = 0.7;

/// Whether [caps] asks for small capitals ([CssFontVariantCaps.smallCaps],
/// [CssFontVariantCaps.allSmallCaps] and their petite forms, which fall
/// back to small capitals).
bool wantsSmallCaps(CssFontVariantCaps? caps) =>
    caps == CssFontVariantCaps.smallCaps ||
    caps == CssFontVariantCaps.allSmallCaps ||
    caps == CssFontVariantCaps.petiteCaps ||
    caps == CssFontVariantCaps.allPetiteCaps;

/// [text] in small capitals synthesized the way Chrome does for a font
/// without them: each run of letters that becomes small capitals is drawn
/// in upper case at [smallCapsScale] of [fontSize]. Lower-case letters
/// become small capitals; with an `all-` value, upper-case letters too.
///
/// [piece] makes the span of one run: its drawn text, the text a selection
/// copies (the original letters), and its style (null for the paragraph's
/// own). Null when nothing in [text] changes.
List<InlineSpan>? synthesizedSmallCaps(
  String text,
  double fontSize,
  CssFontVariantCaps caps,
  InlineSpan Function(String text, String? copyText, TextStyle? style) piece,
) {
  final all =
      caps == CssFontVariantCaps.allSmallCaps ||
      caps == CssFontVariantCaps.allPetiteCaps;
  bool small(String char) {
    final upper = char.toUpperCase();
    if (upper == char) return all && char.toLowerCase() != char;
    return true;
  }

  final pieces = <InlineSpan>[];
  final smaller = TextStyle(fontSize: fontSize * smallCapsScale);
  final buffer = StringBuffer();
  bool? current;
  void flush() {
    if (buffer.isEmpty) return;
    final value = buffer.toString();
    buffer.clear();
    if (current == true) {
      final upper = value.toUpperCase();
      pieces.add(
        piece(upper, upper.length == value.length ? value : null, smaller),
      );
    } else {
      pieces.add(piece(value, null, null));
    }
  }

  var changed = false;
  for (final rune in text.runes) {
    final char = String.fromCharCode(rune);
    final isSmall = small(char);
    changed |= isSmall;
    if (current != null && isSmall != current) flush();
    current = isSmall;
    buffer.write(char);
  }
  flush();
  return changed ? pieces : null;
}

/// U+2060 WORD JOINER: no line break on either side.
const wordJoiner = '\u2060';

/// Whether [rune] is a CJK ideograph, kana or Hangul letter, between which
/// line breaking needs no space.
bool _isCjk(int rune) =>
    (rune >= 0x1100 && rune <= 0x11ff) || // Hangul Jamo
    (rune >= 0x3040 && rune <= 0x30ff) || // Hiragana, Katakana
    (rune >= 0x3130 && rune <= 0x318f) || // Hangul compatibility Jamo
    (rune >= 0x3400 && rune <= 0x4dbf) || // CJK extension A
    (rune >= 0x4e00 && rune <= 0x9fff) || // CJK unified ideographs
    (rune >= 0xa960 && rune <= 0xa97f) || // Hangul Jamo extended A
    (rune >= 0xac00 && rune <= 0xd7ff) || // Hangul syllables, Jamo ext. B
    (rune >= 0xf900 && rune <= 0xfaff) || // CJK compatibility ideographs
    (rune >= 0x20000 && rune <= 0x3ffff); // CJK extensions B and later

/// `word-break: keep-all`: [text] with a [wordJoiner] between every two
/// adjacent CJK or Hangul letters, so lines break only where words do
/// (at spaces and punctuation), as Korean text expects. Returns the text
/// and what a selection copies (the joiners as [selectionFiller]s), or
/// null when [text] has no such pair.
({String text, String copyText})? keepAllText(String text) {
  StringBuffer? joined;
  StringBuffer? copied;
  var previousCjk = false;
  var index = 0;
  for (final rune in text.runes) {
    final cjk = _isCjk(rune);
    if (cjk && previousCjk) {
      if (joined == null) {
        joined = StringBuffer(text.substring(0, index));
        copied = StringBuffer(text.substring(0, index));
      }
      joined.write(wordJoiner);
      copied!.write(selectionFiller);
    }
    final char = String.fromCharCode(rune);
    joined?.write(char);
    copied?.write(char);
    index += char.length;
    previousCjk = cjk;
  }
  if (joined == null) return null;
  return (text: joined.toString(), copyText: copied.toString());
}

/// [span] between the Unicode bidirectional controls of [style]'s
/// `unicode-bidi` (in its `direction`), so mixed right-to-left and
/// left-to-right text orders like a browser's:
/// - `isolate` (`<bdi>`, an element with `dir`): LRI or RLI ... PDI;
/// - `plaintext`: FSI ... PDI;
/// - `embed`: LRE or RLE ... PDF;
/// - `bidi-override` (`<bdo>`): LRO or RLO ... PDF;
/// - `isolate-override`: both, the isolate outside.
///
/// The controls draw nothing, are not read by screen readers and copy as
/// nothing. [span] is returned as it is for `normal`.
InlineSpan bidiControlled(InlineSpan span, HtmlStyle style) {
  final bidi = style.unicodeBidi;
  if (bidi == null || bidi == CssUnicodeBidi.normal) return span;
  final rtl = style.textDirection == TextDirection.rtl;
  final isolate = String.fromCharCode(rtl ? 0x2067 : 0x2066);
  final override = String.fromCharCode(rtl ? 0x202e : 0x202d);
  final pdi = String.fromCharCode(0x2069);
  final pdf = String.fromCharCode(0x202c);
  final (open, close) = switch (bidi) {
    CssUnicodeBidi.isolate => (isolate, pdi),
    CssUnicodeBidi.plaintext => (String.fromCharCode(0x2068), pdi),
    CssUnicodeBidi.embed => (String.fromCharCode(rtl ? 0x202b : 0x202a), pdf),
    CssUnicodeBidi.bidiOverride => (override, pdf),
    CssUnicodeBidi.isolateOverride => ('$isolate$override', '$pdf$pdi'),
    CssUnicodeBidi.normal => ('', ''),
  };
  InlineSpan control(String text) =>
      CopyAsTextSpan(copyText: '', text: text, semanticsLabel: '');
  return TextSpan(children: [control(open), span, control(close)]);
}
