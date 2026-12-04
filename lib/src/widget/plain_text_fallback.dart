import 'package:flutter/foundation.dart' show internal;
import 'package:flutter/widgets.dart';

import '../rendering/layout/inline_selection.dart';

/// A piece of a long plain text ends at the first line feed after this many
/// code units.
const _piece = 4096;

/// A piece without a line feed ends after its last space before this many
/// code units.
const _maxPiece = 16384;

/// The most code units of one run without a line break opportunity in a
/// piece: Flutter lays out a long unbreakable run in time that grows with
/// the square of its length (a quarter of a million `&` took seconds).
const _maxRun = 1024;

/// One piece of [plainTextPieces]: the code units of the text from [start]
/// to [end], and whether a line feed of the text (not part of either
/// piece) separates it from the piece before.
@internal
typedef PlainTextPiece = ({int start, int end, bool breakBefore});

/// Splits [text] into pieces that each lay out in bounded time: whole
/// lines up to about [_piece] code units, a line longer than [_maxPiece]
/// at a space, and a run without a break opportunity every [_maxRun] code
/// units. Text that needs no split is one piece. Internal to the package.
@internal
List<PlainTextPiece> plainTextPieces(String text) {
  final pieces = <PlainTextPiece>[];
  var start = 0;
  var breakBefore = false;
  var runStart = 0;
  var lastSpace = -1;
  void cut(int end, int next, {required bool lineFeed}) {
    pieces.add((start: start, end: end, breakBefore: breakBefore));
    start = next;
    breakBefore = lineFeed;
    lastSpace = -1;
    if (runStart < start) runStart = start;
  }

  for (var i = 0; i < text.length; i++) {
    final unit = text.codeUnitAt(i);
    if (unit == 0x0a) {
      if (i - start >= _piece) cut(i, i + 1, lineFeed: true);
      runStart = i + 1;
      continue;
    }
    if (_breaksRun(unit)) {
      if (unit == 0x20 || unit == 0x09) lastSpace = i;
      runStart = i + 1;
      continue;
    }
    // Never between the two halves of a surrogate pair.
    if (unit >= 0xdc00 && unit <= 0xdfff && i > start) continue;
    if (i - start >= _maxPiece) {
      final end = lastSpace >= start ? lastSpace + 1 : i;
      cut(end, end, lineFeed: false);
    }
    if (i - runStart >= _maxRun && i > start) cut(i, i, lineFeed: false);
  }
  if (start < text.length || pieces.isEmpty) {
    pieces.add((start: start, end: text.length, breakBefore: breakBefore));
  }
  return pieces;
}

/// Whether the text engine may break a line around [unit] (white space,
/// and the scripts it breaks between characters), so it ends a run.
bool _breaksRun(int unit) =>
    unit == 0x20 ||
    unit == 0x09 ||
    unit == 0x0d ||
    unit == 0x200b ||
    // Thai, Lao, Myanmar and Khmer: broken by dictionary.
    (unit >= 0x0e00 && unit <= 0x0eff) ||
    (unit >= 0x1000 && unit <= 0x109f) ||
    (unit >= 0x1780 && unit <= 0x17ff) ||
    // CJK and the ideographic space.
    (unit >= 0x2e80 && unit <= 0x9fff) ||
    (unit >= 0xf900 && unit <= 0xfaff) ||
    (unit >= 0xff00 && unit <= 0xffef);

/// Plain text of any length, laid out in [plainTextPieces] so that a long
/// line or a long run without spaces does not freeze the frame (the
/// fallback text of a message over a content limit holds up to
/// `maxHtmlCharacters` of it). Below an `HtmlSelectionStructure` the
/// pieces copy as the text: joined as they were, or by the line feed
/// between them. Internal to the package.
@internal
class HtmlPlainTextFallback extends StatelessWidget {
  /// Shows [text].
  const HtmlPlainTextFallback(this.text, {super.key});

  /// The text.
  final String text;

  @override
  Widget build(BuildContext context) {
    final pieces = plainTextPieces(text);
    if (pieces.length == 1) return Text(text);
    final paragraph = Object();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < pieces.length; i++)
          SelectionRun(
            paragraph: paragraph,
            index: i,
            breakBefore: pieces[i].breakBefore,
            child: Text(text.substring(pieces[i].start, pieces[i].end)),
          ),
      ],
    );
  }
}
