import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../../css/css_flex_values.dart';
import '../../css/css_length.dart';
import '../../css/css_values.dart' show CssSizingKeyword;
import '../../css/html_style.dart';
import 'dry_baseline.dart';
import 'inline_vertical_align.dart' show cssLastLineBaseline;
import 'intrinsic_sizing.dart' show CssIntrinsicSizes;
import 'vertical_align_box.dart';

/// The container properties of a [CssFlexBox]: its axis, wrapping,
/// alignment and gaps.
@immutable
class CssFlexSpec {
  /// Creates the properties of a flex container.
  const CssFlexSpec({
    this.direction = CssFlexDirection.row,
    this.wrap = CssFlexWrap.nowrap,
    this.justifyContent = CssBoxAlign.normal,
    this.alignItems = CssBoxAlign.normal,
    this.alignContent = CssBoxAlign.normal,
    this.rowGap,
    this.columnGap,
    this.fontSize = 16,
    this.rootFontSize = 16,
    this.textDirection,
    this.shrinkWrap = false,
    this.lineClamp,
  });

  /// `flex-direction`.
  final CssFlexDirection direction;

  /// `flex-wrap`.
  final CssFlexWrap wrap;

  /// `justify-content`.
  final CssBoxAlign justifyContent;

  /// `align-items`: the alignment of items whose `align-self` is `auto`.
  final CssBoxAlign alignItems;

  /// `align-content`: how the lines of a multi-line container share its
  /// cross size.
  final CssBoxAlign alignContent;

  /// `row-gap` and `column-gap`; null for none.
  final CssLength? rowGap, columnGap;

  /// The container's font size and the root font size, for `em`/`rem`
  /// gaps.
  final double fontSize, rootFontSize;

  /// The container's `direction`; the ambient one when null.
  final TextDirection? textDirection;

  /// Whether the container sizes itself to its content within the offered
  /// width (an `inline-flex` box) instead of filling it.
  final bool shrinkWrap;

  /// `-webkit-line-clamp` of a vertical legacy box: the container ends
  /// below its first [lineClamp] lines of text. Null for no clamp.
  final int? lineClamp;

  @override
  bool operator ==(Object other) =>
      other is CssFlexSpec &&
      other.direction == direction &&
      other.wrap == wrap &&
      other.justifyContent == justifyContent &&
      other.alignItems == alignItems &&
      other.alignContent == alignContent &&
      other.rowGap == rowGap &&
      other.columnGap == columnGap &&
      other.fontSize == fontSize &&
      other.rootFontSize == rootFontSize &&
      other.textDirection == textDirection &&
      other.shrinkWrap == shrinkWrap &&
      other.lineClamp == lineClamp;

  @override
  int get hashCode => Object.hash(
    direction,
    wrap,
    justifyContent,
    alignItems,
    alignContent,
    rowGap,
    columnGap,
    fontSize,
    rootFontSize,
    textDirection,
    shrinkWrap,
    lineClamp,
  );
}

/// One item of a [CssFlexBox]: the item's computed [style] (its sizes,
/// margins, padding, borders and `box-sizing`) and its flex properties.
///
/// The item's widget draws its padding, border and background but not its
/// margins or sizes: the flex box resolves those, its margins'
/// percentages against the container's width in both axes.
@immutable
class CssFlexItemSpec {
  /// Describes one flex item.
  const CssFlexItemSpec({
    this.style = HtmlStyle.empty,
    this.grow = 0,
    this.shrink = 1,
    this.basis,
    this.alignSelf = CssBoxAlign.auto,
    this.sizes,
  });

  /// The item's computed style.
  final HtmlStyle style;

  /// The intrinsic sizing keywords of the item's `width`, `min-width` and
  /// `max-width` (which [style] holds as `auto`), resolved from the item's
  /// content: a `max-content` width is its flex basis in a row (it may
  /// still shrink) and its definite width in a column (it does not
  /// stretch); a `min-width: max-content` keeps it from shrinking.
  final CssIntrinsicSizes? sizes;

  /// `flex-grow` and `flex-shrink`.
  final double grow, shrink;

  /// `flex-basis`; null (or `auto`) for the item's main size property.
  final CssLength? basis;

  /// `align-self`; `auto` takes the container's `align-items`.
  final CssBoxAlign alignSelf;

  @override
  bool operator ==(Object other) =>
      other is CssFlexItemSpec &&
      identical(other.style, style) &&
      other.grow == grow &&
      other.shrink == shrink &&
      other.basis == basis &&
      other.alignSelf == alignSelf &&
      other.sizes == sizes;

  @override
  int get hashCode => Object.hash(
    identityHashCode(style),
    grow,
    shrink,
    basis,
    alignSelf,
    sizes,
  );
}

/// A CSS flex container (CSS Flexible Box Layout 1): its children, the flex
/// items in order-modified document order, laid out in rows or columns,
/// on one or several lines, with the flexible lengths, auto margins, gaps
/// and alignments of the specification.
class CssFlexBox extends MultiChildRenderObjectWidget {
  /// Creates a flex container; [items] describes each child.
  const CssFlexBox({
    super.key,
    required this.spec,
    required this.items,
    required super.children,
  }) : assert(items.length == children.length);

  /// The container's properties.
  final CssFlexSpec spec;

  /// Each child's flex item properties.
  final List<CssFlexItemSpec> items;

  @override
  RenderCssFlexBox createRenderObject(BuildContext context) => RenderCssFlexBox(
    spec: spec,
    items: items,
    textDirection: spec.textDirection ?? Directionality.of(context),
  );

  @override
  void updateRenderObject(BuildContext context, RenderCssFlexBox renderObject) {
    renderObject
      ..spec = spec
      ..items = items
      ..textDirection = spec.textDirection ?? Directionality.of(context);
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(EnumProperty('direction', spec.direction))
      ..add(EnumProperty('wrap', spec.wrap))
      ..add(DiagnosticsProperty('justifyContent', spec.justifyContent))
      ..add(DiagnosticsProperty('alignItems', spec.alignItems));
  }
}

/// The parent data of a [RenderCssFlexBox] child: its offset and its last
/// measurement.
class CssFlexParentData extends ContainerBoxParentData<RenderBox> {
  /// The constraints the child was last measured with, and what it reported
  /// for them. See [RenderCssFlexBox.performLayout].
  BoxConstraints? measuredConstraints;

  /// The size the child had for [measuredConstraints].
  Size? measuredSize;

  /// The child's first baseline for [measuredConstraints], when asked for.
  double? measuredBaseline;

  /// Whether [measuredBaseline] was asked for.
  bool baselineMeasured = false;
}

/// Measures children: by laying them out, or with dry layouts.
abstract class _Sizer {
  Size size(RenderBox child, BoxConstraints constraints);

  /// The child's first baseline under [constraints], after [size].
  double? baseline(RenderBox child, BoxConstraints constraints);

  /// The baseline of the child's last line under [constraints], after
  /// [size], or null when it is not known.
  double? lastBaseline(RenderBox child, BoxConstraints constraints);
}

class _DrySizer implements _Sizer {
  const _DrySizer();

  @override
  Size size(RenderBox child, BoxConstraints constraints) =>
      child.getDryLayout(constraints);

  @override
  double? baseline(RenderBox child, BoxConstraints constraints) =>
      cssDryBaselineOf(child, constraints, TextBaseline.alphabetic);

  // A dry layout has no line boxes: the items are aligned at the end.
  @override
  double? lastBaseline(RenderBox child, BoxConstraints constraints) => null;
}

class _LayoutSizer implements _Sizer {
  _LayoutSizer({required this.reuse});

  /// Whether a measurement for the same constraints may be reused.
  final bool reuse;

  @override
  Size size(RenderBox child, BoxConstraints constraints) {
    final data = child.parentData! as CssFlexParentData;
    if (reuse &&
        data.measuredConstraints == constraints &&
        data.measuredSize != null) {
      return data.measuredSize!;
    }
    child.layout(constraints, parentUsesSize: true);
    data
      ..measuredConstraints = constraints
      ..measuredSize = child.size
      ..measuredBaseline = null
      ..baselineMeasured = false;
    return child.size;
  }

  @override
  double? baseline(RenderBox child, BoxConstraints constraints) {
    final data = child.parentData! as CssFlexParentData;
    if (data.baselineMeasured && data.measuredConstraints == constraints) {
      return data.measuredBaseline;
    }
    size(child, constraints);
    final value = child.getDistanceToBaseline(
      TextBaseline.alphabetic,
      onlyReal: true,
    );
    data
      ..measuredBaseline = value
      ..baselineMeasured = true;
    return value;
  }

  @override
  double? lastBaseline(RenderBox child, BoxConstraints constraints) {
    size(child, constraints);
    return cssLastLineBaseline(child, TextBaseline.alphabetic);
  }
}

/// A flex item during one layout.
class _Item {
  _Item(this.child, this.spec);

  final RenderBox child;
  final CssFlexItemSpec spec;

  HtmlStyle get style => spec.style;

  // Margins in px (an auto margin counts as 0 until free space is shared).
  double marginLeft = 0, marginRight = 0, marginTop = 0, marginBottom = 0;
  bool autoLeft = false, autoRight = false, autoTop = false;
  bool autoBottom = false;

  /// Padding plus border, horizontally and vertically.
  double edgesH = 0, edgesV = 0;

  // Border-box size properties; null for `auto`/`none` or unresolvable.
  double? width, minWidth, maxWidth, height, minHeight, maxHeight;

  // Main axis (border box).
  double base = 0, hypothetical = 0, minMain = 0, maxMain = double.infinity;
  double main = 0;
  bool frozen = false;

  /// A column item's content height at its width.
  double content = 0;

  // Cross axis (border box).
  double cross = 0;
  double? baseline;

  /// The baseline of the last line of a `last baseline` item.
  double? lastBaseline;
  BoxConstraints measure = const BoxConstraints();
  BoxConstraints? placed;

  /// The resolved `align-self`.
  CssBoxAlign align = CssBoxAlign.normal;

  /// The border box's offset in the container.
  Offset offset = Offset.zero;

  double factor(bool grow) => grow ? spec.grow : spec.shrink;
}

/// One flex line.
class _Line {
  _Line(this.items);

  final List<_Item> items;
  double cross = 0;
  double ascent = 0;

  /// How far below the shared last baseline of the `last baseline` items
  /// their margin boxes reach.
  double lastDescent = 0;
  double position = 0;
}

/// The result of one layout (or dry layout).
class _Layout {
  _Layout(this.size, this.items, this.firstLine);

  final Size size;
  final List<_Item> items;

  /// The items of the first line, in order.
  final List<_Item> firstLine;
}

/// The render object of [CssFlexBox].
class RenderCssFlexBox extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, CssFlexParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, CssFlexParentData> {
  /// Creates a flex container.
  RenderCssFlexBox({
    required this._spec,
    required this._items,
    required this._textDirection,
  });

  CssFlexSpec _spec;

  /// The container's properties.
  CssFlexSpec get spec => _spec;
  set spec(CssFlexSpec value) {
    if (value == _spec) return;
    _spec = value;
    markNeedsLayout();
  }

  List<CssFlexItemSpec> _items;

  /// Each child's flex item properties.
  List<CssFlexItemSpec> get items => _items;
  set items(List<CssFlexItemSpec> value) {
    if (listEquals(value, _items)) return;
    _items = value;
    markNeedsLayout();
  }

  TextDirection _textDirection;

  /// The direction of the container's inline axis.
  TextDirection get textDirection => _textDirection;
  set textDirection(TextDirection value) {
    if (value == _textDirection) return;
    _textDirection = value;
    markNeedsLayout();
  }

  /// How many times a flex layout (or dry layout) ran, for tests that
  /// check that nested containers lay out in linear time.
  @visibleForTesting
  static int debugLayoutCount = 0;

  /// Whether a child (or a property) may have changed since the last layout.
  /// While false, a child's measurement for unchanged constraints is reused.
  bool _mayHaveChanged = true;

  _Layout? _laidOut;

  @override
  void markNeedsLayout() {
    _mayHaveChanged = true;
    _laidOut = null;
    _clampedSizes.clear();
    super.markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! CssFlexParentData) {
      child.parentData = CssFlexParentData();
    }
  }

  bool get _isColumn => _spec.direction.isColumn;
  bool get _multiLine => _spec.wrap != CssFlexWrap.nowrap;
  bool get _ltr => _textDirection == TextDirection.ltr;

  List<_Item> _collectItems() {
    final result = <_Item>[];
    var child = firstChild;
    var index = 0;
    while (child != null) {
      final spec = index < _items.length
          ? _items[index]
          : const CssFlexItemSpec();
      result.add(_Item(child, spec));
      child = childAfter(child);
      index++;
    }
    return result;
  }

  double? _length(CssLength? length, HtmlStyle style, double? base) {
    if (length == null || length.isAuto) return null;
    final value = length.resolve(
      fontSize: style.resolvedFontSize,
      rootFontSize: _spec.rootFontSize,
      percentBase: base,
    );
    return value == null || !value.isFinite ? null : value;
  }

  /// Resolves [item]'s margins, padding, borders and size properties:
  /// percentages of margins and padding against [width] (the container's
  /// inline size), of heights against [height] when it is definite.
  void _resolveBox(_Item item, double? width, double? height) {
    final style = item.style;
    final margin = style.margin;
    double side(CssLength? length) => _length(length, style, width) ?? 0;
    item
      ..autoLeft = margin?.left?.isAuto ?? false
      ..autoRight = margin?.right?.isAuto ?? false
      ..autoTop = margin?.top?.isAuto ?? false
      ..autoBottom = margin?.bottom?.isAuto ?? false
      ..marginLeft = side(margin?.left)
      ..marginRight = side(margin?.right)
      ..marginTop = side(margin?.top)
      ..marginBottom = side(margin?.bottom);
    final padding = style.padding;
    double pad(CssLength? length) => math.max(0, side(length));
    double border(CssBorderSide? side) =>
        side == null || !side.width.isFinite || side.width <= 0
        ? 0
        : side.width;
    final borders = style.borders;
    item
      ..edgesH =
          pad(padding?.left) +
          pad(padding?.right) +
          border(borders?.left) +
          border(borders?.right)
      ..edgesV =
          pad(padding?.top) +
          pad(padding?.bottom) +
          border(borders?.top) +
          border(borders?.bottom);
    final borderBox = style.boxSizing == CssBoxSizing.borderBox;
    double? size(CssLength? length, double? base, double edges) {
      final value = _length(length, style, base);
      if (value == null) return null;
      return borderBox ? math.max(value, edges) : math.max(0, value) + edges;
    }

    item
      ..width = size(style.width, width, item.edgesH)
      ..minWidth = size(style.minWidth, width, item.edgesH)
      ..maxWidth = size(style.maxWidth, width, item.edgesH)
      ..height = size(style.height, height, item.edgesV)
      ..minHeight = size(style.minHeight, height, item.edgesV)
      ..maxHeight = size(style.maxHeight, height, item.edgesV);
    if (item.spec.sizes case final sizes?) _resolveKeywords(item, sizes, width);
    // `align-self: auto` is the container's `align-items`.
    final self = item.spec.alignSelf;
    item.align = self.keyword == CssBoxAlignKeyword.auto
        ? _spec.alignItems
        : self;
  }

  /// Sets the widths of [item] that have an intrinsic sizing keyword
  /// ([sizes]) to the border-box width it gives the item's content in a
  /// container [width] px wide (null while measuring the container's own
  /// intrinsic widths, where `fit-content` is `max-content` and `stretch`
  /// is `auto`).
  void _resolveKeywords(_Item item, CssIntrinsicSizes sizes, double? width) {
    final child = item.child;
    final edges = item.edgesH;
    final available = width == null
        ? double.infinity
        : math.max(0.0, width - item.marginLeft - item.marginRight);
    double? minContent, maxContent;
    double contentMin() => minContent ??= math.max(
      edges,
      child.getMinIntrinsicWidth(double.infinity),
    );
    double contentMax() => maxContent ??= math.max(
      edges,
      child.getMaxIntrinsicWidth(double.infinity),
    );
    double? of(CssSizingKeyword keyword) => switch (keyword) {
      CssSizingKeyword.minContent => contentMin(),
      CssSizingKeyword.maxContent => contentMax(),
      CssSizingKeyword.fitContent => math.max(
        contentMin(),
        math.min(contentMax(), available),
      ),
      CssSizingKeyword.stretch =>
        available.isFinite ? math.max(edges, available) : null,
    };
    if (sizes.width case final keyword?) item.width = of(keyword);
    if (sizes.minWidth case final keyword?) item.minWidth = of(keyword);
    if (sizes.maxWidth case final keyword?) item.maxWidth = of(keyword);
  }

  /// The border-box size [length] (`flex-basis`) of [item] in px, or null
  /// when it is `auto`, `content` or a percentage of an indefinite size.
  double? _basis(_Item item, double? base, double edges) {
    final value = _length(item.spec.basis, item.style, base);
    if (value == null) return null;
    return item.style.boxSizing == CssBoxSizing.borderBox
        ? math.max(value, edges)
        : math.max(0, value) + edges;
  }

  double _gap(CssLength? gap, double? base) {
    final value = gap?.resolve(
      fontSize: _spec.fontSize,
      rootFontSize: _spec.rootFontSize,
      percentBase: base,
      fallback: 0,
    );
    return value == null || !value.isFinite || value < 0 ? 0 : value;
  }

  static double _clamp(double value, double? min, double? max) {
    var result = value;
    if (max != null && result > max) result = max;
    if (min != null && result < min) result = min;
    return result;
  }

  /// The height [constraints] make definite: a tight height, or the
  /// almost tight one of a stretched item ([stretchedCellConstraints]).
  static double? _definiteHeight(BoxConstraints constraints) {
    if (!constraints.hasBoundedHeight) return null;
    final slack = math.max(2e-6, constraints.minHeight * 2e-9);
    return constraints.maxHeight - constraints.minHeight <= slack
        ? constraints.minHeight
        : null;
  }

  bool _stretches(_Item item, {required bool column}) {
    final keyword = item.align.keyword;
    if (keyword != CssBoxAlignKeyword.stretch &&
        keyword != CssBoxAlignKeyword.normal) {
      return false;
    }
    return column
        ? item.width == null && !item.autoLeft && !item.autoRight
        : item.height == null && !item.autoTop && !item.autoBottom;
  }

  // --- The layout algorithm (CSS Flexbox §9) ---

  _Layout _computeLayout(BoxConstraints constraints, _Sizer sizer) {
    debugLayoutCount++;
    return _isColumn
        ? _layoutColumn(constraints, sizer)
        : _layoutRow(constraints, sizer);
  }

  /// The container's content width: the offered width, or its
  /// fit-content width when it shrink-wraps or the width is unbounded.
  double _containerWidth(BoxConstraints constraints) {
    if (constraints.hasBoundedWidth && !_spec.shrinkWrap) {
      return constraints.maxWidth;
    }
    final maxContent = _intrinsicWidth(minimum: false);
    var width = maxContent;
    if (constraints.hasBoundedWidth) {
      final minContent = _intrinsicWidth(minimum: true);
      width = math.min(maxContent, math.max(minContent, constraints.maxWidth));
    }
    return constraints.constrainWidth(width);
  }

  _Layout _layoutRow(BoxConstraints constraints, _Sizer sizer) {
    final width = _containerWidth(constraints);
    final definite = _definiteHeight(constraints);
    final items = _collectItems();
    final columnGap = _gap(_spec.columnGap, width);
    final rowGap = _gap(_spec.rowGap, definite);
    for (final item in items) {
      _resolveBox(item, width, definite);
      _mainSizesRow(item, width);
    }
    final lines = _breakLines(items, width, columnGap);
    for (final line in lines) {
      _resolveFlexibleLengths(line.items, width, columnGap);
    }
    // Hypothetical cross sizes: each item laid out at its used width.
    for (final line in lines) {
      var ascent = 0.0, descent = 0.0, outer = 0.0;
      var lastAscent = 0.0, lastDescent = 0.0;
      for (final item in line.items) {
        final minHeight = item.minHeight ?? 0;
        final maxHeight = math.max(
          minHeight,
          item.maxHeight ?? double.infinity,
        );
        final fixed = item.height == null
            ? null
            : _clamp(item.height!, minHeight, maxHeight);
        item.measure = fixed != null
            ? stretchedCellConstraints(item.main, fixed)
            : BoxConstraints(
                minWidth: item.main,
                maxWidth: item.main,
                minHeight: minHeight,
                maxHeight: maxHeight,
              );
        final measured = sizer.size(item.child, item.measure).height;
        // A definite height is the height, without the slack of its
        // constraints.
        item.cross = fixed ?? measured;
        final margins = item.marginTop + item.marginBottom;
        if (_isBaseline(item) && !item.autoTop && !item.autoBottom) {
          final baseline =
              sizer.baseline(item.child, item.measure) ?? item.cross;
          item.baseline = baseline;
          ascent = math.max(ascent, item.marginTop + baseline);
          descent = math.max(
            descent,
            item.cross - baseline + item.marginBottom,
          );
        } else if ((item.align.keyword == CssBoxAlignKeyword.lastBaseline &&
                    !item.autoTop &&
                    !item.autoBottom
                ? sizer.lastBaseline(item.child, item.measure)
                : null)
            case final last?) {
          // `last baseline`: the last lines' baselines in a row, the items
          // hanging from the line's end (§8.3).
          item.lastBaseline = last;
          lastAscent = math.max(lastAscent, item.marginTop + last);
          lastDescent = math.max(
            lastDescent,
            item.cross - last + item.marginBottom,
          );
        } else {
          item.lastBaseline = null;
          outer = math.max(outer, item.cross + margins);
        }
      }
      line
        ..cross = math.max(
          math.max(outer, ascent + descent),
          lastAscent + lastDescent,
        )
        ..ascent = ascent
        ..lastDescent = lastDescent;
    }
    // The line cross sizes and the container's height.
    final double height;
    if (!_multiLine) {
      final line = lines.isEmpty ? null : lines.single;
      height = definite ?? constraints.constrainHeight(line?.cross ?? 0.0);
      line?.cross = height;
    } else {
      final total =
          lines.fold(0.0, (sum, line) => sum + line.cross) +
          rowGap * math.max(0, lines.length - 1);
      height = definite ?? constraints.constrainHeight(total);
    }
    _alignContent(lines, height, rowGap, crossStartAtEnd: _wrapReverse);
    // Stretch, then place each item.
    final mainStartLeft = _ltr != _spec.direction.isReverse;
    for (final line in lines) {
      for (final item in line.items) {
        var placed = item.measure;
        if (_stretches(item, column: false)) {
          final minHeight = item.minHeight ?? 0;
          final target = math.max(
            0.0,
            _clamp(
              line.cross - item.marginTop - item.marginBottom,
              minHeight,
              math.max(minHeight, item.maxHeight ?? double.infinity),
            ),
          );
          if ((target - item.cross).abs() > precisionErrorTolerance) {
            // Laid out at this height after the measurement (the measured
            // constraints stay the ones to reuse).
            placed = stretchedCellConstraints(item.main, target);
            item.cross = target;
          }
        }
        item.placed = placed;
      }
      _placeMainAxis(
        line.items,
        size: width,
        gap: columnGap,
        startAtLeftOrTop: mainStartLeft,
        horizontal: true,
      );
      for (final item in line.items) {
        final top = line.position + _crossOffset(item, line, column: false);
        item.offset = Offset(item.offset.dx, top);
      }
    }
    return _Layout(
      constraints.constrain(Size(width, height)),
      items,
      lines.isEmpty ? const [] : lines.first.items,
    );
  }

  bool get _wrapReverse => _spec.wrap == CssFlexWrap.wrapReverse;

  bool _isBaseline(_Item item) =>
      item.align.keyword == CssBoxAlignKeyword.baseline;

  /// The flex base size, hypothetical main size and min/max main sizes of
  /// a row item (§9.2 step 3, §4.5).
  void _mainSizesRow(_Item item, double? width) {
    final child = item.child;
    final edges = item.edgesH;
    double? maxContent;
    double contentMax() =>
        maxContent ??= child.getMaxIntrinsicWidth(double.infinity);
    // `flex-basis: content` sizes the item from its content, not its
    // width.
    final content = item.spec.basis?.isContent ?? false;
    final base =
        _basis(item, width, edges) ??
        (content ? null : item.width) ??
        math.max(edges, contentMax());
    double minMain;
    if (item.minWidth != null) {
      minMain = item.minWidth!;
    } else if (item.style.overflowHidden == true) {
      minMain = edges;
    } else {
      // The automatic minimum size: the content's min-content width, no
      // larger than a definite width or the maximum width.
      var automatic = child.getMinIntrinsicWidth(double.infinity);
      if (item.width != null) automatic = math.min(automatic, item.width!);
      if (item.maxWidth != null) {
        automatic = math.min(automatic, item.maxWidth!);
      }
      minMain = automatic;
    }
    item
      ..base = math.max(base, edges)
      ..minMain = math.max(minMain, edges)
      ..maxMain = math.max(item.maxWidth ?? double.infinity, edges);
    if (item.maxMain < item.minMain) item.maxMain = item.minMain;
    item.hypothetical = _clamp(item.base, item.minMain, item.maxMain);
  }

  double _outerMainHypothetical(_Item item) =>
      item.hypothetical + _mainMargins(item);

  double _mainMargins(_Item item) => _isColumn
      ? item.marginTop + item.marginBottom
      : item.marginLeft + item.marginRight;

  /// Collects [items] into flex lines (§9.3): one line unless the
  /// container wraps and the items exceed [size] (null: unlimited).
  List<_Line> _breakLines(List<_Item> items, double? size, double gap) {
    if (items.isEmpty) return const [];
    if (!_multiLine || size == null) return [_Line(items)];
    final lines = <_Line>[];
    var current = <_Item>[];
    var used = 0.0;
    for (final item in items) {
      final outer = _outerMainHypothetical(item);
      if (current.isNotEmpty &&
          used + gap + outer > size + precisionErrorTolerance) {
        lines.add(_Line(current));
        current = [];
        used = 0;
      }
      used += (current.isEmpty ? 0 : gap) + outer;
      current.add(item);
    }
    lines.add(_Line(current));
    return lines;
  }

  /// Resolves the flexible lengths of one line's [items] in a main size of
  /// [size] (§9.7), setting each item's [_Item.main].
  void _resolveFlexibleLengths(List<_Item> items, double size, double gap) {
    final gaps = gap * math.max(0, items.length - 1);
    final hypotheticalSum = items.fold(
      0.0,
      (sum, item) => sum + _outerMainHypothetical(item),
    );
    final grow = hypotheticalSum + gaps < size;
    for (final item in items) {
      item
        ..main = item.hypothetical
        ..frozen =
            item.factor(grow) == 0 ||
            (grow && item.base > item.hypothetical) ||
            (!grow && item.base < item.hypothetical);
    }
    double freeSpace() {
      var free = size - gaps;
      for (final item in items) {
        free -= _mainMargins(item) + (item.frozen ? item.main : item.base);
      }
      return free;
    }

    final initialFree = freeSpace();
    // Each pass freezes at least one item.
    for (var pass = 0; pass <= items.length; pass++) {
      final unfrozen = [
        for (final item in items)
          if (!item.frozen) item,
      ];
      if (unfrozen.isEmpty) break;
      var free = freeSpace();
      final factors = unfrozen.fold(
        0.0,
        (sum, item) => sum + item.factor(grow),
      );
      if (factors < 1) {
        final scaled = initialFree * factors;
        if (scaled.abs() < free.abs()) free = scaled;
      }
      if (free.isFinite && free != 0) {
        if (grow) {
          for (final item in unfrozen) {
            item.main = item.base + free * (item.factor(true) / factors);
          }
        } else {
          double scaled(_Item item) =>
              item.spec.shrink * math.max(0, item.base - _edgesMain(item));
          final total = unfrozen.fold(0.0, (sum, item) => sum + scaled(item));
          for (final item in unfrozen) {
            item.main = total <= 0
                ? item.base
                : item.base - free.abs() * (scaled(item) / total);
          }
        }
      } else {
        for (final item in unfrozen) {
          item.main = item.base;
        }
      }
      // Fix min/max violations, then freeze the violating items.
      var violation = 0.0;
      final adjustments = <_Item, double>{};
      for (final item in unfrozen) {
        final clamped = _clamp(item.main, item.minMain, item.maxMain);
        adjustments[item] = clamped - item.main;
        violation += clamped - item.main;
        item.main = clamped;
      }
      if (violation.abs() <= precisionErrorTolerance) {
        for (final item in unfrozen) {
          item.frozen = true;
        }
      } else {
        for (final item in unfrozen) {
          final adjustment = adjustments[item]!;
          if (violation > 0 ? adjustment > 0 : adjustment < 0) {
            item.frozen = true;
          }
        }
      }
    }
  }

  double _edgesMain(_Item item) => _isColumn ? item.edgesV : item.edgesH;

  /// Places one line's [items] along the main axis (§9.5 step 12): auto
  /// margins take positive free space first, then `justify-content`
  /// spreads it. Sets the main coordinate of each item's offset.
  void _placeMainAxis(
    List<_Item> items, {
    required double size,
    required double gap,
    required bool startAtLeftOrTop,
    required bool horizontal,
  }) {
    var used = gap * math.max(0, items.length - 1);
    var autoMargins = 0;
    for (final item in items) {
      used += item.main + _mainMargins(item);
      if (horizontal) {
        if (item.autoLeft) autoMargins++;
        if (item.autoRight) autoMargins++;
      } else {
        if (item.autoTop) autoMargins++;
        if (item.autoBottom) autoMargins++;
      }
    }
    final free = size - used;
    var autoShare = 0.0;
    var leading = 0.0;
    var between = 0.0;
    if (autoMargins > 0) {
      if (free > 0) autoShare = free / autoMargins;
    } else {
      (leading, between) = _justify(free, items.length);
    }
    var cursor = leading;
    for (final item in items) {
      // The margins on the main-start and main-end sides.
      final (startMargin, startAuto, endMargin, endAuto) = horizontal
          ? (startAtLeftOrTop
                ? (
                    item.marginLeft,
                    item.autoLeft,
                    item.marginRight,
                    item.autoRight,
                  )
                : (
                    item.marginRight,
                    item.autoRight,
                    item.marginLeft,
                    item.autoLeft,
                  ))
          : (startAtLeftOrTop
                ? (
                    item.marginTop,
                    item.autoTop,
                    item.marginBottom,
                    item.autoBottom,
                  )
                : (
                    item.marginBottom,
                    item.autoBottom,
                    item.marginTop,
                    item.autoTop,
                  ));
      cursor += startMargin + (startAuto ? autoShare : 0);
      final position = startAtLeftOrTop ? cursor : size - cursor - item.main;
      item.offset = horizontal
          ? Offset(position, item.offset.dy)
          : Offset(item.offset.dx, position);
      cursor += item.main + endMargin + (endAuto ? autoShare : 0);
      cursor += gap + between;
    }
  }

  /// The leading space and the extra space between items that
  /// `justify-content` gives [free] space among [count] items.
  (double, double) _justify(double free, int count) {
    final align = _spec.justifyContent;
    if (align.safe && free < 0) return (0, 0);
    final reverse = _spec.direction.isReverse;
    // Whether the main-start edge is the axis's start edge (left in a
    // left-to-right row, the top of a column).
    final mainStartIsStart = !reverse;
    final mainStartIsLeft = _isColumn ? true : _ltr != reverse;
    final atEnd = switch (align.keyword) {
      CssBoxAlignKeyword.flexEnd => true,
      CssBoxAlignKeyword.start => !mainStartIsStart,
      CssBoxAlignKeyword.end => mainStartIsStart,
      // In a column, `left` and `right` behave as `start`.
      CssBoxAlignKeyword.left =>
        _isColumn ? !mainStartIsStart : !mainStartIsLeft,
      CssBoxAlignKeyword.right =>
        _isColumn ? !mainStartIsStart : mainStartIsLeft,
      _ => false,
    };
    return switch (align.keyword) {
      CssBoxAlignKeyword.center => (free / 2, 0),
      CssBoxAlignKeyword.spaceBetween =>
        free > 0 && count > 1 ? (0, free / (count - 1)) : (0, 0),
      // Overflowing, they fall back to `safe center`: the start (Chrome).
      CssBoxAlignKeyword.spaceAround =>
        free > 0 ? (free / count / 2, free / count) : (0, 0),
      CssBoxAlignKeyword.spaceEvenly =>
        free > 0 ? (free / (count + 1), free / (count + 1)) : (0, 0),
      _ => atEnd ? (free, 0) : (0, 0),
    };
  }

  /// Shares the container's cross [size] among [lines] by
  /// `align-content` (§9.4 step 15, §9.6 step 16) and sets each line's
  /// position from the cross-start edge (the bottom or right edge when
  /// [crossStartAtEnd]: `wrap-reverse`).
  void _alignContent(
    List<_Line> lines,
    double size,
    double gap, {
    required bool crossStartAtEnd,
  }) {
    if (lines.isEmpty) return;
    var leading = 0.0, between = 0.0;
    if (_multiLine) {
      final used =
          lines.fold(0.0, (sum, line) => sum + line.cross) +
          gap * (lines.length - 1);
      final free = size - used;
      final align = _spec.alignContent;
      final count = lines.length;
      if (!(align.safe && free < 0)) {
        switch (align.keyword) {
          case CssBoxAlignKeyword.normal || CssBoxAlignKeyword.stretch:
            if (free > 0) {
              for (final line in lines) {
                line.cross += free / count;
              }
            }
          case CssBoxAlignKeyword.center:
            leading = free / 2;
          case CssBoxAlignKeyword.flexEnd:
            leading = free;
          // The writing mode's start edge is the cross-start edge unless
          // the lines wrap in reverse.
          case CssBoxAlignKeyword.end:
            leading = _wrapReverse ? 0 : free;
          case CssBoxAlignKeyword.start:
            leading = _wrapReverse ? free : 0;
          case CssBoxAlignKeyword.lastBaseline:
            leading = free;
          case CssBoxAlignKeyword.spaceBetween:
            if (free > 0 && count > 1) between = free / (count - 1);
          // Overflowing, they fall back to `safe center`: the start.
          case CssBoxAlignKeyword.spaceAround:
            if (free > 0) {
              leading = free / count / 2;
              between = free / count;
            }
          case CssBoxAlignKeyword.spaceEvenly:
            if (free > 0) leading = between = free / (count + 1);
          default:
            break;
        }
      }
    }
    var cursor = leading;
    for (final line in lines) {
      line.position = crossStartAtEnd ? size - cursor - line.cross : cursor;
      cursor += line.cross + gap + between;
    }
  }

  /// Where [item]'s border box sits in [line], from the line's start edge
  /// (top or left), by its cross-axis auto margins or `align-self`
  /// (§9.6 step 13-14).
  double _crossOffset(_Item item, _Line line, {required bool column}) {
    // Margins on the cross-start (top or left) and cross-end sides in
    // physical terms: offsets are measured from the top or left edge.
    final (before, beforeAuto, after, afterAuto) = column
        ? (item.marginLeft, item.autoLeft, item.marginRight, item.autoRight)
        : (item.marginTop, item.autoTop, item.marginBottom, item.autoBottom);
    final free = line.cross - item.cross - before - after;
    if (beforeAuto || afterAuto) {
      if (free <= 0) return before;
      if (beforeAuto && afterAuto) return before + free / 2;
      return beforeAuto ? before + free : before;
    }
    final align = item.align;
    if (align.safe && free < 0) return before;
    // Whether the container's cross-start edge is the bottom (right) one.
    final crossStartFlipped = column ? (_ltr == _wrapReverse) : _wrapReverse;
    // The writing mode's start edge: the top of a row's cross axis, the
    // left (right in RTL) of a column's.
    final startFlipped = column && !_ltr;
    final double position = switch (align.keyword) {
      CssBoxAlignKeyword.flexEnd => crossStartFlipped ? 0 : free,
      CssBoxAlignKeyword.end ||
      CssBoxAlignKeyword.selfEnd => startFlipped ? 0 : free,
      CssBoxAlignKeyword.start ||
      CssBoxAlignKeyword.selfStart => startFlipped ? free : 0,
      CssBoxAlignKeyword.center => free / 2,
      CssBoxAlignKeyword.baseline when !column && item.baseline != null =>
        line.ascent - item.marginTop - item.baseline!,
      // `last baseline`: the items' last baselines on the line's shared
      // one, as near the cross end as they all fit.
      CssBoxAlignKeyword.lastBaseline
          when !column && item.lastBaseline != null && !crossStartFlipped =>
        line.cross - line.lastDescent - item.marginTop - item.lastBaseline!,
      // Without line boxes, the items' ends.
      CssBoxAlignKeyword.lastBaseline => crossStartFlipped ? 0 : free,
      _ => crossStartFlipped ? free : 0,
    };
    return position + before;
  }

  _Layout _layoutColumn(BoxConstraints constraints, _Sizer sizer) {
    final width = _containerWidth(constraints);
    final definite = _definiteHeight(constraints);
    final items = _collectItems();
    final rowGap = _gap(_spec.rowGap, definite);
    final columnGap = _gap(_spec.columnGap, width);
    for (final item in items) {
      _resolveBox(item, width, definite);
      _crossSizeColumn(item, width, stretch: !_multiLine);
      _mainSizesColumn(item, definite, sizer);
    }
    final limit =
        definite ??
        (constraints.hasBoundedHeight ? constraints.maxHeight : null);
    final lines = _breakLines(items, limit, rowGap);
    final double height;
    if (definite != null) {
      height = definite;
    } else {
      var longest = 0.0;
      for (final line in lines) {
        longest = math.max(
          longest,
          line.items.fold(
                0.0,
                (sum, item) => sum + _outerMainHypothetical(item),
              ) +
              rowGap * (line.items.length - 1),
        );
      }
      height = constraints.constrainHeight(longest);
    }
    for (final line in lines) {
      _resolveFlexibleLengths(line.items, height, rowGap);
    }
    // Line cross sizes: the container's width for one line, the widest
    // item of each line for several.
    for (final line in lines) {
      line.cross = _multiLine
          ? line.items.fold(
              0.0,
              (widest, item) => math.max(
                widest,
                item.cross + item.marginLeft + item.marginRight,
              ),
            )
          : width;
    }
    final crossStartAtRight = _ltr == _wrapReverse;
    _alignContent(lines, width, columnGap, crossStartAtEnd: crossStartAtRight);
    for (final line in lines) {
      for (final item in line.items) {
        if (_multiLine && _stretches(item, column: true)) {
          final minWidth = item.minWidth ?? 0;
          item.cross = math.max(
            item.edgesH,
            _clamp(
              line.cross - item.marginLeft - item.marginRight,
              minWidth,
              math.max(minWidth, item.maxWidth ?? double.infinity),
            ),
          );
        }
        final measured = item.measure;
        final sameSize =
            (item.main - item.content).abs() <= precisionErrorTolerance &&
            measured.minWidth == item.cross;
        // An item flexed (or sized) to another height, or in a container of
        // definite height (which makes its height definite), is laid out at
        // its main size; otherwise its measurement stands.
        item.placed = sameSize && definite == null && item.height == null
            ? measured
            : stretchedCellConstraints(item.cross, math.max(0, item.main));
      }
      _placeMainAxis(
        line.items,
        size: height,
        gap: rowGap,
        startAtLeftOrTop: !_spec.direction.isReverse,
        horizontal: false,
      );
      for (final item in line.items) {
        final left = line.position + _crossOffset(item, line, column: true);
        item.offset = Offset(left, item.offset.dy);
      }
    }
    return _Layout(
      constraints.constrain(Size(width, height)),
      items,
      lines.isEmpty ? const [] : lines.first.items,
    );
  }

  /// The used width of a column item (§9.4 step 11 for stretched items,
  /// fit-content otherwise).
  void _crossSizeColumn(_Item item, double width, {required bool stretch}) {
    final minWidth = item.minWidth ?? 0;
    final maxWidth = math.max(minWidth, item.maxWidth ?? double.infinity);
    final available = width - item.marginLeft - item.marginRight;
    double cross;
    if (item.width != null) {
      cross = item.width!;
    } else if (stretch && _stretches(item, column: true)) {
      cross = available;
    } else {
      final child = item.child;
      final maxContent = child.getMaxIntrinsicWidth(double.infinity);
      final minContent = child.getMinIntrinsicWidth(double.infinity);
      cross = math.min(maxContent, math.max(minContent, available));
    }
    item.cross = math.max(item.edgesH, _clamp(cross, minWidth, maxWidth));
  }

  /// The flex base size and hypothetical height of a column item, from
  /// its content laid out at its width.
  void _mainSizesColumn(_Item item, double? height, _Sizer sizer) {
    final edges = item.edgesV;
    item.measure = BoxConstraints.tightFor(width: item.cross);
    final content = item.content = sizer.size(item.child, item.measure).height;
    final base =
        _basis(item, height, edges) ??
        ((item.spec.basis?.isContent ?? false) ? null : item.height) ??
        content;
    double minMain;
    if (item.minHeight != null) {
      minMain = item.minHeight!;
    } else if (item.style.overflowHidden == true) {
      minMain = edges;
    } else {
      var automatic = content;
      if (item.height != null) automatic = math.min(automatic, item.height!);
      if (item.maxHeight != null) {
        automatic = math.min(automatic, item.maxHeight!);
      }
      minMain = automatic;
    }
    item
      ..base = math.max(base, edges)
      ..minMain = math.max(minMain, edges)
      ..maxMain = math.max(item.maxHeight ?? double.infinity, edges);
    if (item.maxMain < item.minMain) item.maxMain = item.minMain;
    item.hypothetical = _clamp(item.base, item.minMain, item.maxMain);
  }

  // --- Intrinsic sizes ---

  /// The min-content or max-content width (§9.9.1 as Chrome computes it:
  /// from each item's width or content, not its flex basis).
  double _intrinsicWidth({required bool minimum}) {
    final items = _collectItems();
    var total = 0.0;
    var widest = 0.0;
    for (final item in items) {
      _resolveBox(item, null, null);
      double contribution;
      final fixed = item.width;
      if (fixed != null) {
        contribution = fixed;
      } else {
        contribution = math.max(
          item.edgesH,
          minimum
              ? item.child.getMinIntrinsicWidth(double.infinity)
              : item.child.getMaxIntrinsicWidth(double.infinity),
        );
      }
      contribution = _clamp(contribution, item.minWidth, item.maxWidth);
      contribution += item.marginLeft + item.marginRight;
      total += contribution;
      widest = math.max(widest, contribution);
    }
    if (_isColumn || (minimum && _multiLine)) return math.max(0, widest);
    final gaps = _gap(_spec.columnGap, null) * math.max(0, items.length - 1);
    return math.max(0, total + gaps);
  }

  @override
  double computeMinIntrinsicWidth(double height) =>
      _intrinsicWidth(minimum: true);

  @override
  double computeMaxIntrinsicWidth(double height) =>
      _intrinsicWidth(minimum: false);

  double _intrinsicHeight(double width) => _dryLayout(
    width.isFinite ? BoxConstraints(maxWidth: width) : const BoxConstraints(),
  ).size.height;

  @override
  double computeMinIntrinsicHeight(double width) => _intrinsicHeight(width);

  @override
  double computeMaxIntrinsicHeight(double width) => _intrinsicHeight(width);

  _Layout _dryLayout(BoxConstraints constraints) => cssDryMemo(
    this,
    #flexDryLayout,
    constraints,
    () => _computeLayout(constraints, const _DrySizer()),
  );

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) =>
      _clampedSizes[constraints] ?? _dryLayout(constraints).size;

  /// The sizes line-clamped layouts had, by constraints: the lines are
  /// found in the laid-out text, so a dry layout reuses them.
  final _clampedSizes = <BoxConstraints, Size>{};

  /// The bottom of the [lines]th line of text in [layout]'s items, in
  /// document order, or null when they have fewer lines.
  static double? _clampBottom(_Layout layout, int lines) {
    var remaining = lines;
    double? result;
    void visit(RenderObject node, double top, int depth) {
      if (result != null || depth > 64) return;
      if (node is RenderParagraph) {
        final length = node.text
            .toPlainText(includeSemanticsLabels: false)
            .length;
        if (length == 0) return;
        final bottoms = <double>[];
        for (final box in node.getBoxesForSelection(
          TextSelection(baseOffset: 0, extentOffset: length),
          boxHeightStyle: ui.BoxHeightStyle.max,
        )) {
          if (bottoms.every((bottom) => (bottom - box.bottom).abs() > 0.5)) {
            bottoms.add(box.bottom);
          }
        }
        bottoms.sort();
        if (bottoms.length >= remaining) {
          result = top + bottoms[remaining - 1];
        } else {
          remaining -= bottoms.length;
        }
        return;
      }
      node.visitChildren((child) {
        final data = child.parentData;
        visit(
          child,
          top + (data is BoxParentData ? data.offset.dy : 0),
          depth + 1,
        );
      });
    }

    for (final item in layout.items) {
      visit(item.child, item.offset.dy, 0);
      if (result != null) break;
    }
    return result;
  }

  @override
  double? computeDryBaseline(
    covariant BoxConstraints constraints,
    TextBaseline baseline,
  ) {
    final layout = _dryLayout(constraints);
    return _baselineOf(
      layout,
      (item) =>
          cssDryBaselineOf(item.child, item.placed ?? item.measure, baseline),
      (item) => item.child.getDryLayout(item.placed ?? item.measure).height,
    );
  }

  /// The container's first baseline (§8.5): the shared baseline of the
  /// first line's baseline-aligned items, or else the first item's
  /// baseline (synthesized from its bottom border edge without one).
  double? _baselineOf(
    _Layout layout,
    double? Function(_Item) baselineOf,
    double Function(_Item) heightOf,
  ) {
    final line = layout.firstLine;
    if (line.isEmpty) return null;
    var item = line.first;
    for (final candidate in line) {
      if (candidate.baseline != null) {
        item = candidate;
        break;
      }
    }
    final baseline = baselineOf(item) ?? heightOf(item);
    return item.offset.dy + baseline;
  }

  @override
  void performLayout() {
    // Measuring an item and then stretching it gives the item two different
    // constraints, so a nested flex container inside an item would lay its
    // own items out twice per layout of this one, doubling the work per
    // nesting level. A clean item measured with the same constraints before
    // has not changed: its measurement is reused, and the final layout
    // below returns at once when its constraints have not changed either.
    final reuse = !_mayHaveChanged;
    _mayHaveChanged = false;
    final layout = _computeLayout(constraints, _LayoutSizer(reuse: reuse));
    for (final item in layout.items) {
      final placed = item.placed ?? item.measure;
      item.child.layout(placed, parentUsesSize: true);
      final data = item.child.parentData! as CssFlexParentData;
      data.offset = item.offset;
    }
    _laidOut = layout;
    var size = layout.size;
    final clamp = _spec.lineClamp;
    if (clamp != null && clamp > 0 && _isColumn) {
      final bottom = _clampBottom(layout, clamp);
      if (bottom != null && bottom < size.height) {
        size = constraints.constrain(Size(size.width, bottom));
      }
      _clampedSizes[constraints] = size;
    }
    this.size = size;
  }

  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) {
    final layout = _laidOut;
    if (layout == null) return null;
    return _baselineOf(
      layout,
      (item) => item.child.getDistanceToActualBaseline(baseline),
      (item) => item.child.size.height,
    );
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(EnumProperty('direction', _spec.direction))
      ..add(EnumProperty('wrap', _spec.wrap))
      ..add(DiagnosticsProperty('justifyContent', _spec.justifyContent))
      ..add(DiagnosticsProperty('alignItems', _spec.alignItems))
      ..add(EnumProperty('textDirection', _textDirection))
      ..add(DoubleProperty('rootFontSize', _spec.rootFontSize));
  }
}
