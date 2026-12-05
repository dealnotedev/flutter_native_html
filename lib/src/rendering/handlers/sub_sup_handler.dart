import 'package:flutter/widgets.dart';
import 'package:html/dom.dart' as dom;

import '../builder/text_style_application.dart';
import '../element_handler.dart';
import '../html_build_result.dart';
import '../html_render_context.dart';
import '../layout/dry_baseline.dart';
import '../layout/inline_vertical_align.dart';

/// Renders `<sub>` and `<sup>`: smaller text whose baseline is shifted by
/// its CSS `vertical-align` (`sub` and `super` by default).
///
/// The shift is a real baseline shift, as in a browser: the element is an
/// inline box whose baseline sits above (or below) the line's, so it also
/// makes room for itself in the line. An author `vertical-align` wins
/// (`sup { vertical-align: baseline }` resets keep the text in the line);
/// lengths, percentages, `top`, `middle` and `bottom` work too.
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
    final style = context.style;
    final verticalAlign = style.verticalAlign;
    final aligned = verticalAlign != null && verticalAlign != 'baseline';
    final boxed = aligned && builder.canNestBox;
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
      if (!inline) return [BlockResult(builder.flow(results, style))];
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
    // An inline box, not a block container: no text-indent.
    final content = builder.flow(results, style.withoutTextIndent);
    final parentSize = builder.session.resolver.parentFontSizeOf(element);
    final scaler =
        MediaQuery.maybeTextScalerOf(context.buildContext) ??
        TextScaler.noScaling;
    final shift = verticalAlignShift(
      verticalAlign,
      style,
      parentFontSize: parentSize,
      rootFontSize: builder.session.rootStyle.resolvedFontSize,
      textScaler: scaler,
    );
    return [
      InlineResult(
        alignedInlineBox(
          // Blocks (an image in a `<div>`) may have no baseline, which
          // Flutter's placeholder wrapper cannot report in debug builds.
          inline ? content : CssInlineBaseline(child: content),
          verticalAlign: verticalAlign,
          shift: shift ?? 0,
          dryDescent: inline ? fontDescent(style, scaler) : null,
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
