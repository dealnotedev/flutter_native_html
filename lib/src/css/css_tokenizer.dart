/// A CSS Syntax Level 3 tokenizer and component-value parser.
///
/// [CssTokenizer] turns CSS source text into tokens exactly as section 4 of
/// CSS Syntax Level 3 describes (identifiers, functions, at-keywords, hashes,
/// strings, URLs, numbers, percentages, dimensions, punctuation, CDO/CDC and
/// every escape form), and [parseComponentValues] groups those tokens into
/// component values: preserved tokens, [CssFunction]s and [CssSimpleBlock]s.
///
/// Both run in linear time with no recursion, so malformed or hostile input
/// (unclosed strings, a long run of `(`, a 20,000-digit number) costs no more
/// than ordinary CSS of the same length. Every token and component value
/// keeps the offsets of the source text it was read from, so callers can
/// recover the author's text verbatim.
///
/// Internal to the package: the stylesheet parser, the selector and media
/// query parsers and the value parsers all build on it.
library;

import 'dart:typed_data';

/// The kind of a [CssToken], one per token type of CSS Syntax Level 3.
enum CssTokenType {
  /// An identifier such as `color` or `-webkit-box`.
  ident,

  /// A function name followed by `(`, such as `rgb(`.
  function,

  /// An at-keyword such as `@media`.
  atKeyword,

  /// A hash such as `#fff` or `#main`.
  hash,

  /// A quoted string.
  string,

  /// A string that a newline ended before its closing quote.
  badString,

  /// An unquoted `url(...)`.
  url,

  /// An unquoted `url(...)` with a quote, `(` or invalid escape inside.
  badUrl,

  /// Any other single code point, such as `.`, `>` or `!`.
  delim,

  /// A number such as `1`, `-0.5` or `1e3`.
  number,

  /// A number followed by `%`.
  percentage,

  /// A number followed by a unit, such as `12px` or `1e3px`.
  dimension,

  /// A run of whitespace.
  whitespace,

  /// `<!--`.
  cdo,

  /// `-->`.
  cdc,

  /// `:`.
  colon,

  /// `;`.
  semicolon,

  /// `,`.
  comma,

  /// `[`.
  leftBracket,

  /// `]`.
  rightBracket,

  /// `(`.
  leftParen,

  /// `)`.
  rightParen,

  /// `{`.
  leftBrace,

  /// `}`.
  rightBrace,
}

/// A component value: a preserved [CssToken], a [CssFunction] or a
/// [CssSimpleBlock].
///
/// [start] and [end] are the offsets of the source text the value was read
/// from (`source.substring(start, end)`), comments inside it included.
sealed class CssComponentValue {
  const CssComponentValue(this.start, this.end);

  /// Offset of the first source code unit of this value.
  final int start;

  /// Offset just past the last source code unit of this value.
  final int end;
}

/// A token produced by [CssTokenizer].
sealed class CssToken extends CssComponentValue {
  const CssToken(super.start, super.end);

  /// The token's kind.
  CssTokenType get type;

  /// Whether this is a whitespace token.
  bool get isWhitespace => type == CssTokenType.whitespace;
}

/// An identifier token. [value] has its escapes resolved.
final class CssIdentToken extends CssToken {
  /// Creates an identifier token.
  const CssIdentToken(this.value, int start, int end) : super(start, end);

  /// The identifier, escapes resolved.
  final String value;

  @override
  CssTokenType get type => CssTokenType.ident;

  @override
  String toString() => 'ident($value)';
}

/// A function token: a name immediately followed by `(`.
final class CssFunctionToken extends CssToken {
  /// Creates a function token.
  const CssFunctionToken(this.name, int start, int end) : super(start, end);

  /// The function name without the `(`, escapes resolved.
  final String name;

  @override
  CssTokenType get type => CssTokenType.function;

  @override
  String toString() => 'function($name)';
}

/// An at-keyword token such as `@media`.
final class CssAtKeywordToken extends CssToken {
  /// Creates an at-keyword token.
  const CssAtKeywordToken(this.value, int start, int end) : super(start, end);

  /// The name after `@`, escapes resolved.
  final String value;

  @override
  CssTokenType get type => CssTokenType.atKeyword;

  @override
  String toString() => 'at-keyword($value)';
}

/// A hash token such as `#fff` or `#main`.
final class CssHashToken extends CssToken {
  /// Creates a hash token.
  const CssHashToken(this.value, this.isId, int start, int end)
    : super(start, end);

  /// The name after `#`, escapes resolved.
  final String value;

  /// Whether [value] is a valid identifier (the "id" type flag), which an id
  /// selector requires: `#a1` is one, `#1a` is not.
  final bool isId;

  @override
  CssTokenType get type => CssTokenType.hash;

  @override
  String toString() => 'hash($value${isId ? ', id' : ''})';
}

/// A quoted string token.
final class CssStringToken extends CssToken {
  /// Creates a string token.
  const CssStringToken(this.value, int start, int end) : super(start, end);

  /// The string without its quotes, escapes resolved.
  final String value;

  @override
  CssTokenType get type => CssTokenType.string;

  @override
  String toString() => 'string($value)';
}

/// An unquoted `url(...)` token.
final class CssUrlToken extends CssToken {
  /// Creates a URL token.
  const CssUrlToken(this.value, int start, int end) : super(start, end);

  /// The URL, surrounding whitespace removed and escapes resolved.
  final String value;

  @override
  CssTokenType get type => CssTokenType.url;

  @override
  String toString() => 'url($value)';
}

/// A delimiter token: a single code point that starts no other token.
final class CssDelimToken extends CssToken {
  /// Creates a delimiter token.
  const CssDelimToken(this.value, int start, int end) : super(start, end);

  /// The code point, as a string.
  final String value;

  @override
  CssTokenType get type => CssTokenType.delim;

  @override
  String toString() => 'delim($value)';
}

/// A number token.
final class CssNumberToken extends CssToken {
  /// Creates a number token.
  const CssNumberToken(
    this.value,
    this.isInteger,
    this.hasSign,
    int start,
    int end,
  ) : super(start, end);

  /// The numeric value (infinite when the source overflows a double).
  final double value;

  /// Whether the number was written without a fraction or exponent.
  final bool isInteger;

  /// Whether the number was written with a leading `+` or `-`.
  final bool hasSign;

  @override
  CssTokenType get type => CssTokenType.number;

  @override
  String toString() => 'number($value${isInteger ? ', integer' : ''})';
}

/// A percentage token.
final class CssPercentageToken extends CssToken {
  /// Creates a percentage token.
  const CssPercentageToken(this.value, this.hasSign, int start, int end)
    : super(start, end);

  /// The number before `%`.
  final double value;

  /// Whether the number was written with a leading `+` or `-`.
  final bool hasSign;

  @override
  CssTokenType get type => CssTokenType.percentage;

  @override
  String toString() => 'percentage($value)';
}

/// A dimension token: a number immediately followed by a unit.
final class CssDimensionToken extends CssToken {
  /// Creates a dimension token.
  const CssDimensionToken(
    this.value,
    this.unit,
    this.isInteger,
    this.hasSign,
    int start,
    int end,
  ) : super(start, end);

  /// The numeric value.
  final double value;

  /// The unit as written (escapes resolved); compare it ASCII
  /// case-insensitively.
  final String unit;

  /// Whether the number was written without a fraction or exponent.
  final bool isInteger;

  /// Whether the number was written with a leading `+` or `-`.
  final bool hasSign;

  @override
  CssTokenType get type => CssTokenType.dimension;

  @override
  String toString() => 'dimension($value, $unit)';
}

/// A token without a value: whitespace, CDO, CDC, punctuation, the six
/// bracket tokens, bad strings and bad URLs.
final class CssSimpleToken extends CssToken {
  /// Creates a token of [type], which must be a type without a value.
  const CssSimpleToken(this.type, int start, int end) : super(start, end);

  @override
  final CssTokenType type;

  @override
  String toString() => type.name;
}

/// A function and its arguments, as grouped by [parseComponentValues].
final class CssFunction extends CssComponentValue {
  /// Creates a function component value.
  const CssFunction(this.name, this.arguments, int start, int end)
    : super(start, end);

  /// The function name as written (escapes resolved); compare it ASCII
  /// case-insensitively.
  final String name;

  /// The component values between `(` and `)`, whitespace included.
  final List<CssComponentValue> arguments;

  @override
  String toString() => '$name($arguments)';
}

/// A `[...]`, `(...)` or `{...}` block, as grouped by [parseComponentValues].
final class CssSimpleBlock extends CssComponentValue {
  /// Creates a block opened by [open].
  const CssSimpleBlock(this.open, this.content, int start, int end)
    : super(start, end);

  /// The opening token: [CssTokenType.leftBracket],
  /// [CssTokenType.leftParen] or [CssTokenType.leftBrace].
  final CssTokenType open;

  /// The component values inside the block, whitespace included.
  final List<CssComponentValue> content;

  @override
  String toString() => '${open.name}$content';
}

/// Tokenizes and groups [source] into a list of component values ("parse a
/// list of component values", CSS Syntax Level 3 §5.3.10).
///
/// Unclosed functions and blocks end at the end of the input, as the
/// specification requires; a closing token that matches no open block is
/// kept as a preserved token. Linear in the length of [source], with no
/// recursion however deeply the input nests.
List<CssComponentValue> parseComponentValues(String source) {
  final tokens = CssTokenizer.tokenize(source);
  final root = <CssComponentValue>[];
  final open = <_OpenValue>[];
  var current = root;
  for (final token in tokens) {
    switch (token.type) {
      case CssTokenType.function ||
          CssTokenType.leftParen ||
          CssTokenType.leftBracket ||
          CssTokenType.leftBrace:
        final value = _OpenValue(token, current);
        open.add(value);
        current = value.content;
      case CssTokenType.rightParen ||
              CssTokenType.rightBracket ||
              CssTokenType.rightBrace
          when open.isNotEmpty && open.last.closer == token.type:
        final value = open.removeLast();
        value.parent.add(value.finish(token.end));
        current = value.parent;
      default:
        current.add(token);
    }
  }
  while (open.isNotEmpty) {
    final value = open.removeLast();
    value.parent.add(value.finish(source.length));
  }
  return root;
}

final class _OpenValue {
  _OpenValue(this.token, this.parent);

  final CssToken token;
  final List<CssComponentValue> parent;
  final content = <CssComponentValue>[];

  CssTokenType get closer => closingTokenType(token.type)!;

  CssComponentValue finish(int end) => switch (token) {
    CssFunctionToken(:final name) => CssFunction(
      name,
      content,
      token.start,
      end,
    ),
    _ => CssSimpleBlock(token.type, content, token.start, end),
  };
}

/// The token type that closes a block or function opened by [type], or null
/// when [type] opens nothing.
CssTokenType? closingTokenType(CssTokenType type) => switch (type) {
  CssTokenType.function || CssTokenType.leftParen => CssTokenType.rightParen,
  CssTokenType.leftBracket => CssTokenType.rightBracket,
  CssTokenType.leftBrace => CssTokenType.rightBrace,
  _ => null,
};

/// Whether [value] equals [lowerCase] ignoring ASCII case. [lowerCase] must
/// be lower case.
bool cssEqualsIgnoreCase(String value, String lowerCase) {
  if (value.length != lowerCase.length) return false;
  for (var i = 0; i < value.length; i++) {
    var c = value.codeUnitAt(i);
    if (c >= 0x41 && c <= 0x5a) c |= 0x20;
    if (c != lowerCase.codeUnitAt(i)) return false;
  }
  return true;
}

/// [value] with ASCII upper-case letters lowered (other characters kept, as
/// CSS keywords compare ASCII case-insensitively).
String cssAsciiLowerCase(String value) {
  for (var i = 0; i < value.length; i++) {
    final c = value.codeUnitAt(i);
    if (c >= 0x41 && c <= 0x5a) {
      final buffer = StringBuffer(value.substring(0, i));
      for (var j = i; j < value.length; j++) {
        final d = value.codeUnitAt(j);
        buffer.writeCharCode(d >= 0x41 && d <= 0x5a ? d | 0x20 : d);
      }
      return buffer.toString();
    }
  }
  return value;
}

/// A flat token list with its block structure, for parsers that walk tokens
/// by index rather than building component-value trees.
///
/// [matching] pairs every opening token (function, `(`, `[`, `{`) with the
/// index of its closing token, or [length] when the input ends first, and
/// every closing token with its opener, or -1 when it closes nothing. With
/// it, [skip] steps over a whole component value in constant time.
final class CssTokenList {
  /// Tokenizes [source].
  CssTokenList(this.source) : tokens = CssTokenizer.tokenize(source) {
    matching = _match(tokens);
  }

  /// The tokenized text.
  final String source;

  /// The tokens of [source], in order.
  final List<CssToken> tokens;

  /// See the class documentation.
  late final Int32List matching;

  /// The number of tokens.
  int get length => tokens.length;

  /// The token at [index].
  CssToken operator [](int index) => tokens[index];

  /// The index just past the component value that starts at [index]: past
  /// the matching closer for a function or block, the next index otherwise.
  int skip(int index) {
    final type = tokens[index].type;
    if (type == CssTokenType.function ||
        type == CssTokenType.leftParen ||
        type == CssTokenType.leftBracket ||
        type == CssTokenType.leftBrace) {
      final close = matching[index];
      return close >= tokens.length ? tokens.length : close + 1;
    }
    return index + 1;
  }

  /// The index of the closing token of the block or function opened at
  /// [index], or [length] when it is unclosed.
  int closeOf(int index) => matching[index];

  /// The first index in `[from, to)` that is not whitespace, or [to].
  int skipWhitespace(int from, int to) {
    var i = from;
    while (i < to && tokens[i].type == CssTokenType.whitespace) {
      i++;
    }
    return i;
  }

  /// The end of `[from, to)` with trailing whitespace tokens removed.
  int trimEnd(int from, int to) {
    var end = to;
    while (end > from && tokens[end - 1].type == CssTokenType.whitespace) {
      end--;
    }
    return end;
  }

  /// The source text of the tokens in `[from, to)`.
  ///
  /// Comments are left out: where one separated two tokens that are not
  /// whitespace, a single space takes its place so the tokens stay apart.
  String text(int from, int to) {
    if (from >= to) return '';
    var contiguous = true;
    for (var i = from + 1; i < to; i++) {
      if (tokens[i].start != tokens[i - 1].end) {
        contiguous = false;
        break;
      }
    }
    if (contiguous) {
      return source.substring(tokens[from].start, tokens[to - 1].end);
    }
    final buffer = StringBuffer();
    for (var i = from; i < to; i++) {
      final token = tokens[i];
      if (i > from &&
          token.start != tokens[i - 1].end &&
          !token.isWhitespace &&
          !tokens[i - 1].isWhitespace) {
        buffer.write(' ');
      }
      buffer.write(source.substring(token.start, token.end));
    }
    return buffer.toString();
  }

  static Int32List _match(List<CssToken> tokens) {
    final matching = Int32List(tokens.length);
    final open = <int>[];
    for (var i = 0; i < tokens.length; i++) {
      final type = tokens[i].type;
      switch (type) {
        case CssTokenType.function ||
            CssTokenType.leftParen ||
            CssTokenType.leftBracket ||
            CssTokenType.leftBrace:
          open.add(i);
          matching[i] = tokens.length;
        case CssTokenType.rightParen ||
            CssTokenType.rightBracket ||
            CssTokenType.rightBrace:
          if (open.isNotEmpty &&
              closingTokenType(tokens[open.last].type) == type) {
            final opener = open.removeLast();
            matching[opener] = i;
            matching[i] = opener;
          } else {
            matching[i] = -1;
          }
        default:
          break;
      }
    }
    return matching;
  }
}

/// The CSS Syntax Level 3 tokenizer ("consume a token", §4.3.1).
///
/// The input is not preprocessed, so token offsets stay valid for the
/// original text; instead CR, FF and CR LF count as newlines, and NUL and
/// lone surrogates in names and strings read as U+FFFD, exactly as
/// preprocessing would make them.
final class CssTokenizer {
  /// Creates a tokenizer over [source].
  CssTokenizer(this.source);

  /// The text being tokenized.
  final String source;

  int _i = 0;

  /// The offset of the next code unit to read.
  int get position => _i;

  /// Tokenizes all of [source].
  static List<CssToken> tokenize(String source) {
    final tokenizer = CssTokenizer(source);
    final tokens = <CssToken>[];
    for (
      var token = tokenizer.next();
      token != null;
      token = tokenizer.next()
    ) {
      tokens.add(token);
    }
    return tokens;
  }

  /// Consumes and returns the next token, or null at the end of the input.
  /// Comments are consumed and produce no token.
  CssToken? next() {
    final s = source;
    final n = s.length;
    while (_i + 1 < n &&
        s.codeUnitAt(_i) == 0x2f &&
        s.codeUnitAt(_i + 1) == 0x2a) {
      final end = s.indexOf('*/', _i + 2);
      _i = end < 0 ? n : end + 2;
    }
    if (_i >= n) return null;
    final start = _i;
    final c = s.codeUnitAt(_i);
    if (_isWhitespace(c)) {
      do {
        _i++;
      } while (_i < n && _isWhitespace(s.codeUnitAt(_i)));
      return CssSimpleToken(CssTokenType.whitespace, start, _i);
    }
    switch (c) {
      case 0x22 || 0x27: // " '
        return _string(c, start);
      case 0x23: // #
        if (_i + 1 < n &&
            (_isNameCodeUnit(s.codeUnitAt(_i + 1)) || _validEscape(_i + 1))) {
          _i++;
          final isId = _startsIdentifier(_i);
          final name = _name();
          return CssHashToken(name, isId, start, _i);
        }
        return _delim(start);
      case 0x28:
        return _simple(CssTokenType.leftParen, start);
      case 0x29:
        return _simple(CssTokenType.rightParen, start);
      case 0x2b: // +
        if (_startsNumber(_i)) return _numeric(start);
        return _delim(start);
      case 0x2c:
        return _simple(CssTokenType.comma, start);
      case 0x2d: // -
        if (_startsNumber(_i)) return _numeric(start);
        if (_i + 2 < n &&
            s.codeUnitAt(_i + 1) == 0x2d &&
            s.codeUnitAt(_i + 2) == 0x3e) {
          _i += 3;
          return CssSimpleToken(CssTokenType.cdc, start, _i);
        }
        if (_startsIdentifier(_i)) return _identLike(start);
        return _delim(start);
      case 0x2e: // .
        if (_startsNumber(_i)) return _numeric(start);
        return _delim(start);
      case 0x3a:
        return _simple(CssTokenType.colon, start);
      case 0x3b:
        return _simple(CssTokenType.semicolon, start);
      case 0x3c: // <
        if (s.startsWith('!--', _i + 1)) {
          _i += 4;
          return CssSimpleToken(CssTokenType.cdo, start, _i);
        }
        return _delim(start);
      case 0x40: // @
        if (_startsIdentifier(_i + 1)) {
          _i++;
          final name = _name();
          return CssAtKeywordToken(name, start, _i);
        }
        return _delim(start);
      case 0x5b:
        return _simple(CssTokenType.leftBracket, start);
      case 0x5c: // \
        if (_validEscape(_i)) return _identLike(start);
        return _delim(start);
      case 0x5d:
        return _simple(CssTokenType.rightBracket, start);
      case 0x7b:
        return _simple(CssTokenType.leftBrace, start);
      case 0x7d:
        return _simple(CssTokenType.rightBrace, start);
    }
    if (_isDigit(c)) return _numeric(start);
    if (_isNameStart(c)) return _identLike(start);
    return _delim(start);
  }

  CssToken _simple(CssTokenType type, int start) {
    _i++;
    return CssSimpleToken(type, start, _i);
  }

  CssToken _delim(int start) {
    final s = source;
    final c = s.codeUnitAt(_i);
    _i++;
    if (_isHighSurrogate(c) &&
        _i < s.length &&
        _isLowSurrogate(s.codeUnitAt(_i))) {
      _i++;
      return CssDelimToken(s.substring(start, _i), start, _i);
    }
    return CssDelimToken(
      String.fromCharCode(c == 0 || _isSurrogate(c) ? 0xfffd : c),
      start,
      _i,
    );
  }

  // --- Checks (§4.3.8 - §4.3.10) ---

  /// Whether the code units at [i] are a valid escape: `\` not followed by
  /// a newline.
  bool _validEscape(int i) {
    final s = source;
    if (i >= s.length || s.codeUnitAt(i) != 0x5c) return false;
    return i + 1 >= s.length || !_isNewline(s.codeUnitAt(i + 1));
  }

  /// Whether the code units at [i] would start an ident sequence.
  bool _startsIdentifier(int i) {
    final s = source;
    final n = s.length;
    if (i >= n) return false;
    final c = s.codeUnitAt(i);
    if (c == 0x2d) {
      if (i + 1 >= n) return false;
      final d = s.codeUnitAt(i + 1);
      return _isNameStart(d) || d == 0x2d || _validEscape(i + 1);
    }
    if (_isNameStart(c)) return true;
    return c == 0x5c && _validEscape(i);
  }

  /// Whether the code units at [i] would start a number.
  bool _startsNumber(int i) {
    final s = source;
    final n = s.length;
    if (i >= n) return false;
    final c = s.codeUnitAt(i);
    if (c == 0x2b || c == 0x2d) {
      if (i + 1 < n && _isDigit(s.codeUnitAt(i + 1))) return true;
      return i + 2 < n &&
          s.codeUnitAt(i + 1) == 0x2e &&
          _isDigit(s.codeUnitAt(i + 2));
    }
    if (c == 0x2e) return i + 1 < n && _isDigit(s.codeUnitAt(i + 1));
    return _isDigit(c);
  }

  // --- Consumers ---

  /// Consumes an ident sequence (§4.3.11), resolving escapes.
  String _name() {
    final s = source;
    final n = s.length;
    final start = _i;
    StringBuffer? buffer;
    var chunk = _i;
    while (_i < n) {
      final c = s.codeUnitAt(_i);
      if (c == 0x5c) {
        if (!_validEscape(_i)) break;
        (buffer ??= StringBuffer()).write(s.substring(chunk, _i));
        _i++;
        buffer.writeCharCode(_escape());
        chunk = _i;
        continue;
      }
      if (!_isNameCodeUnit(c)) break;
      if (c == 0 || _isLoneSurrogate(_i)) {
        (buffer ??= StringBuffer()).write(s.substring(chunk, _i));
        buffer.writeCharCode(0xfffd);
        _i++;
        chunk = _i;
        continue;
      }
      _i++;
    }
    if (buffer == null) return s.substring(start, _i);
    buffer.write(s.substring(chunk, _i));
    return buffer.toString();
  }

  /// Consumes an escaped code point (§4.3.7); the `\` is already consumed.
  int _escape() {
    final s = source;
    final n = s.length;
    if (_i >= n) return 0xfffd;
    final c = s.codeUnitAt(_i);
    if (_isHexDigit(c)) {
      var value = 0;
      var digits = 0;
      while (_i < n && digits < 6) {
        final d = s.codeUnitAt(_i);
        if (!_isHexDigit(d)) break;
        value = value * 16 + _hexValue(d);
        _i++;
        digits++;
      }
      if (_i < n && _isWhitespace(s.codeUnitAt(_i))) {
        if (s.codeUnitAt(_i) == 0x0d &&
            _i + 1 < n &&
            s.codeUnitAt(_i + 1) == 0x0a) {
          _i++;
        }
        _i++;
      }
      if (value == 0 ||
          (value >= 0xd800 && value <= 0xdfff) ||
          value > 0x10ffff) {
        return 0xfffd;
      }
      return value;
    }
    _i++;
    if (_isHighSurrogate(c) && _i < n && _isLowSurrogate(s.codeUnitAt(_i))) {
      final low = s.codeUnitAt(_i);
      _i++;
      return 0x10000 + ((c - 0xd800) << 10) + (low - 0xdc00);
    }
    return c == 0 || _isSurrogate(c) ? 0xfffd : c;
  }

  /// Consumes an ident-like token (§4.3.4): an identifier, a function or a
  /// URL.
  CssToken _identLike(int start) {
    final s = source;
    final n = s.length;
    final name = _name();
    if (_i < n && s.codeUnitAt(_i) == 0x28) {
      _i++;
      if (cssEqualsIgnoreCase(name, 'url')) {
        while (_i + 1 < n &&
            _isWhitespace(s.codeUnitAt(_i)) &&
            _isWhitespace(s.codeUnitAt(_i + 1))) {
          _i++;
        }
        final c = _i < n ? s.codeUnitAt(_i) : -1;
        final quoted =
            _isQuote(c) ||
            (_isWhitespace(c) && _i + 1 < n && _isQuote(s.codeUnitAt(_i + 1)));
        if (!quoted) return _url(start);
      }
      return CssFunctionToken(name, start, _i);
    }
    return CssIdentToken(name, start, _i);
  }

  /// Consumes a string token (§4.3.5); [_i] is at the opening [quote].
  CssToken _string(int quote, int start) {
    final s = source;
    final n = s.length;
    _i++;
    StringBuffer? buffer;
    var chunk = _i;
    String value() {
      if (buffer == null) return s.substring(chunk, _i);
      buffer.write(s.substring(chunk, _i));
      return buffer.toString();
    }

    while (true) {
      if (_i >= n) return CssStringToken(value(), start, _i);
      final c = s.codeUnitAt(_i);
      if (c == quote) {
        final result = value();
        _i++;
        return CssStringToken(result, start, _i);
      }
      if (_isNewline(c)) {
        // Unconsumed: the newline starts the next (whitespace) token.
        return CssSimpleToken(CssTokenType.badString, start, _i);
      }
      if (c == 0x5c) {
        (buffer ??= StringBuffer()).write(s.substring(chunk, _i));
        _i++;
        if (_i < n) {
          final d = s.codeUnitAt(_i);
          if (_isNewline(d)) {
            // An escaped newline continues the string.
            _i++;
            if (d == 0x0d && _i < n && s.codeUnitAt(_i) == 0x0a) _i++;
          } else {
            buffer.writeCharCode(_escape());
          }
        }
        chunk = _i;
        continue;
      }
      if (c == 0 || _isLoneSurrogate(_i)) {
        (buffer ??= StringBuffer()).write(s.substring(chunk, _i));
        buffer.writeCharCode(0xfffd);
        _i++;
        chunk = _i;
        continue;
      }
      _i++;
    }
  }

  /// Consumes a URL token (§4.3.6); `url(` is already consumed.
  CssToken _url(int start) {
    final s = source;
    final n = s.length;
    while (_i < n && _isWhitespace(s.codeUnitAt(_i))) {
      _i++;
    }
    StringBuffer? buffer;
    var chunk = _i;
    String value(int end) {
      if (buffer == null) return s.substring(chunk, end);
      buffer.write(s.substring(chunk, end));
      return buffer.toString();
    }

    while (true) {
      if (_i >= n) return CssUrlToken(value(_i), start, _i);
      final c = s.codeUnitAt(_i);
      if (c == 0x29) {
        final result = value(_i);
        _i++;
        return CssUrlToken(result, start, _i);
      }
      if (_isWhitespace(c)) {
        final end = _i;
        while (_i < n && _isWhitespace(s.codeUnitAt(_i))) {
          _i++;
        }
        if (_i >= n) return CssUrlToken(value(end), start, _i);
        if (s.codeUnitAt(_i) == 0x29) {
          final result = value(end);
          _i++;
          return CssUrlToken(result, start, _i);
        }
        return _badUrl(start);
      }
      if (_isQuote(c) || c == 0x28 || (c != 0 && _isNonPrintable(c))) {
        return _badUrl(start);
      }
      if (c == 0x5c) {
        if (!_validEscape(_i)) return _badUrl(start);
        (buffer ??= StringBuffer()).write(s.substring(chunk, _i));
        _i++;
        buffer.writeCharCode(_escape());
        chunk = _i;
        continue;
      }
      if (c == 0 || _isLoneSurrogate(_i)) {
        (buffer ??= StringBuffer()).write(s.substring(chunk, _i));
        buffer.writeCharCode(0xfffd);
        _i++;
        chunk = _i;
        continue;
      }
      _i++;
    }
  }

  /// Consumes the remnants of a bad URL (§4.3.14).
  CssToken _badUrl(int start) {
    final s = source;
    final n = s.length;
    while (_i < n) {
      final c = s.codeUnitAt(_i);
      if (c == 0x29) {
        _i++;
        break;
      }
      if (_validEscape(_i)) {
        _i++;
        _escape();
        continue;
      }
      _i++;
    }
    return CssSimpleToken(CssTokenType.badUrl, start, _i);
  }

  /// Consumes a numeric token (§4.3.3).
  CssToken _numeric(int start) {
    final s = source;
    final n = s.length;
    var hasSign = false;
    var isInteger = true;
    final c = s.codeUnitAt(_i);
    if (c == 0x2b || c == 0x2d) {
      hasSign = true;
      _i++;
    }
    while (_i < n && _isDigit(s.codeUnitAt(_i))) {
      _i++;
    }
    if (_i + 1 < n &&
        s.codeUnitAt(_i) == 0x2e &&
        _isDigit(s.codeUnitAt(_i + 1))) {
      isInteger = false;
      _i += 2;
      while (_i < n && _isDigit(s.codeUnitAt(_i))) {
        _i++;
      }
    }
    if (_i < n && (s.codeUnitAt(_i) | 0x20) == 0x65) {
      // e or E, with an optional sign, followed by a digit.
      var j = _i + 1;
      if (j < n && (s.codeUnitAt(j) == 0x2b || s.codeUnitAt(j) == 0x2d)) j++;
      if (j < n && _isDigit(s.codeUnitAt(j))) {
        isInteger = false;
        _i = j + 1;
        while (_i < n && _isDigit(s.codeUnitAt(_i))) {
          _i++;
        }
      }
    }
    final value = double.tryParse(s.substring(start, _i)) ?? 0;
    if (_startsIdentifier(_i)) {
      final unit = _name();
      return CssDimensionToken(value, unit, isInteger, hasSign, start, _i);
    }
    if (_i < n && s.codeUnitAt(_i) == 0x25) {
      _i++;
      return CssPercentageToken(value, hasSign, start, _i);
    }
    return CssNumberToken(value, isInteger, hasSign, start, _i);
  }

  bool _isLoneSurrogate(int i) {
    final s = source;
    final c = s.codeUnitAt(i);
    if (_isHighSurrogate(c)) {
      return i + 1 >= s.length || !_isLowSurrogate(s.codeUnitAt(i + 1));
    }
    if (_isLowSurrogate(c)) {
      return i == 0 || !_isHighSurrogate(s.codeUnitAt(i - 1));
    }
    return false;
  }
}

// --- Code point classes (§4.2) ---

bool _isDigit(int c) => c >= 0x30 && c <= 0x39;

bool _isHexDigit(int c) =>
    (c >= 0x30 && c <= 0x39) ||
    (c >= 0x61 && c <= 0x66) ||
    (c >= 0x41 && c <= 0x46);

int _hexValue(int c) => c <= 0x39 ? c - 0x30 : (c | 0x20) - 0x61 + 10;

bool _isNewline(int c) => c == 0x0a || c == 0x0d || c == 0x0c;

bool _isWhitespace(int c) =>
    c == 0x20 || c == 0x09 || c == 0x0a || c == 0x0d || c == 0x0c;

bool _isQuote(int c) => c == 0x22 || c == 0x27;

/// A name-start code point: a letter, `_`, any non-ASCII code point, or NUL
/// (which preprocessing turns into U+FFFD).
bool _isNameStart(int c) =>
    (c >= 0x61 && c <= 0x7a) ||
    (c >= 0x41 && c <= 0x5a) ||
    c == 0x5f ||
    c >= 0x80 ||
    c == 0;

bool _isNameCodeUnit(int c) => _isNameStart(c) || _isDigit(c) || c == 0x2d;

bool _isNonPrintable(int c) =>
    (c >= 0 && c <= 0x08) || c == 0x0b || (c >= 0x0e && c <= 0x1f) || c == 0x7f;

bool _isHighSurrogate(int c) => c >= 0xd800 && c <= 0xdbff;

bool _isLowSurrogate(int c) => c >= 0xdc00 && c <= 0xdfff;

bool _isSurrogate(int c) => c >= 0xd800 && c <= 0xdfff;
