import 'dart:collection';
import 'dart:ui' show Brightness, Color;

import 'package:flutter/foundation.dart';
import 'package:html/dom.dart' as dom;

import '../config/html_render_config.dart';
import '../css/css_length.dart';
import '../css/css_media_query.dart';
import '../css/css_selector.dart';
import '../css/html_style.dart';
import '../css/list_counter_styles.dart';
import '../css/style_resolver.dart';
import '../parsing/html_email_parser.dart';
import '../parsing/url_normalizer.dart';
import '../parsing/utf16.dart';
import '../rendering/builder/text_style_application.dart';
import 'html_message_sections.dart';

/// How [extractHtmlPlainText] (and `HtmlEmailAnalysis.plainText`) turns a
/// message into plain text.
///
/// The defaults follow Chrome's `innerText`: no list markers, nothing for
/// images. The options add what a plain-text reply or a text/plain
/// alternative needs.
@immutable
class HtmlPlainTextOptions {
  /// Creates plain-text options.
  const HtmlPlainTextOptions({
    this.listMarkers = false,
    this.imageAlt = false,
    this.linkTargets = false,
    this.quotePrefixes = false,
    this.maxLength,
  }) : assert(maxLength == null || maxLength >= 0);

  /// Whether list items start with their marker: the counter text of their
  /// `list-style-type` (`1. `, `iv. `) or `• ` for bullets.
  final bool listMarkers;

  /// Whether an image with a non-empty `alt` adds `[alt]`.
  final bool imageAlt;

  /// Whether a link whose text differs from its target is followed by
  /// ` <url>`.
  final bool linkTargets;

  /// Whether lines inside quoted sections (found with
  /// [HtmlQuoteDetector.defaults]) and nested `blockquote[type=cite]`
  /// start with `> ` per quote level, for reply composition.
  final bool quotePrefixes;

  /// The most characters of the result. Extraction stops early, so a small
  /// cap saves work on a long message.
  final int? maxLength;

  /// A copy with the given fields replaced (and [maxLength] removed with
  /// [clearMaxLength]).
  HtmlPlainTextOptions copyWith({
    bool? listMarkers,
    bool? imageAlt,
    bool? linkTargets,
    bool? quotePrefixes,
    int? maxLength,
    bool clearMaxLength = false,
  }) => HtmlPlainTextOptions(
    listMarkers: listMarkers ?? this.listMarkers,
    imageAlt: imageAlt ?? this.imageAlt,
    linkTargets: linkTargets ?? this.linkTargets,
    quotePrefixes: quotePrefixes ?? this.quotePrefixes,
    maxLength: clearMaxLength ? null : (maxLength ?? this.maxLength),
  );

  @override
  bool operator ==(Object other) =>
      other is HtmlPlainTextOptions &&
      other.listMarkers == listMarkers &&
      other.imageAlt == imageAlt &&
      other.linkTargets == linkTargets &&
      other.quotePrefixes == quotePrefixes &&
      other.maxLength == maxLength;

  @override
  int get hashCode =>
      Object.hash(listMarkers, imageAlt, linkTargets, quotePrefixes, maxLength);

  @override
  String toString() =>
      'HtmlPlainTextOptions('
      '${[if (listMarkers) 'listMarkers', if (imageAlt) 'imageAlt', if (linkTargets) 'linkTargets', if (quotePrefixes) 'quotePrefixes', if (maxLength != null) 'maxLength: $maxLength'].join(', ')})';
}

/// The plain text of [email], following Chrome's `innerText` rules at the
/// layout [width] (which `@media` queries see).
///
/// - Elements with a computed `display: none` are skipped, and so is text
///   in `visibility: hidden`, at a font size of 1 px or less, or in a
///   transparent colour, and every visually hidden box (`opacity: 0`, or a
///   zero-height or zero-width box that hides its overflow), such as a
///   hidden preheader.
/// - `white-space` is honoured: `normal` and `nowrap` collapse spaces,
///   `pre` and `pre-wrap` keep spaces and line feeds, `pre-line` keeps line
///   feeds. `text-transform` is applied.
/// - Blocks, list items, tables, table rows and flex containers start and
///   end on their own line; a `<p>` has a blank line before and after it;
///   `<br>` is a line feed; table cells of a row are separated by a tab.
/// - Runs of invisible filler (zero-width spaces and joiners, soft hyphens,
///   `&#847;`, no-break spaces) become one space, or nothing at a line
///   edge; a zero-width joiner or non-joiner between two visible
///   characters is kept (emoji sequences, Persian words).
/// - Lines are right-trimmed, several blank lines collapse to one, and the
///   result is trimmed. No bidi control characters are inserted.
///
/// [config] supplies the sanitizer-independent inputs the renderer uses:
/// [HtmlRenderConfig.baseFontSize], [HtmlRenderConfig.mediaFeatures],
/// [HtmlRenderConfig.documentDirection] and
/// [HtmlRenderConfig.maxCssMatchVisits]. See [HtmlPlainTextOptions] for
/// list markers, image alt text, link targets, quote prefixes and a length
/// cap.
String extractHtmlPlainText(
  ParsedEmail email, {
  HtmlRenderConfig config = const HtmlRenderConfig(),
  HtmlPlainTextOptions options = const HtmlPlainTextOptions(),
  double width = 600,
}) {
  final context = HtmlAnalysisContext(email, config, width: width);
  final sections = options.quotePrefixes
      ? detectSectionsIn(
          context.order,
          isHidden: context.isHiddenForSections,
          signatureDetectors: const [],
        )
      : const <HtmlDetectedSection>[];
  return extractPlainText(context, options, quoteSections: sections).text;
}

// --- Shared analysis context ---

/// The computed state of one element for the analysis.
@internal
final class HtmlElementState {
  HtmlElementState._(
    this.style, {
    required this.notRendered,
    required this.opacityZero,
    required this.clipped,
  });

  factory HtmlElementState._of(HtmlStyle style, HtmlElementState? parent) {
    bool zero(CssLength? length) =>
        length != null && !length.isAuto && !length.isCalc && length.value == 0;
    return HtmlElementState._(
      style,
      notRendered:
          (parent?.notRendered ?? false) || style.display == CssDisplay.none,
      opacityZero: (parent?.opacityZero ?? false) || style.opacity == 0,
      clipped:
          (parent?.clipped ?? false) ||
          (style.overflowHidden == true &&
              (zero(style.height) ||
                  zero(style.maxHeight) ||
                  zero(style.width) ||
                  zero(style.maxWidth))),
    );
  }

  /// The computed style.
  final HtmlStyle style;

  /// `display: none` on the element or an ancestor.
  final bool notRendered;

  /// `opacity: 0` on the element or an ancestor.
  final bool opacityZero;

  /// The element or an ancestor is a zero-sized box hiding its overflow.
  final bool clipped;

  /// Whether the element's box and subtree are invisible (not counting
  /// `visibility`, which descendants may override).
  bool get boxHidden => opacityZero || clipped;

  /// Whether the element itself is rendered but invisible.
  bool get hidden => boxHidden || style.visibilityHidden == true;

  /// Whether text directly in the element is invisible: hidden, or at a
  /// font size of at most 1 px, or in a transparent colour.
  bool get textHidden =>
      notRendered ||
      hidden ||
      style.resolvedFontSize <= 1 ||
      (style.color?.a ?? 1) == 0;
}

/// The style resolver and memoized element states one analysis shares
/// between its resources, links, preheader, plain text, section predicate
/// and colour facts: every element's style is resolved at most once.
/// Internal to the package.
@internal
final class HtmlAnalysisContext {
  /// A context for [email] at [width], with the `prefers-color-scheme`
  /// [colorScheme].
  HtmlAnalysisContext(
    this.email,
    this.config, {
    required this.width,
    this.colorScheme = Brightness.light,
    TargetPlatform? platform,
  }) : rootStyle = HtmlStyle(
         textDirection: config.effectiveDocumentDirection,
         fontSize: config.baseFontSize,
         color: const Color(0xff000000),
         lineHeight: config.defaultLineHeight,
       ) {
    resolver = StyleResolver(
      stylesheet: email.stylesheet,
      rootStyle: rootStyle,
      availableWidth: width,
      brightness: colorScheme,
      matchContext: CssMatchContext(maxVisits: config.maxCssMatchVisits),
      media: CssMediaEnvironment.resolve(
        width: width,
        colorScheme: colorScheme,
        overrides: config.mediaFeatures,
        platform: platform,
      ),
      linkColor: config.linkColor,
      documentColorScheme: email.colorScheme,
    );
  }

  /// The analysed document.
  final ParsedEmail email;

  /// The configuration whose rendering inputs the analysis uses.
  final HtmlRenderConfig config;

  /// The layout width `@media` queries see.
  final double width;

  /// The `prefers-color-scheme` `@media` queries see.
  final Brightness colorScheme;

  /// The document's root style, as the view builds it.
  final HtmlStyle rootStyle;

  /// The one style resolver of the analysis.
  late final StyleResolver resolver;

  /// The nodes of `email.root` in document order.
  late final HtmlDomOrder order = HtmlDomOrder(email.root);

  final Map<dom.Element, HtmlElementState> _states = HashMap.identity();

  /// How many element states all analysis contexts have computed (each
  /// resolves one element's style); for tests of the one-pass guarantee.
  @visibleForTesting
  static int debugResolvedStates = 0;

  /// The state of [element], resolving its ancestors first when needed.
  HtmlElementState stateOf(dom.Element element) {
    final known = _states[element];
    if (known != null) return known;
    final chain = <dom.Element>[];
    HtmlElementState? parent;
    dom.Element? current = element;
    while (current != null) {
      final state = _states[current];
      if (state != null) {
        parent = state;
        break;
      }
      chain.add(current);
      if (identical(current, email.root)) break;
      current = current.parent;
    }
    for (final link in chain.reversed) {
      debugResolvedStates++;
      final inherited = parent?.style ?? rootStyle;
      final style = resolver.resolve(link, inherited.inheritedOnly());
      parent = _states[link] = HtmlElementState._of(style, parent);
    }
    return parent!;
  }

  /// Whether the section scanner skips [element]: it is not rendered or
  /// visually hidden.
  bool isHiddenForSections(dom.Element element) {
    final state = stateOf(element);
    return state.notRendered || state.boxHidden;
  }
}

// --- Extraction ---

/// The plain text of an extraction, with the plain-text offsets of the
/// requested DOM positions. Internal to the package.
@internal
final class PlainTextResult {
  PlainTextResult(this.text, this.offsets);

  /// The plain text.
  final String text;

  /// The offset in [text] of each requested position, in request order.
  final List<int> offsets;
}

/// Extracts the plain text of [context]'s document (or of the nodes with
/// order indexes [from] through [to]) under [options]. [quoteSections]
/// drive the quote prefixes; [positions] are packed DOM positions (see
/// [HtmlDomOrder]) whose plain-text offsets are returned. Internal to the
/// package.
@internal
PlainTextResult extractPlainText(
  HtmlAnalysisContext context,
  HtmlPlainTextOptions options, {
  List<HtmlDetectedSection> quoteSections = const [],
  List<int> positions = const [],
  int from = 0,
  int? to,
}) => _Extractor(context, options, quoteSections, positions, from, to).run();

final class _Open {
  _Open(this.element, this.last);

  final dom.Element element;
  final int last;
  int breaksAfter = 0;
  bool quote = false;
  StringBuffer? linkText;
  String? linkUrl;
}

final class _Extractor {
  _Extractor(
    this.context,
    this.options,
    List<HtmlDetectedSection> quoteSections,
    this.positions,
    this.from,
    int? to,
  ) : to = to ?? context.order.nodes.length - 1 {
    final order = context.order;
    for (final section in quoteSections) {
      final start = order.positionOf(
        section.startContainer,
        section.startOffset,
      );
      final end = order.positionOf(section.endContainer, section.endOffset);
      if (start != null && end != null && end > start) {
        _sections.add((start, end));
      }
    }
    _sections.sort((a, b) => a.$1.compareTo(b.$1));
    _sorted = List.generate(positions.length, (i) => i)
      ..sort((a, b) => positions[a].compareTo(positions[b]));
    _rawOffsets = List.filled(positions.length, 0);
    _raw = _RawText(options.quotePrefixes ? _prefix : null);
  }

  final HtmlAnalysisContext context;
  final HtmlPlainTextOptions options;
  final List<int> positions;
  final int from;
  final int to;

  final List<(int, int)> _sections = [];
  var _section = 0;
  var _inSection = false;
  var _quoteDepth = 0;
  late final List<int> _sorted;
  var _next = 0;
  late final List<int> _rawOffsets;
  late final _RawText _raw;
  final Map<dom.Element, int> _ordinals = HashMap.identity();

  String _prefix() {
    final level = _inSection
        ? (_quoteDepth > 1 ? _quoteDepth : 1)
        : _quoteDepth;
    return level == 0 ? '' : '> ' * level;
  }

  void _resolveUpTo(int position) {
    while (_next < _sorted.length && positions[_sorted[_next]] <= position) {
      _rawOffsets[_sorted[_next]] = _raw.length;
      _next++;
    }
  }

  void _enterPosition(int position) {
    while (_section < _sections.length && _sections[_section].$2 <= position) {
      _section++;
    }
    _inSection =
        _section < _sections.length && _sections[_section].$1 <= position;
  }

  PlainTextResult run() {
    final order = context.order;
    final nodes = order.nodes;
    final open = <_Open>[];
    final maxLength = options.maxLength;
    var threshold = maxLength == null ? -1 : maxLength * 2 + 256;
    var i = from;
    var stopped = false;
    while (i <= to && i < nodes.length) {
      while (open.isNotEmpty && open.last.last < i) {
        _exit(open.removeLast());
      }
      final position = HtmlDomOrder.pack(i, 0);
      _resolveUpTo(position);
      _enterPosition(position);
      final node = nodes[i];
      if (node is dom.Text) {
        _text(node, i);
        if (threshold >= 0 && _raw.length >= threshold) {
          if (normalizePlainText(_raw.toString()).length >= maxLength!) {
            stopped = true;
            break;
          }
          threshold *= 2;
        }
        i++;
        continue;
      }
      if (node is! dom.Element) {
        i++;
        continue;
      }
      final state = context.stateOf(node);
      if (state.notRendered || state.boxHidden) {
        i = order.lastOf(i) + 1;
        continue;
      }
      final entry = _enter(node, state, order.lastOf(i), i == from);
      if (entry != null) open.add(entry);
      i++;
    }
    if (!stopped) {
      while (open.isNotEmpty) {
        _exit(open.removeLast());
      }
    }
    _resolveUpTo(1 << 62);
    var (text, offsets) = normalizePlainTextWithOffsets(
      _raw.toString(),
      _rawOffsets,
    );
    if (maxLength != null && text.length > maxLength) {
      var cut = maxLength;
      if (cut > 0 && _isHighSurrogate(text.codeUnitAt(cut - 1))) cut--;
      text = text.substring(0, cut).trimRight();
      offsets = [for (final offset in offsets) offset.clamp(0, text.length)];
    }
    return PlainTextResult(text, offsets);
  }

  static bool _isHighSurrogate(int unit) => unit >= 0xd800 && unit <= 0xdbff;

  _Open? _enter(
    dom.Element element,
    HtmlElementState state,
    int last,
    bool isRoot,
  ) {
    final tag = element.localName;
    final style = state.style;
    if (tag == 'br') {
      _raw.lineFeed();
      return null;
    }
    if (tag == 'img') {
      final alt = element.attributes['alt']?.trim();
      if (options.imageAlt &&
          alt != null &&
          alt.isNotEmpty &&
          style.visibilityHidden != true) {
        _raw.literal('[$alt]');
      }
      return null;
    }
    final entry = _Open(element, last);
    final display = style.display;
    final block =
        isRoot ||
        switch (display) {
          CssDisplay.block ||
          CssDisplay.listItem ||
          CssDisplay.flex ||
          CssDisplay.table ||
          CssDisplay.tableRow => true,
          _ => false,
        };
    if (block) {
      final breaks = tag == 'p' ? 2 : 1;
      _raw.requireBreaks(breaks);
      entry.breaksAfter = breaks;
    }
    if (display == CssDisplay.tableCell && _hasCellBefore(element)) {
      _raw.literal('\t');
    }
    if (display == CssDisplay.listItem && options.listMarkers) {
      final marker = _markerOf(element, style);
      if (marker.isNotEmpty) _raw.marker = marker;
    }
    if (tag == 'blockquote' &&
        (_inSection ||
            (element.attributes['type'] ?? '').trim().toLowerCase() ==
                'cite')) {
      entry.quote = true;
      _quoteDepth++;
    }
    if (options.linkTargets && tag == 'a') {
      final href = element.attributes['href'];
      if (href != null) {
        final url = HtmlNormalizedUrl.parse(href).value;
        if (url.isNotEmpty && !url.startsWith('#')) {
          entry
            ..linkUrl = url
            ..linkText = StringBuffer();
          _raw.taps.add(entry.linkText!);
        }
      }
    }
    return entry;
  }

  void _exit(_Open entry) {
    final text = entry.linkText;
    if (text != null) {
      _raw.taps.remove(text);
      final shown = text.toString().trim();
      final url = entry.linkUrl!;
      final bare = url.toLowerCase().startsWith('mailto:')
          ? url.substring(7)
          : url;
      if (shown != url && shown != bare) _raw.literal(' <$url>');
    }
    if (entry.quote) _quoteDepth--;
    if (entry.breaksAfter > 0) _raw.requireBreaks(entry.breaksAfter);
  }

  bool _hasCellBefore(dom.Element cell) {
    final parent = cell.parentNode;
    if (parent == null) return false;
    for (final sibling in parent.nodes) {
      if (identical(sibling, cell)) return false;
      if (sibling is dom.Element) {
        final state = context.stateOf(sibling);
        if (!state.notRendered && state.style.display == CssDisplay.tableCell) {
          return true;
        }
      }
    }
    return false;
  }

  String _markerOf(dom.Element item, HtmlStyle style) {
    final type = style.listStyleType ?? 'disc';
    final marker = CssCounterStyles.markerFor(
      type,
      CssCounterStyles.isOrdinal(type) ? _ordinalOf(item) : 0,
    );
    return switch (marker) {
      null => '',
      CssSymbolMarker() => '• ',
      CssTextMarker(:final text) => text,
    };
  }

  /// The ordinal of list item [item]: `<ol start>`, `reversed` and
  /// `<li value>` are honoured.
  int _ordinalOf(dom.Element item) {
    final known = _ordinals[item];
    if (known != null) return known;
    final list = item.parent;
    if (list == null) return 1;
    final reversed = list.attributes.containsKey('reversed');
    final items = [
      for (final child in list.children)
        if (child.localName == 'li') child,
    ];
    var value =
        int.tryParse(list.attributes['start']?.trim() ?? '') ??
        (reversed ? items.length : 1);
    for (final child in items) {
      final own = int.tryParse(child.attributes['value']?.trim() ?? '');
      if (own != null) value = own;
      _ordinals[child] = value;
      value += reversed ? -1 : 1;
    }
    return _ordinals[item] ?? 1;
  }

  void _text(dom.Text node, int index) {
    final parent = node.parent;
    if (parent == null) return;
    final state = context.stateOf(parent);
    if (state.textHidden) {
      _resolveInside(index, node.data.length);
      return;
    }
    final style = state.style;
    final data = node.data;
    // Positions inside the text split it, so they map exactly.
    var start = 0;
    while (_next < _sorted.length) {
      final position = positions[_sorted[_next]];
      if (HtmlDomOrder.indexOfPosition(position) != index) break;
      final offset = HtmlDomOrder.offsetOfPosition(position);
      if (offset > data.length) break;
      _piece(data.substring(start, offset), style);
      start = offset;
      _rawOffsets[_sorted[_next]] = _raw.length;
      _next++;
    }
    _piece(start == 0 ? data : data.substring(start), style);
  }

  void _resolveInside(int index, int length) {
    while (_next < _sorted.length) {
      final position = positions[_sorted[_next]];
      if (HtmlDomOrder.indexOfPosition(position) != index ||
          HtmlDomOrder.offsetOfPosition(position) > length) {
        break;
      }
      _rawOffsets[_sorted[_next]] = _raw.length;
      _next++;
    }
  }

  void _piece(String data, HtmlStyle style) {
    if (data.isEmpty) return;
    final whiteSpace = style.whiteSpace;
    final preserve =
        whiteSpace == CssWhiteSpace.pre || whiteSpace == CssWhiteSpace.preWrap;
    final newlines = preserve || whiteSpace == CssWhiteSpace.preLine;
    var text = data.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    if (!preserve) {
      text = newlines
          ? text.replaceAll(_spaceRun, ' ').replaceAll(_spacedLineFeed, '\n')
          : text.replaceAll(_whitespaceRun, ' ');
    }
    final transform = style.textTransform;
    if (transform != null && transform != CssTextTransform.none) {
      text = transformText(
        text,
        transform,
        locale: style.locale,
        continuesWord:
            transform == CssTextTransform.capitalize && _raw.continuesWord,
      );
    }
    if (preserve) {
      _raw.preserved(text);
    } else {
      _raw.collapsible(text);
    }
  }

  static final RegExp _whitespaceRun = RegExp(r'[ \t\n\f\v]+');
  static final RegExp _spaceRun = RegExp(r'[ \t\f\v]+');
  static final RegExp _spacedLineFeed = RegExp(r' ?\n ?');
}

/// The raw text an extraction writes, before normalization: required line
/// breaks merge, collapsible spaces wait for the next content.
final class _RawText {
  _RawText(this.linePrefix);

  final String Function()? linePrefix;
  final StringBuffer _buffer = StringBuffer();
  int _pending = 0;
  bool _space = false;
  int _trailingLineFeeds = 0;
  bool _empty = true;
  int _lastUnit = 0;

  /// A list marker written before the next content.
  String? marker;

  /// Buffers that receive a copy of the content (link texts).
  final List<StringBuffer> taps = [];

  int get length => _buffer.length;

  bool get continuesWord =>
      !_space &&
      _pending == 0 &&
      _trailingLineFeeds == 0 &&
      !_empty &&
      endsInWordUnit(_lastUnit);

  static bool endsInWordUnit(int unit) => unit < 0xd800 || unit > 0xdfff
      ? endsInWord(String.fromCharCode(unit))
      : true;

  @override
  String toString() => _buffer.toString();

  void requireBreaks(int count) {
    if (count > _pending) _pending = count;
    _space = false;
  }

  void _flushBreaks() {
    if (_pending > 0) {
      if (!_empty) {
        for (var k = _trailingLineFeeds; k < _pending; k++) {
          _writeLineFeed();
        }
      }
      _pending = 0;
      _space = false;
    }
  }

  void _beforeContent() {
    _flushBreaks();
    if (_empty || _trailingLineFeeds > 0) {
      final prefix = linePrefix?.call();
      if (prefix != null && prefix.isNotEmpty) _writeRaw(prefix);
    } else if (_space) {
      _write(' ');
    }
    _space = false;
    final marker = this.marker;
    if (marker != null) {
      this.marker = null;
      _writeRaw(marker);
    }
  }

  void _writeRaw(String text) {
    _buffer.write(text);
    _trailingLineFeeds = 0;
    _empty = false;
  }

  void _write(String text) {
    if (text.isEmpty) return;
    _buffer.write(text);
    for (final tap in taps) {
      tap.write(text);
    }
    _trailingLineFeeds = 0;
    _empty = false;
    _lastUnit = text.codeUnitAt(text.length - 1);
  }

  void _writeLineFeed() {
    _buffer.write('\n');
    for (final tap in taps) {
      tap.write(' ');
    }
    _trailingLineFeeds++;
    _empty = false;
  }

  /// A forced line break (`<br>`, a preserved line feed).
  void lineFeed() {
    _flushBreaks();
    _space = false;
    _writeLineFeed();
  }

  /// Text with collapsed white space (single spaces; line feeds under
  /// `pre-line`).
  void collapsible(String text) {
    var start = -1;
    void flush(int end) {
      if (start < 0) return;
      _beforeContent();
      _write(text.substring(start, end));
      start = -1;
    }

    for (var i = 0; i < text.length; i++) {
      final c = text.codeUnitAt(i);
      if (c == 0x20) {
        flush(i);
        if (!_empty && _trailingLineFeeds == 0) _space = true;
      } else if (c == 0x0a) {
        flush(i);
        lineFeed();
      } else if (start < 0) {
        start = i;
      }
    }
    flush(text.length);
  }

  /// Text whose spaces and line feeds are preserved.
  void preserved(String text) {
    var start = 0;
    for (var i = 0; i <= text.length; i++) {
      if (i < text.length && text.codeUnitAt(i) != 0x0a) continue;
      if (i > start) {
        _beforeContent();
        _write(text.substring(start, i));
      }
      if (i < text.length) lineFeed();
      start = i + 1;
    }
  }

  /// Content written as is (a tab, `[alt]`, ` <url>`).
  void literal(String text) {
    _beforeContent();
    _write(text);
  }
}

// --- Normalization ---

/// [raw] normalized (see [normalizePlainTextWithOffsets]). Internal to the
/// package.
@internal
String normalizePlainText(String raw) =>
    normalizePlainTextWithOffsets(raw, const []).$1;

/// [raw] with the filler rule applied (a run of invisible filler and
/// spaces becomes one space, or nothing at a line edge; a zero-width
/// joiner or non-joiner between visible characters is kept), lines
/// right-trimmed, blank lines collapsed to one, and the whole trimmed;
/// with each of [offsets] (into [raw]) mapped into the result. Internal to
/// the package.
@internal
(String, List<int>) normalizePlainTextWithOffsets(
  String raw,
  List<int> offsets,
) {
  final out = StringBuffer();
  final map = offsets.isEmpty ? null : Int32List(raw.length + 1);
  var pendingSpace = '';
  var pendingFiller = false;
  var pendingLineFeeds = 0;
  var lineStart = true;

  void beforeVisible() {
    if (pendingLineFeeds > 0) {
      // Spaces before the line feed were dropped when it was read; those
      // pending now start the new line.
      if (out.isNotEmpty) out.write(pendingLineFeeds > 1 ? '\n\n' : '\n');
      pendingLineFeeds = 0;
      lineStart = true;
    }
    if (pendingSpace.isNotEmpty) {
      if (!(lineStart && (pendingFiller || out.isEmpty))) {
        out.write(pendingSpace);
      }
      pendingSpace = '';
    }
    pendingFiller = false;
    lineStart = false;
  }

  var i = 0;
  while (i < raw.length) {
    map?[i] = out.length;
    final c = raw.codeUnitAt(i);
    if (c == 0x0a) {
      pendingSpace = '';
      pendingFiller = false;
      pendingLineFeeds++;
      i++;
      continue;
    }
    if (isFillerOrSpace(c)) {
      var j = i;
      var ascii = true;
      var spaced = false;
      var joinersOnly = true;
      while (j < raw.length) {
        final unit = raw.codeUnitAt(j);
        if (unit == 0x0a || !isFillerOrSpace(unit)) break;
        if (unit != 0x20 && unit != 0x09) ascii = false;
        if (unit == 0x20 || unit == 0x09 || unit == 0xa0 || unit == 0x0c) {
          spaced = true;
        }
        if (unit != 0x200c && unit != 0x200d) joinersOnly = false;
        map?[j] = out.length;
        j++;
      }
      if (ascii) {
        pendingSpace += raw.substring(i, j);
      } else if (spaced) {
        pendingSpace = ' ';
        pendingFiller = true;
      } else if (joinersOnly &&
          !lineStart &&
          pendingSpace.isEmpty &&
          pendingLineFeeds == 0 &&
          j < raw.length &&
          !isFillerOrSpace(raw.codeUnitAt(j))) {
        beforeVisible();
        out.write(raw.substring(i, j));
      }
      i = j;
      continue;
    }
    beforeVisible();
    out.writeCharCode(c);
    i++;
  }
  map?[raw.length] = out.length;
  final text = out.toString();
  // Leading output never starts with a line feed or filler space; trailing
  // spaces and line feeds are still pending. Trim leading ASCII spaces.
  var start = 0;
  while (start < text.length &&
      (text.codeUnitAt(start) == 0x20 || text.codeUnitAt(start) == 0x09)) {
    start++;
  }
  final result = start == 0 ? text : text.substring(start);
  if (map == null) return (result, const []);
  return (
    result,
    [
      for (final offset in offsets)
        (map[offset.clamp(0, raw.length)] - start).clamp(0, result.length),
    ],
  );
}

// --- Source fallback ---

/// A best-effort plain text of raw [html] that could not be parsed or was
/// rejected by a limit: a linear tag-stripping pass over at most
/// [maxCharacters] characters. `script`, `style`, `head` and `title`
/// content and comments are dropped; `&nbsp;`, `&lt;`, `&gt;`, `&quot;`,
/// `&#39;`, `&amp;` and numeric references are decoded; block tags end
/// lines. Internal to the package.
@internal
String plainTextOfHtmlSource(String html, {required int maxCharacters}) {
  final source = htmlWellFormed(htmlSafePrefix(html, maxCharacters));
  // Only HTML syntax is case-insensitive. Keep token offsets in source
  // units even when the Unicode lowercase mapping changes a word's length.
  final lower = source.replaceAllMapped(_sourceUppercase, (match) {
    return match[0]!.toLowerCase();
  });
  final out = StringBuffer();
  final n = source.length;
  var i = 0;
  while (i < n) {
    final c = source.codeUnitAt(i);
    if (c == 0x3c) {
      if (lower.startsWith('<!--', i)) {
        final end = lower.indexOf('-->', i + 4);
        i = end < 0 ? n : end + 3;
        continue;
      }
      final close = source.indexOf('>', i + 1);
      if (close < 0) break;
      var nameEnd = i + 1;
      if (nameEnd < close && source.codeUnitAt(nameEnd) == 0x2f) nameEnd++;
      while (nameEnd < close && _isTagNameUnit(lower.codeUnitAt(nameEnd))) {
        nameEnd++;
      }
      final name = lower.substring(i + 1, nameEnd);
      if (name == 'script' ||
          name == 'style' ||
          name == 'head' ||
          name == 'title') {
        final end = lower.indexOf('</$name', close + 1);
        final endClose = end < 0 ? -1 : source.indexOf('>', end);
        i = endClose < 0 ? n : endClose + 1;
        out.write(' ');
        continue;
      }
      out.write(_sourceBreakTags.contains(name) ? '\n' : ' ');
      i = close + 1;
      continue;
    }
    if (c == 0x26) {
      // The entity is at most 10 units long: look for its ';' only that
      // far, so '&'-dense input without semicolons stays linear.
      final limit = i + 10 < n - 1 ? i + 10 : n - 1;
      var semicolon = -1;
      for (var j = i + 1; j <= limit; j++) {
        if (source.codeUnitAt(j) == 0x3b) {
          semicolon = j;
          break;
        }
      }
      if (semicolon > i + 1) {
        final decoded = _decodeEntity(lower.substring(i + 1, semicolon));
        if (decoded != null) {
          out.write(decoded);
          i = semicolon + 1;
          continue;
        }
      }
    }
    out.writeCharCode(c);
    i++;
  }
  return _collapseSourceText(out.toString());
}

final _sourceUppercase = RegExp('[A-Z]');

bool _isTagNameUnit(int c) =>
    (c >= 0x61 && c <= 0x7a) || (c >= 0x30 && c <= 0x39) || c == 0x2d;

const Set<String> _sourceBreakTags = {
  'br',
  'p',
  '/p',
  'div',
  '/div',
  'tr',
  '/tr',
  'li',
  '/li',
  'h1',
  '/h1',
  'h2',
  '/h2',
  'h3',
  '/h3',
  'h4',
  '/h4',
  'h5',
  '/h5',
  'h6',
  '/h6',
  'table',
  '/table',
  'hr',
  'blockquote',
  '/blockquote',
  'ul',
  '/ul',
  'ol',
  '/ol',
  'pre',
  '/pre',
};

String? _decodeEntity(String entity) {
  switch (entity) {
    case 'nbsp':
      return ' ';
    case 'lt':
      return '<';
    case 'gt':
      return '>';
    case 'quot':
      return '"';
    case 'amp':
      return '&';
    case '#39' || 'apos':
      return "'";
  }
  if (!entity.startsWith('#')) return null;
  final hex = entity.length > 1 && entity.codeUnitAt(1) == 0x78;
  final value = int.tryParse(
    entity.substring(hex ? 2 : 1),
    radix: hex ? 16 : 10,
  );
  if (value == null || value <= 0 || value > 0x10ffff) return null;
  if (value >= 0xd800 && value <= 0xdfff) return null;
  return String.fromCharCode(value);
}

/// [text] with spaces collapsed and trimmed per line, blank lines
/// collapsed to one, and the whole trimmed; linear.
String _collapseSourceText(String text) {
  final out = StringBuffer();
  var space = false;
  var lineFeeds = 0;
  for (var i = 0; i < text.length; i++) {
    final c = text.codeUnitAt(i);
    if (c == 0x0a) {
      space = false;
      lineFeeds++;
      continue;
    }
    if (c == 0x20 || c == 0x09 || c == 0x0d || c == 0x0c || c == 0xa0) {
      space = true;
      continue;
    }
    if (lineFeeds > 0) {
      if (out.isNotEmpty) out.write(lineFeeds > 1 ? '\n\n' : '\n');
      lineFeeds = 0;
      space = false;
    } else if (space && out.isNotEmpty) {
      out.write(' ');
    }
    space = false;
    out.writeCharCode(c);
  }
  return out.toString();
}
