import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:html/dom.dart' as dom;

import '../../css/css_length.dart';
import '../../css/html_style.dart';
import '../html_build_result.dart';
import '../html_render_context.dart';
import '../layout/positioned_box.dart';
import '../layout/shifted_text.dart' show hideOffsetText;
import 'build_session.dart';
import 'float_layout.dart';
import 'inline_flow.dart' show InlineBlockResult, PercentInlineBlockResult;

/// CSS positioning (CSS Positioned Layout 3), the subset a message needs:
///
/// - `position:relative` moves the element's box by its `top`/`left`/
///   `right`/`bottom` when it is drawn, without moving anything else, and
///   paints it over the non-positioned boxes of its flow in `z-index`
///   order. Inline text keeps its normal line positions and paints shifted.
/// - `position:sticky` is placed as relative (a message does not scroll
///   inside itself; at the top a sticky box is where its offsets put it).
/// - `position:absolute` takes the element out of the flow and places it
///   in its containing block: the box of the nearest positioned ancestor
///   (or the message for none). `fixed` boxes are placed in the message.
///   They are kept within the containing block's width and never make the
///   message scroll sideways; one placed entirely outside it (the
///   `left:-9999px` hiding idiom) is not drawn. A box with an `auto`
///   offset on one axis takes the containing block's start on that axis;
///   one with every offset `auto` (at its static position) stays in the
///   flow.
class PositionedLayout {
  PositionedLayout(this.session);

  final BuildSession session;

  // For each positioned box being built (innermost last, the message's
  // first): the absolutely positioned boxes it is the containing block of.
  final _layers = <List<Widget>>[];
  final _inlineOffsets = <Offset>{};

  /// Starts collecting the absolutely positioned boxes of the message.
  void openRoot() => _layers.add([]);

  /// [content], the message's root box, with the absolutely positioned
  /// boxes collected since [openRoot] placed over it.
  Widget closeRoot(Widget content) {
    if (_layers.isEmpty) return content;
    final absolutes = _layers.removeLast();
    if (absolutes.isEmpty) return content;
    return CssAbsoluteLayer(children: [content, ...absolutes]);
  }

  /// The results of [element] built by [build], positioned as its
  /// computed `position` says.
  List<HtmlBuildResult> build(
    dom.Element element,
    HtmlRenderContext ctx,
    List<HtmlBuildResult> Function() build,
  ) {
    final declarations = session.resolver.computedDeclarationsFor(element);
    final position = declarations['position']?.trim().toLowerCase();
    switch (position) {
      case 'relative' || 'sticky':
        return _relative(ctx, declarations, build);
      case 'absolute' || 'fixed':
        // Without any offset a box sits at its static position, which only
        // the flow knows: it stays in the flow.
        if (_layers.isEmpty || _offsets(declarations, ctx.style).isNone) {
          return build();
        }
        return _absolute(ctx, declarations, build, fixed: position == 'fixed');
      default:
        return build();
    }
  }

  List<HtmlBuildResult> _relative(
    HtmlRenderContext ctx,
    Map<String, String> declarations,
    List<HtmlBuildResult> Function() build,
  ) {
    // A message does not scroll inside itself: a sticky box stays where
    // its offsets put it at the top, as a relative one.
    final offsets = _offsets(declarations, ctx.style);
    final zIndex = _zIndex(declarations['z-index']);
    _layers.add([]);
    List<HtmlBuildResult> results;
    List<Widget> absolutes;
    try {
      results = build();
    } finally {
      absolutes = _layers.removeLast();
    }
    // Its flow paints positioned boxes in z-index order.
    session.floats.notePositioned();
    final boxes = results.where(_wrappable).length;
    final hostsLayer = absolutes.isNotEmpty && boxes == 1;
    if (absolutes.isNotEmpty && !hostsLayer) {
      // No single box to place them in: the next containing block.
      if (_layers.isNotEmpty) _layers.last.addAll(absolutes);
    }
    final insets = _insets(ctx.style);
    Widget wrap(Widget box) {
      if (hostsLayer) {
        box = CssAbsoluteLayer(insets: insets, children: [box, ...absolutes]);
      }
      return CssRelativePosition(offsets: offsets, zIndex: zIndex, child: box);
    }

    return [
      for (final result in results)
        if (result is InlineResult &&
            result.span is TextSpan &&
            !offsets.isNone)
          _moveText(result, offsets, ctx.style)
        else
          _wrapResult(result, wrap),
    ];
  }

  InlineResult _moveText(
    InlineResult result,
    CssBoxOffsets offsets,
    HtmlStyle style,
  ) {
    final needsWidth =
        offsets.left?.hasPercentage == true ||
        offsets.right?.hasPercentage == true;
    final width = needsWidth ? session.availableWidth : null;
    final height = session.containingBlockHeight;
    final left = offsets.resolve(offsets.left, width);
    final right = offsets.resolve(offsets.right, width);
    final top = offsets.resolve(offsets.top, height);
    final bottom = offsets.resolve(offsets.bottom, height);
    final x = style.textDirection == TextDirection.rtl && right != null
        ? -right
        : left ?? -(right ?? 0);
    final offset = Offset(x, top ?? -(bottom ?? 0));
    // Each distinct translation can require a paragraph overlay. Bound
    // author-supplied offsets so a long line of unique positions cannot
    // force one layout per glyph.
    if (offset == Offset.zero ||
        (_inlineOffsets.length == 32 && !_inlineOffsets.contains(offset))) {
      return result;
    }
    final shifted = hideOffsetText(result.span, offset);
    if (shifted == null) return result;
    _inlineOffsets.add(offset);
    return InlineResult(shifted, isWhitespaceOnly: result.isWhitespaceOnly);
  }

  List<HtmlBuildResult> _absolute(
    HtmlRenderContext ctx,
    Map<String, String> declarations,
    List<HtmlBuildResult> Function() build, {
    required bool fixed,
  }) {
    final style = ctx.style;
    final offsets = _offsets(declarations, style);
    final zIndex = _zIndex(declarations['z-index']);
    _layers.add([]);
    List<HtmlBuildResult> results;
    List<Widget> absolutes;
    try {
      results = build();
    } finally {
      absolutes = _layers.removeLast();
    }
    if (results.isEmpty) return const [];
    // Out of the flow: its own block formatting context.
    Widget box = session.blocks.flow(results, style);
    if (absolutes.isNotEmpty) {
      box = CssAbsoluteLayer(
        insets: _insets(style),
        children: [box, ...absolutes],
      );
    }
    final width = style.width;
    (fixed ? _layers.first : _layers.last).add(
      CssAbsoluteItem(
        offsets: offsets,
        fillsWidth: width != null && width.hasPercentage,
        ownWidth: width != null && !width.isAuto && !width.hasPercentage,
        zIndex: zIndex,
        child: box,
      ),
    );
    session.floats.notePositioned();
    return const [];
  }

  /// Whether [result] is a box a relative offset can move.
  static bool _wrappable(HtmlBuildResult result) => switch (result) {
    BlockResult() || FloatResult() => true,
    PercentInlineBlockResult() => false,
    ColumnResult() => true,
    InlineResult(:final span) => span is WidgetSpan,
  };

  /// [result] with its box wrapped by [wrap].
  static HtmlBuildResult _wrapResult(
    HtmlBuildResult result,
    Widget Function(Widget) wrap,
  ) {
    switch (result) {
      case BlockResult():
        if (identical(result.box, result.widget)) {
          return BlockResult(
            wrap(result.widget),
            clears: result.clears,
            clearSide: result.clearSide,
          );
        }
        return BlockResult.collapsible(
          wrap(result.box),
          margins: result.margins,
          clears: result.clears,
          clearSide: result.clearSide,
        );
      case FloatResult():
        return FloatResult(wrap(result.widget), result.side);
      case FloatColumnResult():
        return FloatColumnResult(
          wrap(result.widget),
          float: result.float!,
          floatWidth: result.floatWidth,
          widthFactor: result.widthFactor,
          extraWidth: result.extraWidth,
          marginTop: result.marginTop,
          marginBottom: result.marginBottom,
          clear: result.clear,
        );
      case PercentInlineBlockResult():
        return result;
      case ColumnResult():
        return ColumnResult(
          wrap(result.widget),
          result.percent,
          float: result.float,
          floatWidth: result.floatWidth,
          exactFloat: result.exactFloat,
          clear: result.clear,
          verticalAlign: result.verticalAlign,
          percentIsEstimate: result.percentIsEstimate,
        );
      case InlineBlockResult(:final span):
        // The offset moves the box as aligned (its `vertical-align` and
        // baseline stay those of the box).
        final placeholder = span as WidgetSpan;
        return InlineBlockResult.aligned(
          WidgetSpan(
            alignment: placeholder.alignment,
            baseline: placeholder.baseline,
            style: placeholder.style,
            child: wrap(placeholder.child),
          ),
        );
      case InlineResult(:final span):
        if (span is! WidgetSpan) return result;
        return InlineResult(
          WidgetSpan(
            alignment: span.alignment,
            baseline: span.baseline,
            style: span.style,
            child: wrap(span.child),
          ),
          isWhitespaceOnly: result.isWhitespaceOnly,
        );
    }
  }

  /// The offsets `top`, `right`, `bottom`, `left` (or the `inset`
  /// shorthand) in [declarations].
  CssBoxOffsets _offsets(Map<String, String> declarations, HtmlStyle style) {
    CssLength? side(String? raw) {
      if (raw == null) return null;
      final length = CssLength.tryParse(raw.trim(), allowUnitless: false);
      return length == null || length.isAuto ? null : length;
    }

    final inset = declarations['inset']?.trim().split(RegExp(r'\s+'));
    String? fromInset(int index) {
      if (inset == null || inset.isEmpty || inset.first.isEmpty) return null;
      return switch (inset.length) {
        1 => inset[0],
        2 => inset[index % 2],
        3 => inset[index == 3 ? 1 : index],
        _ => inset[index],
      };
    }

    return CssBoxOffsets(
      top: side(declarations['top'] ?? fromInset(0)),
      right: side(declarations['right'] ?? fromInset(1)),
      bottom: side(declarations['bottom'] ?? fromInset(2)),
      left: side(declarations['left'] ?? fromInset(3)),
      fontSize: style.resolvedFontSize,
      rootFontSize: session.rootStyle.resolvedFontSize,
    );
  }

  static int? _zIndex(String? raw) {
    if (raw == null) return null;
    return int.tryParse(raw.trim());
  }

  /// Where the padding box of a box with [style] starts inside the box a
  /// relative or absolute element builds (horizontal margins and borders).
  EdgeInsets _insets(HtmlStyle style) {
    double px(CssLength? length) {
      if (length == null || length.isAuto || length.hasPercentage) return 0;
      final value = length.resolve(
        fontSize: style.resolvedFontSize,
        rootFontSize: session.rootStyle.resolvedFontSize,
      );
      return value != null && value.isFinite ? math.max(0.0, value) : 0;
    }

    double border(CssBorderSide? side) =>
        side == null ||
            side.style.isNone ||
            !side.width.isFinite ||
            side.width <= 0
        ? 0
        : side.width;
    final borders = style.borders;
    return EdgeInsets.fromLTRB(
      px(style.margin?.left) + border(borders?.left),
      border(borders?.top),
      px(style.margin?.right) + border(borders?.right),
      border(borders?.bottom),
    );
  }
}
