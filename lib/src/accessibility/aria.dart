import 'package:html/dom.dart' as dom;

import '../rendering/html_link_info.dart';
import 'document_order.dart';

const _namedRoles = {'presentation', 'none', 'img', 'heading'};

class HtmlAria {
  HtmlAria.of(dom.Element element)
    : role = (element.attributes['role'] ?? '')
          .toLowerCase()
          .split(RegExp(r'\s+'))
          .where(_namedRoles.contains)
          .firstOrNull,
      hidden = element.attributes['aria-hidden'] == 'true',
      label = _present(element.attributes['aria-label']),
      labelledBy = (element.attributes['aria-labelledby'] ?? '').trim().split(
        RegExp(r'\s+'),
      ),
      level = _levelOf(element.attributes['aria-level']);

  final String? role;
  final bool hidden;
  final String? label;
  final List<String> labelledBy;
  final int? level;

  bool get presentation => role == 'none' || role == 'presentation';

  String? name(HtmlDocumentOrder order) =>
      order.nameFor(labelledBy) ??
      (label == null ? null : boundedSemanticsText(label!, 1024));

  static int? _levelOf(String? value) {
    final level = int.tryParse(value ?? '');
    return level != null && level >= 1 && level <= 6 ? level : null;
  }
}

String? _present(String? value) {
  final trimmed = value?.trim();
  return trimmed == null || trimmed.isEmpty ? null : trimmed;
}

typedef HtmlLinkSemantics = ({
  String name,
  bool replacesContent,
  String? tooltip,
});

typedef HtmlImageSemantics = ({String? name, String? tooltip});

HtmlImageSemantics htmlImageName(dom.Element element, HtmlDocumentOrder order) {
  final aria = HtmlAria.of(element);
  if (aria.hidden || aria.presentation) return (name: null, tooltip: null);
  final title = _present(element.attributes['title']);
  final alt = element.attributes['alt'];
  final name = aria.name(order) ?? (alt == '' ? null : _present(alt) ?? title);
  return (name: name, tooltip: name == title ? null : title);
}

HtmlLinkSemantics htmlLinkName(
  HtmlLinkInfo link, {
  String? ariaName,
  String? content,
  String? title,
}) {
  title = _present(title ?? link.attributes['title']);
  final visible = _present(content ?? link.text);
  final mail = link.mailto;
  final tel = link.tel;
  final uri = link.uri;
  final host = uri?.scheme == 'http' || uri?.scheme == 'https'
      ? uri?.host
      : null;
  final fallback = link.hasFragmentTarget
      ? _present(link.fragment)
      : mail != null && mail.to.isNotEmpty
      ? mail.to.join(', ')
      : tel?.number ?? _present(host);
  final name =
      ariaName ??
      visible ??
      title ??
      fallback ??
      boundedSemanticsText(link.rawHref, 100);
  return (
    name: boundedSemanticsText(name, 512),
    replacesContent: ariaName != null || visible == null,
    tooltip: title == name ? null : title,
  );
}
