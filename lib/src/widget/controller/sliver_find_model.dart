import 'package:html/dom.dart' as dom;

import '../../css/html_style.dart';
import '../../rendering/builder/build_session.dart';
import '../../rendering/builder/root_chunks.dart';
import '../../rendering/builder/text_style_application.dart';

/// The searchable text of a lazy chunk. The model reuses the plan's
/// cascade and never builds widgets or resolves image providers.
class HtmlSliverFindModel {
  HtmlSliverFindModel(this.session);

  final BuildSession session;

  List<String> leaf(HtmlChunkLeaf leaf) =>
      _units(leaf.nodes, leaf.frame.context.childInherited);

  List<String> body(dom.Element body) {
    final parent = session.resolver.documentParentStyle(body);
    final style = session.resolver.resolve(body, parent.inheritedOnly());
    if (style.display == CssDisplay.none) return const [];
    return _units(body.nodes, style.inheritedOnly());
  }

  List<String> _units(Iterable<dom.Node> nodes, HtmlStyle inherited) {
    final units = <String>[];
    final text = StringBuffer();
    var continuesWord = false;
    void flush() {
      final unit = text.toString();
      if (unit.trim().isNotEmpty) units.add(unit);
      text.clear();
      continuesWord = false;
    }

    void visit(dom.Node node, HtmlStyle inherited) {
      if (session.quotes?.hiddenInFold(node) == true) {
        flush();
        return;
      }
      if (node is dom.Text) {
        if (inherited.visibilityHidden == true ||
            inherited.resolvedFontSize <= 0) {
          return;
        }
        final source = node.data;
        final transform = inherited.textTransform;
        final visible = transform == null || transform == CssTextTransform.none
            ? source
            : transformText(
                source,
                transform,
                locale: inherited.locale,
                continuesWord:
                    continuesWord && transform == CssTextTransform.capitalize,
              );
        text.write(visible);
        continuesWord = endsInWord(source);
        return;
      }
      if (node is! dom.Element) return;
      final style = session.resolver.resolve(node, inherited);
      if (style.display == CssDisplay.none ||
          style.opacity == 0 ||
          (style.overflowHidden == true && _zeroBox(style))) {
        return;
      }

      final tag = node.localName;
      if (tag == 'br') {
        text.write('\n');
        continuesWord = false;
        return;
      }
      if (tag == 'wbr') return;
      if (const {
        'img',
        'input',
        'video',
        'audio',
        'canvas',
        'svg',
        'hr',
      }.contains(tag)) {
        flush();
        return;
      }
      final boundary =
          style.display != CssDisplay.inline &&
          style.display != CssDisplay.contents;
      if (boundary) flush();
      final childStyle = style.inheritedOnly();
      if (tag == 'details' && !node.attributes.containsKey('open')) {
        for (final child in node.nodes) {
          if (child is dom.Element && child.localName == 'summary') {
            visit(child, childStyle);
            break;
          }
        }
      } else {
        for (final child in node.nodes) {
          visit(child, childStyle);
        }
      }
      if (boundary) flush();
    }

    for (final node in nodes) {
      visit(node, inherited);
    }
    flush();
    return units;
  }

  static bool _zeroBox(HtmlStyle style) =>
      style.height?.value == 0 ||
      style.maxHeight?.value == 0 ||
      style.width?.value == 0 ||
      style.maxWidth?.value == 0;
}
