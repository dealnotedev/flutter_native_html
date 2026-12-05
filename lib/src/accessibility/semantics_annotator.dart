import 'package:flutter/widgets.dart';
import 'package:html/dom.dart' as dom;

import '../config/html_email_localizations.dart';
import '../config/html_render_config.dart';
import '../css/css_flex_values.dart';
import '../css/css_values.dart';
import '../css/html_style.dart';
import '../rendering/builder/build_session.dart';
import '../rendering/html_build_result.dart';
import '../rendering/html_render_context.dart';
import 'aria.dart';
import 'paragraph_semantics.dart';

/// Whether splitting a block would split an accessibility container.
bool htmlOwnSemanticsContainer(dom.Element element, HtmlRenderConfig config) {
  final attributes = element.attributes;
  return attributes.containsKey('role') ||
      attributes.containsKey('aria-label') ||
      attributes.containsKey('aria-labelledby') ||
      attributes['aria-hidden'] == 'true' ||
      const {
        'h1',
        'h2',
        'h3',
        'h4',
        'h5',
        'h6',
        'ol',
        'ul',
        'menu',
        'dir',
        'table',
      }.contains(element.localName) ||
      (element.localName == 'blockquote' &&
          config.accessibility.announceQuotes);
}

/// Translates the supported structural HTML and ARIA attributes into
/// semantics without changing the visual and selection trees.
class HtmlSemanticsAnnotator {
  HtmlSemanticsAnnotator(this.session);

  final BuildSession session;
  TextDirection? _direction;

  static const _headings = {
    'h1': 1,
    'h2': 2,
    'h3': 3,
    'h4': 4,
    'h5': 5,
    'h6': 6,
  };

  bool needsAnnotation(dom.Element element, HtmlStyle style) {
    final direction = _direction ?? session.config.effectiveDocumentDirection;
    return _readingDirection(element, style, direction) != direction ||
        _headings.containsKey(element.localName) ||
        (element.localName == 'blockquote' &&
            session.config.accessibility.announceQuotes) ||
        element.attributes.containsKey('role') ||
        element.attributes['aria-hidden'] == 'true' ||
        element.attributes.containsKey('aria-level');
  }

  List<HtmlBuildResult> build(
    dom.Element element,
    HtmlRenderContext context,
    List<HtmlBuildResult> Function() build,
  ) {
    final direction = _direction ?? session.config.effectiveDocumentDirection;
    final ownDirection = _readingDirection(element, context.style, direction);
    final isQuote =
        element.localName == 'blockquote' &&
        session.config.accessibility.announceQuotes;
    final baseHeading = _headings[element.localName];

    final aria = HtmlAria.of(element);
    final heading = aria.presentation
        ? null
        : baseHeading != null || aria.role == 'heading'
        ? aria.level ?? baseHeading ?? 2
        : null;
    final isAnnouncedQuote =
        isQuote &&
        !aria.presentation &&
        !aria.hidden &&
        _hasContent(element, context.style);
    final quoteDirection = context.style.textDirection ?? ownDirection;
    final quoteName = isAnnouncedQuote
        ? aria.name(session.documentOrder(element))
        : null;
    final imageName = aria.role == 'img'
        ? aria.name(session.documentOrder(element)) ??
              element.attributes['title']?.trim()
        : null;
    final isNamedImage = imageName != null && imageName.isNotEmpty;

    final previous = _direction;
    _direction = isAnnouncedQuote ? quoteDirection : ownDirection;
    final List<HtmlBuildResult> results;
    try {
      results = build();
    } finally {
      _direction = previous;
    }
    if (results.isEmpty) return results;
    if (!aria.hidden &&
        !isNamedImage &&
        heading == null &&
        !isAnnouncedQuote &&
        ownDirection == direction) {
      return results;
    }

    Widget annotateBox(Widget box) {
      if (aria.hidden) return ExcludeSemantics(child: box);
      if (isNamedImage) {
        return Semantics(
          image: true,
          label: imageName,
          excludeSemantics: true,
          child: box,
        );
      }
      if (heading != null) {
        box = Semantics(header: true, headingLevel: heading, child: box);
      }
      if (isAnnouncedQuote) {
        return _QuoteSemantics(
          label: quoteName,
          direction: quoteDirection,
          child: box,
        );
      }
      return ownDirection != direction && _hasContent(element, context.style)
          ? Semantics(
              container: true,
              explicitChildNodes: true,
              textDirection: ownDirection,
              child: box,
            )
          : box;
    }

    final inlineKind = aria.hidden
        ? HtmlInlineSemantics.hidden
        : isNamedImage
        ? HtmlInlineSemantics.image
        : heading != null
        ? HtmlInlineSemantics.heading
        : null;
    final group = Object();
    return [
      for (final result in results)
        switch (result) {
          BlockResult() => result.mapBox(annotateBox),
          FloatResult() => FloatResult(annotateBox(result.widget), result.side),
          ColumnResult() => ColumnResult(
            annotateBox(result.widget),
            result.percent,
            float: result.float,
            floatWidth: result.floatWidth,
            exactFloat: result.exactFloat,
            clear: result.clear,
            verticalAlign: result.verticalAlign,
            percentIsEstimate: result.percentIsEstimate,
          ),
          InlineResult() when inlineKind != null => InlineResult(
            HtmlSemanticsGroupSpan(
              kind: inlineKind,
              label: imageName,
              level: heading,
              group: group,
              children: [result.span],
            ),
            isWhitespaceOnly: result.isWhitespaceOnly,
          ),
          InlineResult() => result,
        },
    ];
  }

  bool _hasContent(dom.Element element, HtmlStyle style) {
    final facts = session.facts.of(element, style);
    return facts.hasVisibleText ||
        facts.hasImage ||
        facts.hasLink ||
        facts.hasFormControl;
  }

  TextDirection _readingDirection(
    dom.Element element,
    HtmlStyle style,
    TextDirection inherited,
  ) {
    final flex = style.flexbox?.direction ?? CssFlexDirection.row;
    final direction = style.textDirection ?? inherited;
    final isGrid =
        style.display == CssDisplay.block &&
        direction != inherited &&
        CssValues.displayKeyword(
              session.owner.computedDeclarationsFor(element)['display'] ?? '',
            ) ==
            'grid';
    if (style.display != CssDisplay.table &&
        !(style.isFlexContainer && !flex.isColumn) &&
        !isGrid) {
      return inherited;
    }
    return flex == CssFlexDirection.rowReverse
        ? (direction == TextDirection.ltr
              ? TextDirection.rtl
              : TextDirection.ltr)
        : direction;
  }
}

class _QuoteSemantics extends StatelessWidget {
  const _QuoteSemantics({
    required this.label,
    required this.direction,
    required this.child,
  });

  final String? label;
  final TextDirection direction;
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    explicitChildNodes: true,
    label: label ?? HtmlEmailLocalizations.of(context).quote,
    textDirection: direction,
    child: child,
  );
}
