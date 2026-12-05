/// Folding of quoted history, forwarded messages and signatures behind
/// toggles (`HtmlRenderConfig.quotedText`): which sections fold, and the
/// fold blocks that replace them in the flow. Internal to the package.
///
/// The tree walk asks [QuoteFolds.fold] about every node it builds. When a
/// node starts a folded section, the section's sibling nodes are taken out
/// of the run and replaced by one block: the toggle row and, once the
/// section was expanded, its content, built with the same inherited style
/// and through the same handler and display dispatch as without folding.
/// A section that is collapsed and was never expanded is not built, so its
/// images are never requested and the handlers of its elements never run.
library;

import 'dart:math' as math;

import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:html/dom.dart' as dom;

import '../../accessibility/document_order.dart';
import '../../accessibility/link_focus.dart';
import '../../config/html_email_localizations.dart';
import '../../analysis/html_message_sections.dart';
import '../../analysis/html_tracker_heuristics.dart';
import '../../config/html_quoted_text_config.dart';
import '../../css/css_length.dart';
import '../../css/css_values.dart';
import '../../css/html_style.dart';
import '../../plain_text/plain_text_document.dart';
import '../../widget/controller/find_exclusion.dart';
import '../../widget/html_quote_toggle.dart';
import '../../widget/html_quoted_text_controller.dart';
import '../../widget/quote_fold_scope.dart';
import '../html_build_result.dart';
import '../layout/block_column.dart';
import '../layout/inline_selection.dart';
import 'build_session.dart';

/// The vertical margins of a toggle row.
const HtmlCollapsedMargin _toggleMargin = HtmlCollapsedMargin(4);

/// The fold layer of one build.
class QuoteFolds {
  /// The fold layer of [session]'s build.
  QuoteFolds(this.session)
    : host = session.owner.quoteFolds,
      config = session.config.quotedText;

  /// The build.
  final BuildSession session;

  /// The view's fold host; null outside a view.
  final QuoteFoldHost? host;

  /// The folding configuration; null folds nothing.
  final HtmlQuotedTextConfig? config;

  late final _DocumentPlan? _plan = _makePlan();

  /// The folded sections of this build, decided when the first section
  /// member is reached.
  Map<_FoldSection, _Decision>? _decisions;

  /// The sections whose content is being built (their nodes render
  /// normally inside their fold).
  late final Set<_FoldSection> _building = HashSet.identity();

  /// The computed styles this layer looked up, by element.
  late final Map<dom.Element, HtmlStyle> _styles = HashMap.identity();

  /// The results that replace [node] in a run of nodes built with the
  /// [inherited] style: null when [node] renders normally, the fold block
  /// when it starts a folded section, and nothing for the section's other
  /// nodes.
  List<HtmlBuildResult>? fold(dom.Node node, HtmlStyle inherited) {
    final plan = _plan;
    if (plan == null) return null;
    final section = plan.byMember[node];
    if (section == null || _building.contains(section)) return null;
    final decision = (_decisions ??= _decide(plan))[section];
    if (decision == null) return null;
    if (!identical(node, section.key)) return const [];
    return [_buildFold(section, decision, inherited)];
  }

  /// Publishes every fold before a lazy chunk is built.
  void publishPlan() {
    final plan = _plan;
    if (plan == null) return;
    final decisions = _decisions ??= _decide(plan);
    for (final section in plan.sections) {
      if (decisions[section] case final decision?) {
        host!.noteFold(decision.section, section.key, members: section.members);
      }
    }
  }

  List<dom.Node>? plannedMembersOf(dom.Node node) {
    final plan = _plan;
    final section = plan?.byMember[node];
    if (section == null || (_decisions ??= _decide(plan!))[section] == null) {
      return null;
    }
    return section.members;
  }

  bool hiddenInFold(dom.Node node) {
    final plan = _plan;
    final section = plan?.byMember[node];
    if (section == null || (_decisions ??= _decide(plan!))[section] == null) {
      return false;
    }
    return !host!.controller().isExpandedKey(section.key);
  }

  final _measuredFoldBottom = Map<dom.Node, HtmlCollapsedMargin>.identity();

  // --- Plan (per document and detectors) ---

  _DocumentPlan? _makePlan() {
    final config = this.config;
    final host = this.host;
    final root = session.documentRoot;
    final document = host?.document;
    if (config == null ||
        host == null ||
        root == null ||
        document == null ||
        config.collapse == HtmlQuoteCollapse.none ||
        !identical(document.root, root)) {
      return null;
    }
    if (document is PlainTextParsedEmail) {
      return host.cached(
        _PlanKey(root, null, null),
        () => _DocumentPlan.of(root, (order) => document.sections),
      );
    }
    return host.cached(
      _PlanKey(root, config.quoteDetectors, config.signatureDetectors),
      () => _DocumentPlan.of(
        root,
        (order) => detectSectionsIn(
          order,
          quoteDetectors: config.quoteDetectors,
          signatureDetectors: config.signatureDetectors,
          onDetectorError: (_, error, stack) => host.report(error, stack),
        ),
      ),
    );
  }

  // --- Decisions (per build) ---

  Map<_FoldSection, _Decision> _decide(_DocumentPlan plan) {
    final config = this.config!;
    final decisions = HashMap<_FoldSection, _Decision>.identity();
    bool enabled(_FoldSection section) => switch (section.kind) {
      HtmlMessageSectionKind.quote => true,
      HtmlMessageSectionKind.forward => config.collapseForwarded,
      HtmlMessageSectionKind.signature => config.collapseSignatures,
    };
    final candidates = <_FoldSection>{
      for (final section in plan.sections)
        if (section.members.isNotEmpty &&
            enabled(section) &&
            _foldsInFlow(section))
          section,
    };
    final content = _ContentScan(this, plan, candidates)..run();
    final first = content.first;
    // A message whose visible content would all be folded is shown whole.
    if (first == null) return decisions;
    final last = content.last!;
    var interleaved = false;
    for (final section in plan.sections) {
      final isQuote = section.kind == HtmlMessageSectionKind.quote;
      if (!candidates.contains(section)) {
        if (isQuote && content.visibleIn(section)) interleaved = true;
        continue;
      }
      final start = section.foldStart(plan.order);
      final trailing = last < start;
      final folds = switch (config.collapse) {
        HtmlQuoteCollapse.none => false,
        HtmlQuoteCollapse.all => true,
        HtmlQuoteCollapse.trailing =>
          trailing &&
              (section.kind == HtmlMessageSectionKind.signature ||
                  !interleaved),
      };
      if (!folds) {
        if (isQuote) interleaved = true;
        continue;
      }
      decisions[section] = _Decision(
        section.publicSection(
          plan.order,
          isTrailing: trailing,
          hasContentBefore: first < start,
        ),
      );
    }
    return decisions;
  }

  /// Whether [section] can fold where it is: its first rendered node is a
  /// block in a block container's normal flow (or an atomic inline on a
  /// line of its own, like Outlook's inline-block `<hr>`), it ends a line,
  /// and no ancestor is hidden, floated, positioned, an atomic inline, or
  /// a flex or grid item.
  bool _foldsInFlow(_FoldSection section) {
    final parent = section.parent!;
    final parentStyle = _styleOf(parent);
    if (!_isBlockContainer(parent, parentStyle)) return false;
    // The ancestors up to the message root.
    final root = session.documentRoot;
    for (
      dom.Element? element = parent;
      element != null;
      element = element.parent
    ) {
      final style = _styleOf(element);
      if (style.display == CssDisplay.none ||
          style.opacity == 0 ||
          _clipsToNothing(style) ||
          !_inNormalFlow(element, style)) {
        return false;
      }
      if (identical(element, root)) break;
      final display = style.display ?? CssDisplay.inline;
      if (display == CssDisplay.inlineBlock) return false;
      final container = element.parent;
      if (container != null && _laysOutItems(container)) return false;
    }
    // The first rendered member.
    dom.Element? first;
    for (final member in section.members) {
      if (_isIgnorable(member)) continue;
      if (member is dom.Element) {
        final style = _styleOf(member);
        if (style.display == CssDisplay.none) continue;
        if (!_inNormalFlow(member, style)) return false;
        first = member;
      }
      break;
    }
    if (first == null) return false;
    if (!_isBlockLevel(first)) {
      // An atomic inline (Outlook.com's inline-block `<hr>`) on a line of
      // its own.
      final display = _styleOf(first).display;
      if (display != CssDisplay.inlineBlock) return false;
      final before = _meaningfulSibling(section.members.first, -1);
      if (before != null && !_isBlockLevel(before)) return false;
    }
    final lastMember = section.members.last;
    if (!_isBlockLevel(lastMember)) {
      final after = _meaningfulSibling(lastMember, 1);
      if (after != null && !_isBlockLevel(after)) return false;
    }
    return true;
  }

  bool _isBlockContainer(dom.Element element, HtmlStyle style) {
    if (_laysOutItems(element)) return false;
    // The message root is built as a block whatever its display.
    if (identical(element, session.documentRoot)) {
      return style.display != CssDisplay.none;
    }
    return switch (style.display) {
      CssDisplay.block || CssDisplay.listItem || CssDisplay.tableCell => true,
      _ => false,
    };
  }

  /// Whether [element] lays its children out as flex or grid items.
  bool _laysOutItems(dom.Element element) {
    final style = _styleOf(element);
    if (style.isFlexContainer) return true;
    final display = session.owner.computedDeclarationsFor(element)['display'];
    if (display == null) return false;
    final keyword = CssValues.displayKeyword(display);
    return keyword == 'grid' || keyword == 'inline-grid';
  }

  bool _inNormalFlow(dom.Element element, HtmlStyle style) {
    if (style.float != null) return false;
    final position = session.owner
        .computedDeclarationsFor(element)['position']
        ?.trim()
        .toLowerCase();
    return position != 'absolute' && position != 'fixed';
  }

  /// Whether [node] is a block-level element in normal flow.
  bool _isBlockLevel(dom.Node node) {
    if (node is! dom.Element) return false;
    final style = _styleOf(node);
    if (!_inNormalFlow(node, style)) return false;
    return switch (style.display) {
      CssDisplay.block ||
      CssDisplay.listItem ||
      CssDisplay.table ||
      CssDisplay.flex => true,
      _ => false,
    };
  }

  /// The nearest sibling of [node] in [direction] (-1 before, 1 after)
  /// that is not blank text, a comment or a `display:none` element.
  dom.Node? _meaningfulSibling(dom.Node node, int direction) {
    final parent = node.parentNode;
    if (parent == null) return null;
    final siblings = parent.nodes;
    for (
      var i = indexOfChildNode(siblings, node) + direction;
      i >= 0 && i < siblings.length;
      i += direction
    ) {
      final sibling = siblings[i];
      if (_isIgnorable(sibling)) continue;
      if (sibling is dom.Element &&
          _styleOf(sibling).display == CssDisplay.none) {
        continue;
      }
      return sibling;
    }
    return null;
  }

  static bool _clipsToNothing(HtmlStyle style) {
    if (style.overflowHidden != true) return false;
    bool zero(CssLength? length) =>
        length != null && !length.isAuto && !length.isCalc && length.value == 0;
    return zero(style.height) ||
        zero(style.maxHeight) ||
        zero(style.width) ||
        zero(style.maxWidth);
  }

  /// The computed style of [element], as the build resolves it.
  HtmlStyle _styleOf(dom.Element element) {
    final known = _styles[element];
    if (known != null) return known;
    final resolver = session.resolver;
    final root = session.documentRoot;
    final chain = <dom.Element>[];
    HtmlStyle? base;
    dom.Element? current = element;
    while (current != null) {
      final style = _styles[current];
      if (style != null) {
        base = style;
        break;
      }
      chain.add(current);
      if (identical(current, root)) break;
      current = current.parent;
    }
    for (final link in chain.reversed) {
      final inherited =
          base?.inheritedOnly() ??
          resolver.documentParentStyle(link).inheritedOnly();
      base = _styles[link] = resolver.resolve(link, inherited);
    }
    return base!;
  }

  // --- The fold block ---

  HtmlBuildResult _buildFold(
    _FoldSection section,
    _Decision decision,
    HtmlStyle inherited,
  ) {
    final host = this.host!;
    final config = this.config!;
    final key = section.key;
    final parent = section.parent!;
    final resolver = session.resolver;
    final first = section.members.firstWhere(
      (member) => member is dom.Element,
      orElse: () => key,
    );
    final firstStyle = first is dom.Element
        ? resolver.resolve(first, inherited)
        : inherited;
    final textColor =
        firstStyle.color ?? session.rootStyle.color ?? const Color(0xff000000);
    final direction = firstStyle.textDirection ?? TextDirection.ltr;
    final backdrop = resolver.backdropOf(parent);
    host.noteFold(decision.section, key, members: section.members);
    final controller = host.controller();
    Widget? content;
    var bottom = _toggleMargin;
    if (host.isBuilt(key) || controller.isExpandedKey(key)) {
      host.markBuilt(key);
      _building.add(section);
      // The fixed widths inside a fold do not count in the message's
      // declared width (fit-to-width's hint): the fold may be collapsed
      // without a build. Its content counts them as its minimum width
      // instead, only while it is shown.
      final declaredWidth = session.maxDeclaredFixedWidth;
      var foldWidth = 0.0;
      final List<HtmlBuildResult> results;
      try {
        results = session.walk.buildNodes(section.members, inherited);
      } finally {
        _building.remove(section);
        foldWidth = session.maxDeclaredFixedWidth;
        session.maxDeclaredFixedWidth = declaredWidth;
      }
      final flowed = session.blocks.flowContent(results, _styleOf(parent));
      final run = flowed.margins;
      // The first block's top margin stays inside, below the toggle row;
      // the last block's bottom margin is the fold's own while it is
      // expanded (the content keeps its unfolded geometry, moved down by
      // the row), and the row's margin while it is collapsed. A toggle
      // without a message build keeps the margin of the last build.
      content = withVerticalMargins(
        flowed.widget(top: false, bottom: false),
        top: _toggleMargin.collapseWith(run.leading),
      );
      if (foldWidth > declaredWidth) {
        content = _DeclaredMinWidth(width: foldWidth, child: content);
      }
      bottom = _measuredFoldBottom.putIfAbsent(
        key,
        () => controller.isExpandedKey(key) ? run.trailing : _toggleMargin,
      );
    }
    return BlockResult.collapsible(
      QuoteFold(
        key: ObjectKey(key),
        foldKey: key,
        order: session.documentOrder(key).position(key, -1),
        section: decision.section,
        showLabel: config.labelFor(section.kind, expanded: false),
        hideLabel: config.labelFor(section.kind, expanded: true),
        textColor: textColor,
        backdropColor: backdrop,
        textDirection: direction,
        content: content,
      ),
      margins: HtmlBlockMargins(top: _toggleMargin, bottom: bottom),
    );
  }
}

/// Whether [node] adds nothing to a run of blocks: blank text or a
/// comment.
bool _isIgnorable(dom.Node node) =>
    (node is dom.Text && isBlankText(node.data)) || node is dom.Comment;

/// What a build decided for a folded section.
final class _Decision {
  _Decision(this.section);

  /// The section as plain data, for the controller and the toggle.
  final HtmlMessageSection section;
}

/// The key of a cached [_DocumentPlan].
@immutable
final class _PlanKey {
  const _PlanKey(this.root, this.quotes, this.signatures);

  final dom.Element root;
  final List<HtmlQuoteDetector>? quotes;
  final List<HtmlSignatureDetector>? signatures;

  @override
  bool operator ==(Object other) =>
      other is _PlanKey &&
      identical(other.root, root) &&
      listEquals(other.quotes, quotes) &&
      listEquals(other.signatures, signatures);

  @override
  int get hashCode => Object.hash(
    identityHashCode(root),
    quotes == null ? null : Object.hashAll(quotes!),
    signatures == null ? null : Object.hashAll(signatures!),
  );
}

/// The outermost sections of a document and the sibling nodes each would
/// fold, computed once per document and set of detectors.
final class _DocumentPlan {
  _DocumentPlan(this.order, this.sections) {
    for (final section in sections) {
      for (final member in section.members) {
        byMember[member] = section;
      }
    }
  }

  factory _DocumentPlan.of(
    dom.Element root,
    List<HtmlDetectedSection> Function(HtmlDomOrder order) detect,
  ) {
    final order = HtmlDomOrder(root);
    final detected = detect(order);
    final sections = <_FoldSection>[];
    var end = -1;
    final ranges = <(HtmlDetectedSection, int, int)>[
      for (final section in detected)
        if (order.positionOf(section.startContainer, section.startOffset)
            case final start?)
          if (order.positionOf(section.endContainer, section.endOffset)
              case final stop?)
            (section, start, stop),
    ]..sort((a, b) => a.$2 != b.$2 ? a.$2 - b.$2 : b.$3 - a.$3);
    for (final (section, start, stop) in ranges) {
      // Only outermost sections fold: a nested one is inside its outer
      // section's fold.
      if (start < end) continue;
      end = stop;
      sections.add(_FoldSection.of(root, order, section, start, stop));
    }
    return _DocumentPlan(order, List.unmodifiable(sections));
  }

  final HtmlDomOrder order;

  /// The outermost sections in document order.
  final List<_FoldSection> sections;

  /// The section each folded node belongs to.
  final Map<dom.Node, _FoldSection> byMember = HashMap.identity();
}

/// A detected section and the sibling nodes that fold it.
final class _FoldSection {
  _FoldSection._(
    this.root,
    this.detected,
    this.start,
    this.end,
    this.parent,
    this.members,
    this.nestedQuoteDepth,
  );

  factory _FoldSection.of(
    dom.Element root,
    HtmlDomOrder order,
    HtmlDetectedSection detected,
    int start,
    int end,
  ) {
    final range = _siblingRange(detected);
    return _FoldSection._(
      root,
      detected,
      start,
      end,
      range?.$1,
      range == null
          ? const []
          : List.unmodifiable(range.$1.nodes.sublist(range.$2, range.$3 + 1)),
      nestedQuoteDepthIn(order, start, end),
    );
  }

  final dom.Element root;
  final HtmlDetectedSection detected;

  /// The detected range as positions of the document's [HtmlDomOrder].
  final int start;
  final int end;

  /// The parent of [members]; null when the section is not a sibling
  /// range.
  final dom.Element? parent;

  /// The sibling nodes the fold replaces, without blank text or comments
  /// at either end; empty when the section cannot fold.
  final List<dom.Node> members;

  final int nestedQuoteDepth;

  /// What the section is.
  HtmlMessageSectionKind get kind => detected.kind;

  /// The section's first node: the key of its expansion state.
  dom.Node get key => members.first;

  /// The position just before the fold's first node.
  int foldStart(HtmlDomOrder order) => order.startOf(members.first)!;

  /// The position just after the fold's last node.
  int foldEnd(HtmlDomOrder order) => order.endOf(members.last)!;

  late final HtmlDomRange _range = HtmlDomRange(
    HtmlDomBoundary.of(root, detected.startContainer, detected.startOffset) ??
        const HtmlDomBoundary([], 0),
    HtmlDomBoundary.of(root, detected.endContainer, detected.endOffset) ??
        HtmlDomBoundary(const [], root.nodes.length),
  );

  /// The section as plain data.
  HtmlMessageSection publicSection(
    HtmlDomOrder order, {
    required bool isTrailing,
    required bool hasContentBefore,
  }) {
    final attribution = collapseSectionText(detected.attribution);
    return kind == HtmlMessageSectionKind.signature
        ? HtmlSignatureSection(
            detector: detected.detector,
            attribution: attribution,
            range: _range,
            isTrailing: isTrailing,
            hasContentBefore: hasContentBefore,
          )
        : HtmlQuotedSection(
            kind: kind,
            detector: detected.detector,
            attribution: attribution,
            range: _range,
            isTrailing: isTrailing,
            hasContentBefore: hasContentBefore,
            nestedQuoteDepth: nestedQuoteDepth,
          );
  }

  /// The parent and the first and last child index of the sibling nodes
  /// [section] covers, without blank text and comments at either end; null
  /// when the section starts or ends inside a node's text or across
  /// parents. A section that runs to the end of the document folds to the
  /// end of its parent.
  static (dom.Element, int, int)? _siblingRange(HtmlDetectedSection section) {
    final startContainer = section.startContainer;
    final dom.Element parent;
    int first;
    if (startContainer is dom.Text) {
      final offset = section.startOffset;
      if (offset > 0 && !isBlankTextRange(startContainer.data, 0, offset)) {
        return null;
      }
      final container = startContainer.parent;
      if (container == null) return null;
      parent = container;
      first = indexOfChildNode(container.nodes, startContainer);
    } else if (startContainer is dom.Element) {
      parent = startContainer;
      first = section.startOffset;
    } else {
      return null;
    }
    final children = parent.nodes;
    int last;
    final endContainer = section.endContainer;
    if (section.extendsToEnd) {
      last = children.length - 1;
    } else if (identical(endContainer, parent)) {
      last = section.endOffset - 1;
    } else if (endContainer is dom.Text &&
        identical(endContainer.parentNode, parent) &&
        (section.endOffset >= endContainer.data.length ||
            isBlankTextRange(
              endContainer.data,
              section.endOffset,
              endContainer.data.length,
            ))) {
      last = indexOfChildNode(children, endContainer);
    } else {
      return null;
    }
    if (first < 0 || last >= children.length) return null;
    while (first <= last && _isIgnorable(children[first])) {
      first++;
    }
    while (last >= first && _isIgnorable(children[last])) {
      last--;
    }
    return first > last ? null : (parent, first, last);
  }
}

/// One walk over a build's document for the visible content outside the
/// sections that can fold and the signatures: the first and last such
/// position, and whether the sections that stay shown have any.
///
/// Visible content is non-blank text (no-break and zero-width spaces count
/// as blank) and images other than tracking pixels, outside `display:none`
/// and visually hidden boxes (`opacity:0`, zero-sized boxes that clip,
/// such as hidden preheaders) and outside text that is
/// `visibility:hidden`, transparent or at most 1px. Tables count only for
/// what they hold.
final class _ContentScan {
  _ContentScan(this.folds, this.plan, Set<_FoldSection> candidates)
    : _skipped = [
        for (final section in plan.sections)
          if (candidates.contains(section))
            (section.foldStart(plan.order), section.foldEnd(plan.order))
          else if (section.kind == HtmlMessageSectionKind.signature)
            (section.start, section.end),
      ]..sort((a, b) => a.$1 - b.$1),
      _watched = [
        for (final section in plan.sections)
          if (!candidates.contains(section) &&
              section.kind != HtmlMessageSectionKind.signature)
            section,
      ];

  final QuoteFolds folds;
  final _DocumentPlan plan;
  final List<(int, int)> _skipped;
  final List<_FoldSection> _watched;
  final Set<_FoldSection> _visible = HashSet.identity();

  /// The position of the first and the last visible content.
  int? first;
  int? last;

  /// Whether [section] (a section that is not folded) has visible content.
  bool visibleIn(_FoldSection section) => _visible.contains(section);

  void run() {
    final order = plan.order;
    final nodes = order.nodes;
    var skip = 0;
    var watch = 0;
    var i = 1;
    while (i < nodes.length) {
      final position = HtmlDomOrder.pack(i, 0);
      while (skip < _skipped.length && _skipped[skip].$2 <= position) {
        skip++;
      }
      if (skip < _skipped.length && _skipped[skip].$1 <= position) {
        final next = HtmlDomOrder.nextIndexAt(_skipped[skip].$2);
        i = next > i ? next : i + 1;
        continue;
      }
      final node = nodes[i];
      var content = false;
      if (node is dom.Text) {
        final parent = node.parent;
        content =
            parent != null &&
            !isBlankText(node.data) &&
            !_textHidden(folds._styleOf(parent));
      } else if (node is dom.Element) {
        final tag = node.localName;
        if (tag == 'head' || tag == 'script' || tag == 'style') {
          i = order.lastOf(i) + 1;
          continue;
        }
        final style = folds._styleOf(node);
        if (style.display == CssDisplay.none ||
            style.opacity == 0 ||
            QuoteFolds._clipsToNothing(style)) {
          i = order.lastOf(i) + 1;
          continue;
        }
        if (tag == 'img') {
          content =
              style.visibilityHidden != true && !_isTrackingPixel(node, style);
        } else if (tag == 'video') {
          content = style.visibilityHidden != true;
        }
      }
      if (content) {
        first ??= position;
        last = position;
        while (watch < _watched.length && _watched[watch].end <= position) {
          watch++;
        }
        if (watch < _watched.length && _watched[watch].start <= position) {
          _visible.add(_watched[watch]);
        }
      }
      i++;
    }
  }

  static bool _textHidden(HtmlStyle style) =>
      style.visibilityHidden == true ||
      style.resolvedFontSize <= 1 ||
      (style.color?.a ?? 1) == 0;

  bool _isTrackingPixel(dom.Element image, HtmlStyle style) {
    final rootFontSize = folds.session.rootStyle.resolvedFontSize;
    double? side(CssLength? length, String attribute) {
      if (length != null &&
          !length.isAuto &&
          length.unit != CssLengthUnit.percent &&
          !length.isCalc) {
        return length.resolve(
          fontSize: style.resolvedFontSize,
          rootFontSize: rootFontSize,
        );
      }
      final value = image.attributes[attribute]?.trim().toLowerCase();
      if (value == null || value.isEmpty || value.endsWith('%')) return null;
      return double.tryParse(
        value.endsWith('px') ? value.substring(0, value.length - 2) : value,
      );
    }

    return HtmlTrackerHeuristics.isTrackerSize(
      declaredWidth: side(style.width, 'width'),
      declaredHeight: side(style.height, 'height'),
      relativeSize: declaresRelativeImageSize(image, style.width, style.height),
    );
  }
}

/// The block that replaces a folded section: its toggle row and, while it
/// is expanded, its [content].
@internal
class QuoteFold extends StatefulWidget {
  /// The fold of [section], whose first node is [foldKey].
  const QuoteFold({
    super.key,
    required this.foldKey,
    this.order,
    required this.section,
    required this.showLabel,
    required this.hideLabel,
    required this.textColor,
    required this.backdropColor,
    required this.textDirection,
    required this.content,
  });

  /// The section's first node: the key of its expansion state.
  final dom.Node foldKey;
  final HtmlDocumentPosition? order;

  /// The section as plain data.
  final HtmlMessageSection section;

  /// The toggle's labels while folded and while shown.
  final String showLabel;
  final String hideLabel;

  /// The toggle's colours and direction (see [HtmlQuoteToggleInfo]).
  final Color textColor;
  final Color backdropColor;
  final TextDirection textDirection;

  /// The section's content; null while it was never built.
  final Widget? content;

  @override
  State<QuoteFold> createState() => _QuoteFoldState();
}

class _QuoteFoldState extends State<QuoteFold> {
  QuoteFoldScope? _scope;
  HtmlQuotedTextController? _controller;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = QuoteFoldScope.of(context);
    _scope = scope;
    final controller = scope?.controller;
    if (!identical(controller, _controller)) {
      _controller?.removeListener(_changed);
      _controller = controller?..addListener(_changed);
      _requestContentIfNeeded();
    }
  }

  @override
  void didUpdateWidget(QuoteFold oldWidget) {
    super.didUpdateWidget(oldWidget);
    _requestContentIfNeeded();
  }

  @override
  void dispose() {
    _controller?.removeListener(_changed);
    _controller = null;
    super.dispose();
  }

  bool get _expanded => _controller?.isExpandedKey(widget.foldKey) ?? false;

  /// The first expansion builds the message once more, with the content.
  void _requestContentIfNeeded() {
    if (_expanded && widget.content == null) {
      _scope?.host.requestContent(widget.foldKey);
    }
  }

  /// The state the last build showed.
  bool? _shown;

  void _changed() {
    if (!mounted || _expanded == _shown) return;
    _requestContentIfNeeded();
    setState(() {});
    _scope?.host.onFoldChanged?.call();
    _scope?.host.onFoldChangedAt?.call(widget.foldKey);
  }

  void _toggle() {
    final controller = _controller;
    if (controller == null) return;
    controller.setExpanded(widget.foldKey, !_expanded);
  }

  Widget _toggleFor(BuildContext context, HtmlQuoteToggleInfo info) {
    final builder = _scope?.toggleBuilder;
    if (builder != null) {
      try {
        return builder(context, info);
      } catch (error, stack) {
        _scope?.host.report(error, stack);
      }
    }
    final order = widget.order;
    final toggle = HtmlQuoteToggle.withTapBands(info, order: order);
    return order == null
        ? toggle
        : FocusTraversalOrder(
            order: HtmlDocumentFocusOrder(order),
            child: toggle,
          );
  }

  @override
  Widget build(BuildContext context) {
    final expanded = _shown = _expanded;
    final strings = HtmlEmailLocalizations.of(context);
    final configuredLabel = expanded ? widget.hideLabel : widget.showLabel;
    final signature = widget.section.kind == HtmlMessageSectionKind.signature;
    final (defaultLabel, translation) = switch ((signature, expanded)) {
      (false, false) => (
        HtmlQuotedTextConfig.defaultShowLabel,
        strings.showQuotedText,
      ),
      (false, true) => (
        HtmlQuotedTextConfig.defaultHideLabel,
        strings.hideQuotedText,
      ),
      (true, false) => (
        HtmlQuotedTextConfig.defaultShowSignatureLabel,
        strings.showSignature,
      ),
      (true, true) => (
        HtmlQuotedTextConfig.defaultHideSignatureLabel,
        strings.hideSignature,
      ),
    };
    final label = configuredLabel == defaultLabel
        ? translation
        : configuredLabel;
    final info = HtmlQuoteToggleInfo(
      section: widget.section,
      expanded: expanded,
      onToggle: _toggle,
      label: label,
      textColor: widget.textColor,
      backdropColor: widget.backdropColor,
      textDirection: widget.textDirection,
    );
    final row = _SelectionGap(
      // The toggle's label is not the message's text: finds skip it.
      child: HtmlFindExclusion(
        child: SelectionContainer.disabled(
          child: Directionality(
            textDirection: widget.textDirection,
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minHeight: HtmlQuoteToggle.rowHeight,
              ),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Builder(builder: (context) => _toggleFor(context, info)),
              ),
            ),
          ),
        ),
      ),
    );
    final content = widget.content;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [row, if (expanded && content != null) content],
    );
  }
}

/// Reports at least [width] as the minimum intrinsic width of [child]:
/// the widest fixed width declared inside a fold's content, which
/// fit-to-width counts while the content is shown.
class _DeclaredMinWidth extends SingleChildRenderObjectWidget {
  const _DeclaredMinWidth({required this.width, super.child});

  final double width;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderDeclaredMinWidth(width);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderDeclaredMinWidth renderObject,
  ) {
    renderObject.width = width;
  }
}

class _RenderDeclaredMinWidth extends RenderProxyBox {
  _RenderDeclaredMinWidth(this._width);

  double _width;
  set width(double value) {
    if (value == _width) return;
    _width = value;
    markNeedsLayout();
  }

  @override
  double computeMinIntrinsicWidth(double height) =>
      math.max(_width, super.computeMinIntrinsicWidth(height));

  @override
  double computeMaxIntrinsicWidth(double height) =>
      math.max(_width, super.computeMaxIntrinsicWidth(height));
}

/// A toggle row that a copy does not count as space between the text
/// around it ([selectionGapExtents], in its selection container): its own
/// height and the toggle's
/// margins above and below it.
class _SelectionGap extends SingleChildRenderObjectWidget {
  const _SelectionGap({required super.child});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderSelectionGap()..scope = SelectionContainer.maybeOf(context);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderSelectionGap renderObject,
  ) {
    renderObject.scope = SelectionContainer.maybeOf(context);
  }
}

class _RenderSelectionGap extends RenderProxyBox {
  /// The selection container the row is in: only its copies leave the
  /// row out.
  Object? get scope => _scope;
  Object? _scope;
  set scope(Object? value) {
    if (identical(value, _scope)) return;
    if (attached && _scope != null) removeSelectionGap(_scope!, _extent);
    _scope = value;
    if (attached && value != null) addSelectionGap(value, _extent);
  }

  /// The row's global extent with the toggle's margins; null before
  /// layout. Tear-offs of it are equal, so it is added and removed by
  /// value.
  Rect? _extent() {
    if (!attached || !hasSize) return null;
    final rect = MatrixUtils.transformRect(
      getTransformTo(null),
      Offset.zero & size,
    );
    final scale = size.height > 0 ? rect.height / size.height : 1.0;
    final margin = _toggleMargin.size * scale;
    return Rect.fromLTRB(
      rect.left,
      rect.top - margin,
      rect.right,
      rect.bottom + margin,
    );
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    final scope = _scope;
    if (scope != null) addSelectionGap(scope, _extent);
  }

  @override
  void detach() {
    final scope = _scope;
    if (scope != null) removeSelectionGap(scope, _extent);
    super.detach();
  }
}
