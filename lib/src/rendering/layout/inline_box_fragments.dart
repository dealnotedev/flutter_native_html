import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../link_gestures.dart';
import '../text_wrapping.dart';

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
    this.radius = BorderRadius.zero,
    this.paddingTop = 0,
    this.paddingBottom = 0,
  });

  /// The background colour, or null for none.
  final Color? color;

  /// The border sides (drawn solid).
  final BorderSide top, right, bottom, left;

  /// The corner radii of the whole box (sliced with it).
  final BorderRadius radius;

  /// The vertical padding, drawn outside the content area.
  final double paddingTop, paddingBottom;

  /// Whether this draws anything.
  bool get isVisible =>
      (color != null && color!.a > 0) ||
      [top, right, bottom, left].any((side) => side.width > 0);

  @override
  bool operator ==(Object other) =>
      other is InlineBoxStyle &&
      other.color == color &&
      other.top == top &&
      other.right == right &&
      other.bottom == bottom &&
      other.left == left &&
      other.radius == radius &&
      other.paddingTop == paddingTop &&
      other.paddingBottom == paddingBottom;

  @override
  int get hashCode => Object.hash(
    color,
    top,
    right,
    bottom,
    left,
    radius,
    paddingTop,
    paddingBottom,
  );
}

/// An inline box's text: its children, with the box drawn behind each line
/// fragment of them by [InlineBoxDecorations].
class InlineBoxSpan extends WrappingTextSpan {
  /// The inline box [box] around [children].
  const InlineBoxSpan({
    required this.box,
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

  /// A copy with the given fields replaced (see `copyTextSpan`).
  InlineBoxSpan copy({
    String? text,
    List<InlineSpan>? children,
    GestureRecognizer? recognizer,
    MouseCursor? cursor,
    String? semanticsLabel,
  }) => InlineBoxSpan(
    box: box,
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
      super == other && other is InlineBoxSpan && other.box == box;

  @override
  int get hashCode => Object.hash(super.hashCode, box);
}

/// [span] with every colour of its text and inline boxes multiplied by
/// [opacity]: the `opacity` of an inline box drawn as text.
InlineSpan fadedSpan(InlineSpan span, double opacity) {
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
      box: InlineBoxStyle(
        color: fade(box.color),
        top: box.top.copyWith(color: fade(box.top.color)),
        right: box.right.copyWith(color: fade(box.right.color)),
        bottom: box.bottom.copyWith(color: fade(box.bottom.color)),
        left: box.left.copyWith(color: fade(box.left.color)),
        radius: box.radius,
        paddingTop: box.paddingTop,
        paddingBottom: box.paddingBottom,
      ),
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

/// [span] with the spaces of its text as no-break spaces, so the line
/// cannot break inside it (`white-space:nowrap` on an inline element whose
/// text wraps around it). A selection copies the spaces.
InlineSpan withoutLineBreaks(InlineSpan span) {
  if (span is! TextSpan || preservesWhitespace(span)) return span;
  if (span is HtmlLinkGroupSpan) {
    final children = span.children
        ?.map(withoutLineBreaks)
        .toList(growable: false);
    return children == null ? span : copyTextSpan(span, children: children);
  }
  final text = span.text;
  final children = span.children
      ?.map(withoutLineBreaks)
      .toList(growable: false);
  if (text == null || !text.contains(' ') || span is! WrappingTextSpan) {
    if (text != null && text.contains(' ') && span.runtimeType == TextSpan) {
      return CopyAsTextSpan(
        copyText: text,
        text: text.replaceAll(' ', '\u00a0'),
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
    return children == null ? span : copyTextSpan(span, children: children);
  }
  return CopyAsTextSpan(
    copyText: span is CopyAsTextSpan ? span.copyText : text,
    text: text.replaceAll(' ', '\u00a0'),
    wrapping: span.wrapping,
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
class RenderInlineBoxDecorations extends RenderProxyBox {
  RenderParagraph? _paragraph() {
    RenderObject? node = child;
    for (var depth = 0; node != null && depth < 8; depth++) {
      if (node is RenderParagraph) return node;
      if (node is! RenderObjectWithChildMixin) return null;
      node = node.child;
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
  ) {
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
    return [
      for (final line in lines)
        Rect.fromLTRB(
          line.left,
          line.top - box.paddingTop - box.top.width,
          line.right,
          line.bottom + box.paddingBottom + box.bottom.width,
        ),
    ];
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
      for (final (box, start, end) in _boxes(paragraph.text)) {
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
      }
    }
    super.paint(context, offset);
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
    if (box.color case final color? when color.a > 0) {
      canvas.drawRRect(rrect, Paint()..color = color);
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
