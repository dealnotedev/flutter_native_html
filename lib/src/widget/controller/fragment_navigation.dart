import 'package:flutter/widgets.dart';
import 'package:html/dom.dart' as dom;

import '../../config/html_render_config.dart';
import '../../parsing/html_email_parser.dart';
import '../../rendering/fragment_targets.dart';
import '../../rendering/html_link_targets.dart' show percentDecodeLenient;
import '../../rendering/builder/fragment_registry.dart';

/// Where a fragment of the message leads.
sealed class HtmlFragmentTarget {
  const HtmlFragmentTarget();
}

/// The top of the message (`#`, `#top`).
class HtmlFragmentTop extends HtmlFragmentTarget {
  const HtmlFragmentTop();
}

/// A rendered element of the message.
class HtmlFragmentElement extends HtmlFragmentTarget {
  const HtmlFragmentElement(this.element, {this.atBottom = false});

  /// The element the fragment names.
  final dom.Element element;

  /// Whether it rendered nothing with content after it: it stands for the
  /// bottom of the message.
  final bool atBottom;
}

/// The part of the message [fragment] indicates (HTML's "indicated part
/// of the document"), among the elements [registry] recorded as rendered;
/// null when there is none. Without a registry (a message without `id`s
/// and `<a name>`s) only the top can be indicated.
///
/// A leading `#` is dropped; an empty fragment is the top. Then the first
/// rendered element whose `id` is the fragment, else the first rendered
/// `<a name>` with it; then the same for the percent-decoded fragment;
/// then `top` in any ASCII case is the top.
HtmlFragmentTarget? resolveHtmlFragment(
  String fragment,
  HtmlFragmentRegistry? registry,
) => resolveHtmlFragmentIn(
  fragment,
  registry?.elements,
  isRendered: (element) => registry!.isRendered(element),
  isAtBottom: (element) => registry!.isAtBottom(element),
);

/// [resolveHtmlFragment] among [elements], with [isRendered] telling which
/// of them are rendered (a sliver asks its chunk plan) and [isAtBottom]
/// which stand for the bottom of the message.
HtmlFragmentTarget? resolveHtmlFragmentIn(
  String fragment,
  HtmlFragmentElements? elements, {
  required bool Function(dom.Element element) isRendered,
  bool Function(dom.Element element)? isAtBottom,
}) {
  final raw = fragment.startsWith('#') ? fragment.substring(1) : fragment;
  if (raw.isEmpty) return const HtmlFragmentTop();
  HtmlFragmentTarget? find(String name) {
    if (elements == null) return null;
    for (final list in [elements.ids[name], elements.names[name]]) {
      if (list == null) continue;
      for (final element in list) {
        if (isRendered(element)) {
          return HtmlFragmentElement(
            element,
            atBottom: isAtBottom?.call(element) ?? false,
          );
        }
      }
    }
    return null;
  }

  final found = find(raw);
  if (found != null) return found;
  final decoded = percentDecodeLenient(raw);
  if (decoded != raw) {
    final byDecoded = find(decoded);
    if (byDecoded != null) return byDecoded;
  }
  if (decoded.length == 3 && decoded.toLowerCase() == 'top') {
    return const HtmlFragmentTop();
  }
  return null;
}

/// Whether [email] has a link into itself with a target (an anchor whose
/// fragment names an element or the top), described as the view describes
/// links under [config]; checked once per document.
bool htmlHasInMessageLinks(HtmlRenderConfig config, ParsedEmail email) {
  final known = _inMessageLinks[email.root];
  if (known != null) return known;
  final scope = HtmlLinkScope.of(config, email);
  var found = false;
  for (final anchor in email.root.getElementsByTagName('a')) {
    final href = anchor.attributes['href'];
    if (href == null || !href.contains('#')) continue;
    final link = scope.describe(href, text: '');
    if (link.fragment != null && link.hasFragmentTarget) {
      found = true;
      break;
    }
  }
  _inMessageLinks[email.root] = found;
  return found;
}

final _inMessageLinks = Expando<bool>('in-message links');

/// The render box of the element (under [root]) whose widget is [widget];
/// null when it is not mounted.
RenderBox? renderBoxOfWidget(BuildContext root, Widget widget) {
  RenderObject? found;
  final pending = <Element>[];
  root.visitChildElements(pending.add);
  while (pending.isNotEmpty && found == null) {
    final element = pending.removeLast();
    if (identical(element.widget, widget)) {
      found = element.findRenderObject();
      break;
    }
    // Children are visited before later siblings: the first match in
    // tree order is found.
    final children = <Element>[];
    element.visitChildElements(children.add);
    pending.addAll(children.reversed);
  }
  final box = found;
  return box is RenderBox && box.attached && box.hasSize ? box : null;
}
