import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../accessibility/paragraph_semantics.dart';
import 'layout/inline_advances.dart';
import 'layout/inline_box_fragments.dart';
import 'link_gestures.dart';

enum TextWrapping { breakAll, anywhere }

/// Keeps the computed wrapping policy on the text run through link and
/// whitespace processing. A paragraph can contain several different policies.
class WrappingTextSpan extends TextSpan {
  const WrappingTextSpan({
    required this.wrapping,
    this.preserveWhitespace = false,
    super.text,
    super.children,
    super.style,
    super.recognizer,
    super.mouseCursor,
    super.onEnter,
    super.onExit,
    super.semanticsLabel,
    super.locale,
    super.spellOut,
  });

  final TextWrapping? wrapping;

  /// Whether this span and its children keep their white space
  /// (`white-space:pre`/`pre-wrap` inside text that collapses it): edge
  /// trimming and space collapsing across span boundaries skip it.
  final bool preserveWhitespace;
}

/// Whether [span] keeps its white space (see
/// [WrappingTextSpan.preserveWhitespace]).
bool preservesWhitespace(InlineSpan span) =>
    span is WrappingTextSpan && span.preserveWhitespace;

/// A copy of [span] with the given fields replaced. The copy keeps the
/// span's wrapping policy and white-space preservation, and the kind of
/// span ([CopyAsTextSpan], [InlineBoxSpan], [HtmlLinkGroupSpan]). A [style]
/// replaces the style of a plain or copy-as span.
TextSpan copyTextSpan(
  TextSpan span, {
  String? text,
  List<InlineSpan>? children,
  GestureRecognizer? recognizer,
  MouseCursor? cursor,
  String? semanticsLabel,
  TextStyle? style,
}) {
  if (span is HtmlSemanticsGroupSpan) {
    return span.withChildren(children ?? span.children ?? const []);
  }
  if (span is InlineBoxSpan) {
    return span.copy(
      text: text,
      children: children,
      recognizer: recognizer,
      cursor: cursor,
      semanticsLabel: semanticsLabel,
    );
  }
  if (span is HtmlLinkGroupSpan) {
    return span.copy(
      text: text,
      children: children,
      recognizer: recognizer,
      cursor: cursor,
      semanticsLabel: semanticsLabel,
    );
  }
  if (span is CopyAsTextSpan) {
    // Trimmed or split text keeps the copy text of what is left, when the
    // two line up code unit for code unit.
    final old = span.text!;
    final value = text ?? old;
    final at = old.indexOf(value);
    if ((span.copyText.isEmpty || span.copyText.length == old.length) &&
        at >= 0) {
      return CopyAsTextSpan(
        copyText: span.copyText.isEmpty
            ? ''
            : span.copyText.substring(at, at + value.length),
        silent: span.silent,
        wrapping: span.wrapping,
        preserveWhitespace: span.preserveWhitespace,
        text: value,
        children: children ?? span.children,
        style: style ?? span.style,
        recognizer: recognizer ?? span.recognizer,
        mouseCursor: cursor ?? span.mouseCursor,
        onEnter: span.onEnter,
        onExit: span.onExit,
        semanticsLabel: semanticsLabel ?? span.semanticsLabel,
        locale: span.locale,
        spellOut: span.spellOut,
      );
    }
  }
  return WrappingTextSpan(
    wrapping: span is WrappingTextSpan ? span.wrapping : null,
    preserveWhitespace: preservesWhitespace(span),
    text: text ?? span.text,
    children: children ?? span.children,
    style: style ?? span.style,
    recognizer: recognizer ?? span.recognizer,
    mouseCursor: cursor ?? span.mouseCursor,
    onEnter: span.onEnter,
    onExit: span.onExit,
    semanticsLabel: semanticsLabel ?? span.semanticsLabel,
    locale: span.locale,
    spellOut: span.spellOut,
  );
}

/// A character that stands for nothing in selected (copied) text.
///
/// A span that draws text which is not the document's own text (the spaces
/// that widen a tab, hidden text) gives this character in its plain text
/// for selection instead, one per code unit, so text offsets stay intact.
/// The view's selection removes it from what is copied. U+FDD0 is a Unicode
/// noncharacter, reserved for such internal use.
const selectionFiller = '\ufdd0';

/// Text drawn as [text] that a selection copies as [copyText] (which may be
/// shorter: the rest of the text copies as nothing).
///
/// Screen readers read [text] (or [semanticsLabel]).
class CopyAsTextSpan extends WrappingTextSpan {
  /// Creates a span drawn as [text] that copies as [copyText].
  const CopyAsTextSpan({
    required this.copyText,
    this.silent = false,
    required String super.text,
    super.wrapping,
    super.preserveWhitespace,
    super.children,
    super.style,
    super.recognizer,
    super.mouseCursor,
    super.onEnter,
    super.onExit,
    super.semanticsLabel,
    super.locale,
    super.spellOut,
  });

  /// What a selection of the whole [text] copies.
  final String copyText;

  /// Whether screen readers skip [text] (hidden text that still takes
  /// space). Unlike an empty [semanticsLabel], the span's plain text stays
  /// its text.
  final bool silent;

  @override
  void computeSemanticsInformation(
    List<InlineSpanSemanticsInformation> collector, {
    Locale? inheritedLocale,
    bool inheritedSpellOut = false,
  }) {
    if (!silent) {
      super.computeSemanticsInformation(
        collector,
        inheritedLocale: inheritedLocale,
        inheritedSpellOut: inheritedSpellOut,
      );
      return;
    }
    collector.add(
      InlineSpanSemanticsInformation(
        text!,
        semanticsLabel: '',
        recognizer: recognizer,
      ),
    );
    for (final child in children ?? const <InlineSpan>[]) {
      if (child is TextSpan) {
        child.computeSemanticsInformation(
          collector,
          inheritedLocale: locale ?? inheritedLocale,
          inheritedSpellOut: spellOut ?? inheritedSpellOut,
        );
      } else {
        child.computeSemanticsInformation(collector);
      }
    }
  }

  @override
  void computeToPlainText(
    StringBuffer buffer, {
    bool includeSemanticsLabels = true,
    bool includePlaceholders = true,
  }) {
    if (includeSemanticsLabels) {
      super.computeToPlainText(
        buffer,
        includeSemanticsLabels: includeSemanticsLabels,
        includePlaceholders: includePlaceholders,
      );
      return;
    }
    // Selection: one code unit for each of the text's.
    final length = text!.length;
    final copied = copyText.length <= length
        ? copyText
        : copyText.substring(0, length);
    buffer
      ..write(copied)
      ..write(selectionFiller * (length - copied.length));
    for (final child in children ?? const <InlineSpan>[]) {
      child.computeToPlainText(
        buffer,
        includeSemanticsLabels: includeSemanticsLabels,
        includePlaceholders: includePlaceholders,
      );
    }
  }

  @override
  RenderComparison compareTo(InlineSpan other) {
    final result = super.compareTo(other);
    if (result == RenderComparison.identical &&
        (other is! CopyAsTextSpan ||
            other.copyText != copyText ||
            other.silent != silent)) {
      return RenderComparison.metadata;
    }
    return result;
  }

  @override
  bool operator ==(Object other) =>
      super == other &&
      other is CopyAsTextSpan &&
      other.copyText == copyText &&
      other.silent == silent;

  @override
  int get hashCode => Object.hash(super.hashCode, copyText, silent);
}

/// [text] without the [selectionFiller]s of [CopyAsTextSpan]s.
String withoutSelectionFillers(String text) => text.contains(selectionFiller)
    ? text.replaceAll(selectionFiller, '')
    : text;

const softBreak = '\u200b';
final _nonBreaking = RegExp(r'[\s\u200b\u2060\ufeff]');
// Flutter already applies its Unicode line breaking, including in CJK text.
// Add opportunities inside alphabetic words whose letters do not join across
// clusters. Inserting format controls into joining scripts changes shaping.
final _nonJoiningLetter = RegExp(
  r'^[\p{Script=Latin}\p{Script=Greek}\p{Script=Cyrillic}\p{Nd}]',
  unicode: true,
);

/// Whether the cluster [start]..[end] of [text] is white space or a
/// character that prevents a break around it (`_nonBreaking`).
bool _isNonBreaking(String text, int start, int end) {
  if (end - start == 1) {
    final unit = text.codeUnitAt(start);
    if (unit < 0x80) return unit == 0x20 || (unit >= 0x09 && unit <= 0x0d);
  }
  return _nonBreaking.hasMatch(text.substring(start, end));
}

/// Whether the cluster [start]..[end] of [text] starts with a letter of a
/// script whose letters do not join, or a digit (`_nonJoiningLetter`).
bool _isNonJoiningLetter(String text, int start, int end) {
  final unit = text.codeUnitAt(start);
  if (unit < 0x80) {
    return (unit >= 0x30 && unit <= 0x39) ||
        (unit >= 0x41 && unit <= 0x5a) ||
        (unit >= 0x61 && unit <= 0x7a);
  }
  return _nonJoiningLetter.hasMatch(text.substring(start, end));
}

class ParagraphWrap {
  ParagraphWrap(TextSpan source) : text = source {
    final layoutBreaks = <int>[];
    final intrinsicBreaks = <int>[];
    var offset = 0;
    ({bool breaking, bool nonJoining})? previous;
    TextWrapping? previousWrapping;
    var authoredSoftBreak = false;
    source.visitChildren((span) {
      if (span is! TextSpan) {
        offset++; // A WidgetSpan occupies one placeholder code unit.
        previous = null;
        previousWrapping = null;
        return true;
      }
      final run = span.text!;
      authoredSoftBreak |= run.contains(softBreak);
      final wrapping = span is WrappingTextSpan ? span.wrapping : null;
      if (wrapping == null) {
        offset += run.length;
        previous = null;
      } else {
        // One pass over the clusters; ASCII ones are classified by their
        // code unit, without a regular expression.
        final base = offset;
        forEachCluster(run, (start, end) {
          final before = previous;
          final breaking = !_isNonBreaking(run, start, end);
          if (before != null && before.breaking && breaking) {
            final visual =
                wrapping == TextWrapping.breakAll &&
                previousWrapping == TextWrapping.breakAll &&
                before.nonJoining &&
                _isNonJoiningLetter(run, start, end);
            if (visual) layoutBreaks.add(base + start);
            intrinsicBreaks.add(base + start);
          }
          previous = (
            breaking: breaking,
            nonJoining: breaking && _isNonJoiningLetter(run, start, end),
          );
          previousWrapping = wrapping;
        });
        offset += run.length;
      }
      return true;
    });
    // Preserve authored word separators in selection. This paragraph already
    // has explicit opportunities for the engine to use.
    if (authoredSoftBreak) layoutBreaks.clear();
    if (layoutBreaks.isNotEmpty) {
      text = insertSoftBreaks(source, layoutBreaks, preserveSemantics: true);
      hasVisualBreaks = true;
    }
    var inserted = 0;
    for (final offset in intrinsicBreaks) {
      if (inserted < layoutBreaks.length && layoutBreaks[inserted] == offset) {
        inserted++;
      }
      minContentBreaks.add(offset + inserted);
    }
  }

  TextSpan text;
  bool hasVisualBreaks = false;
  final minContentBreaks = <int>[];
}

/// Applies offsets to the span tree without rebuilding any inline widgets or
/// changing the gesture recognizers on links.
TextSpan insertSoftBreaks(
  TextSpan root,
  List<int> offsets, {
  bool preserveSemantics = false,
  String separator = softBreak,
}) {
  var offset = 0;
  var index = 0;
  InlineSpan visit(InlineSpan span) {
    if (index == offsets.length) return span;
    if (span is! TextSpan) {
      offset++;
      return span;
    }
    final text = span.text;
    String? replacement;
    if (text != null) {
      final end = offset + text.length;
      if (offsets[index] < end) {
        final buffer = StringBuffer();
        var start = 0;
        while (index < offsets.length && offsets[index] < end) {
          final local = offsets[index++] - offset;
          buffer
            ..write(text.substring(start, local))
            ..write(separator);
          start = local;
        }
        replacement = (buffer..write(text.substring(start))).toString();
      }
      offset = end;
    }
    final children = span.children?.map(visit).toList(growable: false);
    return copyTextSpan(
      span,
      text: replacement,
      children: children,
      semanticsLabel: preserveSemantics && replacement != null
          ? span.semanticsLabel ?? text
          : null,
    );
  }

  return visit(root) as TextSpan;
}

/// Keeps layout-only soft breaks out of selection and clipboard text.
class SoftBreakSelection extends StatefulWidget {
  const SoftBreakSelection({super.key, required this.child});

  final Widget child;

  @override
  State<SoftBreakSelection> createState() => _SoftBreakSelectionState();
}

class _SoftBreakSelectionState extends State<SoftBreakSelection> {
  final _delegate = _SoftBreakSelectionDelegate();

  @override
  Widget build(BuildContext context) {
    if (SelectionContainer.maybeOf(context) == null) return widget.child;
    return SelectionContainer(delegate: _delegate, child: widget.child);
  }

  @override
  void dispose() {
    _delegate.dispose();
    super.dispose();
  }
}

class _SoftBreakSelectionDelegate extends StaticSelectionContainerDelegate {
  @override
  SelectedContent? getSelectedContent() {
    final content = super.getSelectedContent();
    return content == null
        ? null
        : SelectedContent(
            plainText: content.plainText.replaceAll(softBreak, ''),
          );
  }
}
