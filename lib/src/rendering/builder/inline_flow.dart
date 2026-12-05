import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:html/dom.dart' as dom;

import '../../accessibility/document_order.dart';
import '../../accessibility/paragraph_semantics.dart';
import '../../analysis/html_message_sections.dart' show indexOfChildNode;
import '../../config/html_render_config.dart';
import '../../css/css_background_values.dart' show CssBoxShadow;
import '../../css/css_length.dart';
import '../../css/html_style.dart';
import '../html_build_result.dart';
import '../html_link_info.dart';
import '../handlers/handler_utils.dart';
import '../html_render_context.dart';
import '../link_detector.dart';
import '../link_gestures.dart';
import '../text_wrapping.dart';
import '../../css/css_values.dart';
import '../layout/inline_box_fragments.dart';
import '../layout/inline_typography.dart';
import '../layout/intrinsic_sizing.dart';
import '../layout/inline_vertical_align.dart';
import '../layout/shifted_text.dart';
import 'build_session.dart';
import 'float_layout.dart' show FloatColumnResult;
import 'predicates.dart';
import 'text_style_application.dart';
import 'whitespace.dart';

/// Inline content: text runs (white space, wrapping, auto-links), inline
/// elements (plain, padded and boxed spans) and inline-blocks.
class InlineFlow {
  InlineFlow(this.session);

  final BuildSession session;

  /// Builds the text of one text node whose parent's children inherit
  /// [inherited].
  List<HtmlBuildResult> buildText(
    String raw,
    HtmlStyle inherited,
    dom.Element? parent, {
    required bool linkify,
    dom.Text? node,
  }) {
    if (raw.isEmpty) return const [];
    final preserve = inherited.preservesWhitespace;
    final preserveNewlines = inherited.preservesNewlines;
    final textStyle = inherited.toTextStyle();
    if (preserve) {
      return _spansFor(raw, textStyle, linkify, inherited, parent, node);
    }
    final collapsed = collapseWhiteSpace(
      raw,
      preserveNewlines: preserveNewlines,
    );
    // Under `pre-line` a segment break survives collapsing: a text node of
    // only a newline (between two inline elements) is a line break, not a
    // space.
    if (isCollapsibleWhitespaceOnly(collapsed) &&
        !(preserveNewlines && collapsed.contains('\n'))) {
      // Only collapsible whitespace: keep a single space the flow step can drop
      // at edges. (A non-breaking space is NOT collapsible — it falls through to
      // a real span below so e.g. a coloured `<div>&nbsp;</div>` spacer keeps
      // its line-box height.)
      return [
        InlineResult(
          TextSpan(text: ' ', style: textStyle),
          isWhitespaceOnly: true,
        ),
      ];
    }
    return _spansFor(collapsed, textStyle, linkify, inherited, parent, node);
  }

  /// Builds spans for a text run, optionally turning bare emails/URLs into
  /// tappable links (Gmail-style auto-linkification).
  List<HtmlBuildResult> _spansFor(
    String text,
    TextStyle style,
    bool linkify,
    HtmlStyle inherited,
    dom.Element? parent,
    dom.Text? node,
  ) {
    final transform = inherited.textTransform;
    final wrapping = inherited.preventsWrapping
        ? null
        : switch (inherited.wordBreak) {
            CssWordBreak.breakAll => TextWrapping.breakAll,
            CssWordBreak.breakWord => TextWrapping.anywhere,
            _ when inherited.overflowWrap == CssOverflowWrap.anywhere =>
              TextWrapping.anywhere,
            _ => null,
          };
    final links = session.links;
    // Text that takes space but is not shown (visibility:hidden) or a
    // hidden preheader: neither read by screen readers nor copied.
    final hidden =
        inherited.visibilityHidden == true ||
        inherited.resolvedFontSize <= 0 ||
        _insideHiddenBox(parent);
    // Decorations with an authored thickness or underline offset are drawn
    // in exact px by the paragraph (Flutter scales the font's own stroke).
    final lines = hidden ? null : _paintedDecorations(inherited);
    InlineResult run(String value, TextStyle style, [HtmlLinkTarget? link]) {
      final result = _textRun(
        value,
        lines == null ? style : style.copyWith(decoration: TextDecoration.none),
        wrapping,
        link,
        link == null ? null : links.linkRecognizer(link),
        locale: inherited.locale,
        caps: inherited.fontVariantCaps,
        keepAll: inherited.wordBreak == CssWordBreak.keepAll,
        hidden: hidden,
      );
      if (lines == null) return result;
      return InlineResult(
        InlineBoxSpan(
          box: InlineBoxStyle(
            lines: [
              for (final line in lines)
                if (line.color == null)
                  InlineDecorationLine(
                    line: line.line,
                    color: style.color ?? const Color(0xff000000),
                    style: line.style,
                    thickness: line.thickness,
                    offset: line.offset,
                    fontSize: line.fontSize,
                    ascentShare: line.ascentShare,
                  )
                else
                  line.resolved(),
            ],
          ),
          children: [result.span],
        ),
      );
    }

    // `capitalize` starts no word inside one that an inline element split
    // (`wo<b>rd</b>`): the text before this node decides.
    var continuesWord =
        transform == CssTextTransform.capitalize && _continuesWord(node);
    String transformed(String piece) {
      if (transform == null || transform == CssTextTransform.none) {
        return piece;
      }
      final result = transformText(
        piece,
        transform,
        locale: inherited.locale,
        continuesWord: continuesWord,
      );
      continuesWord = endsInWord(piece);
      return result;
    }

    if (!linkify || inherited.visibilityHidden == true) {
      return [run(transformed(text), style)];
    }
    final detected = links.detectLinks(text, parent);
    if (detected.isEmpty) {
      return [run(transformed(text), style)];
    }

    final results = <HtmlBuildResult>[];
    final linkStyle = links.autoLinkStyle(style, inherited, parent);
    final config = session.config;
    var last = 0;
    for (final (link, url) in detected) {
      if (link.start > last) {
        results.add(run(transformed(text.substring(last, link.start)), style));
      }
      final visible = text.substring(link.start, link.end);
      final origin = node == null ? null : links.sourceNodeOf(node);
      final order = origin == null
          ? null
          : session.documentOrder(origin).position(origin, link.start);
      final target = _autoLinkTarget(config, url, visible, link.kind, order);
      results.add(run(transformed(visible), linkStyle, target));
      last = link.end;
    }
    if (last < text.length) {
      results.add(run(transformed(text.substring(last)), style));
    }
    return results;
  }

  /// The decorations of text with [style] that are drawn in exact px:
  /// all of them when one has an authored thickness or underline offset;
  /// null otherwise (Flutter's own decorations draw them).
  static List<_PaintedLine>? _paintedDecorations(HtmlStyle style) {
    final decorations = style.decorationsForText;
    if (decorations == null ||
        !decorations.any(
          (decoration) =>
              decoration.thickness != null ||
              decoration.underlineOffset != null,
        )) {
      return null;
    }
    final fontSize = style.resolvedFontSize;
    final share = ascentShare(style.toTextStyle());
    return [
      for (final decoration in decorations)
        for (final line in const [
          TextDecoration.underline,
          TextDecoration.overline,
          TextDecoration.lineThrough,
        ])
          if (decoration.line.contains(line))
            _PaintedLine(
              line: line,
              color: decoration.color,
              style: decoration.style,
              // `auto`: Chrome's stroke for the font size.
              thickness: decoration.thickness ?? (fontSize / 14).ceilToDouble(),
              offset: decoration.underlineOffset,
              fontSize: fontSize,
              ascentShare: share,
            ),
    ];
  }

  /// How many `nowrap` inline elements enclose the content being built.
  int _nowrapDepth = 0;

  final _hiddenBoxes = Expando<bool>();
  static final _leadingNumber = RegExp(r'^\s*([0-9.]+)');

  /// Whether [element] or an ancestor hides its content although it is laid
  /// out: `opacity:0`, or no height (`height` or `max-height` zero) with
  /// its overflow hidden (the hidden preheader of a marketing mail).
  bool _insideHiddenBox(dom.Element? element) {
    if (element == null) return false;
    final known = _hiddenBoxes[element];
    if (known != null) return known;
    bool zero(String? value) {
      if (value == null) return false;
      final number = _leadingNumber.firstMatch(value);
      return number != null && double.tryParse(number.group(1)!) == 0;
    }

    final unchecked = <dom.Element>[];
    var hidden = false;
    for (
      dom.Element? candidate = element;
      candidate != null;
      candidate = candidate.parent
    ) {
      if (_hiddenBoxes[candidate] case final cached?) {
        hidden = cached;
        break;
      }
      unchecked.add(candidate);
      final declarations = session.owner.computedDeclarationsFor(candidate);
      final clipped = ['overflow', 'overflow-y'].any(
        (property) => switch (declarations[property]?.trim().toLowerCase()) {
          'hidden' || 'clip' => true,
          _ => false,
        },
      );
      if (zero(declarations['opacity']) ||
          (clipped &&
              (zero(declarations['max-height']) ||
                  zero(declarations['height'])))) {
        hidden = true;
        break;
      }
    }
    for (final candidate in unchecked) {
      _hiddenBoxes[candidate] = hidden;
    }
    return hidden;
  }

  static const _wordSeparatingTags = {
    'address', 'article', 'aside', 'blockquote', 'body', 'br', 'button', //
    'caption', 'center', 'dd', 'details', 'dialog', 'dir', 'div', 'dl',
    'dt', 'fieldset', 'figcaption', 'figure', 'footer', 'form', 'h1', 'h2',
    'h3', 'h4', 'h5', 'h6', 'header', 'hr', 'html', 'iframe', 'img',
    'input', 'legend', 'li', 'main', 'menu', 'nav', 'ol', 'p', 'pre',
    'section', 'select', 'summary', 'table', 'tbody', 'td', 'textarea',
    'tfoot', 'th', 'thead', 'tr', 'ul', 'video',
  };

  /// Whether [element] separates the words of the text around it: a
  /// block, a line break, a replaced or form element, or an inline-block.
  bool _separatesWords(dom.Element element) {
    if (_wordSeparatingTags.contains(element.localName?.toLowerCase())) {
      return true;
    }
    final display = session.owner.authoredValueFor(element, 'display');
    return display != null && display != 'inline' && display != 'contents';
  }

  /// Whether [node] follows text that
  /// ends inside a word, with nothing that separates words in between.
  bool _continuesWord(dom.Text? node) {
    if (node == null) return false;
    // Back through the document, to the nearest text.
    dom.Node current = node;
    for (var steps = 0; steps < 256; steps++) {
      final container = current.parentNode;
      if (container == null) return false;
      final index = indexOfChildNode(container.nodes, current);
      if (index <= 0) {
        if (container is! dom.Element || _separatesWords(container)) {
          return false;
        }
        current = container;
        continue;
      }
      var previous = container.nodes[index - 1];
      // Into the last descendants of the previous sibling.
      while (true) {
        if (previous is dom.Text) {
          final text = previous.text;
          if (text.isEmpty) break;
          return endsInWord(text);
        }
        if (previous is! dom.Element || _separatesWords(previous)) {
          return false;
        }
        if (previous.nodes.isEmpty) break;
        previous = previous.nodes.last;
      }
      current = previous;
    }
    return false;
  }

  /// One run of text, a link's text when [link] is set. Static, so the
  /// gesture callbacks kept on the span capture only the link, not the
  /// builder.
  static InlineResult _textRun(
    String value,
    TextStyle style,
    TextWrapping? wrapping,
    HtmlLinkTarget? link,
    HtmlLinkRecognizer? recognizer, {
    Locale? locale,
    CssFontVariantCaps? caps,
    bool keepAll = false,
    bool hidden = false,
  }) {
    final cursor = link == null ? null : SystemMouseCursors.click;
    final hover = link != null && link.hasHover
        ? linkHoverCallbacks(link, recognizer!)
        : null;
    // `<wbr>` and soft hyphens stay in the text but not in the spoken label.
    final label = link == null ? null : stripInvisibleBreaks(value);
    final semanticsLabel = label == value ? null : label;
    TextSpan span(String text, {String? copyText, TextStyle? style}) {
      if (hidden) {
        return CopyAsTextSpan(
          copyText: '',
          silent: true,
          wrapping: wrapping,
          text: text,
          style: style,
          locale: locale,
          recognizer: recognizer,
          mouseCursor: cursor,
          onEnter: hover?.onEnter,
          onExit: hover?.onExit,
        );
      }
      if (copyText != null) {
        return CopyAsTextSpan(
          copyText: copyText,
          wrapping: wrapping,
          text: text,
          style: style,
          locale: locale,
          recognizer: recognizer,
          mouseCursor: cursor,
          onEnter: hover?.onEnter,
          onExit: hover?.onExit,
        );
      }
      return wrapping == null
          ? TextSpan(
              text: text,
              style: style,
              locale: locale,
              recognizer: recognizer,
              mouseCursor: cursor,
              onEnter: hover?.onEnter,
              onExit: hover?.onExit,
              semanticsLabel: semanticsLabel,
            )
          : WrappingTextSpan(
              wrapping: wrapping,
              text: text,
              style: style,
              locale: locale,
              recognizer: recognizer,
              mouseCursor: cursor,
              onEnter: hover?.onEnter,
              onExit: hover?.onExit,
              semanticsLabel: semanticsLabel,
            );
    }

    // Small capitals the font lacks: smaller capitals (Chrome's synthesis).
    if (wantsSmallCaps(caps) && !fontHasSmallCaps(style)) {
      final pieces = synthesizedSmallCaps(
        value,
        style.fontSize ?? 14,
        caps!,
        (text, copyText, style) => span(text, copyText: copyText, style: style),
      );
      if (pieces != null) {
        return InlineResult(TextSpan(style: style, children: pieces));
      }
    }
    if (keepAll) {
      final joined = keepAllText(value);
      if (joined != null) {
        return InlineResult(
          span(joined.text, copyText: joined.copyText, style: style),
        );
      }
    }
    return InlineResult(span(value, style: style));
  }

  /// The target of an auto-detected link. Static, so the description closure
  /// captures only the link's own data.
  static HtmlLinkTarget? _autoLinkTarget(
    HtmlRenderConfig config,
    String url,
    String visible,
    HtmlDetectedLinkKind kind,
    HtmlDocumentPosition? order,
  ) => HtmlLinkTarget.maybeCreate(
    config,
    () => HtmlLinkInfo.fromHref(
      url,
      text: visible,
      isAutoDetected: true,
      attributes: {'href': url, 'data-auto-link': kind.name},
    ),
    order: order,
  );

  /// A `display:inline` element without a handler, or one whose handler
  /// adds [wrap] (a link) around what it builds to.
  List<HtmlBuildResult> buildInlineElement(
    dom.Element element,
    HtmlRenderContext ctx, {
    InlineWrap? wrap,
  }) {
    final style = ctx.style;
    // Keep the first traversal even when this inline wrapper contains a
    // block/column. Rebuilding on fallback doubles work at every level.
    final needsBox = inlineNeedsBox(style);
    // Padding, borders, margins, a background and opacity of a plain inline
    // box stay with its text, which keeps wrapping: the box is drawn behind
    // each line fragment (InlineBoxDecorations). A background image, a
    // clipping overflow or percentage edges still need a real box.
    final fragments = needsBox && _drawsAsFragments(style);
    // `vertical-align: super | sub | <length> | <percentage>` moves the
    // span's baseline, which only an atomic inline box can do in Flutter:
    // the shift then also raises the line, as in a browser.
    final textShift = _parentTextShift(style, element);
    final shifted = _shiftsBaseline(style.verticalAlign) || textShift != null;
    // A span that `text-top`, `middle` or `text-bottom` moves and that has
    // no box of its own stays text of its line, as in Chrome
    // ([_shiftedText]): it starts after the text before it, wraps, and the
    // text after it continues on its last line; it is found, copied, read
    // and tapped (a link inside it or around it included) as text, and its
    // glyphs are drawn on the shifted baseline.
    final flowsShifted =
        textShift != null &&
        !needsBox &&
        !style.preventsWrapping &&
        !_hasHorizontalPadding(style);
    final boxed =
        ((needsBox && !fragments) || (shifted && !flowsShifted)) &&
        session.canNestBox;
    // Each decorated level nests a TextSpan with placeholders, which
    // Flutter walks recursively (and, with many levels, at a super-linear
    // cost), so decorated and padded spans count against the box budget;
    // past it they keep their text and styling but not their box.
    final decorated = !boxed && fragments && session.canNestBox;
    // A span that turns wrapping off itself (`white-space:nowrap` inside
    // wrapping text) keeps its text on one line: its spaces become no-break
    // spaces (copied as spaces). One that only inherits a non-wrapping
    // white-space (`<b>` in a `<pre>`) is text of a line that does not
    // wrap anyway.
    // Inside another such element, the outermost one joins all the text.
    final nowrap =
        _nowrapDepth == 0 &&
        style.preventsWrapping &&
        _setsOwnWhiteSpace(element);
    // Plain horizontal padding becomes spacers around the span's text.
    final padding = boxed || decorated
        ? null
        : style.padding?.resolve(
            fontSize: style.resolvedFontSize,
            rootFontSize: session.rootStyle.resolvedFontSize,
          );
    final spaced =
        padding != null &&
        (padding.left > 0 || padding.right > 0) &&
        session.canNestBox;
    // A descendant of such an element that wraps again
    // (`white-space:normal`) keeps its break opportunities: the outermost
    // non-wrapping element leaves its text alone, and a non-wrapping
    // element inside it joins its own text again.
    final wrapsAgain =
        _nowrapDepth > 0 &&
        !style.preventsWrapping &&
        _setsOwnWhiteSpace(element);
    final outerNowrapDepth = _nowrapDepth;
    if (nowrap) _nowrapDepth++;
    if (wrapsAgain) _nowrapDepth = 0;
    List<HtmlBuildResult> children;
    try {
      children = session.walk.buildBoxChildren(
        element,
        ctx,
        boxed: boxed || spaced || decorated || flowsShifted,
      );
    } finally {
      _nowrapDepth = outerNowrapDepth;
    }
    if (wrap != null) children = wrap.children(children);
    Widget wrapBox(Widget box) => wrap == null ? box : wrap.box(box);

    // The inline's own text, styled and decorated as one fragment.
    InlineSpan inline(
      List<HtmlBuildResult> results, {
      bool start = true,
      bool end = true,
    }) {
      var span = inlineFromResults(results, ctx, background: !decorated);
      if (wrap != null) span = wrap.span(span);
      if (nowrap) span = withoutLineBreaks(span);
      if (wrapsAgain) span = WrappingAgainSpan(children: [span]);
      span = bidiControlled(span, style);
      if (decorated) {
        return _decorated(
          span,
          style,
          start: start,
          end: end,
          unbreakable: nowrap,
          link: wrap != null,
        );
      }
      if (!spaced) return span;
      // Plain inline padding does not make its text atomic. Horizontal
      // edges occupy inline space; vertical edges do not enlarge the line.
      final before = [
        if (start && padding.left > 0)
          inlineSpace(padding.left, breakBefore: true),
      ];
      final after = [if (end && padding.right > 0) inlineSpace(padding.right)];
      // An unstyled span is only a list of children: put the spacers
      // beside them instead of adding a TextSpan level for each padded
      // element.
      if (span.runtimeType == TextSpan &&
          span is TextSpan &&
          span.style == null &&
          span.text == null) {
        return TextSpan(children: [...before, ...?span.children, ...after]);
      }
      return TextSpan(children: [...before, span, ...after]);
    }

    if (children.any((child) => child is! InlineResult)) {
      final opacity = (style.opacity ?? 1).clamp(0.0, 1.0);
      // A plain link around a floated image covers the image's border box.
      // Keep the float in this flow and its margins outside the link.
      if (children case [final FloatColumnResult image]
          when image.flowMargins != null &&
              wrap != null &&
              !boxed &&
              !flowsShifted &&
              !spaced &&
              !decorated &&
              opacity == 1) {
        return [image.withWidget(wrapBox(image.widget))];
      }
      // Columns (percentage inline-blocks) cannot take a wrapper of their
      // own: a faded or linked inline around them stays one block.
      final columns =
          (wrap != null || opacity < 1) &&
          children.any((child) => child is ColumnResult);
      if (boxed || flowsShifted || columns) {
        // An inline box split around blocks (CSS 2.1 §9.2.1.1): the
        // blocks' margins collapse with those around the inline, whose own
        // vertical margins do not apply.
        return [
          session.blocks.flowBlock(
            element,
            style,
            children,
            ownMargins: false,
            formattingRoot: ctx.formattingRoot,
            wrap: wrap?.block,
          ),
        ];
      }
      // The blocks inside a faded inline are faded with it, and those
      // inside a link are part of the link.
      return _splitAroundBlocks(
        children,
        inline,
        block: (box) {
          final faded = opacity < 1
              ? Opacity(opacity: opacity, child: box)
              : box;
          return wrap == null ? faded : wrap.block(faded);
        },
      );
    }
    // The text engine can break a line on either side of an inline box
    // (an image, an inline-block, a superscript) whatever characters
    // surround it, so a non-wrapping span that holds one (a price with
    // superscript cents, an icon and its label) stays on one line as an
    // atomic inline box, as Chrome keeps it. So does one holding a padded
    // or bordered span (an order number badge, a `<code>` chip, a padded
    // link): the engine breaks a word too long for the line inside it,
    // where Chrome lets the non-wrapping text overflow the line.
    if (nowrap &&
        !boxed &&
        session.canNestBox &&
        children.any(
          (child) =>
              child is InlineResult &&
              (_holdsPlaceholder(child.span) || hasInlineBoxes(child.span)),
        )) {
      final content = session.blocks.flow(children, style.withoutTextIndent);
      final box = needsBox
          ? session.boxes.decorate(content, style, inline: true)
          : content;
      return [_inlineBlock(wrapBox(box), element, style)];
    }
    // A non-wrapping span of plain text whose text has break opportunities
    // (a sentence, a phone number with spaces), in text that wraps: its
    // no-break spaces keep the engine from breaking the line at them, but
    // the engine still splits a run longer than its line, where Chrome
    // keeps it on one line and lets it overflow. The span is one
    // unbreakable box of text instead ([_textFragment]): it overflows the
    // line, counts whole in min-content (a shrink-to-fit box or an auto
    // table widens to it), and its line keeps the leading of text.
    // A descendant that wraps again (`white-space:normal`) keeps its break
    // opportunities: the span then stays text.
    if (nowrap &&
        !boxed &&
        !decorated &&
        !spaced &&
        session.canNestBox &&
        _hasBreakOpportunity(children) &&
        !children.any(
          (child) => child is InlineResult && _wrapsAgain(child.span),
        ) &&
        _parentWraps(element) &&
        // The text engine always lets a line break before and after a
        // box, so a run glued to the word before it (`bbbb<nobr>cc
        // dd</nobr>`, `(<nobr>…</nobr>)`) or to the text after it
        // (`<nobr>cc dd</nobr>bbbb`, a comma or full stop) stays text,
        // which keeps them together.
        !_gluedBefore(element) &&
        !_gluedAfter(element)) {
      final content = session.blocks.flow(children, style.withoutTextIndent);
      final text = StringBuffer();
      var hasSemanticChildren = false;
      for (final child in children) {
        if (child is InlineResult) {
          hasSemanticChildren |= HtmlParagraphSemantics.needsHtmlSemantics(
            child.span,
          );
          text.write(child.span.toPlainText(includeSemanticsLabels: true));
        }
      }
      return [
        InlineResult(
          TextSpan(
            children: [
              _textFragment(
                wrapBox(content),
                style,
                label: wrap == null && !hasSemanticChildren
                    ? text.toString()
                    : null,
              ),
              _fragmentJoiner,
            ],
          ),
        ),
      ];
    }
    if (flowsShifted) {
      final text = _shiftedText(
        inline(children),
        children,
        style,
        element,
        textShift,
      );
      if (text != null) return [InlineResult(text)];
    }
    if (boxed || (flowsShifted && session.canNestBox)) {
      if (!children.any(
        (child) => child is InlineResult && hasInlineContent(child.span),
      )) {
        return const [];
      }
      // An inline box, not a block container: no text-indent.
      final content = session.blocks.flow(children, style.withoutTextIndent);
      // A box Flutter text cannot draw (a background image, clipping) or a
      // shifted baseline: an atomic inline box, without CSS box dimensions
      // (which do not apply to a non-replaced inline span).
      final box = needsBox
          ? session.boxes.decorate(content, style, inline: true)
          : content;
      return [_inlineBlock(wrapBox(box), element, style, textShift: textShift)];
    }
    return [InlineResult(inline(children))];
  }

  /// An inline element's [children] split around the blocks among them
  /// (CSS 2.1 §9.2.1.1): each run of inline content becomes a fragment of
  /// the inline ([inline]: its styling and box, the start edge on the
  /// first fragment and the end edge on the last), and the blocks join
  /// the enclosing flow, where the text before and after the inline joins
  /// its fragments in the same anonymous blocks. White space between the
  /// blocks stays collapsible.
  List<HtmlBuildResult> _splitAroundBlocks(
    List<HtmlBuildResult> children,
    InlineSpan Function(List<HtmlBuildResult> results, {bool start, bool end})
    inline, {
    required Widget Function(Widget box) block,
  }) {
    final runs = <List<HtmlBuildResult>>[];
    var run = <HtmlBuildResult>[];
    for (final child in children) {
      if (child is InlineResult) {
        run.add(child);
      } else {
        runs
          ..add(run)
          ..add([child]);
        run = [];
      }
    }
    runs.add(run);
    bool meaningful(List<HtmlBuildResult> results) => results.any(
      (result) =>
          result is InlineResult &&
          !result.isWhitespaceOnly &&
          hasInlineContent(result.span),
    );
    final first = runs.indexWhere(meaningful);
    final last = runs.lastIndexWhere(meaningful);
    return [
      for (var i = 0; i < runs.length; i++)
        if (runs[i].length == 1 && runs[i].single is! InlineResult)
          _wrapBlock(runs[i].single, block)
        else if (!meaningful(runs[i]))
          ...runs[i]
        else
          InlineResult(inline(runs[i], start: i == first, end: i == last)),
    ];
  }

  /// [result], a block an inline is split around, with its box wrapped by
  /// [wrap]; its margins still collapse with those around it.
  static HtmlBuildResult _wrapBlock(
    HtmlBuildResult result,
    Widget Function(Widget box) wrap,
  ) => switch (result) {
    BlockResult(margins: HtmlBlockMargins.none) => BlockResult(
      wrap(result.widget),
      clears: result.clears,
      clearSide: result.clearSide,
    ),
    BlockResult() => BlockResult.collapsible(
      wrap(result.box),
      margins: result.margins,
      clears: result.clears,
      clearSide: result.clearSide,
    ),
    FloatResult() => FloatResult(wrap(result.widget), result.side),
    _ => result,
  };

  /// Whether the box of an inline element with [style] can be drawn behind
  /// the fragments of its text: a background colour, borders, fixed
  /// padding and margins and opacity can; a background image, a clipping
  /// overflow and percentage edges need an atomic box.
  static bool _drawsAsFragments(HtmlStyle style) {
    bool percent(CssEdges? edges) {
      bool side(CssLength? length) =>
          length != null &&
          (length.unit == CssLengthUnit.percent || length.hasPercentage) &&
          length.value != 0;
      return edges != null &&
          (side(edges.left) ||
              side(edges.right) ||
              side(edges.top) ||
              side(edges.bottom));
    }

    return style.backgroundImage == null &&
        style.overflowHidden != true &&
        !percent(style.padding) &&
        !percent(style.margin);
  }

  /// [span] as the text of an inline box with [style]: its horizontal
  /// borders and padding as spacers inside the box, its horizontal margins
  /// as spacers outside, and its background, borders and vertical padding
  /// drawn per line fragment. [start] and [end] tell whether this fragment
  /// has the box's start and end edges; [link] that the box is a link's
  /// own box (its padding is tappable).
  InlineSpan _decorated(
    InlineSpan span,
    HtmlStyle style, {
    bool start = true,
    bool end = true,
    bool unbreakable = false,
    bool link = false,
  }) {
    final fontSize = style.resolvedFontSize;
    final rootFontSize = session.rootStyle.resolvedFontSize;
    final padding =
        clampNonNegative(
          style.padding?.resolve(
            fontSize: fontSize,
            rootFontSize: rootFontSize,
          ),
        ) ??
        EdgeInsets.zero;
    final margin =
        clampNonNegative(
          style.margin?.resolve(fontSize: fontSize, rootFontSize: rootFontSize),
        ) ??
        EdgeInsets.zero;
    final hidden = style.visibilityHidden == true;
    BorderSide side(CssBorderSide? side) =>
        side == null ||
            hidden ||
            side.style.isNone ||
            !side.width.isFinite ||
            side.width <= 0
        ? BorderSide.none
        : BorderSide(width: side.width, color: side.color);
    final borders = style.borders;
    final left = start ? side(borders?.left) : BorderSide.none;
    final right = end ? side(borders?.right) : BorderSide.none;
    final radius = switch ((
      style.borderRadiusGeometry,
      style.borderRadius,
      style.borderRadiusPercent,
    )) {
      (final BorderRadius geometry?, _, _) when geometry is! CssCornerRadii =>
        geometry,
      (_, final double px?, _) => BorderRadius.circular(px),
      // `border-radius:50%` on a badge: a pill.
      (_, _, final double percent?) when percent >= 50 => BorderRadius.circular(
        1e4,
      ),
      _ => BorderRadius.zero,
    };
    final opacity = (style.opacity ?? 1).clamp(0.0, 1.0);
    final background = hidden ? null : style.backgroundColor;
    CssBorderStyle styleOf(CssBorderSide? side) =>
        side?.style ?? CssBorderStyle.solid;
    final box = InlineBoxStyle(
      color: background?.withValues(alpha: background.a * opacity),
      top: side(borders?.top),
      bottom: side(borders?.bottom),
      left: left,
      right: right,
      topStyle: styleOf(borders?.top),
      rightStyle: styleOf(borders?.right),
      bottomStyle: styleOf(borders?.bottom),
      leftStyle: styleOf(borders?.left),
      radius: radius,
      paddingTop: padding.top,
      paddingBottom: padding.bottom,
      shadows: hidden
          ? const []
          : [
              for (final shadow in style.boxShadows ?? const <CssBoxShadow>[])
                shadow.mapColor(
                  (color) => color.withValues(alpha: color.a * opacity),
                ),
            ],
      outline: hidden || !(style.outline?.isVisible ?? false)
          ? null
          : style.outline!.mapColor(
              (color) => color.withValues(alpha: color.a * opacity),
            ),
    );
    final inner = start ? left.width + padding.left : 0.0;
    final outer = end ? right.width + padding.right : 0.0;
    final content = opacity < 1 ? fadedSpan(span, opacity) : span;
    // The edges stick to the text next to them: an unbreakable word with
    // padding is wider by the padding, in min-content too (Chrome). The
    // line may still break before the box.
    final marginBefore = start && margin.left > 0;
    return TextSpan(
      children: [
        if (marginBefore) inlineSpace(margin.left, breakBefore: true),
        if (!marginBefore && inner > 0) inlineSpace(0, breakBefore: true),
        InlineBoxSpan(
          box: box,
          unbreakable: unbreakable,
          linkBox: link,
          children: [
            if (inner > 0) inlineSpace(inner),
            content,
            if (outer > 0) inlineSpace(outer),
          ],
        ),
        if (end && margin.right > 0) inlineSpace(margin.right),
      ],
    );
  }

  /// Whether [span] holds an inline box (a placeholder).
  static bool _holdsPlaceholder(InlineSpan span) {
    var found = false;
    span.visitChildren((child) {
      if (child is PlaceholderSpan) found = true;
      return !found;
    });
    return found;
  }

  /// Whether `vertical-align` [value] moves an inline's baseline away from
  /// the text's: `super`, `sub`, a non-zero length or percentage, or the
  /// line-relative `top` and `bottom`.
  static bool _shiftsBaseline(String? value) {
    switch (value) {
      case null || 'baseline' || 'text-top' || 'middle' || 'text-bottom':
        return false;
      // Aligned with the line box rather than the text: on the top (or
      // bottom) of a line that a taller box makes taller than the text.
      case 'super' || 'sub' || 'top' || 'bottom':
        return true;
    }
    final length = verticalAlignLength(value);
    return length != null && length.value != 0;
  }

  /// How far `vertical-align: text-top | middle | text-bottom` raises the
  /// baseline of an inline element with [style] above its parent's (in px,
  /// negative lowers it), or null when the value is another one or moves
  /// the element by less than half a pixel. The element's inline box (its
  /// font's ascent and descent with half its leading, whatever it holds)
  /// is aligned with the parent's text: its top with the top of that text
  /// (`text-top`), its bottom with its bottom (`text-bottom`), its middle
  /// with its middle (`middle`). Such an element flows with its line on
  /// the shifted baseline ([_shiftedWords]), or is one inline box when it
  /// cannot; one the value would not move stays text.
  ///
  /// `middle` deviates from Chrome, which centres the box on the parent's
  /// baseline raised by half the parent font's x-height (5.6px for 14px
  /// Ahem). The text engine exposes no x-height (nor glyph ink bounds to
  /// measure one), so the middle of the parent font's ascent and descent,
  /// (ascent - descent) / 2, stands for it, as for middle-aligned images
  /// and inline-blocks: 3.5px for the 14px test font, about 4.9px for 14px
  /// Arial against Chrome's 3.6px. A 28px middle-aligned "M" in 14px text
  /// therefore sits 3.5px below its baseline-aligned position where Chrome
  /// puts it 2.4px below (Ahem), and a 12px middle-aligned span is raised
  /// 0.5px where Chrome raises it 1.6px.
  TextScaler get _textScaler =>
      MediaQuery.maybeTextScalerOf(session.buildContext) ??
      TextScaler.noScaling;

  double? _parentTextShift(HtmlStyle style, dom.Element element) {
    final value = style.verticalAlign;
    if (value != 'text-top' && value != 'middle' && value != 'text-bottom') {
      return null;
    }
    final fontSize = style.resolvedFontSize;
    final parentFontSize = session.resolver.parentFontSizeOf(element);
    if (!fontSize.isFinite || !parentFontSize.isFinite || parentFontSize <= 0) {
      return null;
    }
    final text = paragraphBaseStyle(style);
    // The element's inline box: zero high at font size 0.
    final scaler = _textScaler;
    final box = fontSize <= 0
        ? (ascent: 0.0, descent: 0.0)
        : lineMetrics(text, scaler);
    // The parent's text: the content area of the same font (font families
    // are inherited) at the parent's size.
    final parent = lineMetrics(
      TextStyle(
        inherit: false,
        fontSize: parentFontSize,
        fontFamily: text.fontFamily,
        fontFamilyFallback: text.fontFamilyFallback,
        fontWeight: text.fontWeight,
        fontStyle: text.fontStyle,
      ),
      scaler,
    );
    final shift = switch (value) {
      'text-top' => parent.ascent - box.ascent,
      'text-bottom' => box.descent - parent.descent,
      _ =>
        (parent.ascent - parent.descent) / 2 - (box.ascent - box.descent) / 2,
    };
    return shift.isFinite && shift.abs() >= 0.5 ? shift : null;
  }

  /// [span], the text of an element whose baseline `vertical-align:
  /// text-top | middle | text-bottom` raises by [shift], as text of its
  /// paragraph drawn on the shifted baseline ([hideShiftedText]; the
  /// paragraph draws it with a [ShiftedTextOverlay]). Its line keeps the
  /// height of its text.
  ///
  /// Null for a span of one word without a line break (a label, an icon,
  /// a price chip), which keeps the exact alignment of one atomic inline
  /// box, and for one holding an inline box (an image, a padded span),
  /// which the paragraph cannot shift.
  InlineSpan? _shiftedText(
    InlineSpan span,
    List<HtmlBuildResult> children,
    HtmlStyle style,
    dom.Element element,
    double shift,
  ) {
    final text = span.toPlainText(includeSemanticsLabels: false);
    if (!text.contains('\n') && !_hasBreakOpportunity(children)) return null;
    return hideShiftedText(
      span,
      shift,
      height: _shiftedLineHeight(style, element, shift),
    );
  }

  /// The line height multiple (with even leading) that gives the text of
  /// an element with [style], raised by [shift], the extent in its line
  /// that Chrome's shifted inline box has: the line holding it is as tall
  /// as Chrome's line of the parent's text and the shifted box (the
  /// parent's line height stands for the line's strut). A shifted box
  /// inside the strut adds nothing to the line, as in Chrome, where the
  /// unshifted text would.
  double? _shiftedLineHeight(
    HtmlStyle style,
    dom.Element element,
    double shift,
  ) {
    final fontSize = style.resolvedFontSize;
    final parentFontSize = session.resolver.parentFontSizeOf(element);
    if (fontSize <= 0 || parentFontSize <= 0) return null;
    final text = paragraphBaseStyle(style);
    TextStyle font(double size, {double? height}) => TextStyle(
      inherit: false,
      fontSize: size,
      fontFamily: text.fontFamily,
      fontFamilyFallback: text.fontFamilyFallback,
      fontWeight: text.fontWeight,
      fontStyle: text.fontStyle,
      height: height,
    );
    double? multiple(double size) => style.lineHeightPx != null
        ? style.lineHeightPx! / size
        : style.lineHeight;
    final scaler = _textScaler;
    final box = lineMetrics(text, scaler);
    final glyphs = lineMetrics(font(fontSize), scaler);
    final strut = lineMetrics(
      font(parentFontSize, height: multiple(parentFontSize)),
      scaler,
    );
    // Chrome's line: the strut and the shifted box.
    final chrome =
        math.max(strut.ascent, box.ascent + shift) +
        math.max(strut.descent, box.descent - shift);
    // This text's line with half-leading [e] on its glyphs.
    double line(double e) =>
        math.max(strut.ascent, glyphs.ascent + e) +
        math.max(strut.descent, glyphs.descent + e);
    final flat = math.min(
      strut.ascent - glyphs.ascent,
      strut.descent - glyphs.descent,
    );
    double e;
    if (chrome <= line(flat) + 1e-6) {
      e = flat;
    } else {
      var low = flat;
      var high = flat + chrome;
      for (var i = 0; i < 40; i++) {
        final middle = (low + high) / 2;
        if (line(middle) < chrome) {
          low = middle;
        } else {
          high = middle;
        }
      }
      e = high;
    }
    final height =
        (glyphs.ascent + glyphs.descent + 2 * e) / scaler.scale(fontSize);
    return height.isFinite ? math.max(0.01, height) : null;
  }

  /// Text after a box of text ([_textFragment]): a zero-width no-break
  /// space (U+FEFF, a word joiner for line breaking) of the enclosing
  /// text, which screen readers skip, a selection copies as nothing and
  /// trimming drops. It keeps the text that directly follows the box (a
  /// full stop) on its line, as in Chrome, and gives the line the metrics
  /// of that text: a line of only inline boxes would take the text's
  /// leading once more around them.
  static const InlineSpan _fragmentJoiner = CopyAsTextSpan(
    copyText: '',
    text: '﻿',
    silent: true,
  );

  /// Whether [span] holds text that wraps again inside non-wrapping text
  /// ([WrappingAgainSpan]).
  static bool _wrapsAgain(InlineSpan span) =>
      span is WrappingAgainSpan ||
      (span is TextSpan && (span.children?.any(_wrapsAgain) ?? false));

  /// [content], the text of an inline element with [style], as one box of
  /// that text on the line's baseline raised by [shift]: unbreakable, and
  /// counted as text by the paragraph, whose lines keep the even leading of
  /// text ([CssInlineBlockBaseline.textFragment]).
  WidgetSpan _textFragment(
    Widget content,
    HtmlStyle style, {
    double shift = 0,
    String? label,
  }) {
    final child = CssInlineBlockBaseline(
      shift: shift,
      dryDescent: _dryDescent(style),
      textFragment: true,
      child: content,
    );
    return label == null
        ? WidgetSpan(
            alignment: PlaceholderAlignment.baseline,
            baseline: TextBaseline.alphabetic,
            child: child,
          )
        : TextFragmentSpan(label: label, child: child);
  }

  /// Whether the text of [children] has a line break opportunity that
  /// `white-space:nowrap` removes: a space or a character after which the
  /// line may break (a hyphen, a slash, a CJK letter), not counting the
  /// spaces at its edges.
  static bool _hasBreakOpportunity(List<HtmlBuildResult> children) {
    final text = StringBuffer();
    for (final child in children) {
      if (child is InlineResult) {
        text.write(child.span.toPlainText(includeSemanticsLabels: false));
      }
    }
    final trimmed = text.toString().trim();
    if (trimmed.isEmpty) return false;
    if (trimmed.contains(' ')) return true;
    // A word joiner follows each character the engine would break after.
    final joined = withoutLineBreaks(
      TextSpan(text: trimmed),
    ).toPlainText(includeSemanticsLabels: false);
    return joined != trimmed;
  }

  /// Whether the text around [element] wraps: the `white-space` its parent
  /// has (set by the nearest ancestor that sets one, author CSS or a
  /// user-agent default such as `<pre>`, `<nobr>` or `<td nowrap>`) is one
  /// that wraps lines.
  /// Whether the text before [element] ends with a character the line may
  /// not break after (a letter, a digit, an opening bracket): the element
  /// is glued to it. White space, a hyphen, a line break or a block before
  /// it, or the start of its block, leave a break opportunity.
  static bool _gluedBefore(dom.Element element) {
    dom.Node node = element;
    for (var depth = 0; depth < 32; depth++) {
      final parent = node.parentNode;
      if (parent == null) return false;
      final siblings = parent.nodes;
      for (var i = indexOfChildNode(siblings, node) - 1; i >= 0; i--) {
        final sibling = siblings[i];
        final String text;
        if (sibling is dom.Text) {
          text = sibling.data;
        } else if (sibling is dom.Element) {
          if (_wordSeparatingTags.contains(sibling.localName)) return false;
          text = sibling.text;
        } else {
          continue;
        }
        if (text.isEmpty) continue;
        final last = text.codeUnitAt(text.length - 1);
        return !(last == 0x20 ||
            last == 0x09 ||
            last == 0x0a ||
            last == 0x0d ||
            last == 0x0c ||
            last == 0x2d ||
            last == 0xad ||
            last == 0x200b);
      }
      // At the start of its parent: glued to what precedes an inline
      // parent, not to anything before a block.
      if (parent is! dom.Element ||
          _wordSeparatingTags.contains(parent.localName)) {
        return false;
      }
      node = parent;
    }
    return false;
  }

  /// Whether the text after [element] starts with a character the line
  /// may not break before (a letter, a digit, a comma, a full stop, a
  /// closing bracket): the element is glued to it. White space, a CJK
  /// letter, a line break or a block after it, or the end of its block,
  /// leave a break opportunity.
  static bool _gluedAfter(dom.Element element) {
    dom.Node node = element;
    for (var depth = 0; depth < 32; depth++) {
      final parent = node.parentNode;
      if (parent == null) return false;
      final siblings = parent.nodes;
      for (
        var i = indexOfChildNode(siblings, node) + 1;
        i < siblings.length;
        i++
      ) {
        final sibling = siblings[i];
        final String text;
        if (sibling is dom.Text) {
          text = sibling.data;
        } else if (sibling is dom.Element) {
          if (_wordSeparatingTags.contains(sibling.localName)) return false;
          text = sibling.text;
        } else {
          continue;
        }
        if (text.isEmpty) continue;
        final first = text.codeUnitAt(0);
        return !(first == 0x20 ||
            first == 0x09 ||
            first == 0x0a ||
            first == 0x0d ||
            first == 0x0c ||
            first == 0x200b ||
            // CJK letters (and the ideographic space): a line may break
            // before each.
            (first >= 0x2e80 && first <= 0x9fff) ||
            (first >= 0xac00 && first <= 0xd7af) ||
            (first >= 0xf900 && first <= 0xfaff));
      }
      // At the end of its parent: glued to what follows an inline parent,
      // not to anything after a block.
      if (parent is! dom.Element ||
          _wordSeparatingTags.contains(parent.localName)) {
        return false;
      }
      node = parent;
    }
    return false;
  }

  bool _parentWraps(dom.Element element) {
    for (var node = element.parent; node != null; node = node.parent) {
      final value = session.owner.authoredValueFor(node, 'white-space');
      if (value != null && value != 'inherit' && value != 'unset') {
        return switch (CssValues.whiteSpace(value)) {
          CssWhiteSpace.nowrap || CssWhiteSpace.pre => false,
          _ => true,
        };
      }
      switch (node.localName?.toLowerCase()) {
        case 'nobr' || 'pre' || 'listing' || 'xmp' || 'plaintext':
          return false;
        case 'td' || 'th' when node.attributes.containsKey('nowrap'):
          return false;
        case 'body' || 'html':
          return true;
      }
    }
    return true;
  }

  /// Whether [style] gives an inline element left or right padding.
  bool _hasHorizontalPadding(HtmlStyle style) {
    final padding = style.padding?.resolve(
      fontSize: style.resolvedFontSize,
      rootFontSize: session.rootStyle.resolvedFontSize,
    );
    return padding != null && (padding.left > 0 || padding.right > 0);
  }

  /// Whether [element] sets its own `white-space` (author CSS, or the
  /// user-agent `nobr { white-space: nowrap }`) rather than inheriting it.
  bool _setsOwnWhiteSpace(dom.Element element) {
    if ((element.localName ?? '').toLowerCase() == 'nobr') return true;
    final value = session.owner.authoredValueFor(element, 'white-space');
    return value != null && value != 'inherit' && value != 'unset';
  }

  /// A `display:inline-block` element without a handler.
  List<HtmlBuildResult> buildInlineBlock(
    dom.Element element,
    HtmlRenderContext ctx,
  ) {
    final walk = session.walk;
    final blocks = session.blocks;
    final boxes = session.boxes;
    if (!session.canNestBox) {
      // Past the box budget the content flows inline, without a box.
      final results = walk.buildChildNodes(element, ctx.childInherited);
      if (results.any((result) => result is! InlineResult)) {
        return [BlockResult(blocks.flow(results, ctx.style))];
      }
      return [InlineResult(inlineFromResults(results, ctx))];
    }
    // Flows inline but keeps its box (width/height/padding/background).
    final results = session.nestBox(
      () => walk.buildChildNodes(element, ctx.childInherited),
    );
    // `width: min-content | max-content` is that width of its content (a
    // max-content box may overflow the line), `stretch`
    // (`-webkit-fill-available`) the line's width less its margins;
    // `fit-content` is its auto width. Lengths of the other widths
    // (`width:40px; min-width:max-content`) are resolved with the keyword.
    final sizes = CssIntrinsicSizes.forBox(
      session.owner.computedDeclarationsFor(element),
      ctx.style,
      rootFontSize: session.rootStyle.resolvedFontSize,
    );
    if (sizes != null) {
      return [
        _inlineBlock(
          CssIntrinsicWidth(
            sizes: sizes,
            block: false,
            child: boxes.decorate(
              blocks.flow(results, ctx.style),
              CssIntrinsicSizes.withoutWidths(ctx.style),
              inline: true,
            ),
          ),
          element,
          ctx.style,
        ),
      ];
    }
    final w = ctx.style.width;
    final mw = ctx.style.maxWidth;
    final hasBlock = results.any((result) => result is! InlineResult);
    final shrinkBlockChildren =
        hasBlock && (w == null || w.isAuto) && mw == null;
    final content = shrinkBlockChildren
        ? IntrinsicWidth(child: blocks.flow(results, ctx.style))
        : blocks.flow(results, ctx.style);
    // A percent-width inline-block is a column (MJML `mj-column-per-N`): the
    // flow step rows a run of them side by side, or stacks them when they
    // don't fit (each 100% on a narrow layout). The effective column width
    // is min(width, max-width) — MJML sets width:100% but caps it with
    // max-width:50% to get a half-width column.
    double? pct;
    final percentWidth =
        w != null && !w.isAuto && w.unit == CssLengthUnit.percent;
    // A hybrid ("spongy") column: `width:100%; max-width:300px`. Its box is
    // min(the percentage of the line, max-width), and like any inline-block
    // it shares a line with its siblings while they fit: two 300px columns
    // sit side by side in a 640px line and stack in a 390px one.
    if (percentWidth &&
        mw != null &&
        !mw.isAuto &&
        !mw.isCalc &&
        mw.unit != CssLengthUnit.percent) {
      return [
        _inlineBlock(
          boxes.decorateBox(
            content,
            ctx.style,
            inline: true,
            percentagePlaceholder: true,
          ),
          element,
          ctx.style,
        ),
      ];
    }
    if (percentWidth) pct = w.value;
    if (mw != null && mw.unit == CssLengthUnit.percent) {
      pct = pct == null ? mw.value : (mw.value < pct ? mw.value : pct);
    }
    if (pct != null) {
      // The column row already allots the percentage. Resolving the
      // box's own percentage again inside that share made a desktop MJML
      // `width:33%` column a third of a third.
      final columnStyle = percentWidth
          ? ctx.style.merge(
              const HtmlStyle(width: CssLength(100, CssLengthUnit.percent)),
            )
          : ctx.style;
      final column = boxes.decorate(content, columnStyle, inline: true);
      if (percentWidth && pct >= 0) {
        final width = pct == 0
            ? CssLength.zero
            : CssLength(pct, CssLengthUnit.percent);
        return [
          PercentInlineBlockResult(
            column,
            pct,
            verticalAlign: ctx.style.verticalAlign,
            () => _inlineBlock(
              boxes.decorateBox(
                content,
                ctx.style.merge(HtmlStyle(width: width)),
                inline: true,
                percentagePlaceholder: true,
              ),
              element,
              ctx.style,
            ),
          ),
        ];
      }
      return [
        ColumnResult(column, pct, verticalAlign: ctx.style.verticalAlign),
      ];
    }
    return [
      _inlineBlock(
        boxes.decorate(content, ctx.style, inline: true),
        element,
        ctx.style,
      ),
    ];
  }

  /// [box], the decorated box of [element] with [style], as an atomic
  /// inline box placed by its `vertical-align` (an inline flex container).
  InlineBlockResult inlineBlockOf(
    Widget box,
    dom.Element element,
    HtmlStyle style,
  ) => _inlineBlock(box, element, style);

  /// [box], the box of [element] with [style], as an atomic inline box
  /// placed by its `vertical-align` (the CSS default `baseline` puts the
  /// baseline of its last line on the line's baseline).
  ///
  /// A span shifted by `text-top`, `middle` or `text-bottom` sits on its
  /// baseline raised by [textShift] (see [_parentTextShift]).
  InlineBlockResult _inlineBlock(
    Widget box,
    dom.Element element,
    HtmlStyle style, {
    double? textShift,
  }) {
    final verticalAlign = style.verticalAlign;
    if (textShift != null) {
      return InlineBlockResult(
        box,
        shift: textShift,
        clipsOverflow: clipsInlineOverflow(style),
        dryDescent: _dryDescent(style),
      );
    }
    return InlineBlockResult(
      box,
      verticalAlign: verticalAlign,
      shift: verticalAlign == null || verticalAlign == 'baseline'
          ? 0
          : verticalAlignShift(
                  verticalAlign,
                  style,
                  parentFontSize: session.resolver.parentFontSizeOf(element),
                  rootFontSize: session.rootStyle.resolvedFontSize,
                  textScaler: _textScaler,
                ) ??
                0,
      clipsOverflow: clipsInlineOverflow(style),
      dryDescent: _dryDescent(style),
    );
  }

  /// How far above the bottom edge of an inline box with [style] its last
  /// line's baseline is expected to be: its bottom padding, border and
  /// margin and the descent of its font (dry layout only; layout measures
  /// the line).
  double _dryDescent(HtmlStyle style) {
    final fontSize = style.resolvedFontSize;
    final rootFontSize = session.rootStyle.resolvedFontSize;
    double edge(CssLength? length) {
      final px = resolveAbsoluteLength(length, fontSize, rootFontSize);
      return px == null || !px.isFinite || px < 0 ? 0 : px;
    }

    final bottom = style.borders?.bottom;
    final border = bottom == null || bottom.style.isNone || bottom.width <= 0
        ? 0.0
        : bottom.width;
    return edge(style.padding?.bottom) +
        border +
        edge(style.margin?.bottom) +
        fontDescent(style, _textScaler);
  }

  /// Combines an element's children into a single [InlineSpan]. Returns `null`
  /// if any child is block-level (so the caller renders a block instead).
  InlineSpan? buildInline(dom.Element element, HtmlRenderContext ctx) {
    final children = session.walk.buildChildNodes(element, ctx.childInherited);
    if (children.any((child) => child is! InlineResult)) return null;
    return inlineFromResults(children, ctx);
  }

  /// The span of an inline element whose children built to [children] (all
  /// [InlineResult]s).
  InlineSpan inlineFromResults(
    List<HtmlBuildResult> children,
    HtmlRenderContext ctx, {
    bool background = true,
  }) {
    final spans = <InlineSpan>[];
    for (final child in children) {
      switch (child) {
        case InlineResult(:final span):
          spans.add(span);
        case BlockResult():
        case ColumnResult():
        case FloatResult():
          throw StateError('Non-inline content must be assembled by flow()');
      }
    }
    final backgroundColor = !background || ctx.style.visibilityHidden == true
        ? null
        : ctx.style.backgroundColor;
    final spanStyle = backgroundColor == null
        ? null
        : TextStyle(backgroundColor: backgroundColor);
    if (ctx.style.preservesWhitespace) {
      return preservedWhitespaceSpan(children: spans, style: spanStyle);
    }
    // An unstyled wrapper around one text span adds nothing but a level of
    // nesting, which Flutter walks recursively for every placeholder in the
    // paragraph (deeply nested `<font>`/`<span>` wrappers).
    if (spanStyle == null && spans.length == 1 && spans.single is TextSpan) {
      return spans.single;
    }
    return TextSpan(children: spans, style: spanStyle);
  }

  /// Whether a nominally-inline element needs a real box instead of a
  /// [TextSpan]. TextSpan can carry text styling and a square background, but
  /// not CSS box decoration. Plain fixed padding is represented by inline
  /// spacers so that the text can still wrap between words.
  bool inlineNeedsBox(HtmlStyle style) {
    final fontSize = style.resolvedFontSize;
    final rootFontSize = session.rootStyle.resolvedFontSize;

    bool hasNonZeroEdges(CssEdges? edges) {
      if (edges == null || edges.isEmpty) return false;
      final resolved = clampNonNegative(
        edges.resolve(fontSize: fontSize, rootFontSize: rootFontSize),
      );
      return resolved != null &&
          (resolved.left > 0 ||
              resolved.right > 0 ||
              resolved.top > 0 ||
              resolved.bottom > 0);
    }

    bool hasPercentEdge(CssEdges? edges) {
      if (edges == null || edges.isEmpty) return false;
      bool percent(CssLength? length) =>
          length != null &&
          length.unit == CssLengthUnit.percent &&
          length.value > 0;
      return percent(edges.left) ||
          percent(edges.right) ||
          percent(edges.top) ||
          percent(edges.bottom);
    }

    final hasPadding =
        hasNonZeroEdges(style.padding) || hasPercentEdge(style.padding);
    final hasMargin =
        hasNonZeroEdges(style.margin) || hasPercentEdge(style.margin);
    final hasBorder =
        borderExtent(style.borders, true) > 0 ||
        borderExtent(style.borders, false) > 0;
    // CSS dimensions do not apply to non-replaced inline elements. In
    // particular, max-width on a price span must not turn it into a clipped
    // inline-block. Explicit inline-blocks take their own sizing path above.
    final hasRadius =
        style.borderRadius != null ||
        style.borderRadiusPercent != null ||
        style.borderRadiusGeometry != null;

    return (hasPadding &&
            (style.preventsWrapping ||
                style.backgroundColor != null ||
                hasPercentEdge(style.padding))) ||
        hasMargin ||
        hasBorder ||
        style.backgroundImage != null ||
        (style.boxShadows?.isNotEmpty ?? false) ||
        (style.outline?.isVisible ?? false) ||
        ((style.backgroundColor != null || hasBorder) && hasRadius) ||
        style.opacity != null ||
        style.overflowHidden == true;
  }
}

/// What a handler wraps around the parts an inline element builds to
/// ([InlineFlow.buildInlineElement]): a link puts a recognizer on its text
/// and a link box around its boxes.
abstract class InlineWrap {
  /// The element's built children, given before anything is made of them:
  /// the children to use.
  List<HtmlBuildResult> children(List<HtmlBuildResult> children);

  /// One fragment of the element's text (the whole text unless the element
  /// is split around blocks), before its own styling and box are added.
  InlineSpan span(InlineSpan span);

  /// An atomic inline box of the element.
  Widget box(Widget box);

  /// A block the element is split around, with the room beside it (the
  /// anonymous block box that holds it, as wide as the line).
  Widget block(Widget block);
}

/// Let Flutter wrap mixed inline-blocks as one paragraph. Each placeholder
/// measures against the full line width, so a percentage is relative to the
/// containing block even after a pixel-width sibling takes part of the line.
Iterable<HtmlBuildResult> joinMixedInlineBlocks(
  List<HtmlBuildResult> results,
) sync* {
  var start = 0;
  while (start < results.length) {
    final first = results[start];
    if (first is! InlineBlockResult && first is! PercentInlineBlockResult) {
      yield first;
      start++;
      continue;
    }

    var hasNonPercentBlock = false;
    var end = start;
    for (; end < results.length; end++) {
      final result = results[end];
      if (result is InlineBlockResult) {
        hasNonPercentBlock = true;
      } else if (result is! PercentInlineBlockResult &&
          !(result is InlineResult && result.isWhitespaceOnly)) {
        break;
      }
    }
    for (; start < end; start++) {
      final result = results[start];
      yield hasNonPercentBlock && result is PercentInlineBlockResult
          ? result.asInline()
          : result;
    }
  }
}

/// An inline-block: its box as a placeholder in the text run, aligned by
/// its CSS `vertical-align` (see [alignedInlineBox]).
class InlineBlockResult extends InlineResult {
  InlineBlockResult(
    Widget box, {
    String? verticalAlign,
    double shift = 0,
    bool clipsOverflow = false,
    double? dryDescent,
  }) : super(
         alignedInlineBox(
           box,
           verticalAlign: verticalAlign,
           shift: shift,
           clipsOverflow: clipsOverflow,
           dryDescent: dryDescent,
         ),
       );

  /// An inline-block whose placeholder [span] is already aligned (an
  /// [alignedInlineBox] whose child was wrapped, e.g. by a relative
  /// offset).
  InlineBlockResult.aligned(WidgetSpan super.span);
}

/// A percent-width inline-block: a column of a column row, or — among
/// fixed-width inline-blocks — [asInline] in the text run.
class PercentInlineBlockResult extends ColumnResult {
  const PercentInlineBlockResult(
    super.widget,
    super.percent,
    this.asInline, {
    super.verticalAlign,
  });

  /// The same box as an inline placeholder.
  final InlineResult Function() asInline;
}

/// A decoration line before its colour is known (null: the text colour).
class _PaintedLine {
  const _PaintedLine({
    required this.line,
    required this.color,
    required this.style,
    required this.thickness,
    required this.offset,
    required this.fontSize,
    required this.ascentShare,
  });

  final TextDecoration line;
  final Color? color;
  final TextDecorationStyle style;
  final double thickness;
  final double? offset;
  final double fontSize;
  final double ascentShare;

  InlineDecorationLine resolved() => InlineDecorationLine(
    line: line,
    color: color!,
    style: style,
    thickness: thickness,
    offset: offset,
    fontSize: fontSize,
    ascentShare: ascentShare,
  );
}
