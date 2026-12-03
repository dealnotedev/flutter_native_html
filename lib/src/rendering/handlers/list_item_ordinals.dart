import 'package:html/dom.dart' as dom;

import '../html_tree_builder.dart';

/// The ordinals of the list items of a build, numbered as Chrome numbers
/// them (HTML §4.4.8 and CSS Lists 3's `list-item` counter).
///
/// An item belongs to its nearest `<ol>`, `<ul>`, `<menu>` or `<dir>`
/// ancestor, through any wrappers (`<ol><div><li>` counts with the `<ol>`),
/// or, outside a list, to its parent element. A list numbers the elements
/// of `display: list-item` it owns in document order, skipping nested lists
/// (they number their own) and content that is not rendered: from its
/// `start` (1 by default, or the number of items in a `reversed` `<ol>`),
/// up by one or, in a `reversed` `<ol>`, down by one. An item's `value`
/// attribute sets its own ordinal, and the items after it continue from
/// there.
///
/// Ordinals are computed once per list, when the first of its items asks,
/// so they do not depend on the order in which items are built.
class ListItemOrdinals {
  ListItemOrdinals._(this._builder);

  static final _perBuild = Expando<ListItemOrdinals>('ListItemOrdinals');

  /// The ordinals of the build of [builder].
  static ListItemOrdinals of(HtmlTreeBuilder builder) =>
      _perBuild[builder] ??= ListItemOrdinals._(builder);

  final HtmlTreeBuilder _builder;
  final Map<dom.Element, int> _ordinals = {};
  final Set<dom.Node> _numbered = {};

  /// How many elements have been visited to number lists, in all builds;
  /// for tests.
  static int debugVisitedElements = 0;

  static const _listTags = {'ol', 'ul', 'menu', 'dir'};

  /// Elements the user-agent style sheet never renders.
  static const _unrendered = {
    'head',
    'style',
    'script',
    'title',
    'meta',
    'link',
    'base',
    'template',
    'noembed',
    'noframes',
  };

  /// The ordinal of the list item [item].
  int ordinalOf(dom.Element item) {
    final known = _ordinals[item];
    if (known != null) return known;
    final owner = ownerOf(item);
    if (owner != null && _numbered.add(owner)) _number(owner);
    return _ordinals[item] ?? 1;
  }

  /// The list [item] belongs to: its nearest list ancestor, or its parent.
  static dom.Node? ownerOf(dom.Element item) {
    for (var node = item.parent; node != null; node = node.parent) {
      if (_isList(node)) return node;
    }
    return item.parentNode;
  }

  static bool _isList(dom.Element element) =>
      _listTags.contains((element.localName ?? '').toLowerCase());

  static String _tag(dom.Element element) =>
      (element.localName ?? '').toLowerCase();

  /// The `display` of [element] as far as numbering needs it: whether it is
  /// a list item, not rendered, or something else.
  _Display _displayOf(dom.Element element) {
    final authored = _builder.displayKeywordFor(element);
    switch (authored) {
      case 'list-item' || 'flow-root list-item':
        return _Display.listItem;
      case 'none':
        return _Display.none;
      case null || 'inherit' || 'initial' || 'unset' || 'revert':
        break;
      case 'revert-layer':
        break;
      default:
        return _Display.other;
    }
    final tag = _tag(element);
    if (element.attributes.containsKey('hidden') || _unrendered.contains(tag)) {
      return _Display.none;
    }
    return tag == 'li' ? _Display.listItem : _Display.other;
  }

  /// Numbers the items of the list [owner].
  void _number(dom.Node owner) {
    final items = <dom.Element>[];
    void visit(dom.Node node) {
      for (final child in node.nodes) {
        if (child is! dom.Element) continue;
        debugVisitedElements++;
        final display = _displayOf(child);
        if (display == _Display.none) continue;
        if (display == _Display.listItem && identical(ownerOf(child), owner)) {
          items.add(child);
        }
        // A nested list numbers its own items.
        if (_isList(child)) continue;
        visit(child);
      }
    }

    visit(owner);
    final ordered = owner is dom.Element && _tag(owner) == 'ol';
    final reversed = ordered && owner.attributes.containsKey('reversed');
    final start = ordered ? parseInteger(owner.attributes['start']) : null;
    var value = start ?? (reversed ? items.length : 1);
    for (final item in items) {
      final explicit = _tag(item) == 'li'
          ? parseInteger(item.attributes['value'])
          : null;
      if (explicit != null) value = explicit;
      _ordinals[item] = value;
      value += reversed ? -1 : 1;
    }
  }

  static final _integer = RegExp(r'^[\t\n\f\r ]*([+-]?[0-9]+)');

  /// An HTML integer attribute value (`start`, `value`): optional leading
  /// white space and sign, then digits; trailing text is ignored. Null when
  /// [value] has no digits.
  static int? parseInteger(String? value) {
    if (value == null) return null;
    final match = _integer.firstMatch(value);
    if (match == null) return null;
    final digits = match.group(1)!;
    final parsed = int.tryParse(digits);
    if (parsed != null) return parsed;
    // Out of range: clamp like a 32-bit integer.
    return digits.startsWith('-') ? -0x80000000 : 0x7fffffff;
  }
}

enum _Display { listItem, none, other }
