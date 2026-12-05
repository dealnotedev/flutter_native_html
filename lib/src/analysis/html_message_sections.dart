/// Detection of quoted history, forwarded messages and signatures in the
/// sanitized DOM of a message.
///
/// Detectors work on the `package:html` DOM that element handlers receive,
/// never on computed styles, so they can run while a message is built as
/// well as in an analysis isolate.
library;

import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart' show TextRange;
import 'package:html/dom.dart' as dom;

import '../css/css_parser.dart';
import 'html_quote_text.dart';

/// What a detected section of a message is.
enum HtmlMessageSectionKind {
  /// Quoted history of a reply.
  quote,

  /// A forwarded message.
  forward,

  /// The sender's signature.
  signature,
}

/// One rendered line of a block's inline content, as offered to
/// [HtmlSectionDetector.matchLines].
///
/// A block's lines are its inline content split at `<br>` and, under
/// preserved white space (`<pre>`, `white-space: pre*`), at line feeds;
/// nested blocks end a line. The four boundary fields are DOM Range
/// boundary points: a text node with a character offset, or an element
/// with a child index.
@immutable
class HtmlTextLine {
  /// A line reading [text] from ([startNode], [startOffset]) to
  /// ([endNode], [endOffset]).
  const HtmlTextLine({
    required this.text,
    required this.startNode,
    required this.startOffset,
    required this.endNode,
    required this.endOffset,
  });

  /// The line's text, white space (no-break spaces included) collapsed to
  /// single spaces and trimmed. Empty for a blank line.
  final String text;

  /// The node the line's first character is in (for a blank line, the
  /// element of the line break).
  final dom.Node startNode;

  /// The offset of the line's start in [startNode].
  final int startOffset;

  /// The node the line's last character is in.
  final dom.Node endNode;

  /// The offset just after the line's last character in [endNode].
  final int endOffset;

  /// Whether the line has no text.
  bool get isBlank => text.isEmpty;

  @override
  bool operator ==(Object other) =>
      other is HtmlTextLine &&
      other.text == text &&
      identical(other.startNode, startNode) &&
      other.startOffset == startOffset &&
      identical(other.endNode, endNode) &&
      other.endOffset == endOffset;

  @override
  int get hashCode => Object.hash(
    text,
    identityHashCode(startNode),
    startOffset,
    identityHashCode(endNode),
    endOffset,
  );

  @override
  String toString() => 'HtmlTextLine("$text")';
}

enum _MatchShape { nodes, toEnd, range }

/// What an [HtmlSectionDetector] found: the extent of a section, its
/// attribution and whether it is a forwarded message.
@immutable
class HtmlSectionMatch {
  /// The section is the sibling nodes from [first] through [last] (just
  /// [first] when [last] is null).
  const HtmlSectionMatch.nodes(
    dom.Node first, {
    dom.Node? last,
    this.attribution,
    this.isForward = false,
  }) : _shape = _MatchShape.nodes,
       startNode = first,
       startOffset = 0,
       endNode = last ?? first,
       endOffset = 0;

  /// The section runs from [start] to the end of the document.
  ///
  /// For a text node, [offset] is a character offset into it. For an
  /// element, an [offset] of 0 starts the section just before the element;
  /// a larger one is a child index inside it.
  const HtmlSectionMatch.toEnd(
    dom.Node start, {
    int offset = 0,
    this.attribution,
    this.isForward = false,
  }) : _shape = _MatchShape.toEnd,
       startNode = start,
       startOffset = offset,
       endNode = null,
       endOffset = 0;

  /// The section is the DOM range from ([startNode], [startOffset]) to
  /// ([endNode], [endOffset]), end exclusive, with DOM Range semantics.
  const HtmlSectionMatch.range({
    required this.startNode,
    this.startOffset = 0,
    required dom.Node this.endNode,
    required this.endOffset,
    this.attribution,
    this.isForward = false,
  }) : _shape = _MatchShape.range;

  final _MatchShape _shape;

  /// The first node of the section, or its start container.
  final dom.Node startNode;

  /// The start offset (see the constructors).
  final int startOffset;

  /// The last node of a [HtmlSectionMatch.nodes] match, the end container
  /// of a [HtmlSectionMatch.range] match, null for
  /// [HtmlSectionMatch.toEnd].
  final dom.Node? endNode;

  /// The end offset of a [HtmlSectionMatch.range] match.
  final int endOffset;

  /// The line that introduces the section, such as
  /// `On Mon, 3 Mar 2025, Ann <ann@example.com> wrote:`.
  final String? attribution;

  /// Whether the section is a forwarded message rather than quoted history.
  final bool isForward;

  /// Whether the section runs to the end of the document.
  bool get extendsToEnd => _shape == _MatchShape.toEnd;

  @override
  bool operator ==(Object other) =>
      other is HtmlSectionMatch &&
      other._shape == _shape &&
      identical(other.startNode, startNode) &&
      other.startOffset == startOffset &&
      identical(other.endNode, endNode) &&
      other.endOffset == endOffset &&
      other.attribution == attribution &&
      other.isForward == isForward;

  @override
  int get hashCode => Object.hash(
    _shape,
    identityHashCode(startNode),
    startOffset,
    identityHashCode(endNode),
    endOffset,
    attribution,
    isForward,
  );

  @override
  String toString() =>
      'HtmlSectionMatch(${_shape.name}${isForward ? ', forward' : ''}'
      '${attribution == null ? '' : ', "$attribution"'})';
}

/// Finds one kind of section (see [HtmlQuoteDetector] and
/// [HtmlSignatureDetector]) in a message's DOM.
///
/// [detectHtmlSections] asks each detector about every element outside the
/// sections found so far ([matchElement]), and offers it every line of
/// every block ([matchLines]). Return null for no match. A detector should
/// be cheap: it is asked about every element.
///
/// Built-in detectors are `static const` instances, so lists of them
/// compare with `==`; a custom detector that is not const must implement
/// `==` and `hashCode`.
abstract class HtmlSectionDetector {
  /// Const constructor for subclasses.
  const HtmlSectionDetector();

  /// A stable name of the detector, reported in
  /// [HtmlDetectedSection.detector] and in analysis warnings.
  String get id;

  /// The section that starts at [element], or null.
  HtmlSectionMatch? matchElement(dom.Element element) => null;

  /// The section that starts at line [index] of [lines] (the lines of one
  /// block), or null.
  HtmlSectionMatch? matchLines(List<HtmlTextLine> lines, int index) => null;
}

/// Finds quoted history or forwarded messages.
///
/// [defaults] recognises the markup of Gmail, Outlook on the web, Outlook
/// for Windows (Word HTML), Apple Mail, Thunderbird, Yahoo and Proton, any
/// `blockquote[type=cite]`, and the plain-text conventions (attribution
/// lines followed by `>` lines, `-----Original Message-----`).
abstract class HtmlQuoteDetector extends HtmlSectionDetector {
  /// Const constructor for subclasses.
  const HtmlQuoteDetector();

  /// Gmail: `div.gmail_quote` (or `gmail_quote_container`), or a lone
  /// `blockquote.gmail_quote`. The attribution is the `.gmail_attr` text; a
  /// `---------- Forwarded message ---------` attribution is a forward.
  static const HtmlQuoteDetector gmail = _GmailQuote();

  /// Outlook on the web, Outlook.com and the new Outlook: everything after
  /// `#appendonsend`, from the `<hr>` before `div#divRplyFwdMsg`, from
  /// legacy Hotmail's `hr#stopSpelling`, and
  /// `div#mail-editor-reference-message-container`.
  static const HtmlQuoteDetector outlookWeb = _OutlookWebQuote();

  /// Outlook for Windows (Word HTML): from a header block in a div with only
  /// a solid top border (`border:none;border-top:solid #E1E1E1 1.0pt`), the
  /// `_MailOriginal` bookmark or `div.OutlookMessageHeader`, to the end. A
  /// `FW:`/`Fwd:` subject is a forward.
  static const HtmlQuoteDetector outlookDesktop = _OutlookDesktopQuote();

  /// Apple Mail: a `blockquote[type=cite]` introduced by an attribution
  /// (inside it, or just before it), from the attribution through the
  /// blockquote. `Begin forwarded message:` makes it a forward.
  static const HtmlQuoteDetector appleMail = _AppleMailQuote();

  /// Thunderbird: `div.moz-cite-prefix` and the `blockquote[type=cite]` after
  /// it; `div.moz-forward-container` is a forward.
  static const HtmlQuoteDetector thunderbird = _ThunderbirdQuote();

  /// Yahoo: an element whose class or id contains `yahoo_quoted`.
  static const HtmlQuoteDetector yahoo = _YahooQuote();

  /// Proton Mail: `div.protonmail_quote` or `blockquote.protonmail_quote`.
  static const HtmlQuoteDetector proton = _ProtonQuote();

  /// Any remaining `blockquote[type=cite]`.
  static const HtmlQuoteDetector citeBlockquote = _CiteBlockquote();

  /// Plain-text conventions (for messages of plain-text clients and
  /// `<pre>`): an attribution line (see [HtmlQuoteText.attributionLength])
  /// directly followed by `>` lines or a `<blockquote>`, and the original
  /// and forwarded message separators (to the end of the message).
  static const HtmlQuoteDetector plainText = _PlainTextQuote();

  /// Every built-in quote detector, in the order they are asked.
  static const List<HtmlQuoteDetector> defaults = [
    gmail,
    outlookWeb,
    outlookDesktop,
    appleMail,
    thunderbird,
    yahoo,
    proton,
    citeBlockquote,
    plainText,
  ];
}

/// Finds the sender's signature.
///
/// Signatures are recognised only outside quoted sections.
abstract class HtmlSignatureDetector extends HtmlSectionDetector {
  /// Const constructor for subclasses.
  const HtmlSignatureDetector();

  /// Gmail: `div.gmail_signature` (or `[data-smartmail=gmail_signature]`),
  /// with the `.gmail_signature_prefix` (`-- `) before it.
  static const HtmlSignatureDetector gmail = _GmailSignature();

  /// Apple Mail on iOS: `#AppleMailSignature`.
  static const HtmlSignatureDetector appleMail = _AppleMailSignature();

  /// Outlook: `div#Signature`, `#ms-outlook-mobile-signature`, and the Word
  /// `_MailAutoSig` bookmark (from its paragraph on).
  static const HtmlSignatureDetector outlook = _OutlookSignature();

  /// Thunderbird: `.moz-signature`.
  static const HtmlSignatureDetector thunderbird = _ThunderbirdSignature();

  /// Proton Mail: `.protonmail_signature_block`.
  static const HtmlSignatureDetector proton = _ProtonSignature();

  /// The RFC 3676 delimiter: a line that is exactly `-- ` (or `--` and a
  /// no-break space, or `--` alone), from that line on.
  static const HtmlSignatureDetector sigDash = _SigDashSignature();

  /// Every built-in signature detector, in the order they are asked.
  static const List<HtmlSignatureDetector> defaults = [
    gmail,
    appleMail,
    outlook,
    thunderbird,
    proton,
    sigDash,
  ];
}

/// A section [detectHtmlSections] found, as a range of the live DOM.
///
/// The boundaries have W3C DOM Range semantics: a text node with a
/// character offset or a container with a child index; the end is
/// exclusive. Keep it only as long as the DOM is not changed.
@immutable
class HtmlDetectedSection {
  /// A section of [kind] found by [detector].
  const HtmlDetectedSection({
    required this.kind,
    required this.detector,
    this.attribution,
    required this.startContainer,
    required this.startOffset,
    required this.endContainer,
    required this.endOffset,
    this.extendsToEnd = false,
  }) : _order = null;

  const HtmlDetectedSection._(
    this._order, {
    required this.kind,
    required this.detector,
    required this.attribution,
    required this.startContainer,
    required this.startOffset,
    required this.endContainer,
    required this.endOffset,
    required this.extendsToEnd,
  });

  /// What the section is.
  final HtmlMessageSectionKind kind;

  /// The [HtmlSectionDetector.id] of the detector that found it.
  final String detector;

  /// The line that introduces the section, if the detector found one.
  final String? attribution;

  /// The node the section starts in.
  final dom.Node startContainer;

  /// The offset of the start in [startContainer].
  final int startOffset;

  /// The node the section ends in.
  final dom.Node endContainer;

  /// The offset of the (exclusive) end in [endContainer].
  final int endOffset;

  /// Whether the section runs to the end of the scanned root.
  final bool extendsToEnd;

  final HtmlDomOrder? _order;

  /// Whether [node] (with its subtree) lies inside the section.
  bool contains(dom.Node node) {
    final order = _order;
    if (order != null) {
      final start = order.positionOf(startContainer, startOffset);
      final end = order.positionOf(endContainer, endOffset);
      final first = order.startOf(node);
      final last = order.endOf(node);
      if (start != null && end != null && first != null && last != null) {
        return start <= first && last <= end;
      }
    }
    final parent = node.parentNode;
    if (parent == null) return false;
    final index = parent.nodes.indexOf(node);
    return _comparePoints(startContainer, startOffset, parent, index) <= 0 &&
        _comparePoints(parent, index + 1, endContainer, endOffset) <= 0;
  }

  @override
  bool operator ==(Object other) =>
      other is HtmlDetectedSection &&
      other.kind == kind &&
      other.detector == detector &&
      other.attribution == attribution &&
      identical(other.startContainer, startContainer) &&
      other.startOffset == startOffset &&
      identical(other.endContainer, endContainer) &&
      other.endOffset == endOffset &&
      other.extendsToEnd == extendsToEnd;

  @override
  int get hashCode => Object.hash(
    kind,
    detector,
    attribution,
    identityHashCode(startContainer),
    startOffset,
    identityHashCode(endContainer),
    endOffset,
    extendsToEnd,
  );

  @override
  String toString() =>
      'HtmlDetectedSection(${kind.name} by $detector'
      '${extendsToEnd ? ', to end' : ''}'
      '${attribution == null ? '' : ', "$attribution"'})';
}

/// Finds quoted history, forwarded messages and signatures below [root]
/// (normally `ParsedEmail.root`).
///
/// One pre-order walk asks, for each element outside the sections found so
/// far, the [quoteDetectors] and then the [signatureDetectors] in list
/// order; the first match wins. Each block's lines are then offered to
/// `matchLines` once. Matched content is not scanned again (nested quotes
/// belong to the outer section), and a quote that runs to the end of the
/// message ends the scan. Signatures are recognised only outside quotes; a
/// signature that runs to the end is cut where the next section starts.
///
/// Subtrees for which [isHidden] returns true are skipped. A detector that
/// throws is reported to [onDetectorError] and not asked again in this
/// scan. The result is in document order, and its sections never overlap.
///
/// ```dart
/// final email = HtmlEmailParser().parse(html);
/// for (final section in detectHtmlSections(email.root)) {
///   if (section.kind == HtmlMessageSectionKind.quote &&
///       section.extendsToEnd) {
///     // Collapse the trailing history behind a "…" toggle.
///   }
/// }
/// ```
List<HtmlDetectedSection> detectHtmlSections(
  dom.Element root, {
  List<HtmlQuoteDetector> quoteDetectors = HtmlQuoteDetector.defaults,
  List<HtmlSignatureDetector> signatureDetectors =
      HtmlSignatureDetector.defaults,
  bool Function(dom.Element element)? isHidden,
  void Function(HtmlSectionDetector detector, Object error, StackTrace stack)?
  onDetectorError,
}) => detectSectionsIn(
  HtmlDomOrder(root),
  quoteDetectors: quoteDetectors,
  signatureDetectors: signatureDetectors,
  isHidden: isHidden,
  onDetectorError: onDetectorError,
);

/// [detectHtmlSections] over an existing [order]. Internal to the package.
@internal
List<HtmlDetectedSection> detectSectionsIn(
  HtmlDomOrder order, {
  List<HtmlQuoteDetector> quoteDetectors = HtmlQuoteDetector.defaults,
  List<HtmlSignatureDetector> signatureDetectors =
      HtmlSignatureDetector.defaults,
  bool Function(dom.Element element)? isHidden,
  void Function(HtmlSectionDetector detector, Object error, StackTrace stack)?
  onDetectorError,
}) => _Scanner(
  order,
  quoteDetectors,
  signatureDetectors,
  isHidden,
  onDetectorError,
).scan();

// --- Results of an analysis ---

/// A DOM boundary point as an index path from `ParsedEmail.root`, so it
/// survives a re-parse: parsing the same HTML with the same sanitizer and
/// limits gives the same tree.
@immutable
class HtmlDomBoundary {
  /// The point at [offset] in the node at [path].
  const HtmlDomBoundary(this.path, this.offset);

  /// The child indexes (over `node.nodes`, so text and comment nodes count)
  /// from the root to the container.
  final List<int> path;

  /// A character offset in a text container, or a child index in an
  /// element container.
  final int offset;

  /// The container and offset in [root], or null when the path or the
  /// offset does not exist there.
  (dom.Node, int)? resolve(dom.Element root) {
    dom.Node node = root;
    for (final index in path) {
      final children = node.nodes;
      if (index < 0 || index >= children.length) return null;
      node = children[index];
    }
    final max = node is dom.Text ? node.data.length : node.nodes.length;
    if (offset < 0 || offset > max) return null;
    return (node, offset);
  }

  /// The boundary of ([container], [offset]) below [root]; null when
  /// [container] is not [root] or one of its descendants.
  static HtmlDomBoundary? of(dom.Element root, dom.Node container, int offset) {
    final path = <int>[];
    dom.Node node = container;
    while (!identical(node, root)) {
      final parent = node.parentNode;
      if (parent == null) return null;
      path.add(_indexOfChild(parent.nodes, node));
      node = parent;
    }
    return HtmlDomBoundary(List.unmodifiable(path.reversed), offset);
  }

  @override
  bool operator ==(Object other) =>
      other is HtmlDomBoundary &&
      other.offset == offset &&
      listEquals(other.path, path);

  @override
  int get hashCode => Object.hash(Object.hashAll(path), offset);

  @override
  String toString() => 'HtmlDomBoundary(${path.join('/')}:$offset)';
}

/// A DOM range between two [HtmlDomBoundary] points, end exclusive.
@immutable
class HtmlDomRange {
  /// The range from [start] to [end].
  const HtmlDomRange(this.start, this.end);

  /// The start point.
  final HtmlDomBoundary start;

  /// The (exclusive) end point.
  final HtmlDomBoundary end;

  @override
  bool operator ==(Object other) =>
      other is HtmlDomRange && other.start == start && other.end == end;

  @override
  int get hashCode => Object.hash(start, end);

  @override
  String toString() => 'HtmlDomRange($start, $end)';
}

/// A quoted, forwarded or signature section of an analysed message (see
/// `HtmlEmailAnalysis.quotedSections` and `HtmlEmailAnalysis.signatures`).
///
/// Plain data: the [range] is an index path, valid for every parse of the
/// same HTML with the same configuration.
@immutable
sealed class HtmlMessageSection {
  const HtmlMessageSection({
    required this.kind,
    required this.detector,
    this.attribution,
    required this.range,
    this.plainTextRange = TextRange.empty,
    this.isTrailing = false,
    this.hasContentBefore = false,
  });

  /// What the section is.
  final HtmlMessageSectionKind kind;

  /// The [HtmlSectionDetector.id] of the detector that found it.
  final String detector;

  /// The introducing line, white space collapsed; null when none was found.
  final String? attribution;

  /// Where the section is in `ParsedEmail.root`.
  final HtmlDomRange range;

  /// The section's text as an index range into `HtmlEmailAnalysis.plainText`
  /// ([TextRange.empty] when it has no text there).
  final TextRange plainTextRange;

  /// Whether no visible text, sized image or link follows the section
  /// outside other sections.
  final bool isTrailing;

  /// Whether visible text or a sized image precedes the section outside
  /// other sections.
  final bool hasContentBefore;

  @override
  bool operator ==(Object other) =>
      other is HtmlMessageSection &&
      other.runtimeType == runtimeType &&
      other.kind == kind &&
      other.detector == detector &&
      other.attribution == attribution &&
      other.range == range &&
      other.plainTextRange == plainTextRange &&
      other.isTrailing == isTrailing &&
      other.hasContentBefore == hasContentBefore;

  @override
  int get hashCode => Object.hash(
    runtimeType,
    kind,
    detector,
    attribution,
    range,
    plainTextRange,
    isTrailing,
    hasContentBefore,
  );
}

/// Quoted history or a forwarded message.
///
/// The recommended collapse rule, which never hides interleaved replies,
/// quote-only forwards or messages that consist only of a quote: collapse
/// only when `isTrailing && hasContentBefore && !isForward`. That matches
/// Gmail, which trims only trailing history and never forwarded messages;
/// Outlook and Apple Mail show the whole thread.
final class HtmlQuotedSection extends HtmlMessageSection {
  /// A quoted section; [kind] is [HtmlMessageSectionKind.quote] or
  /// [HtmlMessageSectionKind.forward].
  const HtmlQuotedSection({
    super.kind = HtmlMessageSectionKind.quote,
    required super.detector,
    super.attribution,
    required super.range,
    super.plainTextRange,
    super.isTrailing,
    super.hasContentBefore,
    this.nestedQuoteDepth = 0,
  }) : assert(kind != HtmlMessageSectionKind.signature);

  /// The plain-data form of a quote [section] that [detectHtmlSections]
  /// found below [root] (for example while a message is built).
  ///
  /// [isTrailing] and [hasContentBefore] are computed from the DOM: text,
  /// images not smaller than tracking pixels and links count as content,
  /// except inside [sections] and inside subtrees for which [isHidden]
  /// returns true. [plainTextRange] is [TextRange.empty]: it is known only
  /// to an analysis.
  factory HtmlQuotedSection.fromDetected(
    HtmlDetectedSection section, {
    required dom.Element root,
    List<HtmlDetectedSection> sections = const [],
    bool Function(dom.Element element)? isHidden,
  }) {
    assert(section.kind != HtmlMessageSectionKind.signature);
    final facts = _DetectedFacts.of(section, root, sections, isHidden);
    return HtmlQuotedSection(
      kind: section.kind,
      detector: section.detector,
      attribution: collapseSectionText(section.attribution),
      range: facts.range,
      isTrailing: facts.isTrailing,
      hasContentBefore: facts.hasContentBefore,
      nestedQuoteDepth: facts.nestedQuoteDepth,
    );
  }

  /// Whether the section is a forwarded message.
  bool get isForward => kind == HtmlMessageSectionKind.forward;

  /// How deeply `<blockquote>`s nest inside the section beyond its own
  /// level: 0 for a single quote, 1 when it quotes a quote, and so on.
  final int nestedQuoteDepth;

  @override
  bool operator ==(Object other) =>
      super == other &&
      other is HtmlQuotedSection &&
      other.nestedQuoteDepth == nestedQuoteDepth;

  @override
  int get hashCode => Object.hash(super.hashCode, nestedQuoteDepth);

  @override
  String toString() =>
      'HtmlQuotedSection(${kind.name} by $detector'
      '${attribution == null ? '' : ', "$attribution"'}'
      '${isTrailing ? ', trailing' : ''}'
      '${hasContentBefore ? ', after content' : ''}'
      '${nestedQuoteDepth > 0 ? ', nested $nestedQuoteDepth' : ''})';
}

/// The sender's signature.
final class HtmlSignatureSection extends HtmlMessageSection {
  /// A signature section.
  const HtmlSignatureSection({
    required super.detector,
    super.attribution,
    required super.range,
    super.plainTextRange,
    super.isTrailing,
    super.hasContentBefore,
  }) : super(kind: HtmlMessageSectionKind.signature);

  /// The plain-data form of a signature [section] found below [root]; see
  /// [HtmlQuotedSection.fromDetected].
  factory HtmlSignatureSection.fromDetected(
    HtmlDetectedSection section, {
    required dom.Element root,
    List<HtmlDetectedSection> sections = const [],
    bool Function(dom.Element element)? isHidden,
  }) {
    final facts = _DetectedFacts.of(section, root, sections, isHidden);
    return HtmlSignatureSection(
      detector: section.detector,
      attribution: collapseSectionText(section.attribution),
      range: facts.range,
      isTrailing: facts.isTrailing,
      hasContentBefore: facts.hasContentBefore,
    );
  }

  @override
  String toString() =>
      'HtmlSignatureSection(by $detector'
      '${isTrailing ? ', trailing' : ''}'
      '${hasContentBefore ? ', after content' : ''})';
}

/// [text] with white space collapsed and trimmed; null when empty.
/// Internal to the package.
@internal
String? collapseSectionText(String? text) {
  if (text == null) return null;
  final collapsed = text.replaceAll(_whiteRun, ' ').trim();
  return collapsed.isEmpty ? null : collapsed;
}

final RegExp _whiteRun = RegExp(r'[\s ]+');

/// The DOM-derived facts of a detected section.
final class _DetectedFacts {
  _DetectedFacts(
    this.range,
    this.isTrailing,
    this.hasContentBefore,
    this.nestedQuoteDepth,
  );

  final HtmlDomRange range;
  final bool isTrailing;
  final bool hasContentBefore;
  final int nestedQuoteDepth;

  static _DetectedFacts of(
    HtmlDetectedSection section,
    dom.Element root,
    List<HtmlDetectedSection> sections,
    bool Function(dom.Element element)? isHidden,
  ) {
    final order = section._order != null && identical(section._order.root, root)
        ? section._order
        : HtmlDomOrder(root);
    final start = HtmlDomBoundary.of(
      root,
      section.startContainer,
      section.startOffset,
    );
    final end = HtmlDomBoundary.of(
      root,
      section.endContainer,
      section.endOffset,
    );
    final range = HtmlDomRange(
      start ?? const HtmlDomBoundary([], 0),
      end ?? HtmlDomBoundary(const [], root.nodes.length),
    );
    final from = order.positionOf(section.startContainer, section.startOffset);
    final to = order.positionOf(section.endContainer, section.endOffset);
    if (from == null || to == null) {
      return _DetectedFacts(range, false, false, 0);
    }
    final others = <(int, int)>[
      for (final other in sections)
        if (order.positionOf(other.startContainer, other.startOffset)
            case final a?)
          if (order.positionOf(other.endContainer, other.endOffset)
              case final b?)
            (a, b),
      (from, to),
    ];
    bool inSection(int position) {
      for (final (a, b) in others) {
        if (position >= a && position < b) return true;
      }
      return false;
    }

    var before = false;
    var after = false;
    final nodes = order.nodes;
    var i = 0;
    while (i < nodes.length) {
      final node = nodes[i];
      if (i > 0 && node is dom.Element && isHidden != null && isHidden(node)) {
        i = order.lastOf(i) + 1;
        continue;
      }
      final position = HtmlDomOrder.pack(i, 0);
      if (_isDomContent(node) && !inSection(position)) {
        if (position < from) before = true;
        if (position >= to) after = true;
      }
      i++;
    }
    return _DetectedFacts(
      range,
      !after,
      before,
      nestedQuoteDepthIn(order, from, to),
    );
  }
}

/// Whether [node] is content for [HtmlMessageSection.isTrailing] without
/// computed styles: non-blank text, an image larger than a tracking pixel,
/// or a link.
bool _isDomContent(dom.Node node) {
  if (node is dom.Text) return !isBlankText(node.data);
  if (node is! dom.Element) return false;
  final tag = node.localName;
  if (tag == 'a') return node.attributes['href'] != null;
  if (tag != 'img') return false;
  bool tiny(String name) {
    final value = double.tryParse(
      (node.attributes[name] ?? '').trim().replaceAll('px', ''),
    );
    return value != null && value <= 2;
  }

  return !tiny('width') && !tiny('height');
}

/// Whether [text] has nothing but white space and invisible filler
/// characters. Internal to the package.
@internal
bool isBlankText(String text) => isBlankTextRange(text, 0, text.length);

/// Whether [text] from [from] to [to] is blank (see [isBlankText]),
/// read in place: it stops at the first content character, so asking at
/// every line of a long text node stays linear. Internal to the package.
@internal
bool isBlankTextRange(String text, int from, int to) {
  for (var i = from; i < to; i++) {
    if (!isFillerOrSpace(text.codeUnitAt(i))) return false;
  }
  return true;
}

/// Whether the UTF-16 unit [c] is white space, a no-break space or an
/// invisible filler character (zero-width spaces and joiners, word joiner,
/// BOM, combining grapheme joiner, soft hyphen, Mongolian vowel
/// separator). Internal to the package.
@internal
bool isFillerOrSpace(int c) =>
    c == 0x20 ||
    c == 0x09 ||
    c == 0x0a ||
    c == 0x0c ||
    c == 0x0d ||
    c == 0x0b ||
    c == 0xa0 ||
    c == 0x200b ||
    c == 0x200c ||
    c == 0x200d ||
    c == 0x2060 ||
    c == 0xfeff ||
    c == 0x034f ||
    c == 0x00ad ||
    c == 0x180e;

/// The deepest nesting of `<blockquote>`s between [from] and [to] beyond
/// the outermost level, 0 when they do not nest. Internal to the package.
@internal
int nestedQuoteDepthIn(HtmlDomOrder order, int from, int to) {
  final nodes = order.nodes;
  var deepest = 0;
  final ends = <int>[];
  final start = HtmlDomOrder.nextIndexAt(from);
  for (var i = start; i < nodes.length; i++) {
    if (HtmlDomOrder.pack(i, 0) >= to) break;
    while (ends.isNotEmpty && ends.last < i) {
      ends.removeLast();
    }
    final node = nodes[i];
    if (node is dom.Element && node.localName == 'blockquote') {
      ends.add(order.lastOf(i));
      if (ends.length > deepest) deepest = ends.length;
    }
  }
  return deepest > 1 ? deepest - 1 : 0;
}

/// Compares two DOM boundary points by tree order: negative when
/// ([a], [aOffset]) comes first.
int _comparePoints(dom.Node a, int aOffset, dom.Node b, int bOffset) {
  if (identical(a, b)) return aOffset.compareTo(bOffset);
  final chainA = _ancestors(a);
  final chainB = _ancestors(b);
  var i = 0;
  while (i < chainA.length &&
      i < chainB.length &&
      identical(chainA[i], chainB[i])) {
    i++;
  }
  if (i == 0) return 0; // Different trees.
  if (i == chainA.length) {
    // a is an ancestor of b: compare a's offset with b's branch.
    final child = chainB[i];
    return a.nodes.indexOf(child) < aOffset ? 1 : -1;
  }
  if (i == chainB.length) {
    final child = chainA[i];
    return b.nodes.indexOf(child) < bOffset ? -1 : 1;
  }
  final parent = chainA[i - 1];
  return parent.nodes
      .indexOf(chainA[i])
      .compareTo(parent.nodes.indexOf(chainB[i]));
}

List<dom.Node> _ancestors(dom.Node node) {
  final chain = <dom.Node>[];
  dom.Node? current = node;
  while (current != null) {
    chain.add(current);
    current = current.parentNode;
  }
  return chain.reversed.toList();
}

// --- DOM order ---

/// The nodes of a DOM subtree in document (pre-) order, with comparable
/// positions for DOM boundary points. Internal to the package.
///
/// A position packs a node's order index and an offset into one integer:
/// `index * 2^30 + offset`. A text node's position offset is a character
/// offset; the position just before a node has offset 0, and the position
/// after a subtree has the largest offset at its last descendant. Packed
/// positions stay below 2^53, so they are exact on the web as well.
@internal
final class HtmlDomOrder {
  /// Indexes every node below and including [root].
  HtmlDomOrder(this.root) {
    final stack = <dom.Node>[root];
    while (stack.isNotEmpty) {
      final node = stack.removeLast();
      final index = nodes.length;
      nodes.add(node);
      _last.add(index);
      _index[node] = index;
      final children = node.nodes;
      for (var i = children.length - 1; i >= 0; i--) {
        stack.add(children[i]);
      }
    }
    // Descendants follow their ancestor, so walking backwards finishes
    // every subtree before its parent takes the subtree's end.
    for (var i = nodes.length - 1; i > 0; i--) {
      final parent = nodes[i].parentNode;
      final p = parent == null ? null : _index[parent];
      if (p != null && _last[i] > _last[p]) _last[p] = _last[i];
    }
  }

  /// The indexed subtree's root.
  final dom.Node root;

  /// The nodes in document order; [root] is first.
  final List<dom.Node> nodes = [];
  final List<int> _last = [];
  final Map<dom.Node, int> _index = HashMap.identity();

  static const int _shift = 1 << 30;
  static const int _maxOffset = _shift - 1;

  /// The order index of [node], or null when it is not in the subtree.
  int? indexOf(dom.Node node) => _index[node];

  /// The order index of the last node of the subtree at [index].
  int lastOf(int index) => _last[index];

  /// The position of order index [index] with [offset].
  static int pack(int index, int offset) =>
      index * _shift +
      (offset < 0 ? 0 : (offset > _maxOffset ? _maxOffset : offset));

  /// The order index of a packed [position].
  static int indexOfPosition(int position) => position ~/ _shift;

  /// The offset of a packed [position].
  static int offsetOfPosition(int position) => position % _shift;

  /// The first order index whose node starts at or after [position].
  static int nextIndexAt(int position) {
    final index = indexOfPosition(position);
    return offsetOfPosition(position) == 0 ? index : index + 1;
  }

  /// The position just before [node]; null outside the subtree.
  int? startOf(dom.Node node) {
    final index = _index[node];
    return index == null ? null : pack(index, 0);
  }

  /// The position just after [node] and its subtree; null outside it.
  int? endOf(dom.Node node) {
    final index = _index[node];
    if (index == null) return null;
    if (node is dom.Text) return pack(index, node.data.length);
    return pack(_last[index], _maxOffset);
  }

  /// The position at the end of the subtree.
  int get end => pack(_last[0], _maxOffset);

  /// The position of the DOM boundary point ([container], [offset]); null
  /// when [container] is outside the subtree.
  int? positionOf(dom.Node container, int offset) {
    final index = _index[container];
    if (index == null) return null;
    if (container is dom.Text) {
      final length = container.data.length;
      return pack(index, offset < 0 ? 0 : (offset > length ? length : offset));
    }
    final children = container.nodes;
    if (offset < children.length) {
      final child = _index[children[offset < 0 ? 0 : offset]];
      if (child != null) return pack(child, 0);
    }
    return pack(_last[index], _maxOffset);
  }
}

// --- Scanner ---

final class _Found {
  _Found({
    required this.kind,
    required this.detector,
    required this.attribution,
    required this.startContainer,
    required this.startOffset,
    required this.start,
    required this.endContainer,
    required this.endOffset,
    required this.end,
    required this.toEnd,
  });

  final HtmlMessageSectionKind kind;
  final String detector;
  final String? attribution;
  final dom.Node startContainer;
  final int startOffset;
  final int start;
  dom.Node endContainer;
  int endOffset;
  int end;
  bool toEnd;
}

final class _Scanner {
  _Scanner(
    this.order,
    this.quotes,
    this.signatures,
    this.isHidden,
    this.onError,
  );

  final HtmlDomOrder order;
  final List<HtmlQuoteDetector> quotes;
  final List<HtmlSignatureDetector> signatures;
  final bool Function(dom.Element element)? isHidden;
  final void Function(HtmlSectionDetector detector, Object error, StackTrace)?
  onError;

  final Set<HtmlSectionDetector> _failed = HashSet.identity();
  final List<_Found> _found = [];
  _Found? _openSignature;
  int _floor = 0;
  bool _done = false;

  List<HtmlDetectedSection> scan() {
    final nodes = order.nodes;
    var i = 0;
    while (i < nodes.length && !_done) {
      final node = nodes[i];
      if (node is! dom.Element) {
        i++;
        continue;
      }
      if (HtmlDomOrder.pack(i, 0) < _floor) {
        final next = HtmlDomOrder.nextIndexAt(_floor);
        i = next > i ? next : i + 1;
        continue;
      }
      if (i > 0 && (isHidden?.call(node) ?? false)) {
        i = order.lastOf(i) + 1;
        continue;
      }
      final next = _askElement(node, i);
      if (next != null) {
        i = next;
        continue;
      }
      if (i == 0 || _blockTags.contains(node.localName)) {
        _offerLines(blockLinesOf(node, isHidden: isHidden));
      }
      i++;
    }
    final open = _openSignature;
    if (open != null) _found.add(open);
    _found.sort((a, b) => a.start.compareTo(b.start));
    return List.unmodifiable([
      for (final found in _found)
        if (found.end > found.start)
          HtmlDetectedSection._(
            order,
            kind: found.kind,
            detector: found.detector,
            attribution: found.attribution,
            startContainer: found.startContainer,
            startOffset: found.startOffset,
            endContainer: found.endContainer,
            endOffset: found.endOffset,
            extendsToEnd: found.toEnd,
          ),
    ]);
  }

  /// Asks every detector about [element] at order index [index]; returns
  /// the index to continue at after an accepted match.
  int? _askElement(dom.Element element, int index) {
    for (final detector in quotes) {
      final match = _ask(detector, () => detector.matchElement(element));
      if (match == null) continue;
      final next = _accept(detector, match, index);
      if (next != null) return next;
    }
    if (_openSignature != null) return null;
    for (final detector in signatures) {
      final match = _ask(detector, () => detector.matchElement(element));
      if (match == null) continue;
      final next = _accept(detector, match, index);
      if (next != null) return next;
    }
    return null;
  }

  void _offerLines(List<HtmlTextLine> lines) {
    for (var index = 0; index < lines.length && !_done; index++) {
      final line = lines[index];
      final position = order.positionOf(line.startNode, line.startOffset);
      if (position == null || position < _floor) continue;
      var matched = false;
      for (final detector in quotes) {
        final match = _ask(detector, () => detector.matchLines(lines, index));
        if (match != null && _accept(detector, match, null) != null) {
          matched = true;
          break;
        }
      }
      if (matched || _openSignature != null) continue;
      for (final detector in signatures) {
        final match = _ask(detector, () => detector.matchLines(lines, index));
        if (match != null && _accept(detector, match, null) != null) break;
      }
    }
  }

  HtmlSectionMatch? _ask(
    HtmlSectionDetector detector,
    HtmlSectionMatch? Function() question,
  ) {
    if (_failed.contains(detector)) return null;
    try {
      return question();
    } catch (error, stack) {
      _failed.add(detector);
      onError?.call(detector, error, stack);
      return null;
    }
  }

  /// Records [match]; returns the order index to continue the walk at
  /// ([current] + 1 when the walk goes on inside it), or null when the
  /// match is rejected (outside the root, empty, or overlapping a section
  /// found before).
  int? _accept(
    HtmlSectionDetector detector,
    HtmlSectionMatch match,
    int? current,
  ) {
    final bounds = _boundsOf(match);
    if (bounds == null) return null;
    final (startContainer, startOffset, endContainer, endOffset) = bounds;
    final start = order.positionOf(startContainer, startOffset);
    final end = order.positionOf(endContainer, endOffset);
    if (start == null || end == null || start < _floor || end <= start) {
      return null;
    }
    final signature = detector is HtmlSignatureDetector;
    final kind = signature
        ? HtmlMessageSectionKind.signature
        : match.isForward
        ? HtmlMessageSectionKind.forward
        : HtmlMessageSectionKind.quote;
    final found = _Found(
      kind: kind,
      detector: detector.id,
      attribution: match.attribution,
      startContainer: startContainer,
      startOffset: startOffset,
      start: start,
      endContainer: endContainer,
      endOffset: endOffset,
      end: end,
      toEnd: match.extendsToEnd,
    );
    if (signature) {
      if (match.extendsToEnd) {
        // Open until the next section starts; quotes are still looked for
        // inside it.
        _openSignature = found;
        return current == null ? 0 : current + 1;
      }
      _found.add(found);
      _floor = end;
      return HtmlDomOrder.nextIndexAt(end);
    }
    final open = _openSignature;
    if (open != null) {
      _openSignature = null;
      if (start > open.start) {
        open
          ..endContainer = startContainer
          ..endOffset = startOffset
          ..end = start
          ..toEnd = false;
        _found.add(open);
      }
    }
    _found.add(found);
    _floor = end;
    if (match.extendsToEnd) _done = true;
    return HtmlDomOrder.nextIndexAt(end);
  }

  (dom.Node, int, dom.Node, int)? _boundsOf(HtmlSectionMatch match) {
    final root = order.root;
    final end = (root, root.nodes.length);
    switch (match._shape) {
      case _MatchShape.nodes:
        final first = match.startNode;
        final last = match.endNode!;
        if (identical(first, root) || identical(last, root)) {
          return (root, 0, end.$1, end.$2);
        }
        final firstParent = first.parentNode;
        final lastParent = last.parentNode;
        if (firstParent == null || lastParent == null) return null;
        return (
          firstParent,
          indexOfChildNode(firstParent.nodes, first),
          lastParent,
          indexOfChildNode(lastParent.nodes, last) + 1,
        );
      case _MatchShape.toEnd:
        final start = match.startNode;
        if (start is dom.Text || match.startOffset > 0) {
          return (start, match.startOffset, end.$1, end.$2);
        }
        final parent = start.parentNode;
        if (identical(start, root) || parent == null) {
          return (root, 0, end.$1, end.$2);
        }
        return (parent, indexOfChildNode(parent.nodes, start), end.$1, end.$2);
      case _MatchShape.range:
        return (
          match.startNode,
          match.startOffset,
          match.endNode!,
          match.endOffset,
        );
    }
  }
}

// --- Lines ---

/// Elements that start and end lines (HTML's block-level elements).
const Set<String> _blockTags = {
  'address',
  'article',
  'aside',
  'blockquote',
  'body',
  'caption',
  'center',
  'dd',
  'details',
  'dialog',
  'dir',
  'div',
  'dl',
  'dt',
  'fieldset',
  'figcaption',
  'figure',
  'footer',
  'form',
  'h1',
  'h2',
  'h3',
  'h4',
  'h5',
  'h6',
  'header',
  'hgroup',
  'hr',
  'html',
  'legend',
  'li',
  'listing',
  'main',
  'menu',
  'nav',
  'ol',
  'p',
  'plaintext',
  'pre',
  'section',
  'summary',
  'table',
  'tbody',
  'td',
  'tfoot',
  'th',
  'thead',
  'tr',
  'ul',
  'xmp',
};

/// Whether [tag] is a block-level element for line splitting. Internal to
/// the package.
@internal
bool isLineBlockTag(String? tag) => _blockTags.contains(tag);

bool _isWhite(int c) =>
    c == 0x20 || c == 0x09 || c == 0x0a || c == 0x0c || c == 0x0d || c == 0xa0;

/// Turns text pieces and breaks into [HtmlTextLine]s.
final class _LineCollector {
  final List<HtmlTextLine> lines = [];
  final StringBuffer _text = StringBuffer();
  bool _space = false;
  bool _started = false;
  dom.Node? _startNode;
  int _startOffset = 0;
  dom.Node? _endNode;
  int _endOffset = 0;

  /// Nodes visited by the walks feeding this collector.
  int visited = 0;

  /// Whether the next forced line break only ends a line that started
  /// before this collector (it is not a blank line of its own).
  bool swallowBreak = false;

  void text(dom.Text node, int from, int to, bool preformatted) {
    final data = node.data;
    for (var i = from; i < to; i++) {
      final c = data.codeUnitAt(i);
      if (preformatted && c == 0x0a) {
        breakLine(node, i, force: true);
        continue;
      }
      if (_isWhite(c)) {
        if (_started) _space = true;
        continue;
      }
      swallowBreak = false;
      if (!_started) {
        _started = true;
        _startNode = node;
        _startOffset = i;
      } else if (_space) {
        _text.write(' ');
      }
      _space = false;
      _text.writeCharCode(c);
      _endNode = node;
      _endOffset = i + 1;
    }
  }

  void breakLine(dom.Node container, int offset, {required bool force}) {
    if (swallowBreak) {
      swallowBreak = false;
      if (!_started) return;
    }
    if (_started) {
      lines.add(
        HtmlTextLine(
          text: _text.toString(),
          startNode: _startNode!,
          startOffset: _startOffset,
          endNode: _endNode!,
          endOffset: _endOffset,
        ),
      );
    } else if (force) {
      lines.add(
        HtmlTextLine(
          text: '',
          startNode: container,
          startOffset: offset,
          endNode: container,
          endOffset: offset,
        ),
      );
    }
    _text.clear();
    _space = false;
    _started = false;
    _startNode = null;
    _endNode = null;
  }

  /// Feeds the text of [node] from [from] to [to] like [text], yielding
  /// each line as soon as it ends: a walk that stops after a few lines
  /// does not read the rest of a long preformatted text node.
  Iterable<HtmlTextLine> textLines(
    dom.Text node,
    int from,
    int to,
    bool preformatted,
  ) sync* {
    if (!preformatted) {
      text(node, from, to, false);
      yield* drain();
      return;
    }
    final data = node.data;
    var start = from;
    while (start < to) {
      final feed = data.indexOf('\n', start);
      final end = feed < 0 || feed >= to ? to : feed + 1;
      text(node, start, end, true);
      yield* drain();
      start = end;
    }
  }

  List<HtmlTextLine> drain() {
    if (lines.isEmpty) return const [];
    final result = List.of(lines);
    lines.clear();
    return result;
  }
}

final Expando<bool> _preformattedElements = Expando('preformatted');

const Set<String> _preTags = {'pre', 'textarea', 'listing', 'xmp', 'plaintext'};

/// Whether text directly in [element] keeps its line feeds: `<pre>` and
/// its relatives, or an inline `white-space: pre*` (inherited).
bool _preformatted(dom.Element? element) {
  final chain = <dom.Element>[];
  bool? known;
  var current = element;
  while (current != null) {
    known = _preformattedElements[current];
    if (known != null) break;
    chain.add(current);
    current = current.parent;
  }
  var value = known ?? false;
  for (final link in chain.reversed) {
    if (_preTags.contains(link.localName)) {
      value = true;
    } else {
      final style = link.attributes['style'];
      if (style != null && style.contains('white-space')) {
        final lower = style.toLowerCase();
        final at = lower.indexOf('white-space');
        final colon = lower.indexOf(':', at);
        if (colon > 0) {
          final rest = lower.substring(colon + 1).trimLeft();
          if (rest.startsWith('pre') || rest.startsWith('break-spaces')) {
            value = true;
          } else if (rest.startsWith('normal') || rest.startsWith('nowrap')) {
            value = false;
          }
        }
      }
    }
    _preformattedElements[link] = value;
  }
  return value;
}

/// The lines of [block]'s own inline content: nested blocks end a line and
/// are left out (they have lines of their own). Subtrees for which
/// [isHidden] returns true are skipped. Internal to the package.
@internal
List<HtmlTextLine> blockLinesOf(
  dom.Element block, {
  bool Function(dom.Element element)? isHidden,
}) {
  final collector = _LineCollector();
  final stack = <(dom.Node, int)>[];
  void push(dom.Node parent) {
    final children = parent.nodes;
    for (var i = children.length - 1; i >= 0; i--) {
      stack.add((children[i], i));
    }
  }

  push(block);
  while (stack.isNotEmpty) {
    final (node, index) = stack.removeLast();
    if (node is dom.Text) {
      collector.text(node, 0, node.data.length, _preformatted(node.parent));
      continue;
    }
    if (node is! dom.Element) continue;
    final tag = node.localName;
    if (tag == 'br') {
      collector.breakLine(node.parentNode!, index, force: true);
      continue;
    }
    if (_blockTags.contains(tag)) {
      collector.breakLine(node.parentNode!, index, force: false);
      continue;
    }
    if (isHidden != null && isHidden(node)) continue;
    push(node);
  }
  collector.breakLine(block, block.nodes.length, force: false);
  return collector.lines;
}

/// The first [count] non-blank lines of [element]'s subtree, nested blocks
/// included.
List<HtmlTextLine> _firstLinesOf(dom.Element element, int count) {
  final lines = <HtmlTextLine>[];
  for (final line in _subtreeLines(element)) {
    if (line.isBlank) continue;
    lines.add(line);
    if (lines.length >= count) break;
  }
  return lines;
}

/// The most nodes one line walk visits.
const int _maxScannedNodes = 20000;

/// Feeds [root] (child [rootIndex] of its parent) and its subtree to
/// [collector] in document order, yielding lines as they complete. Nested
/// blocks start and end lines; `<br>` ends one.
Iterable<HtmlTextLine> _feed(
  _LineCollector collector,
  dom.Node root,
  int rootIndex,
) sync* {
  // Entries: a node to visit, or (with exit: true) a block to close.
  final stack = <(dom.Node, int, bool)>[(root, rootIndex, false)];
  while (stack.isNotEmpty) {
    if (++collector.visited > _maxScannedNodes) return;
    final (node, index, exit) = stack.removeLast();
    if (exit) {
      collector.breakLine(node, node.nodes.length, force: false);
      yield* collector.drain();
      continue;
    }
    if (node is dom.Text) {
      yield* collector.textLines(
        node,
        0,
        node.data.length,
        _preformatted(node.parent),
      );
      continue;
    }
    if (node is! dom.Element) continue;
    final tag = node.localName;
    if (tag == 'br') {
      collector.breakLine(node.parentNode ?? node, index, force: true);
      yield* collector.drain();
      continue;
    }
    if (_blockTags.contains(tag)) {
      collector.breakLine(node.parentNode ?? node, index, force: false);
      yield* collector.drain();
      stack.add((node, index, true));
    }
    final children = node.nodes;
    for (var i = children.length - 1; i >= 0; i--) {
      stack.add((children[i], i, false));
    }
  }
}

/// The lines of [element]'s subtree in document order, nested blocks
/// included, produced lazily.
Iterable<HtmlTextLine> _subtreeLines(dom.Element element) sync* {
  final collector = _LineCollector();
  final children = element.nodes;
  for (var i = 0; i < children.length; i++) {
    yield* _feed(collector, children[i], i);
    if (collector.visited > _maxScannedNodes) break;
  }
  collector.breakLine(element, element.nodes.length, force: false);
  yield* collector.drain();
}

final Expando<Map<dom.Node, int>> _childIndexes = Expando('child indexes');

/// The index of [child] in [siblings] (its parent's nodes), -1 when it is
/// not there. Long child lists keep an index map, checked against the list
/// on every lookup, so the line walks that start at each line of a block
/// with thousands of `<br>` children stay linear. Internal to the package.
@internal
int indexOfChildNode(List<dom.Node> siblings, dom.Node child) =>
    _indexOfChild(siblings, child);

int _indexOfChild(List<dom.Node> siblings, dom.Node child) {
  if (siblings.length < 64) return siblings.indexOf(child);
  final cached = _childIndexes[siblings]?[child];
  if (cached != null &&
      cached < siblings.length &&
      identical(siblings[cached], child)) {
    return cached;
  }
  final map = Map<dom.Node, int>.identity();
  for (var i = 0; i < siblings.length; i++) {
    map[siblings[i]] = i;
  }
  _childIndexes[siblings] = map;
  return map[child] ?? -1;
}

/// The lines that follow the end of a line at ([node], [offset]) in
/// document order, produced lazily. The line break that ends that line
/// (a `<br>` or a line feed) is not a blank line of its own.
Iterable<HtmlTextLine> _linesAfter(dom.Node node, int offset) sync* {
  final collector = _LineCollector()..swallowBreak = true;
  if (node is dom.Text && offset < node.data.length) {
    yield* collector.textLines(
      node,
      offset,
      node.data.length,
      _preformatted(node.parent),
    );
  }
  dom.Node child = node;
  var parent = node.parentNode;
  while (parent != null && collector.visited <= _maxScannedNodes) {
    final siblings = parent.nodes;
    for (var i = _indexOfChild(siblings, child) + 1; i < siblings.length; i++) {
      yield* _feed(collector, siblings[i], i);
      if (collector.visited > _maxScannedNodes) break;
    }
    if (parent is dom.Element && _blockTags.contains(parent.localName)) {
      collector.breakLine(parent, siblings.length, force: false);
      yield* collector.drain();
    }
    child = parent;
    parent = parent.parentNode;
  }
  collector.breakLine(child, child.nodes.length, force: false);
  yield* collector.drain();
}

/// The first node after the point ([node], [offset]) in document order
/// that is content: non-blank text, a `<blockquote>`, an image or a rule
/// (descending into other elements). Null at the end of the document.
dom.Node? _nextContentAfter(dom.Node node, int offset) {
  if (node is dom.Text &&
      offset < node.data.length &&
      !isBlankTextRange(node.data, offset, node.data.length)) {
    return node;
  }
  var visited = 0;
  dom.Node child = node;
  var parent = node.parentNode;
  while (parent != null && visited < _maxScannedNodes) {
    final siblings = parent.nodes;
    for (var i = _indexOfChild(siblings, child) + 1; i < siblings.length; i++) {
      final (found, cost) = _firstContentIn(siblings[i]);
      if (found != null) return found;
      visited += cost;
      if (visited >= _maxScannedNodes) return null;
    }
    child = parent;
    parent = parent.parentNode;
  }
  return null;
}

/// The first content node of [node]'s subtree in pre-order (see
/// [_nextContentAfter]), with the number of nodes visited.
(dom.Node?, int) _firstContentIn(dom.Node node) {
  final stack = <dom.Node>[node];
  var visited = 0;
  while (stack.isNotEmpty && visited < _maxScannedNodes) {
    visited++;
    final current = stack.removeLast();
    if (current is dom.Text) {
      if (!isBlankText(current.data)) return (current, visited);
      continue;
    }
    if (current is! dom.Element) continue;
    final tag = current.localName;
    if (tag == 'br' || tag == 'wbr') continue;
    if (tag == 'blockquote' || tag == 'img' || tag == 'hr') {
      return (current, visited);
    }
    final children = current.nodes;
    for (var i = children.length - 1; i >= 0; i--) {
      stack.add(children[i]);
    }
  }
  return (null, visited);
}

/// The nearest sibling before [node] that is not blank text, a comment or a
/// `<br>`.
dom.Node? _previousMeaningfulSibling(dom.Node node) {
  final parent = node.parentNode;
  if (parent == null) return null;
  final siblings = parent.nodes;
  for (var i = _indexOfChild(siblings, node) - 1; i >= 0; i--) {
    final sibling = siblings[i];
    if (sibling is dom.Text) {
      if (isBlankText(sibling.data)) continue;
      return sibling;
    }
    if (sibling is! dom.Element) continue;
    if (sibling.localName == 'br') continue;
    return sibling;
  }
  return null;
}

/// The nearest element sibling after [node], skipping blank text, comments
/// and `<br>`; null when other content comes first.
dom.Element? _nextElementSibling(dom.Node node) {
  final parent = node.parentNode;
  if (parent == null) return null;
  final siblings = parent.nodes;
  for (var i = _indexOfChild(siblings, node) + 1; i < siblings.length; i++) {
    final sibling = siblings[i];
    if (sibling is dom.Text) {
      if (isBlankText(sibling.data)) continue;
      return null;
    }
    if (sibling is! dom.Element) continue;
    if (sibling.localName == 'br') continue;
    return sibling;
  }
  return null;
}

/// The non-blank lines of [node] (a text node or an element subtree), at
/// most the last three.
List<HtmlTextLine> _lastLinesOf(dom.Node node) {
  final parent = node.parentNode;
  if (parent == null) return const [];
  final collector = _LineCollector();
  final last = <HtmlTextLine>[];
  void keep(Iterable<HtmlTextLine> lines) {
    for (final line in lines) {
      if (line.isBlank) continue;
      last.add(line);
      if (last.length > 3) last.removeAt(0);
    }
  }

  keep(_feed(collector, node, _indexOfChild(parent.nodes, node)));
  collector.breakLine(parent, parent.nodes.length, force: false);
  keep(collector.drain());
  return last;
}

/// The trailing attribution of [lines] (the last line, or the last two
/// when the attribution was wrapped, or a forward introduction): its first
/// line and its text. Null when [lines] do not end in one.
(HtmlTextLine, String, bool)? _trailingAttribution(List<HtmlTextLine> lines) {
  if (lines.isEmpty) return null;
  final last = lines.last;
  if (HtmlQuoteText.isForwardSeparator(last.text)) {
    return (last, last.text, true);
  }
  if (HtmlQuoteText.isAttribution(last.text)) return (last, last.text, false);
  if (lines.length >= 2 && _attributionLengthAt(lines, lines.length - 2) == 2) {
    final first = lines[lines.length - 2];
    return (first, '${first.text} ${last.text}', false);
  }
  return null;
}

// --- Markers ---

final class _Markers {
  _Markers(this.classes, this.id);

  /// Class tokens, lower case, without Outlook's `x_` and Yahoo's
  /// `yiv<digits>` re-quote prefixes.
  final Set<String> classes;

  /// The id, normalized like [classes].
  final String? id;

  bool hasClass(String name) => classes.contains(name);
}

final Expando<_Markers> _markerCache = Expando('section markers');

String _normalizeMarker(String value) {
  var marker = value.toLowerCase();
  while (true) {
    if (marker.startsWith('x_')) {
      marker = marker.substring(2);
      continue;
    }
    if (marker.startsWith('yiv')) {
      var end = 3;
      while (end < marker.length) {
        final c = marker.codeUnitAt(end);
        if (c < 0x30 || c > 0x39) break;
        end++;
      }
      if (end > 3) {
        marker = marker.substring(end);
        continue;
      }
    }
    return marker;
  }
}

_Markers _markersOf(dom.Element element) => _markerCache[element] ??= _Markers(
  {
    for (final token in (element.attributes['class'] ?? '').split(_whiteRun))
      if (token.isNotEmpty) _normalizeMarker(token),
  },
  switch (element.attributes['id']) {
    final id? when id.trim().isNotEmpty => _normalizeMarker(id.trim()),
    _ => null,
  },
);

bool _isCiteBlockquote(dom.Element element) =>
    element.localName == 'blockquote' &&
    (element.attributes['type'] ?? '').trim().toLowerCase() == 'cite';

/// The nearest block-level ancestor of [node] (or [node] itself), below the
/// document.
dom.Element? _blockOf(dom.Node node) {
  var current = node is dom.Element ? node : node.parent;
  while (current != null) {
    if (_blockTags.contains(current.localName)) return current;
    current = current.parent;
  }
  return null;
}

/// Whether the header lines of a quoted message have a forward subject.
bool _hasForwardSubject(Iterable<String> lines) {
  for (final line in lines) {
    final subject = HtmlQuoteText.subjectOf(line);
    if (subject != null) return HtmlQuoteText.isForwardSubject(subject);
  }
  return false;
}

/// The first [count] non-blank line texts of [element].
List<String> _headerLines(dom.Element element, [int count = 8]) => [
  for (final line in _firstLinesOf(element, count)) line.text,
];

// --- Built-in quote detectors ---

final class _GmailQuote extends HtmlQuoteDetector {
  const _GmailQuote();

  @override
  String get id => 'gmail';

  @override
  HtmlSectionMatch? matchElement(dom.Element element) {
    final markers = _markersOf(element);
    final tag = element.localName;
    final container =
        tag == 'div' &&
        (markers.hasClass('gmail_quote') ||
            markers.hasClass('gmail_quote_container'));
    final lone = tag == 'blockquote' && markers.hasClass('gmail_quote');
    if (!container && !lone) return null;
    final attribution = _attributionOf(element);
    final forward =
        attribution != null &&
        HtmlQuoteText.isForwardSeparator(attribution.$2.firstOrNull ?? '');
    return HtmlSectionMatch.nodes(
      element,
      attribution: attribution?.$1,
      isForward: forward,
    );
  }

  /// The text of the first `.gmail_attr` before the quote's blockquote, and
  /// its lines.
  static (String, List<String>)? _attributionOf(dom.Element quote) {
    final stack = <dom.Node>[...quote.nodes.reversed];
    var visited = 0;
    while (stack.isNotEmpty && visited < 200) {
      visited++;
      final node = stack.removeLast();
      if (node is! dom.Element) continue;
      if (node.localName == 'blockquote') return null;
      if (_markersOf(node).hasClass('gmail_attr')) {
        final lines = [
          for (final line in _subtreeLines(node))
            if (!line.isBlank) line.text,
        ];
        final text = collapseSectionText(lines.join(' '));
        return text == null ? null : (text, lines);
      }
      stack.addAll(node.nodes.reversed);
    }
    return null;
  }
}

final class _OutlookWebQuote extends HtmlQuoteDetector {
  const _OutlookWebQuote();

  @override
  String get id => 'outlookWeb';

  @override
  HtmlSectionMatch? matchElement(dom.Element element) {
    final markers = _markersOf(element);
    final id = markers.id;
    if (id == null) return null;
    switch (id) {
      case 'appendonsend':
        final parent = element.parentNode;
        if (parent == null) return null;
        return HtmlSectionMatch.toEnd(
          parent,
          offset: indexOfChildNode(parent.nodes, element) + 1,
        );
      case 'divrplyfwdmsg':
        final lines = _headerLines(element);
        final previous = _previousMeaningfulSibling(element);
        final start = previous is dom.Element && previous.localName == 'hr'
            ? previous
            : element;
        return HtmlSectionMatch.toEnd(
          start,
          attribution: lines.isEmpty ? null : lines.first,
          isForward: _hasForwardSubject(lines),
        );
      case 'stopspelling' when element.localName == 'hr':
        return HtmlSectionMatch.toEnd(element);
      case 'mail-editor-reference-message-container':
        return HtmlSectionMatch.nodes(element);
    }
    return null;
  }
}

final class _OutlookDesktopQuote extends HtmlQuoteDetector {
  const _OutlookDesktopQuote();

  @override
  String get id => 'outlookDesktop';

  @override
  HtmlSectionMatch? matchElement(dom.Element element) {
    final tag = element.localName;
    if (tag == 'a') {
      final name = element.attributes['name'];
      if (name != '_MailOriginal') return null;
      final block = _blockOf(element) ?? element;
      final lines = _headerLines(block);
      return HtmlSectionMatch.toEnd(
        block,
        attribution: lines.isEmpty ? null : lines.first,
        isForward: _hasForwardSubject(lines),
      );
    }
    if (tag != 'div') return null;
    if (_markersOf(element).hasClass('outlookmessageheader')) {
      final lines = _headerLines(element);
      return HtmlSectionMatch.toEnd(
        element,
        attribution: lines.isEmpty ? null : lines.first,
        isForward: _hasForwardSubject(lines),
      );
    }
    final style = element.attributes['style'];
    if (style == null || !style.toLowerCase().contains('border')) return null;
    final values = CssParser.parseInlineDeclarations(style).values;
    String? side(String name) => values['border-$name-style']?.toLowerCase();
    bool none(String name) {
      final value = side(name);
      return value == null || value == 'none' || value == 'hidden';
    }

    if (side('top') != 'solid' ||
        !none('right') ||
        !none('bottom') ||
        !none('left')) {
      return null;
    }
    final lines = _headerLines(element);
    if (lines.isEmpty || !HtmlQuoteText.isHeaderLabel(lines.first)) {
      return null;
    }
    return HtmlSectionMatch.toEnd(
      element,
      attribution: lines.first,
      isForward: _hasForwardSubject(lines),
    );
  }
}

final class _AppleMailQuote extends HtmlQuoteDetector {
  const _AppleMailQuote();

  @override
  String get id => 'appleMail';

  @override
  HtmlSectionMatch? matchElement(dom.Element element) {
    if (!_isCiteBlockquote(element)) return null;
    final first = _firstLinesOf(element, 2);
    if (first.isNotEmpty) {
      final texts = [for (final line in first) line.text];
      if (HtmlQuoteText.isForwardSeparator(texts.first)) {
        return HtmlSectionMatch.nodes(
          element,
          attribution: texts.first,
          isForward: true,
        );
      }
      final length = HtmlQuoteText.attributionLength(texts, 0);
      if (length > 0) {
        return HtmlSectionMatch.nodes(
          element,
          attribution: texts.take(length).join(' '),
        );
      }
    }
    final previous = _previousMeaningfulSibling(element);
    if (previous == null) return null;
    final trailing = _trailingAttribution(_lastLinesOf(previous));
    if (trailing == null) return null;
    final (line, attribution, forward) = trailing;
    final parent = element.parentNode!;
    return HtmlSectionMatch.range(
      startNode: line.startNode,
      startOffset: line.startOffset,
      endNode: parent,
      endOffset: indexOfChildNode(parent.nodes, element) + 1,
      attribution: attribution,
      isForward: forward,
    );
  }

  @override
  HtmlSectionMatch? matchLines(List<HtmlTextLine> lines, int index) {
    final forward = HtmlQuoteText.isForwardSeparator(lines[index].text);
    final attribution = forward
        ? (last: lines[index], text: lines[index].text)
        : _attributionAt(lines, index);
    if (attribution == null) return null;
    final last = attribution.last;
    final next = _nextContentAfter(last.endNode, last.endOffset);
    if (next is! dom.Element || !_isCiteBlockquote(next)) return null;
    final parent = next.parentNode!;
    final end = indexOfChildNode(parent.nodes, next) + 1;
    final (startNode, startOffset) = _rangeStart(lines, index, parent, end);
    return HtmlSectionMatch.range(
      startNode: startNode,
      startOffset: startOffset,
      endNode: parent,
      endOffset: end,
      attribution: attribution.text,
      isForward: forward,
    );
  }
}

/// The attribution that starts at line [index] of a block's [lines]: one
/// line, two lines of the block, or (Gmail wraps the address) a last line
/// continued by the first line after the block. Null when there is none,
/// or when other text of the block follows it.
({HtmlTextLine last, String text})? _attributionAt(
  List<HtmlTextLine> lines,
  int index,
) {
  final length = _attributionLengthAt(lines, index);
  if (length > 0) {
    for (var i = index + length; i < lines.length; i++) {
      if (!lines[i].isBlank) return null;
    }
    return (
      last: lines[index + length - 1],
      text: _joinLines(lines, index, length),
    );
  }
  final line = lines[index];
  if (index != lines.length - 1 || line.isBlank) return null;
  final next = _linesAfter(line.endNode, line.endOffset).firstOrNull;
  if (next == null || next.isBlank) return null;
  if (HtmlQuoteText.attributionLength([line.text, next.text], 0) != 2) {
    return null;
  }
  return (last: next, text: '${line.text} ${next.text}');
}

/// [HtmlQuoteText.attributionLength] at line [index] of [lines]. It reads
/// only the line and the one after it, so offering every line of a block
/// to the detectors stays linear in the block's lines.
int _attributionLengthAt(List<HtmlTextLine> lines, int index) {
  if (index < 0 || index >= lines.length) return 0;
  return HtmlQuoteText.attributionLength([
    lines[index].text,
    if (index + 1 < lines.length) lines[index + 1].text,
  ], 0);
}

/// The texts of [length] lines of [lines] from [index], joined by spaces.
String _joinLines(List<HtmlTextLine> lines, int index, int length) =>
    [for (var i = index; i < index + length; i++) lines[i].text].join(' ');

/// Where a section introduced by line [index] of [lines] and ending at
/// ([endNode], [endOffset]) starts: before the line's block when the block
/// starts with the attribution and the section reaches the block's end, so
/// the whole block belongs to the section; otherwise at the line.
(dom.Node, int) _rangeStart(
  List<HtmlTextLine> lines,
  int index,
  dom.Node endNode,
  int endOffset,
) {
  final line = lines[index];
  final block = _blockOf(line.startNode);
  final parent = block?.parentNode;
  if (block == null || parent is! dom.Element || block.localName == 'body') {
    return (line.startNode, line.startOffset);
  }
  for (var i = 0; i < index; i++) {
    if (!lines[i].isBlank) return (line.startNode, line.startOffset);
  }
  final (first, _) = _firstContentIn(block);
  final startNode = line.startNode;
  if (!identical(first, startNode) ||
      (startNode is dom.Text &&
          !isBlankTextRange(startNode.data, 0, line.startOffset))) {
    return (line.startNode, line.startOffset);
  }
  if (!_endsAfterContentOf(block, endNode, endOffset)) {
    return (line.startNode, line.startOffset);
  }
  return (parent, indexOfChildNode(parent.nodes, block));
}

/// Whether the point ([node], [offset]) lies after all content of [block]:
/// outside it, or inside it with only blank text, comments and `<br>`
/// after it.
bool _endsAfterContentOf(dom.Element block, dom.Node node, int offset) {
  if (identical(node, block)) {
    final children = block.nodes;
    for (var i = offset; i < children.length; i++) {
      final child = children[i];
      if (child is dom.Text && isBlankText(child.data)) continue;
      if (child is dom.Element && child.localName == 'br') continue;
      if (child is dom.Comment) continue;
      return false;
    }
    return true;
  }
  for (
    dom.Node? current = node;
    current != null;
    current = current.parentNode
  ) {
    if (identical(current, block)) return false;
  }
  return true;
}

final class _ThunderbirdQuote extends HtmlQuoteDetector {
  const _ThunderbirdQuote();

  @override
  String get id => 'thunderbird';

  @override
  HtmlSectionMatch? matchElement(dom.Element element) {
    final markers = _markersOf(element);
    if (markers.hasClass('moz-forward-container')) {
      return HtmlSectionMatch.nodes(element, isForward: true);
    }
    if (!markers.hasClass('moz-cite-prefix')) return null;
    final next = _nextElementSibling(element);
    if (next == null || !_isCiteBlockquote(next)) return null;
    return HtmlSectionMatch.nodes(
      element,
      last: next,
      attribution: collapseSectionText(element.text),
    );
  }
}

final class _YahooQuote extends HtmlQuoteDetector {
  const _YahooQuote();

  @override
  String get id => 'yahoo';

  @override
  HtmlSectionMatch? matchElement(dom.Element element) {
    final markers = _markersOf(element);
    final quoted =
        (markers.id?.contains('yahoo_quoted') ?? false) ||
        markers.classes.any((token) => token.contains('yahoo_quoted'));
    return quoted ? HtmlSectionMatch.nodes(element) : null;
  }
}

final class _ProtonQuote extends HtmlQuoteDetector {
  const _ProtonQuote();

  @override
  String get id => 'proton';

  @override
  HtmlSectionMatch? matchElement(dom.Element element) {
    final tag = element.localName;
    if ((tag == 'div' || tag == 'blockquote') &&
        _markersOf(element).hasClass('protonmail_quote')) {
      return HtmlSectionMatch.nodes(element);
    }
    return null;
  }
}

final class _CiteBlockquote extends HtmlQuoteDetector {
  const _CiteBlockquote();

  @override
  String get id => 'citeBlockquote';

  @override
  HtmlSectionMatch? matchElement(dom.Element element) =>
      _isCiteBlockquote(element) ? HtmlSectionMatch.nodes(element) : null;
}

final class _PlainTextQuote extends HtmlQuoteDetector {
  const _PlainTextQuote();

  @override
  String get id => 'plainText';

  @override
  HtmlSectionMatch? matchLines(List<HtmlTextLine> lines, int index) {
    final line = lines[index];
    final text = line.text;
    if (text.isEmpty) return null;
    if (HtmlQuoteText.isOriginalMessageSeparator(text)) {
      return HtmlSectionMatch.toEnd(line.startNode, offset: line.startOffset);
    }
    if (HtmlQuoteText.isForwardSeparator(text)) {
      return HtmlSectionMatch.toEnd(
        line.startNode,
        offset: line.startOffset,
        attribution: text,
        isForward: true,
      );
    }
    if (HtmlQuoteText.isUnderscoreRule(text)) {
      final following = [
        for (final next in _following(lines, index).take(9)) next.text,
      ];
      // A header block within two lines of the rule.
      for (var i = 0; i < following.length && i < 3; i++) {
        if (HtmlQuoteText.isHeaderBlock(following, i)) {
          return HtmlSectionMatch.toEnd(
            line.startNode,
            offset: line.startOffset,
            attribution: following[i],
            isForward: _hasForwardSubject(following),
          );
        }
      }
      return null;
    }
    var length = _attributionLengthAt(lines, index);
    // Within a block, quoted lines may follow the attribution directly.
    ({HtmlTextLine last, String text})? attribution;
    if (length > 0) {
      attribution = (
        last: lines[index + length - 1],
        text: _joinLines(lines, index, length),
      );
    } else {
      attribution = _attributionAt(lines, index);
      length = 1;
    }
    if (attribution == null) return null;
    final last = attribution.last;
    final next = _nextContentAfter(last.endNode, last.endOffset);
    if (next is dom.Element && next.localName == 'blockquote') {
      final parent = next.parentNode!;
      final end = indexOfChildNode(parent.nodes, next) + 1;
      final (startNode, startOffset) = _rangeStart(lines, index, parent, end);
      return HtmlSectionMatch.range(
        startNode: startNode,
        startOffset: startOffset,
        endNode: parent,
        endOffset: end,
        attribution: attribution.text,
      );
    }
    // Quoted lines, possibly after blank lines.
    HtmlTextLine? quoted;
    for (final following in _linesAfter(last.endNode, last.endOffset)) {
      if (following.isBlank) continue;
      if (HtmlQuoteText.quoteDepth(following.text) == 0) break;
      quoted = following;
    }
    if (quoted == null) return null;
    final (startNode, startOffset) = _rangeStart(
      lines,
      index,
      quoted.endNode,
      quoted.endOffset,
    );
    return HtmlSectionMatch.range(
      startNode: startNode,
      startOffset: startOffset,
      endNode: quoted.endNode,
      endOffset: quoted.endOffset,
      attribution: attribution.text,
    );
  }

  /// The lines after line [index] of [lines] in document order (the rest
  /// of the block, nested blocks and what follows the block).
  static Iterable<HtmlTextLine> _following(
    List<HtmlTextLine> lines,
    int index,
  ) {
    final line = lines[index];
    if (line.isBlank) {
      // A blank line ends at its line break: continue after it.
      final container = line.endNode;
      final children = container.nodes;
      if (line.endOffset < children.length) {
        return _linesAfter(children[line.endOffset], 0);
      }
    }
    return _linesAfter(line.endNode, line.endOffset);
  }
}

// --- Built-in signature detectors ---

final class _GmailSignature extends HtmlSignatureDetector {
  const _GmailSignature();

  @override
  String get id => 'gmailSignature';

  static bool _isSignature(dom.Element element) =>
      _markersOf(element).hasClass('gmail_signature') ||
      element.attributes['data-smartmail'] == 'gmail_signature';

  @override
  HtmlSectionMatch? matchElement(dom.Element element) {
    if (_markersOf(element).hasClass('gmail_signature_prefix')) {
      final next = _nextElementSibling(element);
      if (next != null && _isSignature(next)) {
        return HtmlSectionMatch.nodes(element, last: next);
      }
      return null;
    }
    if (!_isSignature(element)) return null;
    final previous = _previousMeaningfulSibling(element);
    if (previous is dom.Element &&
        _markersOf(previous).hasClass('gmail_signature_prefix')) {
      return HtmlSectionMatch.nodes(previous, last: element);
    }
    return HtmlSectionMatch.nodes(element);
  }

  @override
  HtmlSectionMatch? matchLines(List<HtmlTextLine> lines, int index) {
    // The `-- ` prefix is a line of its parent block, offered before the
    // prefix element itself.
    var node = lines[index].startNode.parent;
    for (var depth = 0; node != null && depth < 3; depth++) {
      if (_markersOf(node).hasClass('gmail_signature_prefix')) {
        return matchElement(node);
      }
      node = node.parent;
    }
    return null;
  }
}

final class _AppleMailSignature extends HtmlSignatureDetector {
  const _AppleMailSignature();

  @override
  String get id => 'appleMailSignature';

  @override
  HtmlSectionMatch? matchElement(dom.Element element) =>
      _markersOf(element).id == 'applemailsignature'
      ? HtmlSectionMatch.nodes(element)
      : null;
}

final class _OutlookSignature extends HtmlSignatureDetector {
  const _OutlookSignature();

  @override
  String get id => 'outlookSignature';

  @override
  HtmlSectionMatch? matchElement(dom.Element element) {
    final id = _markersOf(element).id;
    if ((id == 'signature' && element.localName == 'div') ||
        id == 'ms-outlook-mobile-signature') {
      return HtmlSectionMatch.nodes(element);
    }
    if (element.localName == 'a' &&
        element.attributes['name'] == '_MailAutoSig') {
      return HtmlSectionMatch.toEnd(_blockOf(element) ?? element);
    }
    return null;
  }
}

final class _ThunderbirdSignature extends HtmlSignatureDetector {
  const _ThunderbirdSignature();

  @override
  String get id => 'thunderbirdSignature';

  @override
  HtmlSectionMatch? matchElement(dom.Element element) =>
      _markersOf(element).hasClass('moz-signature')
      ? HtmlSectionMatch.nodes(element)
      : null;
}

final class _ProtonSignature extends HtmlSignatureDetector {
  const _ProtonSignature();

  @override
  String get id => 'protonSignature';

  @override
  HtmlSectionMatch? matchElement(dom.Element element) =>
      _markersOf(element).hasClass('protonmail_signature_block')
      ? HtmlSectionMatch.nodes(element)
      : null;
}

final class _SigDashSignature extends HtmlSignatureDetector {
  const _SigDashSignature();

  @override
  String get id => 'sigDash';

  @override
  HtmlSectionMatch? matchLines(List<HtmlTextLine> lines, int index) {
    final line = lines[index];
    if (!HtmlQuoteText.isSignatureDelimiter(line.text)) return null;
    return HtmlSectionMatch.toEnd(line.startNode, offset: line.startOffset);
  }
}
