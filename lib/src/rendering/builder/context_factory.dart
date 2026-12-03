import 'package:html/dom.dart' as dom;

import '../../css/html_style.dart';
import '../html_render_context.dart';
import 'build_session.dart';

/// Creates the [HtmlRenderContext]s handed to element handlers.
///
/// A context is an explicit, immutable description of one element's place in
/// the build (its computed style and what its children inherit); nothing
/// about it depends on what was built before.
class ContextFactory {
  ContextFactory(this.session);

  final BuildSession session;

  final _descendantContexts =
      <(dom.Element, HtmlRenderContext), HtmlRenderContext>{};

  /// A context for [element] with an explicit [style] and [childInherited].
  /// A [formattingRoot] keeps its content's margins inside it whatever its
  /// display (a flex item).
  HtmlRenderContext create(
    dom.Element? element, {
    required HtmlStyle style,
    required HtmlStyle childInherited,
    bool formattingRoot = false,
  }) {
    if (element != null) session.noteStyleElement(style, element);
    return HtmlRenderContext(
      element: element,
      builder: session.owner,
      buildContext: session.buildContext,
      style: style,
      childInherited: childInherited,
      formattingRoot: formattingRoot,
    );
  }

  /// A context for [element] whose computed style is already known.
  HtmlRenderContext withStyle(
    dom.Element? element,
    HtmlStyle style, {
    bool formattingRoot = false,
  }) => create(
    element,
    style: style,
    childInherited: style.inheritedOnly(),
    formattingRoot: formattingRoot,
  );

  /// Resolves [element]'s style against [inherited] and returns a fresh
  /// render context for it.
  HtmlRenderContext contextFor(dom.Element element, HtmlStyle inherited) =>
      withStyle(element, session.resolver.resolve(element, inherited));

  /// Resolves an actual DOM path, retaining styles on intermediate containers
  /// such as tbody. Direct table layout must not skip these ancestors.
  HtmlRenderContext contextForDescendant(
    dom.Element element,
    HtmlRenderContext ancestor,
  ) {
    if (identical(element, ancestor.element)) return ancestor;
    final key = (element, ancestor);
    final cached = _descendantContexts[key];
    if (cached != null) return cached;
    final path = <dom.Element>[];
    var context = ancestor;
    dom.Element? node = element;
    while (node != null && !identical(node, ancestor.element)) {
      final cachedParent = _descendantContexts[(node, ancestor)];
      if (cachedParent != null) {
        context = cachedParent;
        break;
      }
      path.add(node);
      node = node.parent;
    }
    if (node == null) return contextFor(element, ancestor.childInherited);
    for (final child in path.reversed) {
      context = _descendantContexts.putIfAbsent((
        child,
        ancestor,
      ), () => contextFor(child, context.childInherited));
    }
    return context;
  }
}
