// Named parameters cannot initialize the private fields of the render object.
// ignore_for_file: prefer_initializing_formals

import 'dart:math' as math;

import 'package:flutter/rendering.dart';

import '../accessibility/aria.dart';
import '../config/html_email_localizations.dart';
import 'package:flutter/widgets.dart';

/// The glyph an [HtmlImagePlaceholder] draws.
enum HtmlImagePlaceholderGlyph {
  /// A picture crossed out: a remote image the policy did not load.
  blocked,

  /// A torn picture: an image that failed to load or decode.
  broken,
}

/// The default stand-in for a blocked remote image: a muted tile with a vector
/// image icon and the alt text.
///
/// Its colours derive from [foreground] (the text colour at the image), so the
/// tile follows the light or dark scheme and local backdrops. It never forces
/// a minimum size: its min-intrinsic width is 0, a tight (declared) box is
/// honoured exactly, and the alt text wraps and ellipsizes inside it. Without
/// a tight box it sizes to its content (icon plus up to [maxAltLines] lines of
/// alt text, at most [maxContentWidth] wide), optionally with a
/// [fixedHeight].
class HtmlImagePlaceholder extends LeafRenderObjectWidget {
  /// Creates a placeholder.
  const HtmlImagePlaceholder({
    super.key,
    this.alt,
    this.imageSemantics,
    required this.foreground,
    this.fixedHeight,
    this.maxAltLines = 3,
    this.maxContentWidth = 240,
    this.textStyle = const TextStyle(),
    this.glyph = HtmlImagePlaceholderGlyph.blocked,
  }) : assert(maxAltLines > 0),
       assert(maxContentWidth > 0);

  /// The alt text shown next to the icon, if any.
  final String? alt;

  /// Accessible name and tooltip while the image is absent.
  final HtmlImageSemantics? imageSemantics;

  String? get _semanticName =>
      imageSemantics == null ? alt : imageSemantics!.name;

  String _hint(BuildContext context) {
    final strings = HtmlEmailLocalizations.of(context);
    return glyph == HtmlImagePlaceholderGlyph.blocked
        ? strings.imageBlocked
        : strings.imageNotLoaded;
  }

  /// The base colour every placeholder colour is derived from.
  final Color foreground;

  /// A declared height used when the parent does not fix the height.
  final double? fixedHeight;

  /// The alt text line limit when the height is not fixed.
  final int maxAltLines;

  /// The widest the placeholder grows to fit its alt text when the parent
  /// does not fix its width. Longer alt text wraps and is ellipsized.
  final double maxContentWidth;

  /// Font family and fallback for the alt text (size and colour are set by
  /// the placeholder).
  final TextStyle textStyle;

  /// The glyph drawn next to the alt text.
  final HtmlImagePlaceholderGlyph glyph;

  @override
  RenderHtmlImagePlaceholder createRenderObject(BuildContext context) =>
      RenderHtmlImagePlaceholder(
        alt: alt,
        semanticName: _semanticName,
        tooltip: imageSemantics?.tooltip,
        hint: _hint(context),
        foreground: foreground,
        fixedHeight: fixedHeight,
        maxAltLines: maxAltLines,
        maxContentWidth: maxContentWidth,
        textStyle: textStyle,
        glyph: glyph,
        textScaler:
            MediaQuery.maybeTextScalerOf(context) ?? TextScaler.noScaling,
        textDirection: Directionality.maybeOf(context) ?? TextDirection.ltr,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    RenderHtmlImagePlaceholder renderObject,
  ) {
    renderObject
      ..alt = alt
      ..setSemantics(_semanticName, imageSemantics?.tooltip, _hint(context))
      ..foreground = foreground
      ..fixedHeight = fixedHeight
      ..maxAltLines = maxAltLines
      ..maxContentWidth = maxContentWidth
      ..textStyle = textStyle
      ..glyph = glyph
      ..textScaler =
          MediaQuery.maybeTextScalerOf(context) ?? TextScaler.noScaling
      ..textDirection = Directionality.maybeOf(context) ?? TextDirection.ltr;
  }
}

/// Render object of [HtmlImagePlaceholder].
class RenderHtmlImagePlaceholder extends RenderBox {
  /// Creates the render object.
  RenderHtmlImagePlaceholder({
    String? alt,
    String? semanticName,
    String? tooltip,
    String? hint,
    required Color foreground,
    double? fixedHeight,
    int maxAltLines = 3,
    double maxContentWidth = 240,
    TextStyle textStyle = const TextStyle(),
    HtmlImagePlaceholderGlyph glyph = HtmlImagePlaceholderGlyph.blocked,
    TextScaler textScaler = TextScaler.noScaling,
    TextDirection textDirection = TextDirection.ltr,
  }) : _alt = _clean(alt),
       _semanticName = _clean(semanticName),
       _tooltip = tooltip,
       _hint = hint,
       _glyph = glyph,
       _foreground = foreground,
       _fixedHeight = fixedHeight,
       _maxAltLines = maxAltLines,
       _maxContentWidth = maxContentWidth,
       _textStyle = textStyle,
       _textScaler = textScaler,
       _textDirection = textDirection;

  /// Inner padding around the icon and text.
  static const double inset = 3;

  /// The icon's size when the box has room for it.
  static const double iconSize = 16;

  /// Space between the icon and the alt text.
  static const double gap = 4;

  /// Alt text font size.
  static const double fontSize = 12;

  static const double _minTextWidth = 12;

  static String? _clean(String? alt) {
    final text = alt?.replaceAll(RegExp(r'\s+'), ' ').trim();
    return text == null || text.isEmpty ? null : text;
  }

  String? _alt;
  String? _semanticName;
  String? _tooltip;
  String? _hint;

  void setSemantics(String? name, String? tooltip, String hint) {
    name = _clean(name);
    if (name == _semanticName && tooltip == _tooltip && hint == _hint) return;
    _semanticName = name;
    _tooltip = tooltip;
    _hint = hint;
    markNeedsSemanticsUpdate();
  }

  set alt(String? value) {
    final cleaned = _clean(value);
    if (cleaned == _alt) return;
    _alt = cleaned;
    _invalidateText();
  }

  Color _foreground;

  /// The colour the placeholder colours derive from.
  Color get foreground => _foreground;
  set foreground(Color value) {
    if (value == _foreground) return;
    _foreground = value;
    _invalidateText();
  }

  double? _fixedHeight;
  set fixedHeight(double? value) {
    if (value == _fixedHeight) return;
    _fixedHeight = value;
    markNeedsLayout();
  }

  int _maxAltLines;
  set maxAltLines(int value) {
    if (value == _maxAltLines) return;
    _maxAltLines = value;
    markNeedsLayout();
  }

  double _maxContentWidth;
  set maxContentWidth(double value) {
    if (value == _maxContentWidth) return;
    _maxContentWidth = value;
    markNeedsLayout();
  }

  TextStyle _textStyle;
  set textStyle(TextStyle value) {
    if (value == _textStyle) return;
    _textStyle = value;
    _invalidateText();
  }

  HtmlImagePlaceholderGlyph _glyph;

  /// The glyph drawn next to the alt text.
  set glyph(HtmlImagePlaceholderGlyph value) {
    if (value == _glyph) return;
    _glyph = value;
    markNeedsPaint();
  }

  TextScaler _textScaler;
  set textScaler(TextScaler value) {
    if (value == _textScaler) return;
    _textScaler = value;
    _invalidateText();
  }

  TextDirection _textDirection;
  set textDirection(TextDirection value) {
    if (value == _textDirection) return;
    _textDirection = value;
    _invalidateText();
  }

  Color _alpha(double factor) =>
      _foreground.withValues(alpha: _foreground.a * factor);

  /// Tile fill colour.
  Color get fillColor => _alpha(0.07);

  /// Tile outline colour.
  Color get borderColor => _alpha(0.22);

  /// Icon colour.
  Color get iconColor => _alpha(0.6);

  /// Alt text colour.
  Color get textColor => _alpha(0.8);

  // One painter answers intrinsic queries; the other holds the layout that
  // [paint] draws, so a late intrinsic query cannot disturb painting.
  TextPainter? _measure;
  TextPainter? _painter;
  Rect? _iconRect;
  Offset? _textOffset;

  void _invalidateText() {
    _measure?.dispose();
    _measure = null;
    _painter?.dispose();
    _painter = null;
    markNeedsLayout();
    markNeedsSemanticsUpdate();
  }

  TextPainter _newPainter() => TextPainter(
    text: TextSpan(
      text: _alt,
      style: _textStyle.copyWith(
        fontSize: fontSize,
        color: textColor,
        height: 1.25,
        decoration: TextDecoration.none,
      ),
    ),
    textDirection: _textDirection,
    textScaler: _textScaler,
    ellipsis: '…',
  );

  TextPainter _measured(double maxWidth, int maxLines) {
    final painter = _measure ??= _newPainter();
    painter.maxLines = maxLines;
    painter.layout(maxWidth: maxWidth);
    return painter;
  }

  double get _lineHeight => (_measure ??= _newPainter()).preferredLineHeight;

  double _contentWidth() {
    var width = inset * 2 + iconSize;
    if (_alt != null) {
      width += gap + _measured(double.infinity, 1).width;
    }
    return math.min(width, math.max(inset * 2 + iconSize, _maxContentWidth));
  }

  double _contentHeight(double width) {
    final iconOnly = inset * 2 + iconSize;
    if (_alt == null) return iconOnly;
    final textWidth = width - inset * 2 - iconSize - gap;
    if (!textWidth.isFinite || textWidth < _minTextWidth) {
      return math.max(iconOnly, inset * 2 + _lineHeight);
    }
    final text = _measured(textWidth, _maxAltLines).height;
    return inset * 2 + math.max(iconSize, text);
  }

  @override
  double computeMinIntrinsicWidth(double height) => 0;

  @override
  double computeMaxIntrinsicWidth(double height) => _contentWidth();

  @override
  double computeMinIntrinsicHeight(double width) =>
      _fixedHeight ?? _contentHeight(math.min(width, _contentWidth()));

  @override
  double computeMaxIntrinsicHeight(double width) =>
      computeMinIntrinsicHeight(width);

  Size _sizeFor(BoxConstraints constraints) {
    final width = constraints.constrainWidth(_contentWidth());
    final height = constraints.constrainHeight(
      _fixedHeight ?? _contentHeight(width),
    );
    return Size(width, height);
  }

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) =>
      _sizeFor(constraints);

  // Like an image, the placeholder has no text baseline.
  @override
  double? computeDryBaseline(
    covariant BoxConstraints constraints,
    TextBaseline baseline,
  ) => null;

  @override
  void performLayout() {
    size = _sizeFor(constraints);
    _iconRect = null;
    _textOffset = null;
    if (size.isEmpty) return;
    final area = size.width >= inset * 2 + 8 && size.height >= inset * 2 + 8
        ? (Offset.zero & size).deflate(inset)
        : Offset.zero & size;
    final icon = math.min(iconSize, math.min(area.width, area.height));
    var textLeft = area.left;
    if (icon >= 8) {
      final iconRect = Rect.fromLTWH(area.left, area.top, icon, icon);
      _iconRect = _textDirection == TextDirection.rtl
          ? iconRect.translate(area.right - iconRect.right, 0)
          : iconRect;
      textLeft += icon + gap;
    }
    if (_alt == null) return;
    final textWidth = area.right - textLeft;
    if (textWidth < _minTextWidth) return;
    final lineHeight = _lineHeight;
    final lines = _fixedHeight == null && !constraints.hasTightHeight
        ? _maxAltLines
        : math.max(1, (area.height / lineHeight).floor());
    final text = (_painter ??= _newPainter())
      ..maxLines = lines
      ..layout(maxWidth: textWidth);
    final top = area.top + math.max(0.0, (icon - lineHeight) / 2);
    _textOffset = Offset(
      _textDirection == TextDirection.rtl
          ? area.right - (textLeft - area.left) - text.width
          : textLeft,
      math.min(top, math.max(area.top, area.bottom - text.height)),
    );
  }

  @override
  bool hitTestSelf(Offset position) => true;

  @override
  void paint(PaintingContext context, Offset offset) {
    if (size.isEmpty) return;
    final canvas = context.canvas;
    final bounds = offset & size;
    canvas.save();
    canvas.clipRect(bounds);
    final radius = math.min(4.0, size.shortestSide / 4);
    final tile = RRect.fromRectAndRadius(bounds, Radius.circular(radius));
    canvas.drawRRect(tile, Paint()..color = fillColor);
    if (size.shortestSide >= 4) {
      canvas.drawRRect(
        tile.deflate(0.5),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = borderColor,
      );
    }
    final iconRect = _iconRect;
    if (iconRect != null) _paintIcon(canvas, iconRect.shift(offset));
    final textOffset = _textOffset;
    final painter = _painter;
    if (textOffset != null && painter != null) {
      painter.paint(canvas, offset + textOffset);
    }
    canvas.restore();
  }

  /// A framed picture (a mountain and a sun) crossed by a slash (blocked) or
  /// torn in two (broken), drawn as vector paths so no icon font is needed.
  void _paintIcon(Canvas canvas, Rect rect) {
    final s = rect.width;
    Offset p(double x, double y) => rect.topLeft + Offset(x * s, y * s);
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1, s * 0.08)
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round
      ..color = iconColor;
    if (_glyph == HtmlImagePlaceholderGlyph.broken) {
      // Two halves of a framed picture, split by a zigzag tear.
      final tear = [
        p(0.58, 0.16),
        p(0.48, 0.34),
        p(0.6, 0.5),
        p(0.46, 0.68),
        p(0.56, 0.84),
      ];
      final left = Path()..moveTo(tear.first.dx - s * 0.04, tear.first.dy);
      left
        ..lineTo(p(0.1, 0.16).dx, p(0.1, 0.16).dy)
        ..lineTo(p(0.1, 0.84).dx, p(0.1, 0.84).dy)
        ..lineTo(tear.last.dx - s * 0.04, tear.last.dy);
      for (final point in tear.reversed.skip(1)) {
        left.lineTo(point.dx - s * 0.04, point.dy);
      }
      final right = Path()..moveTo(tear.first.dx + s * 0.04, tear.first.dy);
      right
        ..lineTo(p(0.9, 0.16).dx, p(0.9, 0.16).dy)
        ..lineTo(p(0.9, 0.84).dx, p(0.9, 0.84).dy)
        ..lineTo(tear.last.dx + s * 0.04, tear.last.dy);
      for (final point in tear.reversed.skip(1)) {
        right.lineTo(point.dx + s * 0.04, point.dy);
      }
      canvas
        ..drawPath(left, stroke)
        ..drawPath(right, stroke)
        ..drawCircle(p(0.27, 0.36), s * 0.07, Paint()..color = iconColor);
      return;
    }

    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromPoints(p(0.1, 0.16), p(0.9, 0.84)),
        Radius.circular(s * 0.1),
      ),
      stroke,
    );
    canvas.drawPath(
      Path()
        ..moveTo(p(0.2, 0.72).dx, p(0.2, 0.72).dy)
        ..lineTo(p(0.4, 0.5).dx, p(0.4, 0.5).dy)
        ..lineTo(p(0.56, 0.64).dx, p(0.56, 0.64).dy)
        ..lineTo(p(0.66, 0.56).dx, p(0.66, 0.56).dy)
        ..lineTo(p(0.8, 0.72).dx, p(0.8, 0.72).dy),
      stroke,
    );
    canvas.drawCircle(p(0.66, 0.36), s * 0.07, Paint()..color = iconColor);
    canvas.drawLine(p(0.06, 0.94), p(0.94, 0.06), stroke);
  }

  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    final name = _semanticName;
    if (name == null) return;
    config
      ..isSemanticBoundary = true
      ..isImage = true
      ..label = name
      ..tooltip = _tooltip ?? ''
      ..hint = _hint ?? ''
      ..textDirection = _textDirection;
  }

  @override
  void dispose() {
    _measure?.dispose();
    _measure = null;
    _painter?.dispose();
    _painter = null;
    super.dispose();
  }
}
