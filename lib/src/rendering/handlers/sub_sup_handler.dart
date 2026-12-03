import 'package:flutter/widgets.dart';
import 'package:html/dom.dart' as dom;

import '../element_handler.dart';
import '../html_build_result.dart';
import '../html_render_context.dart';
import '../layout/dry_baseline.dart';

/// Renders `<sub>` and `<sup>`: smaller text shifted below or above the
/// baseline.
///
/// The shift needs a [WidgetSpan] per element. Nested ones count against
/// `HtmlRenderConfig.maxBoxNesting`; past it they stay plain smaller text, so
/// pathological nesting cannot overflow the stack. Their font size compounds
/// (0.75x per level) but the style resolver keeps it at 1 logical px or more,
/// which text layout needs.
class SubSupHandler extends HtmlElementHandler {
  const SubSupHandler();

  @override
  Set<String> get tags => const {'sub', 'sup'};

  @override
  List<HtmlBuildResult> build(dom.Element element, HtmlRenderContext context) {
    final builder = context.builder;
    final boxed = builder.canNestBox;
    final results = boxed
        ? builder.nestBox(() => context.buildChildren(element))
        : context.buildChildren(element);
    final inline = results.every((result) => result is InlineResult);
    // Without visible content there is nothing to shift. Flutter's dry
    // baseline pass (used by fit-to-width) also fails on an empty shifted
    // placeholder.
    if (!boxed ||
        (inline &&
            !results.any(
              (result) => _hasVisibleContent((result as InlineResult).span),
            ))) {
      if (!inline) return [BlockResult(builder.flow(results, context.style))];
      return [
        InlineResult(
          TextSpan(
            children: [
              for (final result in results) (result as InlineResult).span,
            ],
          ),
        ),
      ];
    }
    final content = builder.flow(results, context.style);
    // Chrome shifts the baseline by the parent's font size: down by a fifth
    // plus 1px for `sub`, up by a third plus 1px for `super`.
    final parentSize = builder.session.resolver.parentFontSizeOf(element);
    final isSub = (element.localName ?? '').toLowerCase() == 'sub';
    final Widget shifted = Transform.translate(
      offset: Offset(0, isSub ? parentSize / 5 + 1 : -(parentSize / 3 + 1)),
      child: content,
    );
    return [
      InlineResult(
        WidgetSpan(
          alignment: PlaceholderAlignment.baseline,
          baseline: TextBaseline.alphabetic,
          // Text always has a baseline; blocks (an image in a `<div>`) may
          // have none, which Flutter's placeholder wrapper cannot report in
          // debug builds.
          child: inline ? shifted : CssInlineBaseline(child: shifted),
        ),
      ),
    ];
  }

  static bool _hasVisibleContent(InlineSpan span) {
    if (span is PlaceholderSpan) return true;
    if (span is! TextSpan) return true;
    if ((span.text ?? '').trim().isNotEmpty) return true;
    return span.children?.any(_hasVisibleContent) ?? false;
  }
}
