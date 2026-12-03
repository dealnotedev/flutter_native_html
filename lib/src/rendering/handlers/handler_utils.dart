import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:html/dom.dart' as dom;

import '../link_gestures.dart';

/// Returns an element's attributes as a plain `String`-keyed map (the html
/// package keys them by `Object` to allow namespaced attributes).
Map<String, String> attributesOf(dom.Element element) {
  final result = <String, String>{};
  element.attributes.forEach((key, value) {
    result[key.toString()] = value;
  });
  return result;
}

/// The pointer callbacks that report hovering over a link drawn as text
/// spans carrying [recognizer].
///
/// A top-level function on purpose: the callbacks stay on the spans for as
/// long as the link is shown, so they must capture only [link] and
/// [recognizer]. Closures created inside a handler's `build` share a context
/// with everything else that method captures — the render context, and
/// through it the tree builder and its style caches.
({PointerEnterEventListener onEnter, PointerExitEventListener onExit})
linkHoverCallbacks(HtmlLinkTarget link, GestureRecognizer recognizer) => (
  onEnter: (event) => link.enter(textLinkRectAt(event.position, recognizer)),
  onExit: (_) => link.exit(),
);
