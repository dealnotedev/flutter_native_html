import 'package:flutter/widgets.dart';
import 'package:html/dom.dart' as dom;

import '../../css/html_style.dart';
import '../element_handler.dart';
import '../html_build_result.dart';
import '../html_render_context.dart';

/// Renders `<details>` as a browser shows it before any interaction: only
/// its `<summary>` (or a "Details" label when there is none) unless the
/// `open` attribute is present, in which case the content follows the
/// summary. The summary starts with the disclosure triangle (`▸` closed,
/// `▾` open) unless the author's CSS gives it another `display` or a
/// `list-style` of `none`.
///
/// The rendering is static. A host that wants an expandable disclosure can
/// register its own handler for `details` in `HtmlRenderConfig.handlers`.
class DetailsHandler extends HtmlElementHandler {
  const DetailsHandler();

  /// The label a browser shows for a `<details>` without a `<summary>`.
  static const String defaultSummary = 'Details';

  @override
  Set<String> get tags => const {'details'};

  @override
  List<HtmlBuildResult> build(dom.Element element, HtmlRenderContext context) {
    final builder = context.builder;
    final open = element.attributes.containsKey('open');
    final summary = element.children
        .where((child) => (child.localName ?? '').toLowerCase() == 'summary')
        .firstOrNull;

    List<HtmlBuildResult> content() => [
      ..._summary(summary, open, context),
      if (open)
        ...builder.buildNodes(
          element.nodes.where((node) => !identical(node, summary)),
          context.childInherited,
        ),
    ];

    final results = builder.canNestBox ? builder.nestBox(content) : content();
    return [
      BlockResult(context.decorate(builder.flow(results, context.style))),
    ];
  }

  List<HtmlBuildResult> _summary(
    dom.Element? summary,
    bool open,
    HtmlRenderContext details,
  ) {
    final builder = details.builder;
    final summaryContext = summary == null
        ? details
        : builder.contextFor(summary, details.childInherited);
    final style = summaryContext.style;
    if (summary != null && style.display == CssDisplay.none) return const [];
    var marker = true;
    if (summary != null) {
      final display = builder.displayKeywordFor(summary);
      final listStyle = [
        builder.authoredValueFor(summary, 'list-style-type'),
        ...?builder.authoredValueFor(summary, 'list-style')?.split(' '),
      ];
      marker =
          (display == null || display == 'list-item') &&
          !listStyle.contains('none');
    }
    final children = <HtmlBuildResult>[
      if (marker)
        InlineResult(
          TextSpan(text: open ? '▾ ' : '▸ ', style: style.toTextStyle()),
        ),
      if (summary == null)
        InlineResult(
          TextSpan(
            text: defaultSummary,
            style: details.childInherited.toTextStyle(),
          ),
        )
      else
        ...builder.buildChildNodes(summary, summaryContext.childInherited),
    ];
    final flowed = builder.flow(children, style);
    return [
      BlockResult(summary == null ? flowed : summaryContext.decorate(flowed)),
    ];
  }
}
