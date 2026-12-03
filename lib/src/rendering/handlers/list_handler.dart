import 'package:flutter/widgets.dart';
import 'package:html/dom.dart' as dom;

import '../../css/html_style.dart';
import '../builder/predicates.dart';
import '../builder/text_style_application.dart';
import '../element_handler.dart';
import '../html_build_result.dart';
import '../html_render_context.dart';

/// Renders `<ul>`/`<ol>` and their `<li>` items with markers (bullets or
/// numbers). `<menu>` and the obsolete `<dir>` are unordered lists like
/// `<ul>`. Nested lists are handled recursively because each `<li>`'s content
/// is built through the normal pipeline.
///
/// The list and its items are blocks of the normal flow: the items' margins
/// collapse with each other, with their own first and last children's and
/// with the list's (CSS 2.1 §8.3.1). The marker sits outside the item's
/// content, at its start (on the right in a right-to-left item).
class ListHandler extends HtmlElementHandler {
  const ListHandler();

  static final _blank = RegExp(r'^[\t\n\f\r ]*$');

  static const _lists = {'ul', 'ol', 'menu', 'dir'};

  @override
  Set<String> get tags => const {'ul', 'ol', 'menu', 'dir', 'li'};

  @override
  List<HtmlBuildResult> build(dom.Element element, HtmlRenderContext context) {
    final tag = (element.localName ?? '').toLowerCase();
    final blocks = context.builder.session.blocks;
    if (tag == 'li') {
      // A stray <li> outside a list: render as a single bulleted block.
      return [
        blocks.flowBlock(
          element,
          context.style,
          context.buildChildren(element),
          wrapContent: (content) => _row('•', content, context),
        ),
      ];
    }

    final ordered = tag == 'ol';
    final start = int.tryParse(element.attributes['start'] ?? '') ?? 1;
    final unorderedType = context.style.listStyleType ?? 'disc';
    final orderedType = _orderedType(
      context.style.listStyleType,
      element.attributes['type'],
    );

    final rows = <HtmlBuildResult>[];
    final inlineItems = <Widget>[];
    final floated = <({Widget widget, String? side})>[];
    void flushInlineItems() {
      if (inlineItems.isEmpty) return;
      rows.add(
        BlockResult(
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.start,
            children: inlineItems.toList(),
          ),
        ),
      );
      inlineItems.clear();
    }

    void flushFloated() {
      if (floated.isEmpty) return;
      final alignment = floated.every((item) => item.side == 'right')
          ? WrapAlignment.end
          : WrapAlignment.start;
      rows.add(
        BlockResult(
          Wrap(
            alignment: alignment,
            runAlignment: alignment,
            crossAxisAlignment: WrapCrossAlignment.start,
            children: [for (final item in floated) item.widget],
          ),
        ),
      );
      floated.clear();
    }

    var index = start;
    for (final node in element.nodes) {
      if (node is dom.Text) {
        if (_blank.hasMatch(node.text)) continue;
        flushInlineItems();
        flushFloated();
        rows.addAll(context.builder.buildNodes([node], context.childInherited));
        continue;
      }
      if (node is! dom.Element) continue;
      final localName = (node.localName ?? '').toLowerCase();
      if (localName != 'li') {
        // Browsers render non-<li> children (a directly-nested list, or a stray
        // <div>/<p> from a generator) as normal blocks — never drop them.
        final childCtx = context.builder.contextFor(
          node,
          context.childInherited,
        );
        if (childCtx.style.display == CssDisplay.none) continue;
        flushInlineItems();
        flushFloated();
        if (_lists.contains(localName)) {
          rows.addAll(build(node, childCtx));
        } else {
          rows.addAll(
            context.builder.buildNodes([node], context.childInherited),
          );
        }
        continue;
      }
      final liCtx = context.builder.contextFor(node, context.childInherited);
      if (liCtx.style.display == CssDisplay.none) continue;
      final liResults = context.builder.buildChildNodes(
        node,
        liCtx.childInherited,
      );

      final overrideValue = int.tryParse(node.attributes['value'] ?? '');
      if (overrideValue != null) index = overrideValue;

      final liListStyle = liCtx.style.listStyleType;
      final marker = ordered
          ? () {
              final t = liListStyle != null
                  ? _orderedType(liListStyle, null)
                  : orderedType;
              return t == 'none' ? '' : '${_ordinal(index, t)}.';
            }()
          : _bullet(liListStyle ?? unorderedType);
      final float = liCtx.style.float;
      if (float != null && marker.isEmpty) {
        flushInlineItems();
        floated.add((
          widget: context.builder.decorate(
            context.builder.flow(liResults, liCtx.style),
            liCtx.style,
            inline: true,
          ),
          side: float,
        ));
        index++;
        continue;
      }
      if (marker.isEmpty && liCtx.style.display == CssDisplay.inlineBlock) {
        inlineItems.add(
          context.builder.decorate(
            context.builder.flow(liResults, liCtx.style),
            liCtx.style,
            inline: true,
          ),
        );
        index++;
        continue;
      }

      flushInlineItems();
      flushFloated();
      // The item is a block whose margins collapse with its neighbours'.
      // An "image list" uses a background-image as the bullet (the star on
      // the left, with padding-left making room): the item's own box draws
      // the sprite, without a text marker.
      final noMarker = liCtx.style.backgroundImage != null || marker.isEmpty;
      // An empty item still has the line of its marker (Chrome): it is one
      // line tall and its margins do not collapse through it.
      final empty = liResults.every(
        (result) =>
            result is InlineResult &&
            (result.isWhitespaceOnly || !hasInlineContent(result.span)),
      );
      rows.add(
        blocks.flowBlock(
          node,
          liCtx.style,
          liResults,
          wrapContent: noMarker
              ? null
              : (content) => _row(
                  marker,
                  empty ? _MarkerLine(liCtx.style) : content,
                  liCtx,
                ),
        ),
      );
      index++;
    }
    flushInlineItems();
    flushFloated();

    // The list's vertical margins collapse with its items' and with the
    // blocks around it.
    return [context.flowBlock(rows)];
  }

  Widget _row(String marker, Widget content, HtmlRenderContext context) {
    if (marker.isEmpty) return content;
    final markerStyle = context.style.toTextStyle();
    final rtl = context.style.textDirection == TextDirection.rtl;
    // The default CSS marker position is outside the item's content box, at
    // its start. It must not steal text width or add spacing below an
    // explicitly sized line.
    return Stack(
      clipBehavior: Clip.none,
      // The content keeps the item's width (its text aligns in it).
      fit: StackFit.passthrough,
      children: [
        content,
        Positioned(
          left: rtl ? null : 0,
          right: rtl ? 0 : null,
          top: 0,
          child: FractionalTranslation(
            translation: Offset(rtl ? 1 : -1, 0),
            child: Padding(
              padding: rtl
                  ? const EdgeInsets.only(left: 6)
                  : const EdgeInsets.only(right: 6),
              child: Text(
                marker,
                style: markerStyle,
                textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// Maps a CSS `list-style-type` (or the legacy HTML `type` attribute) to the
  /// ordinal token used by [_ordinal]: `1`/`a`/`A`/`i`/`I`, or `none`.
  String _orderedType(String? cssListStyle, String? attrType) {
    switch (cssListStyle) {
      case 'none':
        return 'none';
      case 'decimal':
        return '1';
      case 'lower-alpha':
      case 'lower-latin':
        return 'a';
      case 'upper-alpha':
      case 'upper-latin':
        return 'A';
      case 'lower-roman':
        return 'i';
      case 'upper-roman':
        return 'I';
    }
    return attrType ?? '1';
  }

  String _bullet(String type) {
    switch (type) {
      case 'none':
        return '';
      case 'circle':
        return '◦';
      case 'square':
        return '▪';
      case 'disc':
      default:
        return '•';
    }
  }

  String _ordinal(int index, String type) {
    switch (type) {
      case 'a':
        return _alpha(index, lower: true);
      case 'A':
        return _alpha(index, lower: false);
      case 'i':
        return _roman(index).toLowerCase();
      case 'I':
        return _roman(index);
      default:
        return '$index';
    }
  }

  String _alpha(int n, {required bool lower}) {
    if (n <= 0) return '$n';
    final buffer = StringBuffer();
    var value = n;
    while (value > 0) {
      value--;
      buffer.write(String.fromCharCode((lower ? 97 : 65) + value % 26));
      value ~/= 26;
    }
    return buffer.toString().split('').reversed.join();
  }

  String _roman(int n) {
    if (n <= 0 || n >= 4000) return '$n';
    const numerals = [
      [1000, 'M'],
      [900, 'CM'],
      [500, 'D'],
      [400, 'CD'],
      [100, 'C'],
      [90, 'XC'],
      [50, 'L'],
      [40, 'XL'],
      [10, 'X'],
      [9, 'IX'],
      [5, 'V'],
      [4, 'IV'],
      [1, 'I'],
    ];
    final buffer = StringBuffer();
    var value = n;
    for (final entry in numerals) {
      final amount = entry[0] as int;
      final symbol = entry[1] as String;
      while (value >= amount) {
        buffer.write(symbol);
        value -= amount;
      }
    }
    return buffer.toString();
  }
}

/// The line box of an empty list item's marker: as tall as a line of the
/// item's text.
class _MarkerLine extends StatelessWidget {
  const _MarkerLine(this.style);

  final HtmlStyle style;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: emptyLineHeight(
      style,
      paragraphBaseStyle(style),
      textScaler: MediaQuery.textScalerOf(context),
    ),
  );
}
