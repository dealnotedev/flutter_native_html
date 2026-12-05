import 'package:flutter/foundation.dart';
import 'package:html/dom.dart' as dom;

import '../../css/css_length.dart';
import '../../css/css_values.dart' show CssValues;
import '../../css/html_style.dart';
import 'build_session.dart';
import 'predicates.dart';

/// What one element's subtree contains, computed once per element by
/// [SubtreeFacts] so that predicates and handlers do not walk the same
/// subtree again at every nesting level.
///
/// Subtrees with `display:none` contribute nothing.
@immutable
class ElementFacts {
  const ElementFacts({
    required this.elementCount,
    required this.textLength,
    required this.blockLevel,
    required this.hasBlockChild,
    required this.hasImage,
    required this.hasTable,
    required this.hasFormControl,
    required this.hasFloat,
    required this.hasLink,
    required this.hasPercentWidth,
    this.hasPositioned = false,
  });

  /// The facts of a `display:none` element.
  static const hidden = ElementFacts(
    elementCount: 1,
    textLength: 0,
    blockLevel: false,
    hasBlockChild: false,
    hasImage: false,
    hasTable: false,
    hasFormControl: false,
    hasFloat: false,
    hasLink: false,
    hasPercentWidth: false,
  );

  /// Elements in the subtree, the element itself included.
  final int elementCount;

  /// Characters of text in the subtree that are not collapsible white space.
  final int textLength;

  /// Whether the element itself is block-level (block, list item, table,
  /// flex or a table part) and not floated.
  final bool blockLevel;

  /// Whether a direct child element is block-level.
  final bool hasBlockChild;

  /// Whether the subtree contains an `<img>`.
  final bool hasImage;

  /// Whether the subtree contains a `<table>` or a `display:table` box.
  final bool hasTable;

  /// Whether the subtree contains a form control (`input`, `select`,
  /// `textarea`, `button`).
  final bool hasFormControl;

  /// Whether the subtree contains a float (CSS `float`, or a table or image
  /// with `align=left|right`).
  final bool hasFloat;

  /// Whether the subtree contains a link (`<a href>`).
  final bool hasLink;

  /// Whether an element of the subtree has a percentage width, min-width or
  /// max-width.
  final bool hasPercentWidth;

  /// Whether the subtree contains a positioned or translated box. Such boxes, like
  /// floats, switch the build to float flows.
  final bool hasPositioned;

  /// Whether the subtree has text that is not collapsible white space.
  bool get hasVisibleText => textLength > 0;

  /// Whether building the subtree may read the available width (it holds a
  /// table, an image, a float or a percentage width). A subtree without any
  /// lays out the same at every width inside one `@media` interval.
  bool get dependsOnAvailableWidth =>
      hasTable || hasImage || hasFloat || hasPercentWidth;
}

/// Computes [ElementFacts] in one bottom-up pass and memoizes them per
/// element, together with the ancestor facts text needs (inside a link,
/// inside code).
///
/// Every element is visited at most once however often and in whatever
/// order its facts (or those of its ancestors and descendants) are asked
/// for: a request stops descending at elements whose facts are known.
class SubtreeFacts {
  SubtreeFacts(this.session);

  final BuildSession session;

  final _facts = <dom.Element, ElementFacts>{};
  final _insideAnchor = <dom.Element, bool>{};
  final _insideCode = <dom.Element, bool>{};

  int _visits = 0;
  int _ancestorVisits = 0;

  /// Elements whose [ElementFacts] were computed (each exactly once).
  @visibleForTesting
  int get visits => _visits;

  /// Elements whose ancestor facts were computed (each at most once per
  /// fact).
  @visibleForTesting
  int get ancestorVisits => _ancestorVisits;

  static const _formControls = {'input', 'select', 'textarea', 'button'};

  /// The facts of [element], whose computed style is [style].
  ElementFacts of(dom.Element element, HtmlStyle style) {
    final known = _facts[element];
    if (known != null) return known;
    final resolver = session.resolver;
    // An explicit stack instead of recursion: the DOM can be hundreds of
    // levels deep.
    final stack = <_Frame>[_Frame(element, style)];
    while (stack.isNotEmpty) {
      final frame = stack.last;
      if (!frame.expanded) {
        frame.expanded = true;
        if (frame.style.display == CssDisplay.none) {
          stack.removeLast();
          _record(frame.element, ElementFacts.hidden);
          continue;
        }
        final inherited = frame.style.inheritedOnly();
        for (final child in frame.element.children) {
          if (_facts.containsKey(child)) continue;
          stack.add(_Frame(child, resolver.resolve(child, inherited)));
        }
        continue;
      }
      stack.removeLast();
      _record(frame.element, _combine(frame.element, frame.style));
    }
    return _facts[element]!;
  }

  void _record(dom.Element element, ElementFacts facts) {
    _facts[element] = facts;
    _visits++;
  }

  ElementFacts _combine(dom.Element element, HtmlStyle style) {
    final tag = (element.localName ?? '').toLowerCase();
    var elementCount = 1;
    var textLength = 0;
    var hasBlockChild = false;
    var hasImage = tag == 'img';
    var hasTable = tag == 'table' || style.display == CssDisplay.table;
    var hasFormControl = _formControls.contains(tag);
    final align = (tag == 'table' || tag == 'img')
        ? element.attributes['align']?.trim().toLowerCase()
        : null;
    var hasFloat = style.float != null || align == 'left' || align == 'right';
    var hasLink = tag == 'a' && element.attributes.containsKey('href');
    var hasPercentWidth =
        style.width?.unit == CssLengthUnit.percent ||
        style.minWidth?.unit == CssLengthUnit.percent ||
        style.maxWidth?.unit == CssLengthUnit.percent;
    final declarations = session.resolver.computedDeclarationsFor(element);
    final position = declarations['position']?.trim().toLowerCase();
    final transform = declarations['transform'];
    var hasPositioned =
        (position != null &&
            position != 'static' &&
            position != 'initial' &&
            position != 'unset' &&
            position != 'revert') ||
        (transform != null &&
            CssValues.translations(transform)?.isNotEmpty == true);
    for (final node in element.nodes) {
      if (node is dom.Text) {
        final text = node.text;
        for (var i = 0; i < text.length; i++) {
          if (!isCollapsibleSpace(text.codeUnitAt(i))) textLength++;
        }
      } else if (node is dom.Element) {
        final child = _facts[node]!;
        elementCount += child.elementCount;
        textLength += child.textLength;
        hasBlockChild = hasBlockChild || child.blockLevel;
        hasImage = hasImage || child.hasImage;
        hasTable = hasTable || child.hasTable;
        hasFormControl = hasFormControl || child.hasFormControl;
        hasFloat = hasFloat || child.hasFloat;
        hasLink = hasLink || child.hasLink;
        hasPercentWidth = hasPercentWidth || child.hasPercentWidth;
        hasPositioned = hasPositioned || child.hasPositioned;
      }
    }
    final blockLevel =
        style.float == null &&
        switch (style.display) {
          CssDisplay.block ||
          CssDisplay.listItem ||
          CssDisplay.table ||
          CssDisplay.flex ||
          CssDisplay.tableRowGroup ||
          CssDisplay.tableRow ||
          CssDisplay.tableCell => true,
          _ => false,
        };
    return ElementFacts(
      elementCount: elementCount,
      textLength: textLength,
      blockLevel: blockLevel,
      hasBlockChild: hasBlockChild,
      hasImage: hasImage,
      hasTable: hasTable,
      hasFormControl: hasFormControl,
      hasFloat: hasFloat,
      hasLink: hasLink,
      hasPercentWidth: hasPercentWidth,
      hasPositioned: hasPositioned,
    );
  }

  /// Whether [element] is an `<a>` or inside one.
  bool insideAnchor(dom.Element? element) =>
      _ancestorFlag(element, _insideAnchor, (tag) => tag == 'a');

  /// Whether [element] is code (`code`, `pre`, `kbd`, `samp`, `tt`) or
  /// inside code.
  bool insideCode(dom.Element? element) => _ancestorFlag(
    element,
    _insideCode,
    (tag) =>
        tag == 'code' ||
        tag == 'pre' ||
        tag == 'kbd' ||
        tag == 'samp' ||
        tag == 'tt',
  );

  /// Whether [element] or an ancestor has a tag [matches] accepts. Walks up
  /// only to the nearest element with a known answer and records the answer
  /// for every element on the way.
  bool _ancestorFlag(
    dom.Element? element,
    Map<dom.Element, bool> known,
    bool Function(String tag) matches,
  ) {
    if (element == null) return false;
    final path = <dom.Element>[];
    var result = false;
    dom.Element? node = element;
    while (node != null) {
      final cached = known[node];
      if (cached != null) {
        result = cached;
        break;
      }
      path.add(node);
      node = node.parent;
    }
    for (final step in path.reversed) {
      result = result || matches((step.localName ?? '').toLowerCase());
      known[step] = result;
      _ancestorVisits++;
    }
    return result;
  }
}

class _Frame {
  _Frame(this.element, this.style);

  final dom.Element element;
  final HtmlStyle style;
  bool expanded = false;
}
