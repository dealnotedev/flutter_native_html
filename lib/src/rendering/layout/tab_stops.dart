import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../../css/html_style.dart';

/// A preserved tab character (`white-space: pre`, `pre-wrap`) in a
/// paragraph laid out by [TabStops], which widens it to the next tab stop.
///
/// It is an inline box of the paragraph that [TabStops] sizes during
/// layout; the paragraph's plain text still has a `\t` in its place, so a
/// selection of the paragraph copies the tab.
class TabStopSpan extends WidgetSpan {
  /// A tab of the paragraph's text.
  const TabStopSpan()
    : super(
        child: const _TabStopBox(),
        alignment: PlaceholderAlignment.baseline,
        baseline: TextBaseline.alphabetic,
      );

  @override
  void computeToPlainText(
    StringBuffer buffer, {
    bool includeSemanticsLabels = true,
    bool includePlaceholders = true,
  }) {
    if (includePlaceholders) buffer.writeCharCode(0x09);
  }
}

/// The box of a [TabStopSpan]: as wide as [TabStops] makes it, without
/// height.
class _TabStopBox extends LeafRenderObjectWidget {
  const _TabStopBox();

  @override
  _RenderTabStopBox createRenderObject(BuildContext context) =>
      _RenderTabStopBox();
}

/// A zero-height box as wide as [RenderTabStops] makes it, whose baseline
/// is its top.
class _RenderTabStopBox extends RenderBox {
  double? _width;

  /// Sets the width during [RenderTabStops]' layout.
  void setWidth(double value) {
    if (value == _width) return;
    _width = value;
    markNeedsLayout();
  }

  /// The width; before [RenderTabStops] has measured the line, one tab
  /// interval (the most a tab takes).
  double get _extent {
    if (_width case final width?) return width;
    RenderObject? node = parent;
    for (var depth = 0; node != null && depth < 32; depth++) {
      if (node is RenderTabStops) return node._interval;
      node = node.parent;
    }
    return 0;
  }

  @override
  void performLayout() {
    size = constraints.constrain(Size(_extent, 0));
  }

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) =>
      constraints.constrain(Size(_extent, 0));

  @override
  double? computeDryBaseline(
    covariant BoxConstraints constraints,
    TextBaseline baseline,
  ) => 0;

  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) => 0;

  @override
  double computeMinIntrinsicWidth(double height) => _extent;

  @override
  double computeMaxIntrinsicWidth(double height) => _extent;

  @override
  double computeMinIntrinsicHeight(double width) => 0;

  @override
  double computeMaxIntrinsicHeight(double width) => 0;

  @override
  bool hitTestSelf(Offset position) => false;
}

/// Lays out the tabs ([TabStopSpan]) of the paragraph below it at CSS tab
/// stops: each tab advances to the next multiple of [tabSize] (spaces of
/// [style]'s font, or a length) from the start of its line, measured after
/// everything before it on the line, inline boxes and images included
/// (CSS Text 3 §4.2). A stop closer than half a space is skipped.
///
/// It lays the paragraph out once with narrow tabs, measures where each tab
/// starts, and lays it out again with each tab as wide as it must be.
class TabStops extends SingleChildRenderObjectWidget {
  /// Creates the tab stops of the paragraph in [child].
  const TabStops({
    super.key,
    required this.tabSize,
    required this.style,
    required super.child,
  });

  /// The distance between tab stops; null for 8 spaces.
  final CssTabSize? tabSize;

  /// The block's text style: its space sets the tab stops.
  final TextStyle style;

  @override
  RenderTabStops createRenderObject(BuildContext context) => RenderTabStops(
    tabSize: tabSize,
    style: style,
    textScaler: MediaQuery.maybeTextScalerOf(context) ?? TextScaler.noScaling,
  );

  @override
  void updateRenderObject(BuildContext context, RenderTabStops renderObject) {
    renderObject
      ..tabSize = tabSize
      ..style = style
      ..textScaler =
          MediaQuery.maybeTextScalerOf(context) ?? TextScaler.noScaling;
  }
}

/// The render object of [TabStops].
class RenderTabStops extends RenderProxyBox {
  /// Creates the tab stops.
  RenderTabStops({
    required this._tabSize,
    required this._style,
    required this._textScaler,
  });

  CssTabSize? _tabSize;
  set tabSize(CssTabSize? value) {
    if (value == _tabSize) return;
    _tabSize = value;
    markNeedsLayout();
  }

  TextStyle _style;
  set style(TextStyle value) {
    if (value == _style) return;
    _style = value;
    _space = null;
    markNeedsLayout();
  }

  TextScaler _textScaler;
  set textScaler(TextScaler value) {
    if (value == _textScaler) return;
    _textScaler = value;
    _space = null;
    markNeedsLayout();
  }

  double? _space;

  /// The advance of a space in the block's font, letter spacing included.
  double get _spaceAdvance => _space ??= () {
    final painter = TextPainter(
      text: TextSpan(text: ' ', style: _style),
      textDirection: TextDirection.ltr,
      textScaler: _textScaler,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }();

  /// The distance between two tab stops.
  double get _interval {
    final length = _tabSize?.length;
    if (length != null) {
      final fontSize = _textScaler.scale(_style.fontSize ?? 14);
      final px = length.resolve(
        fontSize: fontSize,
        rootFontSize: fontSize,
        fallback: 0,
      );
      return px != null && px.isFinite ? math.max(0, px) : 0;
    }
    return (_tabSize?.spaces ?? 8) * _spaceAdvance;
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

  /// The tab boxes among [paragraph]'s inline children, in text order.
  static List<_RenderTabStopBox> _tabs(RenderParagraph paragraph) {
    final tabs = <_RenderTabStopBox>[];
    paragraph.visitChildren((child) {
      final box = _tabBoxOf(child);
      if (box != null) tabs.add(box);
    });
    return tabs;
  }

  /// The width each tab of a paragraph takes, from [boxOf] (the box of the
  /// tab at a text offset, laid out one unit wide before scaling) and the
  /// paragraph's plain [text]. Widths are in the tab boxes' own units.
  List<double> _widths(String text, TextBox? Function(int offset) boxOf) {
    final interval = _interval;
    final space = _spaceAdvance;
    final widths = <double>[];
    TextBox? previous;
    var shift = 0.0;
    for (var i = text.indexOf('\t'); i >= 0; i = text.indexOf('\t', i + 1)) {
      final box = boxOf(i);
      if (box == null || interval <= 0) {
        widths.add(0);
        continue;
      }
      final scale = box.right - box.left;
      final sameLine =
          previous != null &&
          (box.top - previous.top).abs() < 0.5 &&
          box.left >= previous.left;
      if (!sameLine) shift = 0;
      previous = box;
      final x = box.left + shift;
      var stop = ((x + 1e-6) / interval).floor() * interval + interval;
      if (stop - x < space / 2) stop += interval;
      final width = stop - x;
      widths.add(scale > 0 ? width / scale : width);
      shift += width - scale;
    }
    return widths;
  }

  @override
  void performLayout() {
    final paragraph = _paragraph();
    final child = this.child;
    final tabs = paragraph == null
        ? const <_RenderTabStopBox>[]
        : _tabs(paragraph);
    if (child == null || paragraph == null || tabs.isEmpty) {
      super.performLayout();
      return;
    }
    // The paragraph with tabs one unit wide: where does each tab start, and
    // how much is it scaled?
    invokeLayoutCallback<BoxConstraints>((_) {
      for (final tab in tabs) {
        tab.setWidth(1);
      }
    });
    child.layout(constraints, parentUsesSize: true);
    final widths = _widths(
      paragraph.text.toPlainText(includeSemanticsLabels: false),
      (offset) {
        final boxes = paragraph.getBoxesForSelection(
          TextSelection(baseOffset: offset, extentOffset: offset + 1),
        );
        return boxes.isEmpty ? null : boxes.first;
      },
    );
    invokeLayoutCallback<BoxConstraints>((_) {
      for (var i = 0; i < tabs.length; i++) {
        tabs[i].setWidth(i < widths.length ? widths[i] : 0);
      }
    });
    child.layout(constraints, parentUsesSize: true);
    size = child.size;
  }

  /// The paragraph laid out at [constraints] without changing it: a text
  /// painter with the paragraph's text and settings, its inline boxes at
  /// their dry sizes, and the tabs as [performLayout] sizes them. Null
  /// without tabs.
  TextPainter? _dryPainter(BoxConstraints constraints) {
    final paragraph = _paragraph();
    if (paragraph == null || _tabs(paragraph).isEmpty) return null;
    final childConstraints = BoxConstraints(maxWidth: constraints.maxWidth);
    // Each inline box at its dry size; a tab as [tabWidth] of its units,
    // scaled like the paragraph scales it.
    List<PlaceholderDimensions> dimensions(double Function(int) tabWidth) {
      final result = <PlaceholderDimensions>[];
      var tab = 0;
      paragraph.visitChildren((object) {
        final child = object as RenderBox;
        final span = (child.parentData! as TextParentData).span;
        final box = _tabBoxOf(child);
        if (box != null) {
          final unit = box._extent;
          final scaled = child.getDryLayout(childConstraints).width;
          final scale = unit > 0 ? scaled / unit : 1.0;
          result.add(
            PlaceholderDimensions(
              size: Size(tabWidth(tab++) * scale, 0),
              alignment: PlaceholderAlignment.baseline,
              baseline: TextBaseline.alphabetic,
              baselineOffset: 0,
            ),
          );
          return;
        }
        final size = child.getDryLayout(childConstraints);
        final alignment = span?.alignment ?? PlaceholderAlignment.bottom;
        final baseline = span?.baseline;
        result.add(
          PlaceholderDimensions(
            size: size,
            alignment: alignment,
            baseline: baseline,
            baselineOffset:
                alignment == PlaceholderAlignment.baseline && baseline != null
                ? child.getDryBaseline(childConstraints, baseline)
                : null,
          ),
        );
      });
      return result;
    }

    final painter = TextPainter(
      text: paragraph.text,
      textAlign: paragraph.textAlign,
      textDirection: paragraph.textDirection,
      textScaler: paragraph.textScaler,
      maxLines: paragraph.maxLines,
      ellipsis: paragraph.overflow == TextOverflow.ellipsis ? '\u2026' : null,
      locale: paragraph.locale,
      strutStyle: paragraph.strutStyle,
      textWidthBasis: paragraph.textWidthBasis,
      textHeightBehavior: paragraph.textHeightBehavior,
    );
    final maxWidth =
        paragraph.softWrap || paragraph.overflow == TextOverflow.ellipsis
        ? constraints.maxWidth
        : double.infinity;
    painter
      ..setPlaceholderDimensions(dimensions((_) => 1))
      ..layout(minWidth: constraints.minWidth, maxWidth: maxWidth);
    final widths = _widths(
      paragraph.text.toPlainText(includeSemanticsLabels: false),
      (offset) {
        final boxes = painter.getBoxesForSelection(
          TextSelection(baseOffset: offset, extentOffset: offset + 1),
        );
        return boxes.isEmpty ? null : boxes.first;
      },
    );
    painter
      ..setPlaceholderDimensions(
        dimensions((i) => i < widths.length ? widths[i] : 0),
      )
      ..layout(minWidth: constraints.minWidth, maxWidth: maxWidth);
    return painter;
  }

  static _RenderTabStopBox? _tabBoxOf(RenderObject child) {
    RenderObject? node = child;
    for (var depth = 0; node != null && depth < 6; depth++) {
      if (node is _RenderTabStopBox) return node;
      if (node is! RenderObjectWithChildMixin) return null;
      node = node.child;
    }
    return null;
  }

  /// [measure] of the paragraph laid out at [constraints] with its tab
  /// stops, or null without tabs.
  double? _measure(
    BoxConstraints constraints,
    double Function(TextPainter painter) measure,
  ) {
    final painter = _dryPainter(constraints);
    if (painter == null) return null;
    final result = measure(painter);
    painter.dispose();
    return result;
  }

  @override
  double computeMinIntrinsicWidth(double height) =>
      _measure(const BoxConstraints(), (p) => p.minIntrinsicWidth) ??
      super.computeMinIntrinsicWidth(height);

  @override
  double computeMaxIntrinsicWidth(double height) =>
      _measure(const BoxConstraints(), (p) => p.maxIntrinsicWidth) ??
      super.computeMaxIntrinsicWidth(height);

  @override
  double computeMinIntrinsicHeight(double width) =>
      _measure(BoxConstraints(maxWidth: width), (p) => p.height) ??
      super.computeMinIntrinsicHeight(width);

  @override
  double computeMaxIntrinsicHeight(double width) =>
      _measure(BoxConstraints(maxWidth: width), (p) => p.height) ??
      super.computeMaxIntrinsicHeight(width);

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) {
    final painter = _dryPainter(constraints);
    if (painter == null) return super.computeDryLayout(constraints);
    final size = constraints.constrain(painter.size);
    painter.dispose();
    return size;
  }

  @override
  double? computeDryBaseline(
    covariant BoxConstraints constraints,
    TextBaseline baseline,
  ) {
    final painter = _dryPainter(constraints);
    if (painter == null) {
      return super.computeDryBaseline(constraints, baseline);
    }
    // Like RenderParagraph: every baseline is the alphabetic one.
    final result = painter.computeDistanceToActualBaseline(
      TextBaseline.alphabetic,
    );
    painter.dispose();
    return result;
  }
}
