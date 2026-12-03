import 'package:flutter/widgets.dart';
import 'package:html/dom.dart' as dom;

import '../element_handler.dart';
import '../html_build_result.dart';
import '../html_render_context.dart';
import '../text_wrapping.dart';

/// Renders `<br>` as a hard line break within the current text run. A
/// `<br clear>` (`all`, `both`, `left` or `right`, or CSS `clear`) also
/// moves the content after it below the floats before it, like a clearing
/// block.
class BreakHandler extends HtmlElementHandler {
  const BreakHandler();

  @override
  Set<String> get tags => const {'br', 'wbr'};

  @override
  List<HtmlBuildResult> build(dom.Element element, HtmlRenderContext context) {
    final wbr = (element.localName ?? '').toLowerCase() == 'wbr';
    final newline = wbr ? softBreak : '\n';
    final line = InlineResult(
      TextSpan(text: newline, style: context.style.toTextStyle()),
    );
    if (wbr) return [line];
    final clear =
        context.authoredValue('clear') ??
        switch (element.attributes['clear']?.trim().toLowerCase()) {
          'all' || 'both' => 'both',
          'left' => 'left',
          'right' => 'right',
          _ => null,
        };
    if (clear != 'both' && clear != 'left' && clear != 'right') return [line];
    return [
      line,
      BlockResult(
        const SizedBox.shrink(),
        clears: true,
        clearSide: clear == 'both' ? null : clear,
      ),
    ];
  }
}
