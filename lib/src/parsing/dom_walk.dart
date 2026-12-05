import 'package:flutter/foundation.dart' show internal;
import 'package:html/dom.dart' as dom;

/// Iterates the direct element children of [node] in document order.
@internal
Iterable<dom.Element> htmlChildElements(dom.Node node) sync* {
  for (final child in node.nodes) {
    if (child is dom.Element) yield child;
  }
}

/// Pushes the element children onto [stack] so the first child is popped first.
///
/// Index the unfiltered node list because each indexed access to
/// `Element.children` rebuilds its filtered view.
@internal
void htmlPushChildElementsReversed(dom.Node node, List<dom.Element> stack) {
  final children = node.nodes;
  for (var index = children.length - 1; index >= 0; index--) {
    final child = children[index];
    if (child is dom.Element) stack.add(child);
  }
}
