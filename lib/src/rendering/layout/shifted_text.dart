import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../link_gestures.dart' show HtmlLinkGroupSpan;
import '../text_wrapping.dart' show copyTextSpan;
import 'dry_baseline.dart';
import 'inline_box_fragments.dart' show InlineBoxSpan;

// Text whose baseline `vertical-align: text-top | middle | text-bottom`
// moves stays text of its paragraph: it wraps, breaks, is found, copied,
// read and tapped like the text around it. Flutter's text engine cannot
// shift a run's baseline, so the paragraph lays the text out where it
// would be unshifted and draws it invisibly ([hideShiftedText]), and
// [ShiftedTextOverlay] draws it again, shifted: a second layout of the
// same text, identical line for line, in which only that text is visible.

const Color _transparent = Color(0x00000000);

/// The original paint of a span's style that [hideShiftedText] made
/// invisible, and how far the text is raised. It travels in the style's
/// `shadows` (as a transparent shadow, which draws nothing), so it is kept
/// by any copy of the span or its style.
@immutable
class _ShiftMarker extends Shadow {
  const _ShiftMarker(
    this.translation, {
    required this.textColor,
    required this.foreground,
    required this.backgroundColor,
    required this.background,
    required this.decorationColor,
    required this.shadows,
  }) : super(color: _transparent);

  /// The paint translation in logical pixels.
  final Offset translation;

  final Color? textColor;
  final Paint? foreground;
  final Color? backgroundColor;
  final Paint? background;
  final Color? decorationColor;
  final List<Shadow>? shadows;

  @override
  bool operator ==(Object other) =>
      other is _ShiftMarker &&
      other.translation == translation &&
      other.textColor == textColor &&
      identical(other.foreground, foreground) &&
      other.backgroundColor == backgroundColor &&
      identical(other.background, background) &&
      other.decorationColor == decorationColor &&
      listEquals(other.shadows, shadows);

  @override
  int get hashCode => Object.hash(
    translation,
    textColor,
    foreground,
    backgroundColor,
    background,
    decorationColor,
    shadows == null ? null : Object.hashAll(shadows!),
  );
}

_ShiftMarker? _markerOf(TextStyle? style) {
  final shadows = style?.shadows;
  if (shadows == null || shadows.length != 1) return null;
  final shadow = shadows.single;
  return shadow is _ShiftMarker ? shadow : null;
}

/// [style] drawing nothing: its text, background, decoration and shadows
/// transparent, its layout unchanged.
TextStyle _invisible(TextStyle style, {List<Shadow> shadows = const []}) {
  var hidden = style.foreground != null
      ? style.copyWith(foreground: Paint()..color = _transparent)
      : style.copyWith(color: _transparent);
  if (style.background != null) {
    hidden = hidden.copyWith(background: Paint()..color = _transparent);
  } else {
    hidden = hidden.copyWith(backgroundColor: _transparent);
  }
  return hidden.copyWith(decorationColor: _transparent, shadows: shadows);
}

/// [span], the text of an element whose baseline is raised by [shift] px,
/// drawn invisibly (laid out, tapped, selected and read as before): the
/// paragraph holding it needs a [ShiftedTextOverlay], which draws it
/// shifted. Null when [span] holds an inline box (an image, a padded or
/// bordered span), which stays where the paragraph puts it.
///
/// [height] (a line height multiple with even leading) replaces the line
/// height of the text, so that its lines grow as the shifted text makes
/// Chrome's grow, and no more.
InlineSpan? hideShiftedText(InlineSpan span, double shift, {double? height}) =>
    hideOffsetText(span, Offset(0, -shift), height: height);

/// Leaves the text in the paragraph and translates its paint by [offset].
InlineSpan? hideOffsetText(InlineSpan span, Offset offset, {double? height}) {
  TextStyle hide(TextStyle style) {
    final original = _markerOf(style);
    return _invisible(
      height == null
          ? style
          : style.copyWith(
              height: height,
              leadingDistribution: TextLeadingDistribution.even,
            ),
      shadows: [
        _ShiftMarker(
          offset + (original?.translation ?? Offset.zero),
          textColor: original == null ? style.color : original.textColor,
          foreground: original == null ? style.foreground : original.foreground,
          backgroundColor: original == null
              ? style.backgroundColor
              : original.backgroundColor,
          background: original == null ? style.background : original.background,
          decorationColor: original == null
              ? style.decorationColor
              : original.decorationColor,
          shadows: original == null ? style.shadows : original.shadows,
        ),
      ],
    );
  }

  var supported = true;
  InlineSpan visit(InlineSpan node) {
    if (node is! TextSpan || node is InlineBoxSpan) {
      supported = false;
      return node;
    }
    final style = node.style;
    if (style != null && node is HtmlLinkGroupSpan) {
      // Its copy keeps its own style.
      supported = false;
      return node;
    }
    final children = node.children;
    return copyTextSpan(
      node,
      style: style == null ? null : hide(style),
      children: children == null ? null : [for (final c in children) visit(c)],
    );
  }

  final hidden = visit(span);
  if (!supported) return null;
  // The paint the span inherits is hidden at its root.
  return TextSpan(style: hide(const TextStyle()), children: [hidden]);
}

/// Whether [span] holds text that [hideShiftedText] made invisible.
bool hasShiftedText(InlineSpan span) {
  var found = false;
  span.visitChildren((child) {
    if (child is TextSpan && _markerOf(child.style) != null) found = true;
    return !found;
  });
  return found;
}

/// The colour [style] gives its text as the paragraph would draw it
/// without [hideShiftedText]: for text it made invisible, the original
/// colour, not the transparent one it lays out with. Null when [style]
/// sets none, so the text inherits its parent's.
Color? originalTextColorOf(TextStyle? style) {
  if (style == null) return null;
  if (_markerOf(style) case final marker?) {
    return marker.textColor ?? marker.foreground?.color;
  }
  return style.color ?? style.foreground?.color;
}

/// The original paint values a span inherits, as the paragraph would draw
/// them without [hideShiftedText].
@immutable
class _Paint {
  const _Paint({
    this.color,
    this.foreground,
    this.backgroundColor,
    this.background,
    this.decorationColor,
    this.shadows,
  });

  final Color? color;
  final Paint? foreground;
  final Color? backgroundColor;
  final Paint? background;
  final Color? decorationColor;
  final List<Shadow>? shadows;

  _Paint withValues({
    required Color? color,
    required Paint? foreground,
    required Color? backgroundColor,
    required Paint? background,
    required Color? decorationColor,
    required List<Shadow>? shadows,
  }) {
    final paints = color != null || foreground != null;
    final backs = backgroundColor != null || background != null;
    return _Paint(
      color: paints ? color : this.color,
      foreground: paints ? foreground : this.foreground,
      backgroundColor: backs ? backgroundColor : this.backgroundColor,
      background: backs ? background : this.background,
      decorationColor: decorationColor ?? this.decorationColor,
      shadows: shadows ?? this.shadows,
    );
  }

  /// [style] drawing with these values.
  TextStyle apply(TextStyle style) {
    var shown = foreground != null
        ? style.copyWith(foreground: foreground)
        : style.copyWith(color: color ?? const Color(0xff000000));
    if (background != null) {
      shown = shown.copyWith(background: background);
    } else {
      shown = shown.copyWith(backgroundColor: backgroundColor ?? _transparent);
    }
    return shown.copyWith(
      decorationColor: decorationColor ?? color ?? foreground?.color,
      shadows: shadows ?? const [],
    );
  }
}

/// The text of a paragraph [root] in which only the text [hideShiftedText]
/// raised by [shift] is drawn, with its original paint: plain spans of the
/// same text and layout.
InlineSpan _overlayText(InlineSpan root, Offset offset) {
  InlineSpan visit(InlineSpan node, _Paint paint, bool shown) {
    if (node is! TextSpan) return node;
    final style = node.style;
    var inherited = paint;
    var visible = shown;
    TextStyle? drawn;
    if (style != null) {
      final marker = _markerOf(style);
      if (marker != null) {
        inherited = paint.withValues(
          color: marker.textColor,
          foreground: marker.foreground,
          backgroundColor: marker.backgroundColor,
          background: marker.background,
          decorationColor: marker.decorationColor,
          shadows: marker.shadows,
        );
        visible = marker.translation == offset;
      } else {
        inherited = paint.withValues(
          color: style.color,
          foreground: style.foreground,
          backgroundColor: style.backgroundColor,
          background: style.background,
          decorationColor: style.decorationColor,
          shadows: style.shadows,
        );
      }
      drawn = visible ? inherited.apply(style) : _invisible(style);
    } else if (visible != shown) {
      drawn = visible
          ? inherited.apply(const TextStyle())
          : _invisible(const TextStyle());
    }
    final children = node.children;
    return TextSpan(
      text: node.text,
      style: drawn,
      locale: node.locale,
      children: children == null
          ? null
          : [for (final child in children) visit(child, inherited, visible)],
    );
  }

  final style = root is TextSpan ? root.style : null;
  return TextSpan(
    style: _invisible(style ?? const TextStyle()),
    children: [visit(root, const _Paint(), false)],
  );
}

/// Draws the text of the paragraph below it that [hideShiftedText] made
/// invisible, shifted by its `vertical-align`: the paragraph's text laid
/// out once more with the same settings, width and inline boxes, in which
/// only that text is visible, painted over the paragraph moved by the
/// shift. Lines, breaks and offsets are the paragraph's own; only the
/// glyphs, their background and their decoration move.
class ShiftedTextOverlay extends SingleChildRenderObjectWidget {
  /// Draws the shifted text of the paragraph [child].
  const ShiftedTextOverlay({super.key, required super.child});

  @override
  RenderShiftedTextOverlay createRenderObject(BuildContext context) =>
      RenderShiftedTextOverlay();
}

/// The render object of [ShiftedTextOverlay].
class RenderShiftedTextOverlay extends RenderProxyBox {
  /// Creates the overlay.
  RenderShiftedTextOverlay();

  final List<(Offset, TextPainter)> _painters = [];
  Offset _paragraphOffset = Offset.zero;

  /// The shifts of the text drawn, one per overlay layout; for tests.
  @visibleForTesting
  List<double> get debugShifts => [
    for (final (offset, _) in _painters) -offset.dy,
  ];

  /// The translations of the layers that paint relative or shifted runs.
  @visibleForTesting
  List<Offset> get debugOffsets => [
    for (final (offset, _) in _painters) offset,
  ];

  /// How many overlays were laid out (one per shift and layout); for tests.
  @visibleForTesting
  static int debugLayoutCount = 0;

  RenderParagraph? _paragraph() {
    RenderObject? node = child;
    var offset = Offset.zero;
    for (var depth = 0; node != null && depth < 8; depth++) {
      if (node is RenderParagraph) {
        _paragraphOffset = offset;
        return node;
      }
      if (node is! RenderObjectWithChildMixin<RenderBox>) return null;
      final next = node.child;
      if (next == null) return null;
      final data = next.parentData;
      if (data is BoxParentData) offset += data.offset;
      node = next;
    }
    return null;
  }

  void _clear() {
    for (final (_, painter) in _painters) {
      painter.dispose();
    }
    _painters.clear();
  }

  @override
  void performLayout() {
    super.performLayout();
    _clear();
    final paragraph = _paragraph();
    if (paragraph == null || !paragraph.hasSize) return;
    final text = paragraph.text;
    final shifts = <Offset>{};
    text.visitChildren((span) {
      if (span is TextSpan) {
        if (_markerOf(span.style) case final marker?) {
          shifts.add(marker.translation);
        }
      }
      return true;
    });
    if (shifts.isEmpty) return;
    final dimensions = _placeholders(paragraph);
    final constraints = paragraph.constraints;
    final widthMatters =
        paragraph.softWrap || paragraph.overflow == TextOverflow.ellipsis;
    for (final shift in shifts) {
      debugLayoutCount++;
      final painter = TextPainter(
        text: _overlayText(text, shift),
        textAlign: paragraph.textAlign,
        textDirection: paragraph.textDirection,
        textScaler: paragraph.textScaler,
        maxLines: paragraph.maxLines,
        ellipsis: paragraph.overflow == TextOverflow.ellipsis ? '…' : null,
        locale: paragraph.locale,
        strutStyle: paragraph.strutStyle,
        textWidthBasis: paragraph.textWidthBasis,
        textHeightBehavior: paragraph.textHeightBehavior,
      );
      if (dimensions.isNotEmpty) painter.setPlaceholderDimensions(dimensions);
      painter.layout(
        minWidth: constraints.minWidth,
        maxWidth: widthMatters ? constraints.maxWidth : double.infinity,
      );
      _painters.add((shift, painter));
    }
  }

  /// The dimensions of [paragraph]'s inline boxes, from their dry layout
  /// under the constraints the paragraph gave them.
  static List<PlaceholderDimensions> _placeholders(RenderParagraph paragraph) {
    final dimensions = <PlaceholderDimensions>[];
    var outermost = false;
    assert(() {
      if (!RenderObject.debugCheckingIntrinsics) {
        RenderObject.debugCheckingIntrinsics = true;
        outermost = true;
      }
      return true;
    }());
    try {
      for (
        var box = paragraph.firstChild;
        box != null;
        box = paragraph.childAfter(box)
      ) {
        final span = (box.parentData! as TextParentData).span;
        if (span == null || !box.hasSize) {
          dimensions.add(PlaceholderDimensions.empty);
          continue;
        }
        final constraints = box.constraints;
        final size = box.getDryLayout(constraints);
        dimensions.add(
          PlaceholderDimensions(
            size: size,
            alignment: span.alignment,
            baseline: span.baseline,
            baselineOffset: span.alignment == PlaceholderAlignment.baseline
                ? cssDryBaselineOf(box, constraints, span.baseline!) ??
                      size.height
                : null,
          ),
        );
      }
    } finally {
      assert(() {
        if (outermost) RenderObject.debugCheckingIntrinsics = false;
        return true;
      }());
    }
    return dimensions;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    super.paint(context, offset);
    if (_painters.isEmpty) return;
    final canvas = context.canvas;
    for (final (shift, painter) in _painters) {
      painter.paint(canvas, offset + _paragraphOffset + shift);
    }
  }

  @override
  void dispose() {
    _clear();
    super.dispose();
  }
}
