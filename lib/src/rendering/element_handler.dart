import 'package:html/dom.dart' as dom;

import 'html_build_result.dart';
import 'html_render_context.dart';

/// Renders one (or several) HTML tags into [HtmlBuildResult]s.
///
/// This is the primary extension point: register a custom handler via
/// `HtmlRenderConfig.handlers` to override built-in rendering or add support
/// for new tags. Custom handlers take precedence over built-ins for the same
/// tag.
///
/// The [HtmlRenderContext] passed to [build] carries the element's computed
/// style and builds, lays out and decorates its content. A handler returns:
/// - [InlineResult]s for content that flows in the surrounding text;
/// - a [BlockResult] for a block. Build it with
///   [HtmlRenderContext.flowBlock] or [HtmlRenderContext.decorateBlock] so
///   its vertical margins collapse with the blocks around it, as in a
///   browser; a `BlockResult(widget)` draws its margins itself.
///
/// ```dart
/// class CalloutHandler extends HtmlElementHandler {
///   const CalloutHandler();
///
///   @override
///   Set<String> get tags => const {'aside'};
///
///   @override
///   List<HtmlBuildResult> build(
///     dom.Element element,
///     HtmlRenderContext context,
///   ) => [context.flowBlock(context.buildChildren(element))];
/// }
/// ```
abstract class HtmlElementHandler {
  /// Const constructor for subclasses.
  const HtmlElementHandler();

  /// Lower-case tag names this handler is responsible for.
  Set<String> get tags;

  /// Produces the rendered output for [element].
  List<HtmlBuildResult> build(dom.Element element, HtmlRenderContext context);
}
