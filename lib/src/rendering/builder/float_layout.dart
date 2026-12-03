import 'package:flutter/widgets.dart';
import 'package:html/dom.dart' as dom;

import '../../css/css_length.dart';
import '../../css/html_style.dart';
import '../html_build_result.dart';
import '../html_render_context.dart';
import '../layout/float_flow.dart';
import '../layout/vertical_align_box.dart';
import 'build_session.dart';

/// CSS floats and the column rows of percent-width inline-blocks and legacy
/// `align` float tables.
class FloatLayout {
  FloatLayout(this.session);

  final BuildSession session;

  /// A floated element without a handler.
  ///
  /// Auto floats share the adjacent inline row. Sized columns retain their
  /// block alignment; percentage table floats use [ColumnResult] separately.
  List<HtmlBuildResult> buildFloatElement(
    dom.Element element,
    HtmlRenderContext ctx,
  ) {
    final width = ctx.style.width;
    if ((width == null || width.isAuto) && !session.canNestBox) {
      // Past the box budget a float flows with the content around it.
      return session.walk.buildChildNodes(element, ctx.childInherited);
    }
    if (width == null || width.isAuto) {
      return [
        FloatResult(
          session.boxes.decorate(
            session.blocks.flow(
              session.nestBox(
                () => session.walk.buildChildNodes(element, ctx.childInherited),
              ),
              ctx.style,
            ),
            ctx.style,
            inline: true,
          ),
          ctx.style.float!,
        ),
      ];
    }
    final outer = _outerWidth(ctx.style);
    if (outer != null) {
      // A float of a fixed width is a float column: the blocks after it
      // flow beside it while there is room, and it does not separate the
      // margins of the blocks around it.
      final side = ctx.style.float!;
      final available = session.availableWidth;
      final clear = session.resolver
          .computedDeclarationsFor(element)['clear']
          ?.trim()
          .toLowerCase();
      return [
        ColumnResult(
          FillWidth(
            child: Align(
              alignment: side == 'right'
                  ? Alignment.topRight
                  : Alignment.topLeft,
              heightFactor: 1,
              child: session.blocks.buildBlock(element, ctx),
            ),
          ),
          // The share of the line it takes in a row of columns.
          available.isFinite && available > 0
              ? (outer / available * 100).clamp(1.0, 100.0)
              : 100.0,
          float: side,
          floatWidth: outer,
          exactFloat: true,
          clear: clear,
        ),
      ];
    }
    return [BlockResult(session.blocks.buildBlock(element, ctx))];
  }

  /// The margin-box width of a float with a px [style] width, or null.
  double? _outerWidth(HtmlStyle style) {
    final width = style.width;
    if (width == null || width.isAuto || width.hasPercentage) return null;
    final fontSize = style.resolvedFontSize;
    final rootFontSize = session.rootStyle.resolvedFontSize;
    final px = width.resolve(fontSize: fontSize, rootFontSize: rootFontSize);
    if (px == null || !px.isFinite || px <= 0) return null;
    double side(CssLength? length) {
      if (length == null || length.isAuto || length.hasPercentage) return 0;
      final value = length.resolve(
        fontSize: fontSize,
        rootFontSize: rootFontSize,
      );
      return value != null && value.isFinite && value > 0 ? value : 0;
    }

    double border(CssBorderSide? side) =>
        side == null ||
            side.style.isNone ||
            !side.width.isFinite ||
            side.width <= 0
        ? 0
        : side.width;
    final box = style.boxSizing == CssBoxSizing.borderBox
        ? 0.0
        : side(style.padding?.left) +
              side(style.padding?.right) +
              border(style.borders?.left) +
              border(style.borders?.right);
    return px + box + side(style.margin?.left) + side(style.margin?.right);
  }

  /// A float column the content after it can flow beside: a CSS float of
  /// a fixed width, or a legacy float column (`<table align="left">`
  /// around an image) of known width that leaves most of the line.
  bool isFloatable(ColumnResult column) {
    final width = column.floatWidth;
    if (column.float == null || width == null || width <= 0) return false;
    return column.exactFloat ||
        !session.availableWidth.isFinite ||
        width <= session.availableWidth / 2;
  }
}

/// The floats and columns of one block's flow, and where its widgets go.
///
/// While a legacy float is open ([startFloat]) the content after it collects
/// beside it; [endFloat] closes it into a [FloatFlow]. Auto floats
/// ([addFloat]) wait for the next paragraph, which [withFloats] lays out
/// beside them.
class FlowFloats {
  FlowFloats(this._layout, this.containerStyle);

  final FloatLayout _layout;

  /// The style of the block being flowed.
  final HtmlStyle containerStyle;

  /// The block's widgets, top to bottom.
  final List<Widget> children = [];

  // While a float flow is open, the content after its floats (and the
  // CSS floats among that content) collects here and becomes a FloatFlow.
  final _floatChildren = <Widget>[];
  late List<Widget> _target = children;
  List<ColumnResult>? _openFloats;
  final _floats = <FloatResult>[];
  // A run of percent-width inline-block columns (MJML `mj-column-per-N`): lay
  // them out side by side in a Row when their widths fit (sum <= ~100%), or
  // stack them when they don't (each is 100% on a narrow layout).
  final _columns = <ColumnResult>[];

  /// Adds [widget] where the flow currently places content.
  void add(Widget widget) => _target.add(widget);

  /// Adds [widget] to the block itself, outside any open float.
  void addToBlock(Widget widget) => children.add(widget);

  /// Whether auto floats wait for the next paragraph.
  bool get hasFloats => _floats.isNotEmpty;

  /// Whether a run of columns is pending.
  bool get hasColumns => _columns.isNotEmpty;

  /// Queues an auto float for the next paragraph.
  void addFloat(FloatResult float) => _floats.add(float);

  /// Queues a column of the current column run.
  void addColumn(ColumnResult column) => _columns.add(column);

  /// [paragraph] laid out beside the pending auto floats, if any.
  Widget withFloats(Widget paragraph) {
    final floats = _floats;
    if (floats.isEmpty) return paragraph;
    if (floats.length == 1) {
      // One float (`<div style="float:right"><img width=240></div>` before
      // a paragraph): the text goes under it where it cannot fit beside,
      // instead of a word-breaking sliver for its whole length.
      final float = floats.single;
      floats.clear();
      return FloatFlow(
        right: float.side == 'right',
        children: [float.widget, paragraph],
      );
    }
    final left = floats
        .where((f) => f.side == 'left')
        .map((f) => f.widget)
        .toList();
    final right = floats
        .where((f) => f.side == 'right')
        .map((f) => f.widget)
        .toList()
        .reversed;
    final row = [...left, paragraph, ...right];
    floats.clear();
    return Table(
      textDirection: TextDirection.ltr,
      columnWidths: {
        for (var i = 0; i < row.length; i++)
          i: i == left.length
              ? const FlexColumnWidth(1)
              : const IntrinsicColumnWidth(),
      },
      defaultVerticalAlignment: TableCellVerticalAlignment.top,
      children: [TableRow(children: row)],
    );
  }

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

  // One line of columns side by side; each takes its percentage as flex.
  Widget _columnRow(List<ColumnResult> line, double total) {
    final containerStyle = this.containerStyle;
    final hasRightFloat = line.any((c) => c.float == 'right');
    final allFloated = line.every((c) => c.float != null);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      // `direction:rtl` on the container reverses the columns (the email
      // trick for "image on the right" with image-first source order).
      textDirection: containerStyle.textDirection,
      children: hasRightFloat && allFloated
          ? [
              // CSS floats consume their intrinsic widths from opposite
              // sides. The flexible remainder belongs between the left
              // and right groups (e.g. three app badges floated left and
              // the final badge floated right).
              for (final c in line.where((c) => c.float != 'right'))
                Flexible(
                  flex: (c.percent * 100).round().clamp(1, 100000),
                  child: c.widget,
                ),
              if (total < 100)
                Spacer(flex: ((100 - total) * 100).round().clamp(1, 100000)),
              for (final c in line.where((c) => c.float == 'right'))
                Flexible(
                  flex: (c.percent * 100).round().clamp(1, 100000),
                  child: c.widget,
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
                  child: c.widget,
                ),
              if (total < 99.5 && _leadingSpace(containerStyle) < 1)
                Spacer(
                  flex:
                      ((100 - total) *
                              100 *
                              (1 - _leadingSpace(containerStyle)))
                          .round()
                          .clamp(1, 100000),
                ),
            ],
    );
  }

  /// Lays out the pending column run.
  void flushColumns() {
    final columns = _columns;
    if (columns.isEmpty) return;
    if (columns.every((c) => c.exactFloat)) {
      // CSS floats with nothing after them: placed by the float flow.
      _openFloats = List.of(columns);
      columns.clear();
      endFloat();
      return;
    }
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

  /// The pending float columns the content after them flows beside, the
  /// way an `align="left"` image table lets the next text wrap around it:
  /// one narrow float column, or a run of CSS floats of fixed widths.
  List<ColumnResult>? pendingFloats() {
    if (_openFloats != null || _columns.isEmpty) return null;
    if (!_columns.every(_layout.isFloatable)) return null;
    if (_columns.length > 1 && !_columns.every((c) => c.exactFloat)) {
      return null;
    }
    return List.of(_columns);
  }

  /// Whether a float flow is open: content goes beside its floats.
  bool get floatOpen => _openFloats != null;

  /// Whether [column] floats in the open float flow, beside or below the
  /// floats and content already in it (a CSS float of a fixed width).
  bool joinsFloat(ColumnResult column) =>
      _openFloats != null && column.exactFloat && _layout.isFloatable(column);

  /// Adds [column], a float, to the open float flow.
  void floatInto(ColumnResult column) => _floatChildren.add(_floatItem(column));

  static Widget _floatItem(ColumnResult column) => FloatFlowItem(
    float: column.float,
    width: column.floatWidth,
    halfLine: !column.exactFloat,
    clear: FloatClear.parse(column.clear),
    child: column.widget,
  );

  /// Opens a float flow with [floats]: the content after them collects
  /// beside them.
  void startFloat(List<ColumnResult> floats) {
    _columns.clear();
    _openFloats = floats;
    _target = _floatChildren;
  }

  /// Closes the open float flow, if any, into a [FloatFlow] in the block.
  void endFloat() {
    final floats = _openFloats;
    if (floats == null) return;
    final content = [..._floatChildren];
    _floatChildren.clear();
    _openFloats = null;
    _target = children;
    final first = floats.first;
    children.add(
      FloatFlow(
        floatWidth: first.floatWidth,
        right: first.float == 'right',
        exactWidth: first.exactFloat,
        children: [
          // A lone float keeps the flow's own float settings.
          if (floats.length == 1 && first.clear == null)
            first.widget
          else
            _floatItem(first),
          for (final float in floats.skip(1)) _floatItem(float),
          ...content,
        ],
      ),
    );
  }
}
