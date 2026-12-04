import 'dart:typed_data';

import 'package:flutter/rendering.dart';

import 'find_exclusion.dart';

/// One searchable run of text: the part of a paragraph's text between two
/// atomic inline boxes (or the paragraph's edges). A match never crosses a
/// unit, like Chrome's find never crosses a block or a replaced element.
class FindUnit {
  FindUnit(this.paragraph, this.text, this.start, this.end, this.order);

  /// The paragraph that lays the text out.
  final RenderParagraph paragraph;

  /// The paragraph's plain text (as the paragraph counts its offsets).
  final String text;

  /// The unit's range in [text].
  final int start;
  final int end;

  /// The unit's place in document order.
  final int order;

  FoldedText? _insensitive;
  FoldedText? _sensitive;

  /// The unit's text folded for a search.
  FoldedText folded({required bool caseSensitive}) => caseSensitive
      ? (_sensitive ??= FoldedText.of(text, start, end, caseSensitive: true))
      : (_insensitive ??= FoldedText.of(
          text,
          start,
          end,
          caseSensitive: false,
        ));
}

/// A match of a find: a range of a paragraph's text.
class FindMatch {
  const FindMatch(this.unit, this.start, this.end);

  /// Where the match is.
  final FindUnit unit;

  /// The match's range in the paragraph's text.
  final int start;
  final int end;

  /// The paragraph that lays the match out.
  RenderParagraph get paragraph => unit.paragraph;

  /// Whether this match comes before [other] in document order (or is it).
  bool isAtOrAfter(FindMatch other) =>
      unit.order > other.unit.order ||
      (unit.order == other.unit.order && start >= other.start);
}

/// The text of the paragraphs under a message's root, in document order,
/// ready for finds. Built once per built message.
class FindTextIndex {
  FindTextIndex._(this.units);

  /// Indexes the paragraphs under [root] in a depth-first walk of the
  /// render tree. Offstage subtrees, subtrees at zero opacity, subtrees
  /// marked with [HtmlFindExclusion] and empty paragraphs are left out. The
  /// text of an inline box is searched on its own, at its placeholder's
  /// place.
  factory FindTextIndex.of(RenderObject root) {
    final units = <FindUnit>[];
    void visit(RenderObject node) {
      if (node is RenderOffstage && node.offstage) return;
      if (node is RenderOpacity && node.opacity <= 0) return;
      if (node is RenderAnimatedOpacity && node.opacity.value <= 0) return;
      if (node is RenderFindExclusion) return;
      if (node is RenderParagraph) {
        _visitParagraph(node, units, visit);
        return;
      }
      node.visitChildren(visit);
    }

    visit(root);
    return FindTextIndex._(units);
  }

  static void _visitParagraph(
    RenderParagraph paragraph,
    List<FindUnit> units,
    void Function(RenderObject) visit,
  ) {
    final children = <RenderObject>[];
    paragraph.visitChildren(children.add);
    final visible = paragraph.hasSize && !paragraph.size.isEmpty;
    final text = visible
        ? paragraph.text.toPlainText(includeSemanticsLabels: false)
        : '';
    var start = 0;
    var child = 0;
    void addUnit(int end) {
      if (end > start) {
        units.add(FindUnit(paragraph, text, start, end, units.length));
      }
    }

    for (var i = 0; i < text.length; i++) {
      if (text.codeUnitAt(i) != _placeholder) continue;
      addUnit(i);
      if (child < children.length) visit(children[child++]);
      start = i + 1;
    }
    addUnit(text.length);
    // Inline boxes of a paragraph whose text is not searched (an empty
    // paragraph) still hold text of their own.
    while (child < children.length) {
      visit(children[child++]);
    }
  }

  /// The searchable runs of text in document order.
  final List<FindUnit> units;

  /// The matches of [query] in document order, at most [limit] of them;
  /// `truncated` tells whether there were more.
  ({List<FindMatch> matches, bool truncated}) search(
    String query, {
    required bool caseSensitive,
    required bool wholeWord,
    int limit = 10000,
  }) {
    final needle = FoldedText.of(
      query,
      0,
      query.length,
      caseSensitive: caseSensitive,
      isQuery: true,
    ).text;
    final matches = <FindMatch>[];
    if (needle.isEmpty) return (matches: matches, truncated: false);
    for (final unit in units) {
      final folded = unit.folded(caseSensitive: caseSensitive);
      final haystack = folded.text;
      var from = 0;
      while (true) {
        final at = haystack.indexOf(needle, from);
        if (at < 0) break;
        final end = at + needle.length;
        if ((wholeWord && !_isWordBoundary(haystack, at, end)) ||
            (caseSensitive && _splitsCharacter(haystack, at, end))) {
          from = at + 1;
          continue;
        }
        if (matches.length == limit) {
          return (matches: matches, truncated: true);
        }
        matches.add(FindMatch(unit, folded.startOf(at), folded.endOf(end - 1)));
        from = end;
      }
    }
    return (matches: matches, truncated: false);
  }

  /// Whether a match at `text[start, end)` would split a character from
  /// its combining marks (case-sensitive text keeps them).
  static bool _splitsCharacter(String text, int start, int end) =>
      (end < text.length && _isMark(text.codeUnitAt(end))) ||
      _isMark(text.codeUnitAt(start));

  static bool _isMark(int unit) => unit >= 0x0300 && unit <= 0x036F;

  static final _wordCharacter = RegExp(r'[\p{L}\p{N}\p{M}_]', unicode: true);

  static bool _isWordBoundary(String text, int start, int end) {
    bool isWord(int rune) => _wordCharacter.hasMatch(String.fromCharCode(rune));
    if (start > 0) {
      var before = text.codeUnitAt(start - 1);
      if (_isLowSurrogate(before) && start > 1) {
        before = _rune(text.codeUnitAt(start - 2), before);
      }
      if (isWord(before)) return false;
    }
    if (end < text.length) {
      var after = text.codeUnitAt(end);
      if (_isHighSurrogate(after) && end + 1 < text.length) {
        after = _rune(after, text.codeUnitAt(end + 1));
      }
      if (isWord(after)) return false;
    }
    return true;
  }
}

const _placeholder = 0xFFFC;

bool _isHighSurrogate(int unit) => unit >= 0xD800 && unit <= 0xDBFF;
bool _isLowSurrogate(int unit) => unit >= 0xDC00 && unit <= 0xDFFF;
int _rune(int high, int low) =>
    0x10000 + ((high - 0xD800) << 10) + low - 0xDC00;

/// A text folded for comparison, with a map from each code unit of the
/// folded text back to the range of the original text it stands for.
///
/// Folding (also applied to the query):
/// - a run of white space (space, tab, line feed, no-break space,
///   U+2000-U+200A, U+202F, U+3000 and the like) becomes one space;
/// - soft hyphens, zero-width spaces and joiners, word joiners, byte order
///   marks, bidi controls and the renderer's selection fillers (U+FDD0)
///   are left out;
/// - without [caseSensitive], each character is lower-cased with a mapping
///   that never changes the number of characters (`ß` stays `ß`),
///   diacritics of Latin letters (precomposed or combining, U+0300-U+036F)
///   are dropped and `ё` reads as `е`, as Chrome's find ignores case and
///   accents.
class FoldedText {
  FoldedText._(this.text, this._starts, this._ends);

  /// Folds `source[start, end)`.
  factory FoldedText.of(
    String source,
    int start,
    int end, {
    required bool caseSensitive,
    bool isQuery = false,
  }) {
    final buffer = StringBuffer();
    final starts = Int32List(end - start + 1);
    final ends = Int32List(end - start + 1);
    var length = 0;
    var inSpace = false;
    void emit(int rune, int from, int to) {
      if (rune > 0xFFFF) {
        buffer.writeCharCode(rune);
        starts[length] = from;
        ends[length] = to;
        length++;
        starts[length] = from;
        ends[length] = to;
        length++;
      } else {
        buffer.writeCharCode(rune);
        starts[length] = from;
        ends[length] = to;
        length++;
      }
    }

    var i = start;
    while (i < end) {
      final from = i;
      var rune = source.codeUnitAt(i++);
      if (_isHighSurrogate(rune) && i < end) {
        final low = source.codeUnitAt(i);
        if (_isLowSurrogate(low)) {
          rune = _rune(rune, low);
          i++;
        }
      }
      if (_isIgnorable(rune) || (!caseSensitive && _isCombiningMark(rune))) {
        // Left out; a combining mark extends the character before it.
        if (length > 0 && _isCombiningMark(rune) && !inSpace) {
          ends[length - 1] = i;
        }
        continue;
      }
      if (_isSpace(rune)) {
        if (inSpace) {
          ends[length - 1] = i;
        } else {
          emit(0x20, from, i);
          inSpace = true;
        }
        continue;
      }
      inSpace = false;
      emit(caseSensitive ? rune : foldRune(rune), from, i);
    }
    return FoldedText._(buffer.toString(), starts, ends);
  }

  /// The folded text.
  final String text;
  final Int32List _starts;
  final Int32List _ends;

  /// The start (in the original text) of the folded code unit [index].
  int startOf(int index) => _starts[index];

  /// The end (in the original text) of the folded code unit [index].
  int endOf(int index) => _ends[index];

  static bool _isSpace(int rune) =>
      rune == 0x20 ||
      rune == 0x09 ||
      rune == 0x0A ||
      rune == 0x0D ||
      rune == 0x0C ||
      rune == 0x0B ||
      rune == 0xA0 ||
      rune == 0x1680 ||
      (rune >= 0x2000 && rune <= 0x200A) ||
      rune == 0x2028 ||
      rune == 0x2029 ||
      rune == 0x202F ||
      rune == 0x205F ||
      rune == 0x3000;

  static bool _isIgnorable(int rune) =>
      rune == 0xAD ||
      (rune >= 0x200B && rune <= 0x200F) ||
      rune == 0x2060 ||
      rune == 0xFEFF ||
      rune == 0xFDD0 ||
      (rune >= 0x202A && rune <= 0x202E) ||
      (rune >= 0x2066 && rune <= 0x2069) ||
      rune == 0x061C;

  static bool _isCombiningMark(int rune) => rune >= 0x0300 && rune <= 0x036F;

  static final _cache = <int, int>{};

  /// [rune] lower-cased (one character for one) and without the diacritic
  /// of a Latin letter.
  static int foldRune(int rune) {
    if (rune < 0x80) {
      return rune >= 0x41 && rune <= 0x5A ? rune + 0x20 : rune;
    }
    final cached = _cache[rune];
    if (cached != null) return cached;
    var folded = rune;
    final lower = String.fromCharCode(rune).toLowerCase();
    final runes = lower.runes.toList();
    if (runes.length == 1) {
      folded = runes.first;
    } else if (runes.isNotEmpty &&
        runes.skip(1).every(_isCombiningMark) &&
        runes.first < 0x80) {
      // `İ` lower-cases to `i` and a combining dot.
      folded = runes.first;
    }
    folded = _baseLetters[folded] ?? folded;
    if (_cache.length < 4096) _cache[rune] = folded;
    return folded;
  }

  /// Lower-case Latin letters with a diacritic and their base letters
  /// (Latin-1 Supplement, Latin Extended-A and the common Latin Extended-B
  /// and Vietnamese letters), plus Cyrillic `ё`.
  static final Map<int, int> _baseLetters = () {
    final map = <int, int>{};
    void add(String letters, String base) {
      for (final rune in letters.runes) {
        map[rune] = base.codeUnitAt(0);
      }
    }

    add('àáâãäåāăąǎǟǡǻȁȃȧạảấầẩẫậắằẳẵặ', 'a');
    add('çćĉċč', 'c');
    add('ďđ', 'd');
    add('èéêëēĕėęěȅȇȩẹẻẽếềểễệ', 'e');
    add('ĝğġģǧǵ', 'g');
    add('ĥħ', 'h');
    add('ìíîïĩīĭįıǐȉȋỉị', 'i');
    add('ĵǰ', 'j');
    add('ķǩ', 'k');
    add('ĺļľŀł', 'l');
    add('ñńņňŉǹ', 'n');
    add('òóôõöøōŏőơǒǫǭǿȍȏȫȭȯȱọỏốồổỗộớờởỡợ', 'o');
    add('ŕŗřȑȓ', 'r');
    add('śŝşšșß', 's');
    add('ţťŧț', 't');
    add('ùúûüũūŭůűųưǔǖǘǚǜȕȗụủứừửữự', 'u');
    add('ŵẁẃẅ', 'w');
    add('ýÿŷȳỳỵỷỹ', 'y');
    add('źżž', 'z');
    add('ё', 'е');
    // `ß` keeps its own letter: it never matches `ss` (or `s`).
    map.remove(0xDF);
    return map;
  }();
}
