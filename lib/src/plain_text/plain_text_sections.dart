/// The structure of a decoded plain-text body: attribution lines, reply
/// and forward separators, signatures, and the quoted, forwarded and
/// signature sections they start. Internal to the package.
library;

import 'package:flutter/foundation.dart' show immutable, internal;

import '../analysis/html_message_sections.dart' show HtmlMessageSectionKind;
import '../analysis/html_quote_text.dart';
import 'plain_text_decoder.dart';

/// What a decoded line is.
@internal
enum PlainTextLineRole {
  /// Text of the message or of a quote.
  text,

  /// A line of the paragraph that introduces a quote (`On … wrote:`).
  attribution,

  /// A reply or forward separator (`-----Original Message-----`,
  /// `---------- Forwarded message ---------`, an underscore rule).
  separator,

  /// A line of a signature, its `-- ` separator included.
  signature,
}

/// A section of a plain-text body: the lines [first] through [last].
@internal
@immutable
final class PlainTextSection {
  /// A section of [kind] at quote [depth] over lines [first]..[last].
  const PlainTextSection({
    required this.kind,
    required this.depth,
    required this.first,
    required this.last,
    this.attribution,
    this.blockStart,
  });

  /// What the section is.
  final HtmlMessageSectionKind kind;

  /// The quote depth of the section's first line.
  final int depth;

  /// The index of the first line.
  final int first;

  /// The index of the last line (inclusive).
  final int last;

  /// The introducing line or separator text, if any.
  final String? attribution;

  /// For a quote block section: the index of the block's first quoted line
  /// (after its attribution).
  final int? blockStart;

  @override
  bool operator ==(Object other) =>
      other is PlainTextSection &&
      other.kind == kind &&
      other.depth == depth &&
      other.first == first &&
      other.last == last &&
      other.attribution == attribution &&
      other.blockStart == blockStart;

  @override
  int get hashCode =>
      Object.hash(kind, depth, first, last, attribution, blockStart);

  @override
  String toString() =>
      'PlainTextSection(${kind.name} at $depth, $first..$last'
      '${attribution == null ? '' : ', "$attribution"'})';
}

/// The roles of [lines] and their sections.
@internal
@immutable
final class PlainTextStructure {
  /// The structure [roles] and [sections] of a body.
  const PlainTextStructure(this.roles, this.sections);

  /// The role of each line.
  final List<PlainTextLineRole> roles;

  /// The sections, ordered by their first line (an outer section before
  /// the sections nested in it).
  final List<PlainTextSection> sections;
}

/// The longest attribution paragraph, in source lines.
const int _maxAttributionLines = 3;

/// The longest attribution paragraph, in characters.
const int _maxAttributionLength = 300;

/// The most non-empty lines a fixed-format `--` separator may be followed
/// by in its signature.
const int _maxLooseSignatureLines = 15;

/// Finds the attributions, separators, signatures and sections of [lines].
///
/// - A separator at depth d (`-----Original Message-----` and its
///   translations, Thunderbird's `-------- Original Message --------`, a
///   rule of ten or more underscores followed within two lines by a
///   `From:` header line, which are replies, or Gmail's, Thunderbird's and
///   Apple Mail's forward separators) starts a section that runs to the end
///   of depth d's scope (until the depth drops below d).
/// - Each block of depth-1 lines is a quote section, with its attribution:
///   the last paragraph at depth 0 directly before it (at most one empty
///   line between them) of at most three source lines or 300 characters,
///   ending in `:` or `：`.
/// - A signature separator at depth d (`-- `; in fixed format also a line
///   that is exactly `--` followed by at most 15 non-empty lines) starts a
///   signature that ends where the depth drops below d, at a reply or
///   forward separator of depth d, where a quote section starts, or at the
///   end of the body.
///
/// Linear in the number of lines.
@internal
PlainTextStructure findPlainTextStructure(
  List<PlainTextLine> lines, {
  required bool flowed,
}) {
  final count = lines.length;
  final roles = List<PlainTextLineRole>.filled(count, PlainTextLineRole.text);
  if (count == 0) return PlainTextStructure(roles, const []);
  // The last line of each line's depth scope (the line before the next
  // shallower one), by a monotonic stack.
  final scopeEnd = List<int>.filled(count, count - 1);
  final stack = <int>[];
  for (var i = 0; i < count; i++) {
    final depth = lines[i].depth;
    while (stack.isNotEmpty && lines[stack.last].depth > depth) {
      scopeEnd[stack.removeLast()] = i - 1;
    }
    stack.add(i);
  }
  final sections = <PlainTextSection>[];
  // Separators.
  final separators = List<HtmlMessageSectionKind?>.filled(count, null);
  for (var i = 0; i < count; i++) {
    final kind = _separatorKind(lines, i);
    if (kind == null) continue;
    separators[i] = kind;
    roles[i] = PlainTextLineRole.separator;
    sections.add(
      PlainTextSection(
        kind: kind,
        depth: lines[i].depth,
        first: i,
        last: scopeEnd[i],
        attribution: lines[i].text.trim(),
      ),
    );
  }
  // Quote blocks (depth 1 and deeper) with their attributions.
  final sectionStarts = List<bool>.filled(count, false);
  for (final section in sections) {
    sectionStarts[section.first] = true;
  }
  var i = 0;
  while (i < count) {
    final outer = i == 0 ? 0 : lines[i - 1].depth;
    if (lines[i].depth <= outer) {
      i++;
      continue;
    }
    // A deeper block starts at line i.
    final attribution = _attributionBefore(lines, i, outer, separators);
    if (attribution != null) {
      for (var k = attribution.$1; k <= attribution.$2; k++) {
        roles[k] = PlainTextLineRole.attribution;
      }
    }
    if (outer == 0) {
      // A block of the message's own level: one quote section from its
      // attribution (or its first line) through its last quoted line.
      var end = i;
      while (end + 1 < count && lines[end + 1].depth >= 1) {
        end++;
      }
      final first = attribution?.$1 ?? i;
      sectionStarts[first] = true;
      sections.add(
        PlainTextSection(
          kind: HtmlMessageSectionKind.quote,
          depth: 0,
          first: first,
          last: end,
          attribution: attribution?.$3,
          blockStart: i,
        ),
      );
    }
    i++;
  }
  // Signatures.
  for (var s = 0; s < count; s++) {
    if (roles[s] != PlainTextLineRole.text) continue;
    final line = lines[s];
    final strict = line.text == '-- ';
    final loose = !flowed && line.text == '--';
    if (!strict && !loose) continue;
    final depth = line.depth;
    var end = s;
    var nonEmpty = 0;
    while (end + 1 < count) {
      final next = end + 1;
      final nextDepth = lines[next].depth;
      if (nextDepth < depth) break;
      if (nextDepth == depth && separators[next] != null) break;
      if (sectionStarts[next]) break;
      if (depth == 0 && nextDepth >= 1) break;
      end = next;
      if (!lines[next].isEmpty) nonEmpty++;
      // A loose separator with too long a signature is no separator: stop
      // here, so a body of many `--` lines stays linear.
      if (loose && !strict && nonEmpty > _maxLooseSignatureLines) break;
    }
    if (loose && !strict && nonEmpty > _maxLooseSignatureLines) continue;
    for (var k = s; k <= end; k++) {
      if (lines[k].depth == depth) roles[k] = PlainTextLineRole.signature;
    }
    sections.add(
      PlainTextSection(
        kind: HtmlMessageSectionKind.signature,
        depth: depth,
        first: s,
        last: end,
      ),
    );
    s = end;
  }
  sections.sort((a, b) {
    final byFirst = a.first.compareTo(b.first);
    return byFirst != 0 ? byFirst : b.last.compareTo(a.last);
  });
  return PlainTextStructure(roles, List.unmodifiable(sections));
}

/// The reply or forward separator kind of line [index], or null.
HtmlMessageSectionKind? _separatorKind(List<PlainTextLine> lines, int index) {
  final text = lines[index].text;
  if (text.isEmpty) return null;
  if (HtmlQuoteText.isForwardSeparator(text)) {
    return HtmlMessageSectionKind.forward;
  }
  if (HtmlQuoteText.isOriginalMessageSeparator(text)) {
    return HtmlMessageSectionKind.quote;
  }
  if (HtmlQuoteText.isUnderscoreRule(text)) {
    final depth = lines[index].depth;
    for (var k = index + 1; k <= index + 2 && k < lines.length; k++) {
      if (lines[k].depth != depth) break;
      if (HtmlQuoteText.isHeaderLabel(lines[k].text)) {
        return HtmlMessageSectionKind.quote;
      }
    }
  }
  return null;
}

/// The attribution paragraph at [depth] directly before the deeper block
/// that starts at line [block]: its first and last line and its text, or
/// null when there is none.
(int, int, String)? _attributionBefore(
  List<PlainTextLine> lines,
  int block,
  int depth,
  List<HtmlMessageSectionKind?> separators,
) {
  var last = block - 1;
  if (last < 0 || lines[last].depth != depth) return null;
  if (lines[last].isEmpty) {
    last--;
    if (last < 0 || lines[last].depth != depth || lines[last].isEmpty) {
      return null;
    }
  }
  if (separators[last] != null) return null;
  final ending = lines[last].text.trimRight();
  if (!ending.endsWith(':') && !ending.endsWith('：')) return null;
  var first = last;
  var physical = lines[last].physicalLines;
  var length = lines[last].text.length;
  while (first - 1 >= 0) {
    final previous = lines[first - 1];
    if (previous.depth != depth ||
        previous.isEmpty ||
        separators[first - 1] != null) {
      break;
    }
    physical += previous.physicalLines;
    length += previous.text.length + 1;
    if (physical > _maxAttributionLines || length > _maxAttributionLength) {
      return null;
    }
    first--;
  }
  if (physical > _maxAttributionLines || length > _maxAttributionLength) {
    return null;
  }
  final text = [
    for (var k = first; k <= last; k++) lines[k].text.trim(),
  ].join(' ');
  return (first, last, text);
}
