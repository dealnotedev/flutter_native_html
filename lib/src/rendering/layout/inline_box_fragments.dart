import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../../css/css_background_values.dart';
import '../../css/html_style.dart';
import '../../widget/html_ink_overflow.dart';
import '../html_build_result.dart';
import '../link_gestures.dart';
import '../paint/box_geometry.dart';
import '../paint/css_border_painter.dart';
import '../paint/css_box_decoration.dart' show paintCssOutline;
import '../paint/css_shadow_painter.dart';
import '../text_wrapping.dart';
import 'inline_advances.dart';

/// A text decoration line drawn by [InlineBoxDecorations] in exact px,
/// where Flutter's own decorations scale the font's stroke: an underline,
/// overline or line-through with an authored `text-decoration-thickness` or
/// `text-underline-offset`.
@immutable
class InlineDecorationLine {
  /// Creates a decoration line.
  const InlineDecorationLine({
    required this.line,
    required this.color,
    this.style = TextDecorationStyle.solid,
    required this.thickness,
    this.offset,
    required this.fontSize,
    required this.ascentShare,
  });

  /// [TextDecoration.underline], [TextDecoration.overline] or
  /// [TextDecoration.lineThrough] (one line).
  final TextDecoration line;

  /// The line's colour.
  final Color color;

  /// The stroke style.
  final TextDecorationStyle style;

  /// The stroke thickness in px.
  final double thickness;

  /// `text-underline-offset`: the underline's distance below the baseline,
  /// in px; null for the font's position (a tenth of the font size).
  final double? offset;

  /// The text's font size.
  final double fontSize;

  /// The share of the text's content area above its baseline.
  final double ascentShare;

  @override
  bool operator ==(Object other) =>
      other is InlineDecorationLine &&
      other.line == line &&
      other.color == color &&
      other.style == style &&
      other.thickness == thickness &&
      other.offset == offset &&
      other.fontSize == fontSize &&
      other.ascentShare == ascentShare;

  @override
  int get hashCode =>
      Object.hash(line, color, style, thickness, offset, fontSize, ascentShare);
}

/// The background, borders and vertical padding of a non-replaced inline
/// box (a `<span>` or `<code>` with padding, a border or a background), drawn
/// per line fragment of its text with `box-decoration-break: slice`, the
/// CSS default: the start edge is drawn on the first fragment, the end edge
/// on the last, the top and bottom on every one.
///
/// Horizontal padding and borders take space in the line as spacers at the
/// box's start and end; vertical padding and borders extend the drawn box
/// above and below the text's content area without growing the line, as in
/// a browser.
@immutable
class InlineBoxStyle {
  /// Creates the decoration of an inline box.
  const InlineBoxStyle({
    this.color,
    this.top = BorderSide.none,
    this.right = BorderSide.none,
    this.bottom = BorderSide.none,
    this.left = BorderSide.none,
    this.topStyle = CssBorderStyle.solid,
    this.rightStyle = CssBorderStyle.solid,
    this.bottomStyle = CssBorderStyle.solid,
    this.leftStyle = CssBorderStyle.solid,
    this.radius = BorderRadius.zero,
    this.paddingTop = 0,
    this.paddingBottom = 0,
    this.shadows = const [],
    this.lines = const [],
    this.outline,
  });

  /// The outline drawn around each fragment, or null for none.
  final CssOutline? outline;

  /// The background colour, or null for none.
  final Color? color;

  /// The widths and colours of the border sides.
  final BorderSide top, right, bottom, left;

  /// The styles of the border sides: a side that is not solid (dashed,
  /// dotted, double or a shaded 3D style) is drawn by the CSS border
  /// painter, as on a block.
  final CssBorderStyle topStyle, rightStyle, bottomStyle, leftStyle;

  /// The corner radii of the whole box (sliced with it).
  final BorderRadius radius;

  /// The vertical padding, drawn outside the content area.
  final double paddingTop, paddingBottom;

  /// The box shadows (`box-shadow`), drawn around (or, `inset`, inside)
  /// each fragment.
  final List<CssBoxShadow> shadows;

  /// Decoration lines drawn over the box's text.
  final List<InlineDecorationLine> lines;

  /// Whether this draws anything.
  bool get isVisible =>
      (color != null && color!.a > 0) ||
      lines.isNotEmpty ||
      (outline?.isVisible ?? false) ||
      shadows.any((shadow) => shadow.color.a > 0) ||
      [top, right, bottom, left].any((side) => side.width > 0);

  /// A copy with the given fields replaced.
  InlineBoxStyle copyWith({
    Color? color,
    BorderSide? top,
    BorderSide? right,
    BorderSide? bottom,
    BorderSide? left,
    BorderRadius? radius,
    List<CssBoxShadow>? shadows,
    List<InlineDecorationLine>? lines,
    CssOutline? outline,
  }) => InlineBoxStyle(
    color: color ?? this.color,
    top: top ?? this.top,
    right: right ?? this.right,
    bottom: bottom ?? this.bottom,
    left: left ?? this.left,
    topStyle: topStyle,
    rightStyle: rightStyle,
    bottomStyle: bottomStyle,
    leftStyle: leftStyle,
    radius: radius ?? this.radius,
    paddingTop: paddingTop,
    paddingBottom: paddingBottom,
    shadows: shadows ?? this.shadows,
    lines: lines ?? this.lines,
    outline: outline ?? this.outline,
  );

  /// This box, or the piece of it that lacks its start edge (unless
  /// [start]) or its end edge (unless [end]): the border and the rounded
  /// corners of a missing edge are not drawn (`box-decoration-break:
  /// slice`). As in the fragments, the start edge is the left one.
  InlineBoxStyle withEdges({required bool start, required bool end}) {
    if (start && end) return this;
    return copyWith(
      left: start ? left : BorderSide.none,
      right: end ? right : BorderSide.none,
      radius: radius.copyWith(
        topLeft: start ? radius.topLeft : Radius.zero,
        bottomLeft: start ? radius.bottomLeft : Radius.zero,
        topRight: end ? radius.topRight : Radius.zero,
        bottomRight: end ? radius.bottomRight : Radius.zero,
      ),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is InlineBoxStyle &&
      other.color == color &&
      other.top == top &&
      other.right == right &&
      other.bottom == bottom &&
      other.left == left &&
      other.topStyle == topStyle &&
      other.rightStyle == rightStyle &&
      other.bottomStyle == bottomStyle &&
      other.leftStyle == leftStyle &&
      other.radius == radius &&
      other.paddingTop == paddingTop &&
      other.paddingBottom == paddingBottom &&
      listEquals(other.shadows, shadows) &&
      listEquals(other.lines, lines) &&
      other.outline == outline;

  @override
  int get hashCode => Object.hash(
    color,
    top,
    right,
    bottom,
    left,
    Object.hash(topStyle, rightStyle, bottomStyle, leftStyle),
    radius,
    paddingTop,
    paddingBottom,
    Object.hashAll(shadows),
    Object.hash(Object.hashAll(lines), outline),
  );
}

/// An inline box's text: its children, with the box drawn behind each line
/// fragment of them by [InlineBoxDecorations].
class InlineBoxSpan extends WrappingTextSpan {
  /// The inline box [box] around [children].
  const InlineBoxSpan({
    required this.box,
    this.unbreakable = false,
    this.linkBox = false,
    super.wrapping,
    super.preserveWhitespace,
    super.text,
    super.children,
    super.style,
    super.recognizer,
    super.mouseCursor,
    super.onEnter,
    super.onExit,
    super.semanticsLabel,
    super.locale,
    super.spellOut,
  });

  /// The box drawn behind the text.
  final InlineBoxStyle box;

  /// Whether the box's text has no line break opportunity (`nowrap`): its
  /// edges and text are one unbreakable piece of the line, which the
  /// paragraph's min-content width must hold.
  final bool unbreakable;

  /// Whether the box is a link's own box (`<a style="padding:10px 20px">`):
  /// its padding and borders are part of the link, which a tap there
  /// follows ([InlineBoxDecorations]), as one on its text does.
  final bool linkBox;

  /// A copy with the given fields replaced (see `copyTextSpan`).
  InlineBoxSpan copy({
    InlineBoxStyle? box,
    String? text,
    List<InlineSpan>? children,
    GestureRecognizer? recognizer,
    MouseCursor? cursor,
    String? semanticsLabel,
  }) => InlineBoxSpan(
    box: box ?? this.box,
    unbreakable: unbreakable,
    linkBox: linkBox,
    wrapping: wrapping,
    preserveWhitespace: preserveWhitespace,
    text: text ?? this.text,
    children: children ?? this.children,
    style: style,
    recognizer: recognizer ?? this.recognizer,
    mouseCursor: cursor ?? mouseCursor,
    onEnter: onEnter,
    onExit: onExit,
    semanticsLabel: semanticsLabel ?? this.semanticsLabel,
    locale: locale,
    spellOut: spellOut,
  );

  @override
  RenderComparison compareTo(InlineSpan other) {
    final result = super.compareTo(other);
    if (result == RenderComparison.identical &&
        (other is! InlineBoxSpan || other.box != box)) {
      return RenderComparison.paint;
    }
    return result;
  }

  @override
  bool operator ==(Object other) =>
      super == other &&
      other is InlineBoxSpan &&
      other.box == box &&
      other.linkBox == linkBox;

  @override
  int get hashCode => Object.hash(super.hashCode, box, linkBox);
}

/// [span] with every colour of its text and inline boxes multiplied by
/// [opacity]: the `opacity` of an inline box drawn as text.
InlineSpan fadedSpan(InlineSpan span, double opacity) {
  // Images and inline boxes in the span are drawn through the opacity
  // (spacers draw nothing).
  if (span is WidgetSpan && span is! InlineSpacerSpan) {
    return WidgetSpan(
      alignment: span.alignment,
      baseline: span.baseline,
      style: span.style,
      child: Opacity(opacity: opacity, child: span.child),
    );
  }
  if (span is! TextSpan) return span;
  Color? fade(Color? color) => color?.withValues(alpha: color.a * opacity);
  final style = span.style;
  final faded = style?.copyWith(
    color: fade(style.color),
    backgroundColor: fade(style.backgroundColor),
    decorationColor: fade(style.decorationColor),
    shadows: style.shadows == null
        ? null
        : [
            for (final shadow in style.shadows!)
              Shadow(
                color: fade(shadow.color)!,
                offset: shadow.offset,
                blurRadius: shadow.blurRadius,
              ),
          ],
  );
  final children = span.children
      ?.map((child) => fadedSpan(child, opacity))
      .toList(growable: false);
  if (span is InlineBoxSpan) {
    final box = span.box;
    return InlineBoxSpan(
      box: box.copyWith(
        color: fade(box.color),
        top: box.top.copyWith(color: fade(box.top.color)),
        right: box.right.copyWith(color: fade(box.right.color)),
        bottom: box.bottom.copyWith(color: fade(box.bottom.color)),
        left: box.left.copyWith(color: fade(box.left.color)),
        shadows: [
          for (final shadow in box.shadows)
            shadow.mapColor((color) => fade(color)!),
        ],
        outline: box.outline?.mapColor((color) => fade(color)!),
        lines: [
          for (final line in box.lines)
            InlineDecorationLine(
              line: line.line,
              color: fade(line.color)!,
              style: line.style,
              thickness: line.thickness,
              offset: line.offset,
              fontSize: line.fontSize,
              ascentShare: line.ascentShare,
            ),
        ],
      ),
      unbreakable: span.unbreakable,
      linkBox: span.linkBox,
      wrapping: span.wrapping,
      preserveWhitespace: span.preserveWhitespace,
      text: span.text,
      children: children,
      style: faded,
      recognizer: span.recognizer,
      mouseCursor: span.mouseCursor,
      onEnter: span.onEnter,
      onExit: span.onExit,
      semanticsLabel: span.semanticsLabel,
      locale: span.locale,
      spellOut: span.spellOut,
    );
  }
  return copyTextSpan(span, children: children, style: faded);
}

/// [span] with no line break opportunity inside its text, so the line
/// cannot break inside it (`white-space:nowrap` or `pre` on an inline
/// element whose text wraps around it): its spaces become no-break spaces
/// and a word joiner follows each character after which the engine would
/// still break (a hyphen, a slash, closing punctuation, a CJK or Hangul
/// letter). Letters, digits and separators inside numbers need none, so
/// most text keeps its length. Forced breaks of preserved white space
/// stay. A selection copies the text as written; screen readers read it.
InlineSpan withoutLineBreaks(InlineSpan span) {
  if (span is! TextSpan) return span;
  if (span is WrappingAgainSpan) return span;
  final children = span.children
      ?.map(withoutLineBreaks)
      .toList(growable: false);
  final text = span.text;
  if (span is HtmlLinkGroupSpan ||
      span is InlineBoxSpan ||
      text == null ||
      text.isEmpty) {
    return children == null ? span : copyTextSpan(span, children: children);
  }
  final copied = span is CopyAsTextSpan && span.copyText.length == text.length
      ? span.copyText
      : text;
  final joined = StringBuffer();
  final copy = StringBuffer();
  var index = 0;
  for (final cluster in text.characters) {
    final original = copied.substring(index, index + cluster.length);
    index += cluster.length;
    if (cluster == '\n' || cluster == '\r\n' || cluster == '\t') {
      joined.write(cluster);
      copy.write(original);
      continue;
    }
    joined.write(cluster == ' ' ? '\u00a0' : cluster);
    copy.write(original);
    if (_breaksAfter(cluster)) {
      joined.write(wordJoinerCharacter);
      copy.write(selectionFiller);
    }
  }
  if (joined.length == text.length && !text.contains(' ')) {
    return children == null ? span : copyTextSpan(span, children: children);
  }
  return CopyAsTextSpan(
    copyText: copy.toString(),
    silent: span is CopyAsTextSpan && span.silent,
    text: joined.toString(),
    wrapping: span is WrappingTextSpan ? span.wrapping : null,
    preserveWhitespace: preservesWhitespace(span),
    children: children,
    style: span.style,
    recognizer: span.recognizer,
    mouseCursor: span.mouseCursor,
    onEnter: span.onEnter,
    onExit: span.onExit,
    semanticsLabel: span.semanticsLabel ?? text,
    locale: span.locale,
    spellOut: span.spellOut,
  );
}

/// A descendant of a `white-space:nowrap` span that sets a wrapping
/// `white-space` again (`<b style="white-space:normal">`): its text keeps
/// its break opportunities inside the nowrap span.
class WrappingAgainSpan extends TextSpan {
  /// Wraps [children] that wrap again.
  const WrappingAgainSpan({super.children});
}

/// Whether a line may break after [cluster] in text without spaces: a
/// hyphen or dash, a slash, `?`, `!`, closing brackets, `|`, or a CJK,
/// kana or Hangul letter.
bool _breaksAfter(String cluster) {
  final rune = cluster.runes.last;
  if (rune < 0x80) {
    return switch (rune) {
      0x2d || 0x2f || 0x3f || 0x21 || 0x29 || 0x5d || 0x7d || 0x7c => true,
      _ => false,
    };
  }
  return (rune >= 0x2010 && rune <= 0x2015) ||
      rune == 0x00ad ||
      (rune >= 0x1100 && rune <= 0x11ff) ||
      (rune >= 0x3000 && rune <= 0x30ff) ||
      (rune >= 0x3130 && rune <= 0x318f) ||
      (rune >= 0x3400 && rune <= 0x9fff) ||
      (rune >= 0xac00 && rune <= 0xd7ff) ||
      (rune >= 0xf900 && rune <= 0xfaff) ||
      (rune >= 0xff00 && rune <= 0xffef) ||
      rune >= 0x20000;
}

/// U+2060 WORD JOINER: no line break on either side.
const wordJoinerCharacter = '\u2060';

/// Horizontal space of [width] in text, for the padding, border and
/// margin edges of an inline box: a word joiner whose letter spacing is
/// [width], after a plain word joiner (the text engine moves a line whose
/// first glyph has letter spacing by half the spacing; the plain joiner is
/// that glyph instead). No line break on either side, except before it
/// with [breakBefore] (the start edge of a box: a zero-width space first,
/// which keeps the break opportunity of a space before the box that the
/// word joiner would take away; [resolveInlineEdgeBreaks] turns it into a
/// joiner where the text before the box offers no break, as an inline
/// box's edge is no break opportunity in CSS).
/// Copied and read as nothing; its plain text keeps its characters (not an
/// empty semantics label), so text offsets taken from the plain text
/// match the paragraph's.
///
/// Text, unlike an inline box per edge, keeps the paragraph linear in
/// the text engine, which lays out many inline boxes super-linearly.
InlineSpan inlineSpace(double width, {bool breakBefore = false}) => TextSpan(
  children: [
    if (breakBefore) _zeroWidthSpace,
    _plainJoiner,
    if (width > 0)
      CopyAsTextSpan(
        copyText: '',
        text: wordJoinerCharacter,
        silent: true,
        style: TextStyle(letterSpacing: width),
      ),
  ],
);

const InlineSpan _plainJoiner = CopyAsTextSpan(
  copyText: '',
  text: wordJoinerCharacter,
  silent: true,
);

const InlineSpan _zeroWidthSpace = CopyAsTextSpan(
  copyText: '',
  text: '\u200b',
  silent: true,
);

/// Whether [span] is the break opportunity [inlineSpace] puts before the
/// start edge of an inline box (also as copied by a span transform).
bool _isEdgeBreak(TextSpan span) =>
    span is CopyAsTextSpan &&
    span.silent &&
    span.copyText.isEmpty &&
    span.text == '\u200b' &&
    (span.children?.isEmpty ?? true);

/// [spans], the inline content of one paragraph in order, with the break
/// opportunity before the start edge of each inline box ([inlineSpace]
/// with `breakBefore`) turned into a word joiner where the text before
/// the box offers none: the edge of a padded, bordered or margined inline
/// box is no break opportunity in CSS, so `bb<span style="padding:0
/// 4px">xx</span>cc` is one word, and the no-break spaces of a
/// `white-space:nowrap` span keep a decorated span inside it on the line
/// of the text before it. A space, a zero-width space, an inline box, a
/// hyphen or a CJK letter before the box keeps the break. Changes [spans]
/// in place; the text keeps its length.
void resolveInlineEdgeBreaks(List<InlineSpan> spans) {
  // Whether the line may break after the content met so far (true at the
  // start of the paragraph).
  var breakable = true;
  void note(String text) {
    for (var i = text.length - 1; i >= 0; i--) {
      final unit = text.codeUnitAt(i);
      // Bidi controls and marks are transparent to line breaking.
      if ((unit >= 0x2066 && unit <= 0x2069) ||
          (unit >= 0x202a && unit <= 0x202e) ||
          unit == 0x200e ||
          unit == 0x200f) {
        continue;
      }
      if (unit == 0x20 ||
          unit == 0x09 ||
          unit == 0x0a ||
          unit == 0x0d ||
          unit == 0x200b ||
          unit == 0xfffc) {
        breakable = true;
        return;
      }
      // The last cluster: a lone surrogate half reads as itself.
      final start = i > 0 && unit >= 0xdc00 && unit <= 0xdfff ? i - 1 : i;
      breakable = _breaksAfter(text.substring(start, i + 1));
      return;
    }
  }

  InlineSpan visit(InlineSpan span) {
    if (span is! TextSpan) {
      // An image or inline-block: a break may follow it.
      breakable = true;
      return span;
    }
    if (_isEdgeBreak(span)) {
      if (breakable) return span;
      return CopyAsTextSpan(
        copyText: '',
        text: wordJoinerCharacter,
        silent: true,
        style: span.style,
      );
    }
    final text = span.text;
    if (text != null && text.isNotEmpty) note(text);
    final children = span.children;
    if (children == null || children.isEmpty) return span;
    List<InlineSpan>? changed;
    for (var i = 0; i < children.length; i++) {
      final child = visit(children[i]);
      if (!identical(child, children[i])) {
        (changed ??= List.of(children))[i] = child;
      }
    }
    return changed == null ? span : copyTextSpan(span, children: changed);
  }

  for (var i = 0; i < spans.length; i++) {
    spans[i] = visit(spans[i]);
  }
}

/// Whether [span] holds an [InlineBoxSpan].
bool hasInlineBoxes(InlineSpan span) =>
    span is InlineBoxSpan ||
    (span is TextSpan && (span.children?.any(hasInlineBoxes) ?? false));

/// Draws the [InlineBoxSpan]s of the paragraph below it, per line fragment,
/// behind the text.
class InlineBoxDecorations extends SingleChildRenderObjectWidget {
  /// Decorates the inline boxes of the paragraph in [child].
  const InlineBoxDecorations({super.key, required super.child});

  @override
  RenderInlineBoxDecorations createRenderObject(BuildContext context) =>
      RenderInlineBoxDecorations();
}

/// The render object of [InlineBoxDecorations].
class RenderInlineBoxDecorations extends RenderProxyBox
    implements HtmlInkOverflow {
  // --- Ink overflow at the view's edges (HtmlInkOverflowScope) ---

  Rect? _inkOverflow;
  RenderHtmlInkOverflowScope? _inkScope;

  /// The fragments (padding, borders and backgrounds) of this paragraph's
  /// inline boxes united, in this box's coordinates, when one extends above
  /// or below this box; null when all lie inside it.
  @override
  Rect? get inkOverflowRect => _inkOverflow;

  @override
  void performLayout() {
    super.performLayout();
    _updateInkOverflow();
  }

  /// Registers with the nearest [HtmlInkOverflowScope] after a layout in
  /// which a fragment extends outside this box, and unregisters once none
  /// does.
  void _updateInkOverflow() {
    Rect? overflow;
    final paragraph = _paragraph();
    if (paragraph != null && paragraph.hasSize) {
      final origin = MatrixUtils.transformPoint(
        paragraph.getTransformTo(this),
        Offset.zero,
      );
      for (final (box, start, end) in _boxes(paragraph.text)) {
        // Only vertical padding or borders draw beyond the line.
        if (!box.isVisible ||
            (box.paddingTop + box.top.width <= 0 &&
                box.paddingBottom + box.bottom.width <= 0)) {
          continue;
        }
        for (final fragment in fragments(paragraph, box, start, end)) {
          final rect = fragment.shift(origin);
          if (rect.top >= -0.01 && rect.bottom <= size.height + 0.01) {
            continue;
          }
          overflow = overflow?.expandToInclude(rect) ?? rect;
        }
      }
    }
    _inkOverflow = overflow;
    if (overflow != null) {
      final scope = _inkScope ??= RenderHtmlInkOverflowScope.of(this);
      scope?.register(this);
    } else {
      _inkScope?.unregister(this);
      _inkScope = null;
    }
  }

  @override
  void detach() {
    _inkScope?.unregister(this);
    _inkScope = null;
    super.detach();
  }

  @override
  double computeMinIntrinsicWidth(double height) {
    final own = super.computeMinIntrinsicWidth(height);
    final paragraph = _paragraph();
    if (paragraph == null) return own;
    // The text engine counts inline boxes as break opportunities: an
    // unbreakable inline box would lose its padding and borders.
    return math.max(own, _widestUnbreakable(paragraph));
  }

  /// The width of the widest [InlineBoxSpan.unbreakable] box of
  /// [paragraph]: its spacers and the advances of its text.
  static double _widestUnbreakable(RenderParagraph paragraph) {
    final advances = ClusterAdvances.of(paragraph.textScaler);
    var widest = 0.0;
    double width(InlineSpan span, TextStyle inherited) {
      if (span is InlineSpacerSpan) {
        final child = span.child;
        return child is SizedBox ? child.width ?? 0 : 0;
      }
      if (span is! TextSpan) return 0;
      final style = span.style == null
          ? inherited
          : inherited.merge(span.style);
      var total = 0.0;
      if (span.text case final text? when text.isNotEmpty) {
        total += advances.forStyle(style).advance(text, 0);
      }
      for (final child in span.children ?? const <InlineSpan>[]) {
        total += width(child, style);
      }
      return total;
    }

    void visit(InlineSpan span, TextStyle inherited) {
      if (span is! TextSpan) return;
      final style = span.style == null
          ? inherited
          : inherited.merge(span.style);
      if (span is InlineBoxSpan && span.unbreakable) {
        widest = math.max(widest, width(span, inherited));
        return;
      }
      for (final child in span.children ?? const <InlineSpan>[]) {
        visit(child, style);
      }
    }

    visit(paragraph.text, const TextStyle());
    return widest;
  }

  RenderParagraph? _paragraph() {
    RenderObject? node = child;
    for (var depth = 0; node != null && depth < 8; depth++) {
      if (node is RenderParagraph) return node;
      if (node is! RenderObjectWithChildMixin) return null;
      node = node.child;
    }
    return null;
  }

  // The padding and borders of a link's inline box, and of an inline box
  // inside a link, are part of the link (Chrome hits the anchor there),
  // also where they are drawn outside the paragraph (the vertical padding
  // of a link on the first line): a tap there goes to the link's text.
  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (size.contains(position)) {
      return super.hitTest(result, position: position);
    }
    final link = _linkAt(position);
    if (link == null) return false;
    result
      ..add(HitTestEntry(link))
      ..add(BoxHitTestEntry(this, position));
    return true;
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    final hit = super.hitTestChildren(result, position: position);
    final link = _linkAt(position);
    if (link == null) return hit;
    // The link's own text under the pointer already takes the tap.
    for (final entry in result.path) {
      final target = entry.target;
      if (target is TextSpan && identical(target.recognizer, link.recognizer)) {
        return true;
      }
    }
    result.add(HitTestEntry(link));
    return true;
  }

  /// A text span of the link whose inline box (or an inline box inside
  /// it) has a fragment under [position] (in this box), the innermost
  /// box first; null when no link's box is there.
  TextSpan? _linkAt(Offset position) {
    final paragraph = _paragraph();
    if (paragraph == null || !paragraph.hasSize) return null;
    final text = paragraph.text;
    if (!identical(text, _linkBoxesOf)) {
      _linkBoxesOf = text;
      _linkBoxList = _linkBoxes(text);
    }
    final boxes = _linkBoxList;
    if (boxes.isEmpty) return null;
    final local =
        position -
        MatrixUtils.transformPoint(paragraph.getTransformTo(this), Offset.zero);
    // Inner boxes come after the boxes around them.
    for (final (box, start, end, link) in boxes.reversed) {
      for (final rect in fragments(paragraph, box, start, end)) {
        if (rect.contains(local)) return link;
      }
    }
    return null;
  }

  // The link boxes of the paragraph's text, found once per text.
  InlineSpan? _linkBoxesOf;
  List<(InlineBoxStyle, int, int, TextSpan)> _linkBoxList = const [];

  /// The inline boxes of [text] that belong to a link (a link's own box or
  /// one inside a link), with their text ranges and a text span carrying
  /// the link's recognizer, outermost first.
  static List<(InlineBoxStyle, int, int, TextSpan)> _linkBoxes(
    InlineSpan text,
  ) {
    final result = <(InlineBoxStyle, int, int, TextSpan)>[];
    var offset = 0;
    void visit(InlineSpan span, TextSpan? link) {
      if (span is! TextSpan) {
        offset++;
        return;
      }
      var current = link;
      if (span is HtmlLinkGroupSpan) {
        current = _recognizerSpan(span, span.linkRecognizer) ?? current;
      } else if (span is InlineBoxSpan && span.linkBox && current == null) {
        current = _firstLinkSpan(span);
      }
      final start = offset;
      final index = result.length;
      final box = span is InlineBoxSpan && current != null ? span.box : null;
      if (box != null) result.add((box, start, start, current!));
      offset += span.text?.length ?? 0;
      for (final child in span.children ?? const <InlineSpan>[]) {
        visit(child, current);
      }
      if (box != null) result[index] = (box, start, offset, current!);
    }

    visit(text, null);
    return result;
  }

  /// The first text span in [span] that carries [recognizer].
  static TextSpan? _recognizerSpan(
    InlineSpan span,
    GestureRecognizer recognizer,
  ) {
    TextSpan? found;
    span.visitChildren((child) {
      if (child is TextSpan && identical(child.recognizer, recognizer)) {
        found = child;
      }
      return found == null;
    });
    return found;
  }

  /// A text span carrying the recognizer of the first link group in
  /// [span] ([InlineSpan.visitChildren] skips spans without text).
  static TextSpan? _firstLinkSpan(InlineSpan span, [int depth = 0]) {
    if (span is! TextSpan || depth > 64) return null;
    if (span is HtmlLinkGroupSpan) {
      return _recognizerSpan(span, span.linkRecognizer);
    }
    for (final child in span.children ?? const <InlineSpan>[]) {
      final found = _firstLinkSpan(child, depth + 1);
      if (found != null) return found;
    }
    return null;
  }

  /// The inline boxes of [text] with their text ranges (placeholders count
  /// one code unit), outermost first.
  static List<(InlineBoxStyle, int, int)> _boxes(InlineSpan text) {
    final result = <(InlineBoxStyle, int, int)>[];
    var offset = 0;
    void visit(InlineSpan span) {
      if (span is! TextSpan) {
        offset++;
        return;
      }
      final start = offset;
      final box = span is InlineBoxSpan ? span.box : null;
      final index = result.length;
      if (box != null) result.add((box, start, start));
      offset += span.text?.length ?? 0;
      for (final child in span.children ?? const <InlineSpan>[]) {
        visit(child);
      }
      if (box != null) result[index] = (box, start, offset);
    }

    visit(text);
    return result;
  }

  /// The fragments of [box] laid out in [paragraph]: one rectangle per
  /// line, in the paragraph's coordinates, with its padding and borders.
  @visibleForTesting
  static List<Rect> fragments(
    RenderParagraph paragraph,
    InlineBoxStyle box,
    int start,
    int end,
  ) => [
    for (final line in _lineRects(paragraph, start, end))
      Rect.fromLTRB(
        line.left,
        line.top - box.paddingTop - box.top.width,
        line.right,
        line.bottom + box.paddingBottom + box.bottom.width,
      ),
  ];

  /// The text boxes of [start]..[end] united per line.
  static List<Rect> _lineRects(RenderParagraph paragraph, int start, int end) {
    if (end <= start) return const [];
    final boxes = paragraph.getBoxesForSelection(
      TextSelection(baseOffset: start, extentOffset: end),
    );
    final lines = <Rect>[];
    for (final textBox in boxes) {
      final rect = textBox.toRect();
      if (lines.isNotEmpty) {
        final last = lines.last;
        final overlap =
            math.min(last.bottom, rect.bottom) - math.max(last.top, rect.top);
        // A spacer is a box without height on its line's baseline.
        bool within(Rect flat, Rect box) =>
            flat.top >= box.top - 0.01 && flat.top <= box.bottom + 0.01;
        if (overlap > 0 ||
            (rect.height == 0 && within(rect, last)) ||
            (last.height == 0 && within(last, rect))) {
          lines[lines.length - 1] = last.expandToInclude(rect);
          continue;
        }
      }
      lines.add(rect);
    }
    return lines;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final paragraph = _paragraph();
    final child = this.child;
    if (paragraph != null && child != null) {
      final origin =
          MatrixUtils.transformPoint(
            paragraph.getTransformTo(this),
            Offset.zero,
          ) +
          offset;
      final canvas = context.canvas;
      final boxes = _boxes(paragraph.text);
      for (final (box, start, end) in boxes) {
        if (!box.isVisible) continue;
        final rects = fragments(paragraph, box, start, end);
        for (var i = 0; i < rects.length; i++) {
          _paintFragment(
            canvas,
            rects[i].shift(origin),
            box,
            first: i == 0,
            last: i == rects.length - 1,
          );
        }
        _paintLines(canvas, paragraph, box, start, end, origin, over: false);
      }
      super.paint(context, offset);
      // A line-through is drawn over the text.
      for (final (box, start, end) in boxes) {
        _paintLines(context.canvas, paragraph, box, start, end, origin);
      }
      return;
    }
    super.paint(context, offset);
  }

  /// The rectangles [line] covers over the text line [rect] (the text's
  /// content area): the stroke, in exact px.
  @visibleForTesting
  static Rect lineStroke(
    Rect rect,
    InlineDecorationLine line, {
    double? scaledFontSize,
  }) {
    final size = scaledFontSize ?? line.fontSize;
    final baseline = rect.top + rect.height * line.ascentShare;
    final double top;
    if (line.line == TextDecoration.underline) {
      top = baseline + (line.offset ?? size / 10);
    } else if (line.line == TextDecoration.overline) {
      // Above the content area, as Chrome draws a thick overline.
      top = rect.top - line.thickness;
    } else {
      // The strikeout sits about at half the x-height.
      top = baseline - size * 0.3 - line.thickness / 2;
    }
    return Rect.fromLTWH(rect.left, top, rect.width, line.thickness);
  }

  static void _paintLines(
    Canvas canvas,
    RenderParagraph paragraph,
    InlineBoxStyle box,
    int start,
    int end,
    Offset origin, {
    bool over = true,
  }) {
    if (box.lines.isEmpty) return;
    final rects = _lineRects(paragraph, start, end);
    for (final line in box.lines) {
      if ((line.line == TextDecoration.lineThrough) != over) continue;
      if (line.thickness <= 0) continue;
      final paint = Paint()..color = line.color;
      for (final rect in rects) {
        final stroke = lineStroke(
          rect,
          line,
          scaledFontSize: paragraph.textScaler.scale(line.fontSize),
        ).shift(origin);
        switch (line.style) {
          case TextDecorationStyle.double:
            canvas
              ..drawRect(stroke, paint)
              // Chrome: the second stroke 1px below the first.
              ..drawRect(stroke.shift(Offset(0, line.thickness + 1)), paint);
          case TextDecorationStyle.dotted || TextDecorationStyle.dashed:
            final dash = line.style == TextDecorationStyle.dotted
                ? line.thickness
                : line.thickness * 3;
            for (var x = stroke.left; x < stroke.right; x += dash * 2) {
              canvas.drawRect(
                Rect.fromLTRB(
                  x,
                  stroke.top,
                  math.min(x + dash, stroke.right),
                  stroke.bottom,
                ),
                paint,
              );
            }
          case TextDecorationStyle.wavy:
            final wave = Path();
            final amplitude = line.thickness;
            final step = line.thickness * 2;
            final middle = stroke.center.dy;
            wave.moveTo(stroke.left, middle);
            var up = true;
            for (var x = stroke.left; x < stroke.right; x += step) {
              wave.quadraticBezierTo(
                x + step / 2,
                middle + (up ? -amplitude : amplitude),
                math.min(x + step, stroke.right),
                middle,
              );
              up = !up;
            }
            canvas.drawPath(
              wave,
              Paint()
                ..color = line.color
                ..style = PaintingStyle.stroke
                ..strokeWidth = line.thickness,
            );
          case TextDecorationStyle.solid:
            canvas.drawRect(stroke, paint);
        }
      }
    }
  }

  static void _paintFragment(
    Canvas canvas,
    Rect rect,
    InlineBoxStyle box, {
    required bool first,
    required bool last,
  }) {
    final radius = BorderRadius.only(
      topLeft: first ? box.radius.topLeft : Radius.zero,
      bottomLeft: first ? box.radius.bottomLeft : Radius.zero,
      topRight: last ? box.radius.topRight : Radius.zero,
      bottomRight: last ? box.radius.bottomRight : Radius.zero,
    );
    final rrect = radius.toRRect(rect);
    // The outline around the fragment (Chrome draws one per line box).
    if (box.outline case final outline?) {
      paintCssOutline(canvas, rect, outline, borderRadius: radius);
    }
    final left = first ? box.left : BorderSide.none;
    final right = last ? box.right : BorderSide.none;
    if (box.shadows.isNotEmpty) paintOuterShadows(canvas, rrect, box.shadows);
    if (box.color case final color? when color.a > 0) {
      canvas.drawRRect(rrect, Paint()..color = color);
    }
    if (box.shadows.any((shadow) => shadow.inset)) {
      final paddingBox = deflateRRect(
        rrect,
        EdgeInsets.fromLTRB(
          left.width,
          box.top.width,
          right.width,
          box.bottom.width,
        ),
      );
      paintInsetShadows(canvas, paddingBox, box.shadows);
    }
    bool patterned(BorderSide side, CssBorderStyle style) =>
        side.width > 0 &&
        side.style != BorderStyle.none &&
        style != CssBorderStyle.solid;
    if (patterned(box.top, box.topStyle) ||
        patterned(box.bottom, box.bottomStyle) ||
        patterned(left, box.leftStyle) ||
        patterned(right, box.rightStyle)) {
      // Dashed, dotted, double and 3D sides: the painter of block borders.
      CssBorderSide? css(BorderSide side, CssBorderStyle style) =>
          side.width <= 0 || side.style == BorderStyle.none
          ? null
          : CssBorderSide(width: side.width, color: side.color, style: style);
      paintCssBorders(
        canvas,
        rrect,
        CssBorders(
          top: css(box.top, box.topStyle),
          right: css(right, box.rightStyle),
          bottom: css(box.bottom, box.bottomStyle),
          left: css(left, box.leftStyle),
        ),
      );
      return;
    }
    void edge(BorderSide side, Rect band) {
      if (side.width <= 0 || side.style == BorderStyle.none) return;
      canvas.drawRect(band, Paint()..color = side.color);
    }

    final rounded = radius != BorderRadius.zero;
    if (rounded &&
        box.top == box.bottom &&
        (!first || box.left == box.top) &&
        (!last || box.right == box.top) &&
        box.top.width > 0) {
      // A uniform rounded border: one stroke along the rounded outline.
      final width = box.top.width;
      canvas.drawRRect(
        rrect.deflate(width / 2),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = width
          ..color = box.top.color,
      );
      return;
    }
    edge(
      box.top,
      Rect.fromLTRB(rect.left, rect.top, rect.right, rect.top + box.top.width),
    );
    edge(
      box.bottom,
      Rect.fromLTRB(
        rect.left,
        rect.bottom - box.bottom.width,
        rect.right,
        rect.bottom,
      ),
    );
    if (first) {
      edge(
        box.left,
        Rect.fromLTRB(
          rect.left,
          rect.top,
          rect.left + box.left.width,
          rect.bottom,
        ),
      );
    }
    if (last) {
      edge(
        box.right,
        Rect.fromLTRB(
          rect.right - box.right.width,
          rect.top,
          rect.right,
          rect.bottom,
        ),
      );
    }
  }
}
