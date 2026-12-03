/// White-space processing of text runs (CSS Text 3 §4): collapsing source
/// white space, trimming it at line edges and around boundaries between
/// differently styled runs, and expanding preserved tabs.
///
/// Only ASCII white space collapses: space, tab, line feed and carriage
/// return (plus form feed and vertical tab, which browsers draw as nothing
/// and Flutter would otherwise treat as line breaks). Every other space —
/// U+00A0, U+2000–U+200A, U+202F, U+205F, U+3000, U+FEFF — is content: it is
/// never collapsed or trimmed.
library;

import 'package:flutter/painting.dart';

import '../html_build_result.dart';
import '../text_wrapping.dart';
import 'predicates.dart';

/// A span whose children keep their white space (`white-space:pre` and
/// `pre-wrap` inside text that collapses it): collapsing and edge trimming
/// skip it, and the marker survives [copyTextSpan].
TextSpan preservedWhitespaceSpan({
  List<InlineSpan>? children,
  TextStyle? style,
}) => WrappingTextSpan(
  wrapping: null,
  preserveWhitespace: true,
  children: children,
  style: style,
);

final RegExp _whitespaceRun = RegExp(r'[ \t\n\r\f\v]+');
final RegExp _spaceRun = RegExp(r'[\t\f\v ]+');
final RegExp _spacedLineFeed = RegExp(r' *\r?\n *');

/// Collapses [raw]'s white space for a text node whose `white-space` does not
/// preserve spaces. With [preserveNewlines] (`pre-line`) a line feed and the
/// spaces around it become one line feed.
String collapseWhiteSpace(String raw, {required bool preserveNewlines}) =>
    preserveNewlines
    ? raw.replaceAll(_spaceRun, ' ').replaceAll(_spacedLineFeed, '\n')
    : raw.replaceAll(_whitespaceRun, ' ');

/// [spans] without the white-space-only results at either end.
List<InlineResult> trimWhitespace(List<InlineResult> spans) {
  var start = 0;
  var end = spans.length;
  while (start < end && spans[start].isWhitespaceOnly) {
    start++;
  }
  while (end > start && spans[end - 1].isWhitespaceOnly) {
    end--;
  }
  return spans.sublist(start, end);
}

// Collapsible white space at the start or end of a line's text.
final RegExp _leadingCollapsible = RegExp(r'^[ \t\n\r\f\v]+');
final RegExp _trailingCollapsible = RegExp(r'[ \t\n\r\f\v]+$');
final RegExp _leadingSpaces = RegExp(r'^[ \t\r\f\v]+');

/// HTML collapses an ASCII space even when the two source runs are separated
/// by a style/link boundary. Preserve span metadata and non-breaking spaces.
void collapseAdjacentSpaces(List<InlineSpan> spans) {
  var previousSpace = false;
  var lineStart = false;
  InlineSpan visit(InlineSpan span) {
    if (span is! TextSpan || preservesWhitespace(span)) {
      previousSpace = false;
      lineStart = false;
      return span;
    }
    var text = span.text;
    if (text != null && text.isNotEmpty) {
      if ((previousSpace || lineStart) && text.startsWith(' ')) {
        text = text.substring(1);
      }
      if (text.isNotEmpty) {
        previousSpace = text.endsWith(' ');
        lineStart = text.endsWith('\n');
      }
    }
    final children = span.children?.map(visit).toList();
    return copyTextSpan(span, text: text, children: children);
  }

  for (var i = 0; i < spans.length; i++) {
    spans[i] = visit(spans[i]);
  }
}

/// Strips collapsible whitespace from the [start] (or end) of [span]'s text,
/// recursing into the first/last child with content so a leading space
/// inside a nested run (e.g. `<b>` at the line start, or after an empty
/// `<i></i>`) is trimmed too. A non-breaking space is left intact.
/// [TextSpan] style/recognizer/cursor are preserved; a [WidgetSpan] (e.g. an
/// inline image at the edge) is returned unchanged.
///
/// With [preserveNewlines] (`white-space:pre-line`) a line feed at the start
/// is a preserved segment break, not collapsible space: it starts the block
/// with an empty line, as in a browser.
InlineSpan trimSpanWhitespace(
  InlineSpan span, {
  required bool start,
  bool preserveNewlines = false,
}) {
  if (span is! TextSpan || preservesWhitespace(span)) return span;
  final text = span.text;
  // A source newline has already collapsed to a space. This newline is an
  // explicit BR and must create an empty first line when it precedes text.
  if (start && text == '\n') return span;
  if (text != null && text.isNotEmpty) {
    final trimmed = text.replaceFirst(
      start
          ? (preserveNewlines ? _leadingSpaces : _leadingCollapsible)
          : _trailingCollapsible,
      '',
    );
    if (trimmed == text) return span;
    return copyTextSpan(span, text: trimmed);
  }
  final children = span.children;
  if (children == null || children.isEmpty) return span;
  // Empty formatting spans (`<b></b>`) create no text: the edge is the
  // first (or last) child with content.
  final step = start ? 1 : -1;
  var i = start ? 0 : children.length - 1;
  while (i >= 0 && i < children.length && !hasInlineContent(children[i])) {
    i += step;
  }
  if (i < 0 || i >= children.length) return span;
  final trimmed = trimSpanWhitespace(
    children[i],
    start: start,
    preserveNewlines: preserveNewlines,
  );
  if (identical(trimmed, children[i])) return span;
  final newChildren = List<InlineSpan>.of(children)..[i] = trimmed;
  return copyTextSpan(span, children: newChildren);
}

/// Replaces each tab in [spans] with spaces up to the next tab stop, every
/// [tabSize] columns counted from the start of the line (CSS `tab-size`,
/// 8 by default). Columns are counted in characters, which matches browsers
/// for monospaced text (`<pre>`, plain-text bodies) and approximates them
/// otherwise; an inline widget counts as one column.
///
/// Only preserved white space still contains tabs: collapsing turns every
/// other tab into a space before spans are built.
void expandTabs(List<InlineSpan> spans, {int tabSize = 8}) {
  var column = 0;
  InlineSpan visit(InlineSpan span) {
    if (span is! TextSpan) {
      column++;
      return span;
    }
    final text = span.text;
    String? expanded;
    if (text != null) {
      final buffer = text.contains('\t') ? StringBuffer() : null;
      for (var i = 0; i < text.length; i++) {
        final unit = text.codeUnitAt(i);
        if (unit == 0x09) {
          final spaces = tabSize - column % tabSize;
          buffer!.write(' ' * spaces);
          column += spaces;
          continue;
        }
        buffer?.writeCharCode(unit);
        if (unit == 0x0a) {
          column = 0;
        } else if (unit < 0xdc00 || unit > 0xdfff) {
          // A low surrogate completes a character counted already.
          column++;
        }
      }
      expanded = buffer?.toString();
    }
    List<InlineSpan>? children;
    if (span.children case final original?) {
      for (var i = 0; i < original.length; i++) {
        final child = visit(original[i]);
        if (!identical(child, original[i])) {
          (children ??= List.of(original))[i] = child;
        }
      }
    }
    return expanded == null && children == null
        ? span
        : copyTextSpan(span, text: expanded, children: children);
  }

  for (var i = 0; i < spans.length; i++) {
    spans[i] = visit(spans[i]);
  }
}

/// Walk the span tree in reverse paint order, retaining each span's style
/// and links while removing the trailing hard breaks and collapsible space.
({TextSpan content, int breakCount}) detachTrailingBreaks(
  TextSpan source,
  bool preserveWhitespace,
) {
  var atEnd = true;
  var breakCount = 0;
  InlineSpan detach(InlineSpan span, bool preserve) {
    if (span is! TextSpan) {
      atEnd = false;
      return span;
    }
    final keepSpaces = preserve || preservesWhitespace(span);
    List<InlineSpan>? children;
    if (span.children case final original?) {
      for (var index = original.length - 1; index >= 0 && atEnd; index--) {
        final child = detach(original[index], keepSpaces);
        if (!identical(child, original[index])) {
          (children ??= List.of(original))[index] = child;
        }
      }
    }
    final text = span.text;
    String? trimmed;
    if (atEnd && text != null) {
      var end = text.length;
      while (end > 0) {
        final char = text.codeUnitAt(end - 1);
        if (char == 0x0a) {
          breakCount++;
        } else if (keepSpaces ||
            (char != 0x20 && char != 0x09 && char != 0x0c && char != 0x0d)) {
          atEnd = false;
          break;
        }
        end--;
      }
      if (end < text.length) trimmed = text.substring(0, end);
    }
    return trimmed == null && children == null
        ? span
        : copyTextSpan(span, text: trimmed, children: children);
  }

  final content = detach(source, preserveWhitespace) as TextSpan;
  return (content: content, breakCount: breakCount);
}
