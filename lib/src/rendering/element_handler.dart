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
/// Handlers are chosen per element: for each element the custom handlers
/// whose [tags] contain its tag (or `'*'`) are tried in their list order,
/// and the first whose [matches] accepts the element renders it. When none
/// does, the built-in handler of the tag (if any) or the display-based
/// rendering takes over.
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
///
/// A handler can also wrap the default rendering of the elements it
/// matches instead of replacing it: [HtmlRenderContext.buildDefault] builds
/// the element as it would be built without the handler, and
/// [BlockResult.mapBox] wraps a block's box while its margins keep
/// collapsing. This one collapses Gmail's quoted text behind a widget of
/// the host:
///
/// ```dart
/// class QuoteHandler extends HtmlElementHandler {
///   const QuoteHandler();
///
///   static final _quote = HtmlSelector('div.gmail_quote, blockquote[type=cite]');
///
///   @override
///   Set<String> get tags => const {'div', 'blockquote'};
///
///   @override
///   bool matches(dom.Element element) => _quote.matches(element);
///
///   @override
///   List<HtmlBuildResult> build(
///     dom.Element element,
///     HtmlRenderContext context,
///   ) => [
///     for (final result in context.buildDefault(element))
///       result is BlockResult
///           ? result.mapBox((box) => CollapsedQuote(child: box))
///           : result,
///   ];
/// }
/// ```
abstract class HtmlElementHandler {
  /// Const constructor for subclasses.
  const HtmlElementHandler();

  /// Lower-case tag names this handler is responsible for. `'*'` stands for
  /// every element: [matches] is then called for every element of the
  /// message (also those another handler renders), so keep it cheap.
  Set<String> get tags;

  /// Whether this handler renders [element], a sanitized element whose tag
  /// is in [tags] (any element for `'*'`). Returning false leaves the
  /// element to the next handler in `HtmlRenderConfig.handlers` and finally
  /// to the built-in rendering. Defaults to true.
  ///
  /// It must be cheap and free of side effects: it may be called more than
  /// once per element, and by the analyses (dark mode, insets, page layout)
  /// as well as the build. An exception thrown here is handled like one
  /// thrown by [build]: the view reports it to `HtmlRenderConfig.onError`
  /// and shows its error fallback.
  ///
  /// ```dart
  /// static final _quote = HtmlSelector('.gmail_quote');
  ///
  /// @override
  /// Set<String> get tags => const {'div', 'blockquote'};
  ///
  /// @override
  /// bool matches(dom.Element element) => _quote.matches(element);
  /// ```
  bool matches(dom.Element element) => true;

  /// Whether a message with elements this handler renders can still be
  /// adapted to a dark appearance automatically
  /// (`HtmlEmailColorMode.auto`). The handler's output is built with the
  /// adapted styles in [HtmlRenderContext.style]; return false when it
  /// paints fixed light colours of its own, and such a message keeps its
  /// light presentation in auto mode. Only elements the handler actually
  /// renders (its [tags] and [matches]) count. Defaults to true.
  bool get supportsAutoDarkMode => true;

  /// Whether the view may add `HtmlRenderConfig.fallbackHorizontalPadding`
  /// to messages with elements this handler renders. The insets analysis
  /// treats those elements as content of unknown size; return false when
  /// the handler draws edge-to-edge content that must not get side gutters.
  /// Only visible elements the handler actually renders (its [tags] and
  /// [matches]) withhold the gutters. Defaults to true.
  bool get allowsFallbackPadding => true;

  /// Produces the rendered output for [element].
  List<HtmlBuildResult> build(dom.Element element, HtmlRenderContext context);
}
