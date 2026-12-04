/// The document a `text/plain` body renders as: a DOM built directly with
/// `package:html` node constructors (text only ever enters as text nodes)
/// and a stylesheet generated from typed values. Internal to the package.
library;

import 'dart:ui' show Color, TextDirection;

import 'package:flutter/foundation.dart' show internal;
import 'package:html/dom.dart' as dom;

import '../analysis/html_message_sections.dart';
import '../css/bidi_direction.dart';
import '../css/css_parser.dart';
import '../parsing/html_email_parser.dart';
import 'html_plain_text.dart';
import 'plain_text_decoder.dart';
import 'plain_text_sections.dart';

/// A [ParsedEmail] made from a plain-text body by `parsePlainTextEmail`.
///
/// It records the exact sections it created ([sections]), which the fold
/// layer uses instead of the heuristic detectors.
@internal
final class PlainTextParsedEmail extends ParsedEmail {
  /// A plain-text document below [root] with the generated [stylesheet].
  PlainTextParsedEmail({
    required super.root,
    required super.stylesheet,
    required super.facts,
    required this.sections,
  }) : super(colorScheme: 'light dark');

  /// The quote blocks (with their attributions), the ranges from a reply
  /// or forward separator to the end of its scope, and the signatures, in
  /// document order (an outer section before the sections nested in it).
  final List<HtmlDetectedSection> sections;
}

/// The most lines one text block holds.
const int _maxChunkLines = 64;

/// The class of a signature block.
const String _signatureClass = 's';

/// The class marking a quote whose bar is on the right.
const String _rightToLeftClass = 'r';

/// Builds the document of [lines] with [structure], presented with
/// [style]. Throws an [HtmlContentLimitException] for
/// [HtmlContentLimit.domNodes] past [maxDomNodes] nodes.
@internal
PlainTextParsedEmail buildPlainTextDocument(
  List<PlainTextLine> lines,
  PlainTextStructure structure,
  HtmlPlainTextStyle style, {
  required int maxDomNodes,
}) {
  final builder = _DocumentBuilder(lines, structure, maxDomNodes);
  final body = builder.build();
  return PlainTextParsedEmail(
    root: body,
    stylesheet: CssParser.parseStylesheet(plainTextStylesheet(style)),
    facts: HtmlDocumentFacts(nodeCount: builder.nodes),
    sections: builder.sections(),
  );
}

/// The style sheet of a plain-text document presented with [style]: the
/// body's white-space handling and font, the quote levels' bars in light
/// and (under `prefers-color-scheme: dark`) dark colours, and the dimmed
/// signature. Generated from typed values only.
@internal
String plainTextStylesheet(HtmlPlainTextStyle style) {
  final css = StringBuffer()
    ..write('body{margin:0;')
    ..write('white-space:${style.softWrap ? 'pre-wrap' : 'pre'};')
    ..write('overflow-wrap:anywhere;')
    ..write('tab-size:${style.tabSize}');
  if (style.monospace) {
    final family = style.monospaceFontFamily;
    css.write(
      family == null || family.trim().isEmpty
          ? ';font-family:monospace'
          : ';font-family:${_cssString(family)},monospace',
    );
  }
  css.write('}blockquote{margin:0}');
  final width = _cssNumber(style.quoteBarWidth);
  final indent = _cssNumber(style.quoteIndent);
  final light = style.quoteBarColors.isEmpty
      ? HtmlPlainTextStyle.defaultQuoteBarColors
      : style.quoteBarColors;
  final dark = style.darkQuoteBarColors.isEmpty
      ? HtmlPlainTextStyle.defaultDarkQuoteBarColors
      : style.darkQuoteBarColors;
  assert(
    style.quoteBarColors.isNotEmpty && style.darkQuoteBarColors.isNotEmpty,
    'HtmlPlainTextStyle needs at least one quote bar colour',
  );
  final darkRules = StringBuffer();
  for (var level = 1; level <= style.maxQuoteDepth; level++) {
    final color = _cssColor(light[(level - 1) % light.length]);
    final darkColor = _cssColor(dark[(level - 1) % dark.length]);
    final selector = 'blockquote.q$level';
    final rtl = '$selector.$_rightToLeftClass';
    css
      ..write('$selector{border-left:${width}px solid $color;')
      ..write('padding-left:${indent}px}')
      ..write('$rtl{border-left:none;padding-left:0;')
      ..write('border-right:${width}px solid $color;')
      ..write('padding-right:${indent}px}');
    darkRules
      ..write('$selector{border-left-color:$darkColor}')
      ..write('$rtl{border-right-color:$darkColor}');
  }
  if (style.signatureOpacity < 1) {
    css.write(
      'div.$_signatureClass{opacity:${_cssNumber(style.signatureOpacity)}}',
    );
  }
  css.write('@media (prefers-color-scheme: dark){$darkRules}');
  return css.toString();
}

String _cssNumber(double value) {
  if (!value.isFinite || value <= 0) return '0';
  final fixed = value.toStringAsFixed(3);
  // Trim trailing zeros: `2.000` → `2`, `0.600` → `0.6`.
  var end = fixed.length;
  while (end > 0 && fixed.codeUnitAt(end - 1) == 0x30) {
    end--;
  }
  if (end > 0 && fixed.codeUnitAt(end - 1) == 0x2e) end--;
  return fixed.substring(0, end);
}

String _cssColor(Color color) {
  int channel(double value) => (value * 255).round().clamp(0, 255);
  return 'rgba(${channel(color.r)},${channel(color.g)},${channel(color.b)},'
      '${_cssNumber(color.a)})';
}

/// [value] as a CSS string: letters, digits, spaces, `-` and `_` as they
/// are, every other character as a hexadecimal escape.
String _cssString(String value) {
  final buffer = StringBuffer('"');
  for (final rune in value.runes) {
    final letter =
        (rune >= 0x30 && rune <= 0x39) ||
        (rune >= 0x41 && rune <= 0x5a) ||
        (rune >= 0x61 && rune <= 0x7a) ||
        rune == 0x20 ||
        rune == 0x2d ||
        rune == 0x5f;
    if (letter) {
      buffer.writeCharCode(rune);
    } else {
      buffer.write('\\${rune.toRadixString(16)} ');
    }
  }
  buffer.write('"');
  return buffer.toString();
}

/// Builds the DOM of a plain-text body line by line.
final class _DocumentBuilder {
  _DocumentBuilder(this.lines, this.structure, this.maxNodes);

  final List<PlainTextLine> lines;
  final PlainTextStructure structure;
  final int maxNodes;

  /// The nodes created so far.
  int nodes = 0;

  /// The element each line is in, as a child of its container.
  late final List<dom.Element?> _lineNodes = List.filled(lines.length, null);

  /// The quote depth of each container (body, blockquotes, signatures).
  final _depths = Expando<int>('plain text container depth');

  /// The containers that are signature blocks.
  final _signatures = Expando<bool>('plain text signature');

  /// The open containers, innermost last.
  final List<dom.Element> _stack = [];

  /// The lines waiting to become text blocks of the innermost container.
  final List<int> _pending = [];
  PlainTextLineRole? _pendingRole;

  late final dom.Element _body;

  void _count(int added) {
    nodes += added;
    if (nodes > maxNodes) {
      throw HtmlContentLimitException(
        HtmlContentLimit.domNodes,
        observed: nodes,
        allowed: maxNodes,
      );
    }
  }

  dom.Element _element(String tag) {
    _count(1);
    return dom.Element.tag(tag);
  }

  dom.Element build() {
    final document = dom.Document();
    final html = _element('html');
    final head = _element('head');
    _body = _element('body');
    document.append(html);
    html
      ..append(head)
      ..append(_body);
    _depths[_body] = 0;
    _stack.add(_body);
    // The signature that starts at each line, by its last line.
    final signatureEnds = <int, int>{};
    for (final section in structure.sections) {
      if (section.kind == HtmlMessageSectionKind.signature) {
        signatureEnds[section.first] = section.last;
      }
    }
    final openSignatureEnds = <int>[];
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      // Close the signatures that ended (with the quotes inside them), then
      // the quotes deeper than the line.
      while (openSignatureEnds.isNotEmpty && openSignatureEnds.last < i) {
        _flush();
        while (!(_signatures[_stack.last] ?? false)) {
          _closeContainer();
        }
        _closeContainer();
        openSignatureEnds.removeLast();
      }
      while (!(_signatures[_stack.last] ?? false) &&
          _depths[_stack.last]! > line.depth) {
        _flush();
        _closeContainer();
      }
      final signatureEnd = signatureEnds[i];
      if (signatureEnd != null) {
        _flush();
        final block = _element('div')..attributes['class'] = _signatureClass;
        _depths[block] = line.depth;
        _signatures[block] = true;
        _openContainer(block);
        openSignatureEnds.add(signatureEnd);
      }
      while (_depths[_stack.last]! < line.depth) {
        _flush();
        final level = _depths[_stack.last]! + 1;
        final quote = _element('blockquote')
          ..attributes['type'] = 'cite'
          ..attributes['class'] = 'q$level';
        _depths[quote] = level;
        _openContainer(quote);
      }
      final role = structure.roles[i];
      if (_pending.isNotEmpty &&
          (role != _pendingRole ||
              role == PlainTextLineRole.separator ||
              role == PlainTextLineRole.attribution && _startsSection(i))) {
        _flush();
      }
      _pending.add(i);
      _pendingRole = role;
    }
    _flush();
    while (_stack.length > 1) {
      _closeContainer();
    }
    return _body;
  }

  /// Whether a section starts at line [index].
  late final Set<int> _sectionStarts = {
    for (final section in structure.sections) section.first,
  };

  bool _startsSection(int index) => _sectionStarts.contains(index);

  void _openContainer(dom.Element container) {
    _append(_stack.last, container);
    _stack.add(container);
  }

  /// Closes the innermost container; a quote gets its bar on the side of
  /// its first strong character, and that direction (so its fold's toggle
  /// sits at the inline start of the quote's own text).
  void _closeContainer() {
    final container = _stack.removeLast();
    if (container.localName != 'blockquote') return;
    final direction = _firstStrongDirection(container);
    if (direction == null) return;
    container.attributes['dir'] = direction == TextDirection.rtl
        ? 'rtl'
        : 'ltr';
    if (direction == TextDirection.rtl) {
      container.attributes['class'] =
          '${container.attributes['class']} $_rightToLeftClass';
    }
  }

  TextDirection? _firstStrongDirection(dom.Element container) {
    final pending = <dom.Node>[container];
    while (pending.isNotEmpty) {
      final node = pending.removeLast();
      if (node is dom.Text) {
        final direction = BidiDirection.firstStrongDirection(node.data);
        if (direction != null) return direction;
        continue;
      }
      for (var i = node.nodes.length - 1; i >= 0; i--) {
        pending.add(node.nodes[i]);
      }
    }
    return null;
  }

  void _append(dom.Element parent, dom.Node child) {
    _indexes[child] = parent.nodes.length;
    parent.append(child);
  }

  /// Each node's index among its parent's children.
  final _indexes = Expando<int>('plain text child index');

  /// Turns the pending lines into text blocks of at most
  /// [_maxChunkLines] lines, split at an empty line where possible; an
  /// empty line at a block boundary becomes `<div><br></div>`.
  void _flush() {
    if (_pending.isEmpty) return;
    final container = _stack.last;
    final run = List.of(_pending);
    _pending.clear();
    var start = 0;
    while (start < run.length) {
      if (lines[run[start]].isEmpty) {
        final blank = _element('div');
        _count(1);
        blank.append(dom.Element.tag('br'));
        _append(container, blank);
        _lineNodes[run[start]] = blank;
        start++;
        continue;
      }
      var end = start + _maxChunkLines;
      if (end >= run.length) {
        end = run.length;
      } else if (!lines[run[end]].isEmpty) {
        // Split at the last empty line of the block, if it has one.
        for (var k = end - 1; k > start; k--) {
          if (lines[run[k]].isEmpty) {
            end = k;
            break;
          }
        }
      }
      // Empty lines at the block's end become blank blocks of their own.
      while (end > start + 1 && lines[run[end - 1]].isEmpty) {
        end--;
      }
      final chunk = _element('div')..attributes['dir'] = 'auto';
      final text = StringBuffer();
      for (var k = start; k < end; k++) {
        if (k > start) text.writeCharCode(0x0a);
        text.write(lines[run[k]].text);
        _lineNodes[run[k]] = chunk;
      }
      _count(1);
      chunk.append(dom.Text(text.toString()));
      _append(container, chunk);
      start = end;
    }
  }

  /// The recorded sections as DOM ranges.
  List<HtmlDetectedSection> sections() => List.unmodifiable([
    for (final section in structure.sections) ?_rangeOf(section),
  ]);

  HtmlDetectedSection? _rangeOf(PlainTextSection section) {
    final firstNode = _lineNodes[section.first];
    final lastNode = _lineNodes[section.last];
    if (firstNode == null || lastNode == null) return null;
    // The container the section's lines of its own depth are in: the
    // nearest body or quote of that depth (a signature's own block is a
    // child of it).
    dom.Element? parent = firstNode.parent;
    while (parent != null &&
        ((_signatures[parent] ?? false) ||
            (_depths[parent] ?? -1) != section.depth)) {
      parent = parent.parent;
    }
    if (parent == null) return null;
    final start = _childOf(parent, firstNode);
    final end = _childOf(parent, lastNode);
    if (start == null || end == null) return null;
    final startIndex = _indexes[start];
    final endIndex = _indexes[end];
    if (startIndex == null || endIndex == null || endIndex < startIndex) {
      return null;
    }
    return HtmlDetectedSection(
      kind: section.kind,
      detector: section.kind == HtmlMessageSectionKind.signature
          ? HtmlSignatureDetector.sigDash.id
          : HtmlQuoteDetector.plainText.id,
      attribution: section.attribution,
      startContainer: parent,
      startOffset: startIndex,
      endContainer: parent,
      endOffset: endIndex + 1,
    );
  }

  /// The ancestor-or-self of [node] that is a child of [parent].
  static dom.Node? _childOf(dom.Element parent, dom.Node node) {
    dom.Node? current = node;
    while (current != null && !identical(current.parentNode, parent)) {
      current = current.parentNode;
    }
    return current;
  }
}
