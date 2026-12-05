import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:html/dom.dart' as dom;

import '../../accessibility/paragraph_semantics.dart';
import '../../css/css_length.dart';
import '../../css/css_values.dart' show CssSizingKeyword;
import '../../css/html_style.dart';
import '../html_build_result.dart';
import '../html_render_context.dart';
import '../layout/block_column.dart';
import '../layout/final_line_break_trim.dart';
import '../layout/float_flow.dart';
import '../layout/float_text_wrap.dart';
import '../layout/inline_vertical_align.dart' show CssLineRelativeBoxes;
import '../layout/inline_box_fragments.dart' show InlineBoxDecorations;
import '../layout/intrinsic_sizing.dart';
import '../layout/paragraph_min_width.dart';
import '../layout/percent_boxes.dart' show PercentMathSides;
import '../layout/shifted_text.dart' show ShiftedTextOverlay;
import '../layout/vertical_align_box.dart';
import '../text_wrapping.dart' show CopyAsTextSpan, SoftBreakSelection;
import 'block_flow.dart';
import 'build_session.dart';
import 'inline_flow.dart' show joinMixedInlineBlocks;
import 'margin_collapse.dart';
import 'paragraph_builder.dart';
import 'predicates.dart';

/// A CSS float placed in the float flow of its block: a float of a fixed
/// width ([floatWidth], margins included), of a percentage of the flow's
/// width ([widthFactor] plus [extraWidth] px), or with neither sized to its
/// content (shrink-to-fit). [marginTop] and [marginBottom] are its vertical
/// margins, which may be negative.
class FloatColumnResult extends ColumnResult {
  /// Creates the float.
  const FloatColumnResult(
    Widget widget, {
    required String super.float,
    super.floatWidth,
    this.widthFactor,
    this.extraWidth = 0,
    this.marginTop = 0,
    this.marginBottom = 0,
    this.flowMargins,
    super.clear,
  }) : super(widget, 100, exactFloat: true);

  /// The float's width as a fraction of its containing block's width.
  final double? widthFactor;

  /// Fixed px added to a [widthFactor] width.
  final double extraWidth;

  /// The float's top margin.
  final double marginTop;

  /// The float's bottom margin.
  final double marginBottom;

  /// Margins of a float laid out against the full containing block width.
  final PercentMathSides? flowMargins;

  /// Replaces the box of the float without changing its placement.
  FloatColumnResult withWidget(Widget box) => FloatColumnResult(
    box,
    float: float!,
    floatWidth: floatWidth,
    widthFactor: widthFactor,
    extraWidth: extraWidth,
    marginTop: marginTop,
    marginBottom: marginBottom,
    flowMargins: flowMargins,
    clear: clear,
  );
}

/// CSS floats and the column rows of percent-width inline-blocks and legacy
/// `align` float tables.
///
/// Once a float is built, every block of the document flows its content
/// into a [FloatFlow] ([flowContent]): the floats take part in the flow of
/// the block that contains them and of the blocks after it up to the
/// nearest formatting root, the paragraphs beside them wrap around them
/// line by line ([FloatWrapText]), and the boxes that must not overlap
/// them move beside or below them. A document without floats keeps plain
/// columns.
class FloatLayout {
  FloatLayout(this.session);

  final BuildSession session;

  bool _floatsSeen = false;

  /// Whether a float was built: from then on the flows are float flows.
  bool get floatMode => _floatsSeen;

  /// Notes a positioned box: the flows after it are float flows, which
  /// paint positioned boxes over the others in `z-index` order.
  void notePositioned() => _floatsSeen = true;

  /// Notes the floats among [results] (built before the flow that places
  /// them runs).
  void noteFloats(List<HtmlBuildResult> results) {
    if (_floatsSeen) return;
    for (final result in results) {
      if (result is FloatResult ||
          (result is ColumnResult && result.float != null)) {
        _floatsSeen = true;
        return;
      }
    }
  }

  /// A floated element without a handler. [wrapContent] wraps the
  /// float's content inside its box (a floated list item's marker beside
  /// it), [wrapBox] its box (a link), and [children] changes its built
  /// children (an inside marker before them).
  List<HtmlBuildResult> buildFloatElement(
    dom.Element element,
    HtmlRenderContext ctx, {
    Widget Function(Widget content)? wrapContent,
    Widget Function(Widget box)? wrapBox,
    List<HtmlBuildResult> Function(List<HtmlBuildResult> results)? children,
  }) {
    List<HtmlBuildResult> built(List<HtmlBuildResult> results) =>
        children == null ? results : children(results);
    // `width: min-content | max-content` takes that width of its content,
    // `stretch` (`-webkit-fill-available`) the whole line less its
    // margins; lengths of the other widths are resolved with the keyword
    // (`width:40px; min-width:max-content`), so the box is built without
    // them.
    final sizes = CssIntrinsicSizes.forBox(
      session.resolver.computedDeclarationsFor(element),
      ctx.style,
      rootFontSize: session.rootStyle.resolvedFontSize,
    );
    final style = sizes == null
        ? ctx.style
        : CssIntrinsicSizes.withoutWidths(ctx.style);
    final width = style.width;
    if ((width == null || width.isAuto) && !session.canNestBox) {
      // Past the box budget a float flows with the content around it.
      return session.walk.buildChildNodes(element, ctx.childInherited);
    }
    final side = style.float!;
    final clear = session.resolver
        .computedDeclarationsFor(element)['clear']
        ?.trim()
        .toLowerCase();
    if (width == null || width.isAuto) {
      // Shrink-to-fit: the float takes its content's width, up to the
      // line, or the width [sizes] give it.
      Widget box = session.boxes.decorate(
        _wrapped(
          session.blocks.flow(
            session.nestBox(
              () => built(
                session.flex.buildFlexChildren(
                      element,
                      ctx,
                      shrinkWrap: true,
                    ) ??
                    session.walk.buildChildNodes(element, ctx.childInherited),
              ),
            ),
            style,
          ),
          wrapContent,
        ),
        style,
        inline: true,
      );
      if (sizes != null) {
        box = CssIntrinsicWidth(sizes: sizes, block: false, child: box);
      }
      return [
        FloatColumnResult(
          _wrapped(box, wrapBox),
          float: side,
          widthFactor: sizes?.width == CssSizingKeyword.stretch ? 1 : null,
          clear: clear,
        ),
      ];
    }
    final outer = _outerWidth(style);
    if (outer != null) {
      // A float of a fixed width: the blocks after it flow beside it while
      // there is room, and it does not separate the margins of the blocks
      // around it.
      final block = session.blocks.flowBlock(
        element,
        style,
        built(_boxChildren(element, ctx)),
        formattingRoot: ctx.formattingRoot,
        wrapContent: wrapContent,
      );
      final (box, top, bottom) = _verticalMargins(block);
      return [
        FloatColumnResult(
          FillWidth(
            child: Align(
              alignment: side == 'right'
                  ? Alignment.topRight
                  : Alignment.topLeft,
              heightFactor: 1,
              child: _wrapped(box, wrapBox),
            ),
          ),
          float: side,
          floatWidth: outer,
          marginTop: top,
          marginBottom: bottom,
          clear: clear,
        ),
      ];
    }
    if (width.unit == CssLengthUnit.percent && width.value > 0) {
      // A percentage of the containing block: the float flow gives it that
      // share of the line, so its box fills the share.
      final full = style.merge(
        const HtmlStyle(width: CssLength(100, CssLengthUnit.percent)),
      );
      final block = session.blocks.flowBlock(
        element,
        full,
        built(_boxChildren(element, ctx)),
        formattingRoot: ctx.formattingRoot,
        wrapContent: wrapContent,
      );
      final (box, top, bottom) = _verticalMargins(block);
      return [
        FloatColumnResult(
          _wrapped(box, wrapBox),
          float: side,
          widthFactor: width.value / 100,
          extraWidth: _horizontalExtras(style),
          marginTop: top,
          marginBottom: bottom,
          clear: clear,
        ),
      ];
    }
    return [
      BlockResult(_wrapped(session.blocks.buildBlock(element, ctx), wrapBox)),
    ];
  }

  /// The children of the floated [element] inside its box of a definite
  /// width: one block laying them out as flex items when it is a flex
  /// container, its child nodes otherwise.
  List<HtmlBuildResult> _boxChildren(
    dom.Element element,
    HtmlRenderContext ctx,
  ) =>
      session.flex.buildFlexChildren(element, ctx, shrinkWrap: false) ??
      session.walk.buildBoxChildren(element, ctx, boxed: !isBareBox(ctx.style));

  static Widget _wrapped(Widget content, Widget Function(Widget)? wrap) =>
      wrap == null ? content : wrap(content);

  /// A floated image [box] on [side]: [width] px wide, [widthFactor] of the
  /// line, or its own width. When [flowMargins] is set, the flow gives [box]
  /// the containing width and places its margins outside it.
  HtmlBuildResult floatedImage(
    Widget box,
    String side, {
    double? width,
    double? widthFactor,
    double extraWidth = 0,
    PercentMathSides? flowMargins,
  }) => FloatColumnResult(
    box,
    float: side,
    floatWidth: widthFactor == null ? width : null,
    widthFactor: widthFactor,
    extraWidth: extraWidth,
    flowMargins: flowMargins,
  );

  /// The box of [block] for a float, and its fixed vertical margins (a
  /// margin with a percentage stays in the box).
  static (Widget, double, double) _verticalMargins(BlockResult block) {
    final margins = block.margins;
    if (margins.collapsesThrough ||
        margins.top.dependsOnWidth ||
        margins.bottom.dependsOnWidth) {
      return (block.widget, 0, 0);
    }
    return (block.box, margins.top.size, margins.bottom.size);
  }

  double _px(CssLength? length, HtmlStyle style) {
    if (length == null || length.isAuto || length.hasPercentage) return 0;
    final value = length.resolve(
      fontSize: style.resolvedFontSize,
      rootFontSize: session.rootStyle.resolvedFontSize,
    );
    return value != null && value.isFinite ? value : 0;
  }

  static double _border(CssBorderSide? side) =>
      side == null ||
          side.style.isNone ||
          !side.width.isFinite ||
          side.width <= 0
      ? 0
      : side.width;

  /// The px a box with [style] adds to its `width`: horizontal padding and
  /// borders (content-box sizing) and margins.
  double _horizontalExtras(HtmlStyle style) {
    final box = style.boxSizing == CssBoxSizing.borderBox
        ? 0.0
        : _px(style.padding?.left, style).clamp(0.0, double.infinity) +
              _px(style.padding?.right, style).clamp(0.0, double.infinity) +
              _border(style.borders?.left) +
              _border(style.borders?.right);
    return box +
        _px(style.margin?.left, style) +
        _px(style.margin?.right, style);
  }

  /// The margin-box width of a float with a px [style] width, or null.
  double? _outerWidth(HtmlStyle style) {
    final width = style.width;
    if (width == null || width.isAuto || width.hasPercentage) return null;
    final px = width.resolve(
      fontSize: style.resolvedFontSize,
      rootFontSize: session.rootStyle.resolvedFontSize,
    );
    if (px == null || !px.isFinite || px <= 0) return null;
    double positive(CssLength? length) =>
        _px(length, style).clamp(0.0, double.infinity);
    final box = style.boxSizing == CssBoxSizing.borderBox
        ? 0.0
        : positive(style.padding?.left) +
              positive(style.padding?.right) +
              _border(style.borders?.left) +
              _border(style.borders?.right);
    // A negative margin makes the float's margin box narrower than its box
    // (the box moves out over the edge).
    return math.max(
      0.0,
      px +
          box +
          _px(style.margin?.left, style) +
          _px(style.margin?.right, style),
    );
  }

  /// A float column the content after it flows beside: a CSS float, a
  /// floated table (`<table align="left">`, `float:left`) or a legacy
  /// float table of a percentage width.
  bool isFloatable(ColumnResult column) {
    if (column.float == null) return false;
    if (column is FloatColumnResult) return true;
    final width = column.floatWidth;
    if (width == null) return column.percent > 0 && column.percent < 100;
    return width > 0;
  }

  /// The [FloatFlowItem] that places [result], a float, in a float flow.
  Widget floatItem(HtmlBuildResult result, {bool anchored = false}) =>
      switch (result) {
        FloatColumnResult() => FloatFlowItem(
          anchored: anchored,
          float: result.float,
          width: result.floatWidth,
          widthFactor: result.widthFactor,
          extraWidth: result.extraWidth,
          marginTop: result.marginTop,
          marginBottom: result.marginBottom,
          flowMargins: result.flowMargins,
          clear: FloatClear.parse(result.clear),
          child: result.widget,
        ),
        // A floated table takes its own (shrink-to-fit) width, or its
        // percentage of the line; its column estimate only serves rows.
        ColumnResult() => FloatFlowItem(
          anchored: anchored,
          float: result.float,
          width: result.exactFloat ? result.floatWidth : null,
          widthFactor: result.floatWidth == null && !result.percentIsEstimate
              ? result.percent / 100
              : null,
          clear: FloatClear.parse(result.clear),
          child: result.widget,
        ),
        FloatResult() => FloatFlowItem(
          anchored: anchored,
          float: result.side,
          child: result.widget,
        ),
        _ => throw ArgumentError.value(result, 'result', 'not a float'),
      };

  /// [paragraph], as built by a [ParagraphAssembler], with its lines
  /// wrapping around the floats beside it; unchanged when its text cannot
  /// be split (tab stops, a first-line or hanging `text-indent` that moves
  /// the lines, blank lines).
  static Widget wrappingParagraph(Widget paragraph) {
    // The one-line label of a paragraph with boxes of text stays around
    // its runs of lines.
    if (paragraph is Semantics &&
        paragraph.excludeSemantics &&
        paragraph.child != null) {
      final wrapped = wrappingParagraph(paragraph.child!);
      return identical(wrapped, paragraph.child)
          ? paragraph
          : Semantics.fromProperties(
              properties: paragraph.properties,
              excludeSemantics: true,
              child: wrapped,
            );
    }
    Widget? node = paragraph;
    var softBreaks = false;
    var inlineBoxes = false;
    var lineRelative = false;
    var shifted = false;
    if (node is ParagraphMinWidth) node = node.child;
    if (node is SoftBreakSelection) {
      softBreaks = true;
      node = node.child;
    }
    if (node is ParagraphMinWidth) node = node.child;
    // Each run of lines draws the fragments of the inline boxes it holds.
    if (node is InlineBoxDecorations) {
      inlineBoxes = true;
      node = node.child;
    }
    // Each run of lines aligns its top and bottom boxes with its lines.
    if (node is CssLineRelativeBoxes) {
      lineRelative = true;
      node = node.child;
    }
    // The run of lines that ends with the final forced break ends with
    // its last line of text too.
    var finalBreak = false;
    if (node is FinalLineBreakTrim) {
      finalBreak = true;
      node = node.child;
    }
    // Each run of lines draws the shifted text it holds.
    if (node is ShiftedTextOverlay) {
      shifted = true;
      node = node.child;
    }
    if (node is HtmlParagraphSemantics) node = node.child;
    if (node is! Text) return paragraph;
    return FloatWrapText(
      paragraph: paragraph,
      text: node,
      trimsFinalBreak: finalBreak,
      wrapSegment:
          softBreaks || inlineBoxes || lineRelative || shifted || finalBreak
          ? _segmentWrapper(
              softBreaks: softBreaks,
              inlineBoxes: inlineBoxes,
              lineRelative: lineRelative,
              shifted: shifted,
              finalBreak: finalBreak,
            )
          : null,
    );
  }

  /// Wraps a run of a paragraph's lines in the helpers the paragraph had,
  /// in the same order. Static, so the closure captures only the flags.
  static Widget Function(Widget segment) _segmentWrapper({
    required bool softBreaks,
    required bool inlineBoxes,
    required bool lineRelative,
    required bool shifted,
    required bool finalBreak,
  }) => (segment) {
    var wrapped = shifted ? ShiftedTextOverlay(child: segment) : segment;
    // Only the run that holds the final break ends with one.
    if (finalBreak) wrapped = FinalLineBreakTrim(child: wrapped);
    if (lineRelative) wrapped = CssLineRelativeBoxes(child: wrapped);
    if (inlineBoxes) wrapped = InlineBoxDecorations(child: wrapped);
    if (softBreaks) wrapped = SoftBreakSelection(child: wrapped);
    return wrapped;
  };

  /// Flows [results] top to bottom into a float flow, collapsing the
  /// margins between the blocks; the margins at the run's edges are left
  /// to the caller (see [BlockFlow.flowContent]).
  ///
  /// A float is placed after the margin of the block before it, which
  /// still collapses with the margin of the block after it; a float met in
  /// a line of text is placed at that line's top.
  FlowedContent flowContent(
    List<HtmlBuildResult> results,
    HtmlStyle containerStyle, {
    TextWidthBasis textWidthBasis = TextWidthBasis.parent,
  }) {
    final out = FlowFloats(containerStyle);
    final paragraphs = ParagraphAssembler(
      session,
      containerStyle,
      textWidthBasis: textWidthBasis,
    );
    final margins = MarginRun();
    final buffer = <InlineResult>[];
    // Floats met inside the current run of inline content: anchored in
    // its text (a [floatAnchorMark] where each was met), they are placed
    // on the line that holds their anchor.
    final queued = <HtmlBuildResult>[];
    // The margin placed before a float, which the margin of the next box
    // collapses with.
    HtmlCollapsedMargin? ahead;
    // Whether a float was placed in this run.
    var floated = false;

    void space(HtmlCollapsedMargin gap) {
      if (gap.dependsOnWidth || gap.size < 0) {
        out.add(CssMarginGap(gap));
      } else if (gap.size > 0) {
        out.add(SizedBox(height: gap.size));
      }
    }

    // The space [collapsed] adds to [placed], a margin already placed.
    void extraSpace(HtmlCollapsedMargin collapsed, HtmlCollapsedMargin placed) {
      if (collapsed.dependsOnWidth || placed.dependsOnWidth) {
        out.add(CssMarginGap(collapsed, less: placed));
        return;
      }
      final extra = collapsed.size - placed.size;
      if (extra > 0) {
        out.add(SizedBox(height: extra));
      } else if (extra < 0) {
        out.add(CssMarginGap(HtmlCollapsedMargin(extra)));
      }
    }

    // The margin before a box whose top margin is [top].
    void placeBefore(HtmlCollapsedMargin top) {
      final collapsed = margins.place(top);
      final placed = ahead;
      ahead = null;
      if (placed == null) {
        space(collapsed);
      } else {
        extraSpace(collapsed, placed);
      }
    }

    // A line box or a row of columns: margins do not collapse across it.
    void placeContent() {
      placeBefore(HtmlCollapsedMargin.zero);
      margins.after();
    }

    void placeFloat(Widget item) {
      floated = true;
      // A float starts below the margin of the box before it.
      if (ahead == null && !margins.isEmpty) {
        ahead = margins.pending;
        space(ahead!);
      }
      out.add(item);
    }

    void placeBlock(BlockResult block) {
      final m = block.margins;
      // The first block of the run, clearing the floats before it: its
      // top margin would collapse with its parent's, which puts its border
      // edge above the floats' bottom, so it gets clearance instead (CSS
      // 2.1 §9.5.2). Its border edge is then at the floats' bottom however
      // large the margin (the clearance may be negative), and the margin no
      // longer collapses with the parent's.
      final cleared =
          block.clears && floated && margins.isEmpty && !m.collapsesThrough;
      if (cleared) margins.start();
      if (m.collapsesThrough) {
        margins.through(m.top);
      } else {
        placeBefore(cleared ? HtmlCollapsedMargin.zero : m.top);
        margins.after(m.bottom);
      }
      final clear = block.clears
          ? FloatClear.parse(block.clearSide ?? 'both')
          : FloatClear.none;
      out.add(
        clear == FloatClear.none
            ? block.box
            : FloatFlowItem(clear: clear, child: block.box),
      );
    }

    bool empty(InlineResult result) =>
        result.isWhitespaceOnly || !hasInlineContent(result.span);

    void flushInline() {
      final paragraph = paragraphs.build(buffer);
      if (paragraph != null) {
        placeContent();
        if (queued.isNotEmpty) floated = true;
        out.add(wrappingParagraph(paragraph));
        for (final float in queued) {
          out.add(floatItem(float, anchored: true));
        }
      } else {
        for (final float in queued) {
          placeFloat(floatItem(float));
        }
      }
      queued.clear();
      buffer.clear();
    }

    void flushColumns() {
      if (out.hasColumns) placeContent();
      out.flushColumns();
    }

    for (final result in joinMixedInlineBlocks(results)) {
      final isFloat =
          result is FloatResult ||
          (result is ColumnResult && isFloatable(result));
      if (isFloat) {
        if (buffer.any((r) => !empty(r)) && !_endsWithForcedBreak(buffer)) {
          buffer.add(InlineResult(_floatAnchor));
          queued.add(result);
          continue;
        }
        final item = floatItem(result);
        if (buffer.isNotEmpty) {
          // A float right after a line break (`text<br><img align=right>`)
          // is placed at the top of the next line: the text before it ends
          // there anyway, so it is a paragraph of its own and the text
          // after it wraps beside the float from its first line.
          flushInline();
          paragraphs.noteBlock();
          placeFloat(item);
        } else {
          flushColumns();
          placeFloat(item);
        }
        continue;
      }
      switch (result) {
        case InlineResult():
          // Whitespace between columns (source newlines), or an empty
          // inline element, must not break the run.
          if (empty(result) && out.hasColumns && buffer.isEmpty) break;
          flushColumns();
          buffer.add(result);
        case ColumnResult():
          flushInline();
          // The text after a block does not start the block's first line
          // (`text-indent`); a float does not end it.
          paragraphs.noteBlock();
          if (result.float == null) placeContent();
          out.addColumn(result);
        case FloatResult():
          break;
        case BlockResult():
          flushInline();
          flushColumns();
          paragraphs.noteBlock();
          placeBlock(result);
      }
    }
    flushInline();
    flushColumns();
    return _FloatFlowedContent(out.children, margins);
  }
}

/// Where a float was met in a line of text ([FloatFlowItem.anchored]): an
/// invisible character that is not copied or read.
const _floatAnchor = CopyAsTextSpan(
  text: floatAnchorMark,
  copyText: '',
  silent: true,
);

/// Whether the inline content [buffer] ends with a forced line break
/// (`<br>` or a preserved newline), white space after it aside.
bool _endsWithForcedBreak(List<InlineResult> buffer) {
  for (var i = buffer.length - 1; i >= 0; i--) {
    final text = buffer[i].span.toPlainText(includeSemanticsLabels: false);
    for (var j = text.length - 1; j >= 0; j--) {
      final unit = text.codeUnitAt(j);
      if (unit == 0x0a) return true;
      // Spaces and tabs after the break collapse at the line start.
      if (unit != 0x20 && unit != 0x09) return false;
    }
  }
  return false;
}

/// A run of flowed content laid out as a [FloatFlow].
class _FloatFlowedContent extends FlowedContent {
  _FloatFlowedContent(super.children, super.margins);

  @override
  Widget widget({required bool top, required bool bottom}) {
    final HtmlCollapsedMargin before;
    final HtmlCollapsedMargin after;
    if (margins.isEmpty) {
      before = top && bottom ? margins.leading : HtmlCollapsedMargin.zero;
      after = HtmlCollapsedMargin.zero;
    } else {
      before = top ? margins.leading : HtmlCollapsedMargin.zero;
      after = bottom ? margins.trailing : HtmlCollapsedMargin.zero;
    }
    return floatFlowOf(children, before: before, after: after);
  }
}

/// [children], a run of a float flow, as one widget with the margins
/// [before] and [after] drawn inside it.
///
/// The margins are part of the flow: the box ends at the lower of its last
/// margin and its floats (and the floats its blocks carry), and floats
/// before the first block sit above that block's margin. A negative margin
/// at an edge moves the content over it.
Widget floatFlowOf(
  List<Widget> children, {
  HtmlCollapsedMargin before = HtmlCollapsedMargin.zero,
  HtmlCollapsedMargin after = HtmlCollapsedMargin.zero,
}) {
  Widget? spacer(HtmlCollapsedMargin margin) {
    if (margin.isZero) return null;
    if (margin.dependsOnWidth || margin.size < 0) return CssMarginGap(margin);
    return margin.size > 0 ? SizedBox(height: margin.size) : null;
  }

  bool isFloat(Widget child) => child is FloatFlowItem && child.float != null;
  final items = [...children];
  if (spacer(before) case final leading?) {
    final first = items.indexWhere((child) => !isFloat(child));
    items.insert(first < 0 ? items.length : first, leading);
  }
  if (spacer(after) case final trailing?) items.add(trailing);
  if (items.isEmpty) return const SizedBox.shrink();
  // One block takes part in the flow around it by itself.
  if (items.length == 1 && items.single is! FloatFlowItem) return items.single;
  return FloatFlow.column(children: items);
}

/// The widgets of one block's flow and its runs of columns.
///
/// A run of percent-width inline-block columns (MJML `mj-column-per-N`) is
/// laid out side by side in a [Row] when the widths fit (sum <= ~100%), or
/// stacked when they don't (each is 100% on a narrow layout); legacy float
/// tables too wide to float share a row when they fit.
class FlowFloats {
  FlowFloats(this.containerStyle);

  /// The style of the block being flowed.
  final HtmlStyle containerStyle;

  /// The block's widgets, top to bottom.
  final List<Widget> children = [];

  final _columns = <ColumnResult>[];

  /// Adds [widget] to the block.
  void add(Widget widget) => children.add(widget);

  /// Whether a run of columns is pending.
  bool get hasColumns => _columns.isNotEmpty;

  /// Queues a column of the current column run.
  void addColumn(ColumnResult column) => _columns.add(column);

  // Share of a short column run's free space placed before it.
  static double _leadingSpace(HtmlStyle style) {
    final rtl = style.textDirection == TextDirection.rtl;
    return switch (style.effectiveTextAlign) {
      TextAlign.center => 0.5,
      TextAlign.right => 1,
      TextAlign.left => 0,
      TextAlign.end => rtl ? 0 : 1,
      _ => rtl ? 1 : 0,
    };
  }

  /// Where the inline-block [column] sits in its row: `middle` centres it
  /// and `bottom` puts it at the bottom of the row; `top`, `baseline` (a
  /// column's own line baselines are not aligned) and floats at the top.
  static CrossAxisAlignment _crossAlignment(ColumnResult column) =>
      column.float != null
      ? CrossAxisAlignment.start
      : switch (column.verticalAlign) {
          'middle' => CrossAxisAlignment.center,
          'bottom' => CrossAxisAlignment.end,
          _ => CrossAxisAlignment.start,
        };

  // One line of columns side by side; each takes its percentage as flex.
  Widget _columnRow(List<ColumnResult> line, double total) {
    final hasRightFloat = line.any((c) => c.float == 'right');
    final allFloated = line.every((c) => c.float != null);
    // Columns with the same `vertical-align` (MJML sets it on each column)
    // are aligned by the row; mixed ones each in the row's full height.
    final alignments = {for (final c in line) _crossAlignment(c)};
    final mixed = alignments.length > 1;
    Widget column(ColumnResult c) => mixed
        ? Align(
            alignment: switch (_crossAlignment(c)) {
              CrossAxisAlignment.center => Alignment.centerLeft,
              CrossAxisAlignment.end => Alignment.bottomLeft,
              _ => Alignment.topLeft,
            },
            widthFactor: 1,
            child: c.widget,
          )
        : c.widget;
    final children = _columnRowChildren(
      line,
      total,
      hasRightFloat && allFloated,
      column,
    );
    // `direction:rtl` on the container reverses the columns (the email
    // trick for "image on the right" with image-first source order).
    final direction = containerStyle.textDirection;
    return mixed
        ? IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              textDirection: direction,
              children: children,
            ),
          )
        : Row(
            crossAxisAlignment: alignments.single,
            textDirection: direction,
            children: children,
          );
  }

  /// The flexible slots of a row of columns, and the space around them.
  List<Widget> _columnRowChildren(
    List<ColumnResult> line,
    double total,
    bool floatsOnBothSides,
    Widget Function(ColumnResult column) column,
  ) => floatsOnBothSides
      ? [
          // CSS floats consume their intrinsic widths from opposite
          // sides. The flexible remainder belongs between the left
          // and right groups (e.g. three app badges floated left and
          // the final badge floated right).
          for (final c in line.where((c) => c.float != 'right'))
            Flexible(
              flex: (c.percent * 100).round().clamp(1, 100000),
              child: column(c),
            ),
          if (total < 100)
            Spacer(flex: ((100 - total) * 100).round().clamp(1, 100000)),
          for (final c in line.where((c) => c.float == 'right'))
            Flexible(
              flex: (c.percent * 100).round().clamp(1, 100000),
              child: column(c),
            ),
        ]
      : [
          // Columns narrower than the line in total keep their
          // percentages; the line's text-align places the rest.
          if (total < 99.5 && _leadingSpace(containerStyle) > 0)
            Spacer(
              flex: ((100 - total) * 100 * _leadingSpace(containerStyle))
                  .round()
                  .clamp(1, 100000),
            ),
          for (final c in line)
            Flexible(
              flex: (c.percent * 100).round().clamp(1, 100000),
              child: column(c),
            ),
          if (total < 99.5 && _leadingSpace(containerStyle) < 1)
            Spacer(
              flex: ((100 - total) * 100 * (1 - _leadingSpace(containerStyle)))
                  .round()
                  .clamp(1, 100000),
            ),
        ];

  /// Lays out the pending column run.
  void flushColumns() {
    final columns = _columns;
    if (columns.isEmpty) return;
    if (columns.length > 1 &&
        columns.first.float != null &&
        columns.every(
          (c) =>
              c.float == columns.first.float && c.floatWidth?.isFinite == true,
        )) {
      // Size floats against the space in this block. Viewport-based flex
      // estimates lose the widths of small tables inside shrink-to-fit cells.
      add(
        Wrap(
          textDirection: columns.first.float == 'right'
              ? TextDirection.rtl
              : TextDirection.ltr,
          alignment: containerStyle.effectiveTextAlign == TextAlign.center
              ? WrapAlignment.center
              : WrapAlignment.start,
          children: [
            for (final c in columns)
              SizedBox(width: c.floatWidth, child: c.widget),
          ],
        ),
      );
    } else if (columns.every((c) => c.float == null)) {
      // Inline-block columns wrap like the inline boxes they are: a line
      // takes columns until the next would overflow it (105% tolerates
      // rounded `33.34%` triples), and each keeps its own share. Their
      // boxes fill the slot their line allots, so a lone or wrapped
      // `width:60%` column must still get a row of its own.
      var line = <ColumnResult>[];
      var sum = 0.0;
      void emitLine() {
        if (line.isEmpty) return;
        add(
          line.length == 1 && sum >= 99.5
              ? line.single.widget
              : _columnRow(line, sum),
        );
        line = [];
        sum = 0;
      }

      for (final c in columns) {
        if (line.isNotEmpty && sum + c.percent > 105) emitLine();
        line.add(c);
        sum += c.percent;
      }
      emitLine();
    } else {
      // Legacy float tables (`align=left/right`): their percentages are
      // estimates, so only a run that fits shares a row.
      final total = columns.fold<double>(0, (s, c) => s + c.percent);
      if (columns.length > 1 && total <= 105) {
        add(_columnRow(columns, total));
      } else {
        for (final c in columns) {
          add(c.widget);
        }
      }
    }
    columns.clear();
  }
}
