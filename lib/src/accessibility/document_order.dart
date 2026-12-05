import 'dart:collection';

import 'package:html/dom.dart' as dom;

typedef HtmlDocumentPosition = (int node, int offset);

/// One pre-order index of a parsed document. All renders of the same parsed
/// tree use the same positions, even when only some chunks are mounted.
class HtmlDocumentOrder {
  HtmlDocumentOrder._(dom.Node root) {
    var index = 0;
    final stack = Queue<Iterator<dom.Node>>()..add([root].iterator);
    while (stack.isNotEmpty) {
      final siblings = stack.last;
      if (!siblings.moveNext()) {
        stack.removeLast();
        continue;
      }
      final node = siblings.current;
      _positions[node] = index++;
      if (node is dom.Element && node.id.isNotEmpty) {
        _ids.putIfAbsent(node.id, () => node);
      }
      if (node.nodes.isNotEmpty) stack.add(node.nodes.iterator);
    }
  }

  static final _orders = Expando<HtmlDocumentOrder>();
  final _positions = Map<dom.Node, int>.identity();
  final _ids = <String, dom.Element>{};
  final _labels = <String, String>{};

  static HtmlDocumentOrder of(dom.Node root) =>
      _orders[root] ??= HtmlDocumentOrder._(root);

  static HtmlDocumentOrder forNode(dom.Node node) {
    var root = node;
    while (root.parentNode != null) {
      root = root.parentNode!;
    }
    return of(root);
  }

  HtmlDocumentPosition? position(dom.Node node, [int offset = 0]) {
    final index = _positions[node];
    return index == null ? null : (index, offset);
  }

  String? nameFor(List<String> ids) {
    final parts = [
      for (final id in ids.take(16))
        if (_ids.containsKey(id))
          _labels.putIfAbsent(id, () => _labelOf(_ids[id]!)),
    ].where((part) => part.isNotEmpty).join(' ');
    return parts.isEmpty ? null : boundedSemanticsText(parts, 1024);
  }

  static String _labelOf(dom.Element element) {
    final text = StringBuffer();
    final stack = Queue<Iterator<dom.Node>>()..add([element].iterator);
    while (stack.isNotEmpty && text.length < 512) {
      final siblings = stack.last;
      if (!siblings.moveNext()) {
        stack.removeLast();
        continue;
      }
      final node = siblings.current;
      if (node is dom.Text) {
        text.write(boundedSemanticsText(node.data, 512 - text.length));
      } else if (node is dom.Element &&
          !const {'script', 'style', 'template'}.contains(node.localName) &&
          node.nodes.isNotEmpty) {
        stack.add(node.nodes.iterator);
      }
    }
    return text.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
  }
}

/// Cuts a semantics label without leaving an unpaired UTF-16 surrogate.
String boundedSemanticsText(String text, int limit) {
  if (text.length <= limit) return text;
  if (limit == 0) return '';
  final last = text.codeUnitAt(limit - 1);
  return text.substring(
    0,
    last >= 0xd800 && last <= 0xdbff ? limit - 1 : limit,
  );
}
