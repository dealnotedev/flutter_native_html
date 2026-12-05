import 'package:flutter/foundation.dart' show internal;
import 'package:html/dom.dart' as dom;

import '../analysis/html_plain_text.dart' show normalizePlainText;
import '../css/css_length.dart';
import '../css/html_style.dart';
import '../parsing/utf16.dart';
import 'builder/text_style_application.dart' show endsInWord, transformText;

/// The most characters of link text kept: enough for any visible label or
/// address, bounded for a link that wraps a whole message.
const int _maxLinkText = 4096;

/// The visible text of the link [anchor] (whose computed style is
/// [anchorStyle]), as one line: the text the reader sees, the way
/// `HtmlLinkInfo.text` describes it to the host's link callbacks, to
/// `HtmlImageInfo.link` and to the message analysis (`HtmlEmailLink`).
/// [styleOf] gives the computed style of an element inside the link from
/// its parent's: the view's style resolver, or the analysis's.
///
/// The text of every descendant counts, inline-blocks and blocks included
/// (blocks, table cells, list items and line breaks are separated by a
/// space), with its `text-transform`. Content that is not rendered
/// (`display:none`) or invisible (`opacity:0`, a zero-sized box clipping
/// its overflow) is left out with its subtree, and so is text that cannot
/// be seen (`visibility:hidden`, a font size of at most 1px, a transparent
/// colour). Spaces collapse and invisible filler characters are dropped
/// (`normalizePlainText`'s filler rule). Internal to the package.
@internal
String htmlLinkText(
  dom.Element anchor,
  HtmlStyle anchorStyle,
  HtmlStyle Function(dom.Element element, HtmlStyle parent) styleOf, {
  String? Function(dom.Element image)? imageName,
}) {
  final out = StringBuffer();
  var space = false;
  void separate() => space = true;
  void write(String text) {
    if (text.isEmpty || out.length >= _maxLinkText) return;
    if (space && out.isNotEmpty) out.write(' ');
    space = false;
    out.write(text);
  }

  void visit(dom.Node node, HtmlStyle parent, int depth) {
    if (out.length >= _maxLinkText) return;
    if (node is dom.Text) {
      if (_textHidden(parent)) return;
      var text = node.data.replaceAll(_whitespace, ' ');
      if (text.startsWith(' ')) {
        separate();
        text = text.substring(1);
      }
      final trailing = text.endsWith(' ');
      if (trailing) text = text.substring(0, text.length - 1);
      final transform = parent.textTransform;
      if (transform != null && transform != CssTextTransform.none) {
        text = transformText(
          text,
          transform,
          locale: parent.locale,
          continuesWord:
              transform == CssTextTransform.capitalize &&
              !space &&
              out.isNotEmpty &&
              _continuesWord(out),
        );
      }
      write(text);
      if (trailing) separate();
      return;
    }
    if (node is! dom.Element || depth > 256) return;
    final style = styleOf(node, parent);
    if (style.display == CssDisplay.none || _boxHidden(style)) return;
    if (imageName != null && node.attributes['aria-hidden'] == 'true') return;
    final tag = node.localName;
    if (tag == 'br') {
      separate();
      return;
    }
    if (tag == 'img') {
      final name = style.visibilityHidden == true
          ? null
          : imageName?.call(node);
      if (name != null) {
        separate();
        write(name);
        separate();
      }
      return;
    }
    final block = switch (style.display) {
      CssDisplay.block ||
      CssDisplay.flex ||
      CssDisplay.listItem ||
      CssDisplay.table ||
      CssDisplay.tableRowGroup ||
      CssDisplay.tableRow ||
      CssDisplay.tableCell => true,
      _ => false,
    };
    if (block) separate();
    for (final child in node.nodes) {
      visit(child, style, depth + 1);
    }
    if (block) separate();
  }

  for (final child in anchor.nodes) {
    visit(child, anchorStyle, 0);
  }
  var text = normalizePlainText(out.toString());
  text = htmlSafePrefix(text, _maxLinkText);
  return text.replaceAll('\n', ' ');
}

final RegExp _whitespace = RegExp(r'[ \t\n\r\f\v]+');

bool _continuesWord(StringBuffer out) {
  final text = out.toString();
  return endsInWord(text.substring(text.length - 1));
}

/// Whether text directly in an element of [style] cannot be seen.
bool _textHidden(HtmlStyle style) =>
    style.visibilityHidden == true ||
    style.resolvedFontSize <= 1 ||
    (style.color?.a ?? 1) == 0;

/// Whether the box of [style] and its subtree are invisible: fully
/// transparent, or a zero-sized box clipping its overflow.
bool _boxHidden(HtmlStyle style) {
  if (style.opacity == 0) return true;
  if (style.overflowHidden != true) return false;
  bool zero(CssLength? length) =>
      length != null && !length.isAuto && !length.isCalc && length.value == 0;
  return zero(style.height) ||
      zero(style.maxHeight) ||
      zero(style.width) ||
      zero(style.maxWidth);
}
