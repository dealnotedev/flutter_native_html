import 'package:flutter/widgets.dart';
import 'package:html/dom.dart' as dom;

import '../../css/html_style.dart';
import '../html_build_result.dart';
import '../html_render_context.dart';
import 'build_session.dart';
import 'float_layout.dart';
import 'inline_flow.dart';
import 'paragraph_builder.dart';
import 'predicates.dart';

/// Block boxes and the vertical flow of a block's content: runs of inline
/// results become paragraphs, block results stack, and columns and floats
/// share rows ([FlowFloats]).
class BlockFlow {
  BlockFlow(this.session);

  final BuildSession session;

  static const _headings = {'h1', 'h2', 'h3', 'h4', 'h5', 'h6'};

  /// A `display:block` element without a handler.
  List<HtmlBuildResult> buildBlockElement(
    dom.Element element,
    HtmlRenderContext ctx,
  ) {
    final results = session.walk.buildBoxChildren(
      element,
      ctx,
      boxed: !isBareBox(ctx.style),
    );
    // A bare wrapper around one narrow floated table (Constant Contact's
    // `<div><table align="left">image</table></div>` before the text
    // block) passes the float on, so the next block wraps beside it.
    final clear = session.resolver
        .computedDeclarationsFor(element)['clear']
        ?.trim()
        .toLowerCase();
    final clears = clear == 'both' || clear == 'left' || clear == 'right';
    final content = results
        .where((r) => r is! InlineResult || !r.isWhitespaceOnly)
        .toList();
    // A clearing wrapper must stay a block: it starts below the floats
    // before it, so its own float cannot join their row.
    if (!clears &&
        content.length == 1 &&
        content.single is ColumnResult &&
        session.floats.isNarrowFloat(content.single as ColumnResult) &&
        isBareBox(ctx.style)) {
      return content;
    }
    return [
      BlockResult(blockFromResults(element, ctx, results), clears: clears),
    ];
  }

  /// Flows an element's children into a block widget and applies its box
  /// decoration.
  Widget buildBlock(dom.Element element, HtmlRenderContext ctx) {
    final results = session.walk.buildBoxChildren(
      element,
      ctx,
      boxed: !isBareBox(ctx.style),
    );
    return blockFromResults(element, ctx, results);
  }

  /// The block of [element] around its already built [results].
  Widget blockFromResults(
    dom.Element element,
    HtmlRenderContext ctx,
    List<HtmlBuildResult> results,
  ) {
    final content = flow(results, ctx.style);
    var result = session.boxes.decorate(content, ctx.style);
    final tag = (element.localName ?? '').toLowerCase();
    if (_headings.contains(tag)) {
      result = Semantics(header: true, child: result);
    }
    return result;
  }

  /// Lays a result list out vertically: runs of inline spans become rich-text
  /// paragraphs; block results are emitted as siblings.
  /// A single inline run can use [TextWidthBasis.longestLine] to shrink during
  /// paragraph layout without an additional intrinsic-width parent.
  Widget flow(
    List<HtmlBuildResult> results,
    HtmlStyle containerStyle, {
    TextWidthBasis textWidthBasis = TextWidthBasis.parent,
  }) {
    final out = FlowFloats(session.floats, containerStyle);
    final paragraphs = ParagraphAssembler(
      session,
      containerStyle,
      textWidthBasis: textWidthBasis,
    );
    final buffer = <InlineResult>[];

    void flushInline() {
      final paragraph = paragraphs.build(buffer);
      if (paragraph != null) {
        out.add(out.withFloats(paragraph));
      } else if (out.hasFloats) {
        out.add(out.withFloats(const SizedBox.shrink()));
      }
      buffer.clear();
    }

    for (final result in joinMixedInlineBlocks(results)) {
      switch (result) {
        case InlineResult():
          // Whitespace between columns (source newlines) must not break the run.
          if (result.isWhitespaceOnly && out.hasColumns && buffer.isEmpty) {
            break;
          }
          final float = out.loneFloat();
          if (float != null && !result.isWhitespaceOnly) out.startFloat(float);
          out.flushColumns();
          buffer.add(result);
        case ColumnResult():
          flushInline();
          out.endFloat();
          out.addColumn(result);
        case FloatResult():
          out.flushColumns();
          out.addFloat(result);
        case BlockResult(:final widget, :final clears):
          if (clears) {
            flushInline();
            out.flushColumns();
            out.endFloat();
            out.addToBlock(widget);
            break;
          }
          final float = out.loneFloat();
          if (float != null &&
              !out.hasFloats &&
              buffer.every((r) => r.isWhitespaceOnly)) {
            buffer.clear();
            out.startFloat(float);
            out.add(widget);
            break;
          }
          flushInline();
          out.flushColumns();
          out.add(widget);
      }
    }
    flushInline();
    out.flushColumns();
    out.endFloat();

    final children = out.children;
    if (children.isEmpty) return const SizedBox.shrink();
    if (children.length == 1) return children.first;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: children,
    );
  }
}
