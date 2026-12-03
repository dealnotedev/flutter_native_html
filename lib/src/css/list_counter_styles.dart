/// The predefined counter styles of CSS Counter Styles 3 that
/// `list-style-type` names, as Chrome draws them in list markers.
/// Internal to the package.
library;

/// The marker a `list-style-type` gives a list item.
sealed class CssListMarkerKind {
  const CssListMarkerKind();
}

/// A marker drawn as text (`1. `, `iv. `, `→ `), its suffix included.
final class CssTextMarker extends CssListMarkerKind {
  /// A marker that reads [text].
  const CssTextMarker(this.text);

  /// The marker's text, with the counter style's suffix (`. ` for
  /// `decimal`, `、` for `cjk-decimal`) or a string marker as written.
  final String text;

  @override
  bool operator ==(Object other) =>
      other is CssTextMarker && other.text == text;

  @override
  int get hashCode => text.hashCode;

  @override
  String toString() => 'CssTextMarker("$text")';
}

/// The shape of a [CssSymbolMarker].
enum CssMarkerSymbol {
  /// A filled circle (`disc`).
  disc,

  /// A hollow circle (`circle`).
  circle,

  /// A filled square (`square`).
  square,
}

/// A bullet (`disc`, `circle`, `square`): Chrome draws it as a shape whose
/// size follows the font's ascent, whatever the font's own bullet glyph.
final class CssSymbolMarker extends CssListMarkerKind {
  /// A bullet of [symbol].
  const CssSymbolMarker(this.symbol);

  /// The bullet's shape.
  final CssMarkerSymbol symbol;

  /// The character a text rendering of the bullet uses (for semantics and
  /// tests).
  String get character => switch (symbol) {
    CssMarkerSymbol.disc => '•',
    CssMarkerSymbol.circle => '◦',
    CssMarkerSymbol.square => '▪',
  };

  @override
  bool operator ==(Object other) =>
      other is CssSymbolMarker && other.symbol == symbol;

  @override
  int get hashCode => symbol.hashCode;

  @override
  String toString() => 'CssSymbolMarker($symbol)';
}

/// The counter styles of `list-style-type`.
abstract final class CssCounterStyles {
  /// The marker of a list item whose computed `list-style-type` is [type]
  /// (a lower-case counter style name, or a string in double quotes) and
  /// whose ordinal is [value]; null for `none`.
  ///
  /// An unknown counter style counts like `decimal`, and a value outside a
  /// style's range uses the style's fallback, as in Chrome.
  static CssListMarkerKind? markerFor(String? type, int value) {
    final name = type ?? 'disc';
    if (name.length >= 2 && name.startsWith('"') && name.endsWith('"')) {
      return CssTextMarker(name.substring(1, name.length - 1));
    }
    switch (name) {
      case 'none':
        return null;
      case 'disc':
        return const CssSymbolMarker(CssMarkerSymbol.disc);
      case 'circle':
        return const CssSymbolMarker(CssMarkerSymbol.circle);
      case 'square':
        return const CssSymbolMarker(CssMarkerSymbol.square);
      case 'disclosure-open':
        return const CssTextMarker('▾ ');
      case 'disclosure-closed':
        return const CssTextMarker('▸ ');
    }
    return CssTextMarker(counterText(name, value) + suffixOf(name));
  }

  /// Whether [type] is a counter style that draws a number for the
  /// item's ordinal (not a bullet, a string or `none`).
  static bool isOrdinal(String? type) {
    final name = type ?? 'disc';
    if (name.startsWith('"')) return false;
    return !const {
      'none',
      'disc',
      'circle',
      'square',
      'disclosure-open',
      'disclosure-closed',
    }.contains(name);
  }

  /// The suffix the counter style [name] adds after the counter.
  static String suffixOf(String name) {
    if (_cjkSuffixed.contains(name)) return '、';
    if (name.startsWith('korean-')) return ', ';
    return '. ';
  }

  static const _cjkSuffixed = {
    'cjk-decimal',
    'cjk-earthly-branch',
    'cjk-heavenly-stem',
    'cjk-ideographic',
    'hiragana',
    'katakana',
    'hiragana-iroha',
    'katakana-iroha',
    'japanese-informal',
    'japanese-formal',
    'simp-chinese-informal',
    'simp-chinese-formal',
    'trad-chinese-informal',
    'trad-chinese-formal',
  };

  /// The representation of [value] in the counter style [name], without
  /// the suffix. An unknown style is `decimal`.
  static String counterText(String name, int value) {
    final numeric = _numericDigits[name];
    if (numeric != null) {
      if (name == 'decimal-leading-zero') {
        // `pad: 2 "0"`; the negative sign takes part of the pad.
        final digits = '${value.abs()}';
        final padded = value < 0 || digits.length >= 2 ? digits : '0$digits';
        return value < 0 ? '-$padded' : padded;
      }
      return _numeric(value, numeric);
    }
    final alphabet = _alphabets[name];
    if (alphabet != null) {
      if (value < 1) return _fallback(name, value);
      return _alphabetic(value, alphabet);
    }
    final additive = _additive[name];
    if (additive != null) {
      final (max, symbols) = additive;
      if (value < 1 || value > max) return _fallback(name, value);
      return _additiveText(value, symbols);
    }
    final cjk = _cjk[name];
    if (cjk != null) {
      if (value < -9999 || value > 9999) return _fallback(name, value);
      final text = _cjkText(value.abs(), cjk);
      return value < 0 ? '${cjk.negative}$text' : text;
    }
    return _numeric(value, _decimal);
  }

  /// The style a value out of [name]'s range is drawn in.
  static String _fallback(String name, int value) {
    final fallback = _cjk.containsKey(name) || _cjkFallback.contains(name)
        ? 'cjk-decimal'
        : 'decimal';
    return counterText(fallback, value);
  }

  static const _cjkFallback = {'cjk-earthly-branch', 'cjk-heavenly-stem'};

  static const _decimal = '0123456789';

  /// Positional (`numeric`) systems: their ten digits.
  static const Map<String, String> _numericDigits = {
    'decimal': _decimal,
    'decimal-leading-zero': _decimal,
    'arabic-indic':
        '٠١٢٣٤٥٦٧'
        '٨٩',
    'persian': '۰۱۲۳۴۵۶۷۸۹',
    'devanagari':
        '०१२३४५६७'
        '८९',
    'bengali': '০১২৩৪৫৬৭৮৯',
    'gujarati':
        '૦૧૨૩૪૫૬૭૮'
        '૯',
    'gurmukhi':
        '੦੧੨੩੪੫੬੭੮'
        '੯',
    'kannada': '೦೧೨೩೪೫೬೭೮೯',
    'khmer': '០១២៣៤៥៦៧៨៩',
    'lao': '໐໑໒໓໔໕໖໗໘໙',
    'malayalam':
        '൦൧൨൩൪൫൬൭൮'
        '൯',
    'mongolian':
        '᠐᠑᠒᠓᠔᠕᠖᠗᠘'
        '᠙',
    'myanmar':
        '၀၁၂၃၄၅၆၇၈'
        '၉',
    'oriya': '୦୧୨୩୪୫୬୭୮୯',
    'tamil': '௦௧௨௩௪௫௬௭௮௯',
    'telugu': '౦౧౨౩౪౫౬౭౮౯',
    'thai': '๐๑๒๓๔๕๖๗๘๙',
    'tibetan':
        '༠༡༢༣༤༥༦༧༨'
        '༩',
    'cjk-decimal':
        '〇一二三四五六七八'
        '九',
  };

  static String _numeric(int value, String digits) {
    final symbols = digits.runes.toList();
    final buffer = StringBuffer();
    var rest = value.abs();
    final out = <int>[];
    do {
      out.add(symbols[rest % 10]);
      rest ~/= 10;
    } while (rest > 0);
    if (value < 0) buffer.write('-');
    buffer.write(String.fromCharCodes(out.reversed));
    return buffer.toString();
  }

  /// Bijective (`alphabetic`) systems: their symbols, from 1.
  static const Map<String, String> _alphabets = {
    'lower-alpha': 'abcdefghijklmnopqrstuvwxyz',
    'lower-latin': 'abcdefghijklmnopqrstuvwxyz',
    'upper-alpha': 'ABCDEFGHIJKLMNOPQRSTUVWXYZ',
    'upper-latin': 'ABCDEFGHIJKLMNOPQRSTUVWXYZ',
    // Without the final sigma.
    'lower-greek':
        'αβγδεζηθικ'
        'λμνξοπρστυ'
        'φχψω',
    'hiragana':
        'あいうえおかきくけこ'
        'さしすせそたちつてと'
        'なにぬねのはひふへほ'
        'まみむめもやゆよらり'
        'るれろわゐゑをん',
    'katakana':
        'アイウエオカキクケコ'
        'サシスセソタチツテト'
        'ナニヌネノハヒフヘホ'
        'マミムメモヤユヨラリ'
        'ルレロワヰヱヲン',
    'hiragana-iroha':
        'いろはにほへとちりぬ'
        'るをわかよたれそつね'
        'ならむうゐのおくやま'
        'けふこえてあさきゆめ'
        'みしゑひもせす',
    'katakana-iroha':
        'イロハニホヘトチリヌ'
        'ルヲワカヨタレソツネ'
        'ナラムウヰノオクヤマ'
        'ケフコエテアサキユメ'
        'ミシヱヒモセス',
    'cjk-earthly-branch':
        '子丑寅卯辰巳午未申酉'
        '戌亥',
    'cjk-heavenly-stem': '甲乙丙丁戊己庚辛壬癸',
  };

  static String _alphabetic(int value, String alphabet) {
    final symbols = alphabet.runes.toList();
    final out = <int>[];
    var rest = value;
    while (rest > 0) {
      rest--;
      out.add(symbols[rest % symbols.length]);
      rest ~/= symbols.length;
    }
    return String.fromCharCodes(out.reversed);
  }

  /// Additive systems: their range's maximum and their weighted symbols,
  /// largest first.
  static final Map<String, (int, List<(int, String)>)> _additive = {
    'lower-roman': (3999, _roman(upper: false)),
    'upper-roman': (3999, _roman(upper: true)),
    'armenian': (9999, _armenianUpper),
    'upper-armenian': (9999, _armenianUpper),
    'lower-armenian': (9999, _armenianLower),
    'georgian': (19999, _georgian),
    'hebrew': (10999, _hebrew),
  };

  static List<(int, String)> _roman({required bool upper}) {
    const symbols = [
      (1000, 'm'),
      (900, 'cm'),
      (500, 'd'),
      (400, 'cd'),
      (100, 'c'),
      (90, 'xc'),
      (50, 'l'),
      (40, 'xl'),
      (10, 'x'),
      (9, 'ix'),
      (5, 'v'),
      (4, 'iv'),
      (1, 'i'),
    ];
    return [
      for (final (weight, symbol) in symbols)
        (weight, upper ? symbol.toUpperCase() : symbol),
    ];
  }

  static const _armenianWeights = [
    9000, 8000, 7000, 6000, 5000, 4000, 3000, 2000, 1000, //
    900, 800, 700, 600, 500, 400, 300, 200, 100, //
    90, 80, 70, 60, 50, 40, 30, 20, 10, //
    9, 8, 7, 6, 5, 4, 3, 2, 1,
  ];

  static final List<(int, String)> _armenianUpper = [
    for (var i = 0; i < _armenianWeights.length; i++)
      (
        _armenianWeights[i],
        'ՔՓՒՑՐՏՎՍՌ'
            'ՋՊՉՈՇՆՅՄՃ'
            'ՂՁՀԿԾԽԼԻԺ'
            'ԹԸԷԶԵԴԳԲԱ'[i],
      ),
  ];

  static final List<(int, String)> _armenianLower = [
    for (var i = 0; i < _armenianWeights.length; i++)
      (
        _armenianWeights[i],
        'քփւցրտվսռ'
            'ջպչոշնյմճ'
            'ղձհկծխլիժ'
            'թըէզեդգբա'[i],
      ),
  ];

  static const _georgianWeights = [
    10000, 9000, 8000, 7000, 6000, 5000, 4000, 3000, 2000, 1000, //
    900, 800, 700, 600, 500, 400, 300, 200, 100, //
    90, 80, 70, 60, 50, 40, 30, 20, 10, //
    9, 8, 7, 6, 5, 4, 3, 2, 1,
  ];

  static final List<(int, String)> _georgian = [
    for (var i = 0; i < _georgianWeights.length; i++)
      (
        _georgianWeights[i],
        'ჵჰჯჴხჭწძცჩ'
            'შყღქფჳტსრ'
            'ჟპოჲნმლკი'
            'თჱზვედგბა'[i],
      ),
  ];

  static const List<(int, String)> _hebrew = [
    (10000, 'י׳'),
    (9000, 'ט׳'),
    (8000, 'ח׳'),
    (7000, 'ז׳'),
    (6000, 'ו׳'),
    (5000, 'ה׳'),
    (4000, 'ד׳'),
    (3000, 'ג׳'),
    (2000, 'ב׳'),
    (1000, 'א׳'),
    (400, 'ת'),
    (300, 'ש'),
    (200, 'ר'),
    (100, 'ק'),
    (90, 'צ'),
    (80, 'פ'),
    (70, 'ע'),
    (60, 'ס'),
    (50, 'נ'),
    (40, 'מ'),
    (30, 'ל'),
    (20, 'כ'),
    // 15 and 16 avoid spelling a name of God.
    (19, 'יט'),
    (18, 'יח'),
    (17, 'יז'),
    (16, 'טז'),
    (15, 'טו'),
    (10, 'י'),
    (9, 'ט'),
    (8, 'ח'),
    (7, 'ז'),
    (6, 'ו'),
    (5, 'ה'),
    (4, 'ד'),
    (3, 'ג'),
    (2, 'ב'),
    (1, 'א'),
  ];

  static String _additiveText(int value, List<(int, String)> symbols) {
    final buffer = StringBuffer();
    var rest = value;
    for (final (weight, symbol) in symbols) {
      if (rest == 0) break;
      while (rest >= weight) {
        buffer.write(symbol);
        rest -= weight;
      }
    }
    return buffer.toString();
  }

  /// The Chinese, Japanese and Korean longhand styles (CSS Counter Styles
  /// 3 §7.1), from -9999 to 9999.
  static const Map<String, _CjkStyle> _cjk = {
    'cjk-ideographic': _tradInformal,
    'trad-chinese-informal': _tradInformal,
    'trad-chinese-formal': _CjkStyle(
      digits: '零壹貳參肆伍陸柒捌玖',
      markers: '拾佰仟',
      negative: '負',
      chineseZeros: true,
    ),
    'simp-chinese-informal': _CjkStyle(
      digits: '零一二三四五六七八九',
      markers: '十百千',
      negative: '负',
      chineseZeros: true,
      dropTeenOne: true,
    ),
    'simp-chinese-formal': _CjkStyle(
      digits: '零壹贰叁肆伍陆柒捌玖',
      markers: '拾佰仟',
      negative: '负',
      chineseZeros: true,
    ),
    'japanese-informal': _CjkStyle(
      digits: '〇一二三四五六七八九',
      markers: '十百千',
      negative: 'マイナス',
      dropAllOnes: true,
    ),
    'japanese-formal': _CjkStyle(
      digits: '零壱弐参四伍六七八九',
      markers: '拾百阡',
      negative: 'マイナス',
    ),
    'korean-hangul-formal': _CjkStyle(
      digits: '영일이삼사오육칠팔구',
      markers: '십백천',
      negative: '마이너스 ',
    ),
    'korean-hanja-informal': _CjkStyle(
      digits: '零一二三四五六七八九',
      markers: '十百千',
      negative: '마이너스 ',
      dropAllOnes: true,
    ),
    'korean-hanja-formal': _CjkStyle(
      digits: '零壹貳參四五六七八九',
      markers: '拾百仟',
      negative: '마이너스 ',
    ),
  };

  static const _tradInformal = _CjkStyle(
    digits: '零一二三四五六七八九',
    markers: '十百千',
    negative: '負',
    chineseZeros: true,
    dropTeenOne: true,
  );

  static String _cjkText(int value, _CjkStyle style) {
    if (value == 0) return style.digits[0];
    final buffer = StringBuffer();
    var started = false;
    var pendingZero = false;
    for (var position = 3; position >= 0; position--) {
      var unit = 1;
      for (var i = 0; i < position; i++) {
        unit *= 10;
      }
      final digit = value ~/ unit % 10;
      if (digit == 0) {
        if (started && style.chineseZeros) pendingZero = true;
        continue;
      }
      if (pendingZero) {
        buffer.write(style.digits[0]);
        pendingZero = false;
      }
      started = true;
      final dropOne =
          digit == 1 &&
          position > 0 &&
          (style.dropAllOnes ||
              (style.dropTeenOne && position == 1 && value < 20));
      if (!dropOne) buffer.write(style.digits[digit]);
      if (position > 0) buffer.write(style.markers[position - 1]);
    }
    return buffer.toString();
  }
}

/// A CJK longhand counter style: ten [digits], the markers of tens,
/// hundreds and thousands, and how zeros and ones are written.
class _CjkStyle {
  const _CjkStyle({
    required this.digits,
    required this.markers,
    required this.negative,
    this.chineseZeros = false,
    this.dropTeenOne = false,
    this.dropAllOnes = false,
  });

  final String digits;
  final String markers;
  final String negative;

  /// A run of zero digits inside the number is written as one zero digit
  /// (Chinese); otherwise zero digits are dropped (Japanese, Korean).
  final bool chineseZeros;

  /// 10 to 19 drop the digit one before the tens marker (informal
  /// Chinese).
  final bool dropTeenOne;

  /// The digit one is dropped before every marker (informal Japanese and
  /// Korean hanja).
  final bool dropAllOnes;
}
