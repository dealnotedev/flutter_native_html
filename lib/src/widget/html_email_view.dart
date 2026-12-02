import 'package:flutter/material.dart';

import '../analysis/email_color_policy.dart';
import '../analysis/html_document_insets.dart';
import '../config/html_render_config.dart';
import '../css/css_selector.dart';
import '../css/email_color_transform.dart';
import '../css/html_style.dart';
import '../css/style_resolver.dart';
import '../parsing/html_email_parser.dart';
import '../rendering/html_tree_builder.dart';
import 'fallback_horizontal_padding.dart';
import 'fit_to_width.dart';
import 'html_email_zoom.dart';

/// A native (no-WebView) widget that renders an HTML email body.
///
/// Pipeline: parse + sanitize → resolve CSS (inline + `<style>`) → build a
/// Flutter widget tree of paragraphs, lists, tables and inline images. Remote
/// images are blocked by default; links are surfaced through
/// [HtmlRenderConfig.onLinkTap] rather than opened automatically.
///
/// Place it inside a width-bounded parent (e.g. a `ListView`, `Padding`, or
/// `SizedBox`); it sizes its height to content.
class HtmlEmailView extends StatefulWidget {
  const HtmlEmailView({
    super.key,
    required this.html,
    this.config = const HtmlRenderConfig(),
    this.zoomController,
  }) : document = null;

  /// Renders an already parsed/sanitized document. Useful when the host caches
  /// preparation outside frequent widget rebuilds.
  ///
  /// Parsing limits and sanitization are applied by [HtmlEmailParser], not
  /// repeated from [config]. Treat the document DOM as immutable after parsing;
  /// prepare a new document when changing content or its sanitization policy.
  const HtmlEmailView.document({
    super.key,
    required this.document,
    this.config = const HtmlRenderConfig(),
    this.zoomController,
  }) : html = '';

  /// The raw HTML email body.
  final String html;
  final ParsedEmail? document;

  /// Rendering configuration (image policy, link handling, styling, custom
  /// handlers). Defaults to the privacy-first configuration.
  final HtmlRenderConfig config;

  /// Reads or resets the pinch zoom when [HtmlRenderConfig.zoom] is set.
  /// Without one, the view keeps its own and resets it for a new message.
  final HtmlZoomController? zoomController;

  @override
  State<HtmlEmailView> createState() => _HtmlEmailViewState();
}

class _HtmlEmailViewState extends State<HtmlEmailView> {
  ParsedEmail? _parsed;
  String? _parsedSource;
  HtmlTreeBuilder? _builder;
  Widget? _rendered;
  double? _renderedWidth;
  HtmlRenderConfig? _renderedConfig;
  Brightness? _renderedBrightness;
  String? _renderedFontFamily;
  TextDirection? _renderedDirection;
  bool _contentRejected = false;
  HtmlZoomController? _ownZoom;

  HtmlZoomController get _zoomController =>
      widget.zoomController ?? (_ownZoom ??= HtmlZoomController());

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Custom handlers can depend on any inherited widget through buildContext,
    // even when the resolved root text colour and config remain unchanged.
    _disposeBuilder();
  }

  @override
  void didUpdateWidget(covariant HtmlEmailView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.html != widget.html ||
        !identical(oldWidget.document, widget.document) ||
        oldWidget.config.sanitizer != widget.config.sanitizer ||
        oldWidget.config.maxHtmlCharacters != widget.config.maxHtmlCharacters ||
        oldWidget.config.maxDomNodes != widget.config.maxDomNodes ||
        oldWidget.config.maxCssCharacters != widget.config.maxCssCharacters ||
        oldWidget.config.maxCssRules != widget.config.maxCssRules ||
        oldWidget.config.maxDomDepth != widget.config.maxDomDepth ||
        oldWidget.config.maxDataUriCharacters !=
            widget.config.maxDataUriCharacters) {
      _parsed = null; // re-parse on next build
      _disposeBuilder();
    }
    // A new message starts unzoomed (a host controller is the host's call).
    if (oldWidget.html != widget.html ||
        !identical(oldWidget.document, widget.document)) {
      _ownZoom?.reset();
    }
  }

  @override
  void dispose() {
    _disposeBuilder();
    _ownZoom?.dispose();
    super.dispose();
  }

  void _disposeBuilder() {
    final builder = _builder;
    if (builder != null) {
      for (final recognizer in builder.recognizers) {
        recognizer.dispose();
      }
      _builder = null;
    }
    _rendered = null;
    _renderedWidth = null;
    _renderedConfig = null;
  }

  ParsedEmail _ensureParsed() {
    final prepared = widget.document;
    if (prepared != null) {
      _contentRejected = false;
      return prepared;
    }
    if (_parsed == null || _parsedSource != widget.html) {
      // Inline data: images have their own allowance; the parser applies
      // the exact split.
      _contentRejected =
          widget.html.length >
          widget.config.maxHtmlCharacters + widget.config.maxDataUriCharacters;
      final parser = HtmlEmailParser(
        sanitizer: widget.config.sanitizer,
        maxHtmlCharacters: widget.config.maxHtmlCharacters,
        maxDomNodes: widget.config.maxDomNodes,
        maxDomDepth: widget.config.maxDomDepth,
        maxCssCharacters: widget.config.maxCssCharacters,
        maxCssRules: widget.config.maxCssRules,
        maxDataUriCharacters: widget.config.maxDataUriCharacters,
      );
      try {
        _parsed = parser.parse(_contentRejected ? '' : widget.html);
      } on HtmlContentLimitException {
        _contentRejected = true;
        _parsed = HtmlEmailParser(
          sanitizer: widget.config.sanitizer,
          maxDomNodes: 100,
        ).parse('');
      }
      _parsedSource = widget.html;
    }
    return _parsed!;
  }

  @override
  Widget build(BuildContext context) {
    final parsed = _ensureParsed();
    final config = widget.config;

    if (_contentRejected) {
      return _contentLimitNotice;
    }

    final ambient = DefaultTextStyle.of(context).style;
    final rootFontFamily = config.defaultFontFamily ?? ambient.fontFamily;
    final brightness = Theme.of(context).brightness;
    final textDirection = Directionality.of(context);

    // Resolve against the actual available width so responsive emails adapt:
    // `@media (max-width: N)` rules apply when the layout is narrower than N.
    final layout = LayoutBuilder(
      builder: (_, constraints) {
        final width = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : double.infinity;
        if (_rendered != null &&
            _renderedWidth == width &&
            identical(_renderedConfig, config) &&
            _renderedBrightness == brightness &&
            _renderedFontFamily == rootFontFamily &&
            _renderedDirection == textDirection) {
          return _rendered!;
        }
        try {
          return _buildDocument(
            parsed,
            config,
            width,
            brightness,
            textDirection,
            rootFontFamily,
          );
        } on CssMatchLimitException {
          _disposeBuilder();
          return _contentLimitNotice;
        }
      },
    );
    final Widget body =
        config.fallbackHorizontalPadding == 0 || config.handlers.isNotEmpty
        ? layout
        : HtmlFallbackHorizontalPadding(
            padding: config.fallbackHorizontalPadding,
            estimateInsets: (width) => estimateHtmlDocumentInsets(
              parsed,
              availableWidth: width,
              config: config,
              textDirection: textDirection,
              brightness: brightness,
            ),
            child: layout,
          );
    final zoom = config.zoom;
    if (zoom == null) return body;
    return HtmlEmailZoom(
      config: zoom,
      controller: _zoomController,
      child: body,
    );
  }

  static final _contentLimitNotice = Semantics(
    liveRegion: true,
    child: const Text('Email content is too large to render.'),
  );

  Widget _buildDocument(
    ParsedEmail parsed,
    HtmlRenderConfig config,
    double width,
    Brightness brightness,
    TextDirection textDirection,
    String? rootFontFamily,
  ) {
    final matches = CssMatchContext();
    final colors = resolveEmailColorPolicy(
      parsed,
      width: width,
      config: config,
      brightness: brightness,
      matchContext: matches,
    );
    final rootStyle = HtmlStyle(
      textDirection: textDirection,
      fontSize: config.baseFontSize,
      color: config.defaultColor ?? colors.text,
      fontFamilies: rootFontFamily != null ? [rootFontFamily] : null,
      fallbackFontFamily: config.fallbackFontFamily,
      lineHeight: 1.35,
    );
    final resolver = StyleResolver(
      stylesheet: parsed.stylesheet,
      rootStyle: rootStyle,
      availableWidth: width,
      brightness: colors.brightness,
      matchContext: matches,
      canvasColor: colors.canvas,
      colorTransform: colors.adapt
          ? EmailColorTransform(darkBackgroundColor: colors.canvas)
          : null,
    );

    // Rebuild the tree; release recognizers from the previous build first.
    _disposeBuilder();
    final builder = HtmlTreeBuilder(
      config: config,
      buildContext: context,
      rootStyle: rootStyle,
      resolver: resolver,
      lineHeightQuirk: parsed.lineHeightQuirk,
      allowDataUriImages: parsed.allowDataUriImages,
    );
    _builder = builder;

    final root = builder.buildRoot(parsed.root);
    // On a narrow viewport, present an oversized (non-responsive) email
    // whole by scaling it to fit, like a mobile mail client. Responsive
    // emails resolve their widths to percentages and normally stay at
    // scale 1; genuinely oversized minimum layouts are shrunk.
    Widget rendered = !config.fitToWidth
        ? root
        : FitToWidth(
            declaredWidthHint: builder.maxDeclaredFixedWidth,
            minScale: config.fitToWidthMinScale,
            child: root,
          );
    if (config.enableTextSelection) {
      rendered = SelectionArea(child: rendered);
    }
    var canvas = colors.canvas;
    final html = parsed.root.parent;
    if (html != null) {
      final background = resolver
          .resolve(html, rootStyle.inheritedOnly())
          .backgroundColor;
      if (background != null) canvas = Color.alphaBlend(background, canvas);
    }
    rendered = ColoredBox(color: canvas, child: rendered);
    _rendered = rendered;
    _renderedWidth = width;
    _renderedConfig = config;
    _renderedBrightness = brightness;
    _renderedFontFamily = rootFontFamily;
    _renderedDirection = textDirection;
    return rendered;
  }
}
