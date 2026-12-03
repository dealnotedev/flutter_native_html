import 'dart:ui' show Brightness;

import 'package:flutter/foundation.dart' show internal;
import 'package:flutter/painting.dart';
import 'package:html/dom.dart' as dom;

import '../config/html_color_transform.dart';
import '../config/html_render_config.dart';
import '../css/css_length.dart';
import '../css/css_selector.dart';
import '../css/css_stylesheet.dart';
import '../css/email_color_transform.dart';
import '../css/html_style.dart';
import '../css/css_user_styles.dart';
import '../css/style_resolver.dart';
import '../parsing/html_email_parser.dart';
import '../rendering/element_registry.dart';

/// A shared decision for rendering and pre-layout analysis at the same width.
class EmailColorPolicy {
  const EmailColorPolicy(
    this.brightness, {
    this.adapt = false,
    this.canvas = const Color(0xffffffff),
    Color? text,
    this.treatment = HtmlEmailColorTreatment.original,
    this.reason = HtmlEmailColorReason.lightAppearance,
    this.authorSupportsDark = false,
    this.senderPrefersLight = false,
  }) : _text = text; // ignore: prefer_initializing_formals

  /// The `prefers-color-scheme` the author's media queries see.
  final Brightness brightness;
  final bool adapt;
  final Color canvas;
  final Color? _text;

  /// How the message is presented, and why (see [HtmlEmailColorDecision]).
  final HtmlEmailColorTreatment treatment;
  final HtmlEmailColorReason reason;

  /// Whether the author supplies dark styles: a `color-scheme` (CSS or
  /// meta) that includes `dark`, or `prefers-color-scheme: dark` rules.
  final bool authorSupportsDark;

  /// Whether the message declares `color-scheme: only light`.
  final bool senderPrefersLight;

  /// Default text color (CSS `CanvasText` of the canvas's scheme).
  Color get text =>
      _text ??
      (brightness == Brightness.dark
          ? const Color(0xffeeeeee)
          : const Color(0xff000000));

  EmailColorPolicy _because(
    HtmlEmailColorReason reason, {
    required bool authorSupportsDark,
    required bool senderPrefersLight,
  }) => EmailColorPolicy(
    brightness,
    adapt: adapt,
    canvas: canvas,
    text: _text,
    treatment: treatment,
    reason: reason,
    authorSupportsDark: authorSupportsDark,
    senderPrefersLight: senderPrefersLight,
  );

  /// The decision reported to the host.
  HtmlEmailColorDecision decision({Color? canvasColor}) =>
      HtmlEmailColorDecision(
        treatment: treatment,
        reason: reason,
        authorSupportsDark: authorSupportsDark,
        senderPrefersLight: senderPrefersLight,
        canvasColor: canvasColor ?? canvas,
      );
}

/// Decides the colour policy of [document] at [width].
///
/// The walk has a selector budget of its own ([matchContext], or a fresh one
/// sized by [HtmlRenderConfig.maxCssMatchVisits]) so the analysis can never
/// exhaust the budget of the render pass that follows it. When the budget is
/// exhausted the policy falls back to the light presentation (or to the
/// adapted dark one when dark mode is forced), so dark mode never rejects a
/// message that light mode renders.
///
/// [media] supplies the host's media features (its width is replaced by
/// [width]); without it, only [HtmlRenderConfig.mediaFeatures] is known.
EmailColorPolicy resolveEmailColorPolicy(
  ParsedEmail document, {
  required double width,
  required HtmlRenderConfig config,
  Brightness brightness = Brightness.light,
  CssMatchContext? matchContext,
  CssMediaEnvironment? media,
}) {
  final preferred = switch (config.colorMode) {
    HtmlEmailColorMode.original => Brightness.light,
    HtmlEmailColorMode.dark => Brightness.dark,
    HtmlEmailColorMode.auto => config.brightness ?? brightness,
  };
  if (preferred == Brightness.light) {
    return EmailColorPolicy(
      Brightness.light,
      reason: config.colorMode == HtmlEmailColorMode.original
          ? HtmlEmailColorReason.originalMode
          : HtmlEmailColorReason.lightAppearance,
    );
  }
  final force = config.colorMode == HtmlEmailColorMode.dark;
  final adapted = EmailColorPolicy(
    Brightness.dark,
    adapt: true,
    canvas: config.darkBackgroundColor,
    treatment: HtmlEmailColorTreatment.adapted,
    reason: force
        ? HtmlEmailColorReason.forcedDark
        : HtmlEmailColorReason.simpleMessage,
  );
  try {
    return _resolveDarkPolicy(
      document,
      width: width,
      config: config,
      force: force,
      adapted: adapted,
      matchContext:
          matchContext ?? CssMatchContext(maxVisits: config.maxCssMatchVisits),
      media:
          media ??
          CssMediaEnvironment.resolve(
            width: width,
            overrides: config.mediaFeatures,
          ),
    );
  } on CssMatchLimitException {
    return force
        ? adapted
        : const EmailColorPolicy(
            Brightness.light,
            reason: HtmlEmailColorReason.selectorBudget,
          );
  }
}

/// Whether [stylesheet] has a rule that applies only to a dark scheme at
/// [width] (in [environment], when given). Without one, no element can carry
/// dark-only styles. Constant time after the first call per environment.
bool hasDarkOnlyRules(
  CssStylesheet stylesheet,
  double width, {
  CssMediaEnvironment? environment,
}) => stylesheet.hasDarkOnlyRules(
  (environment ?? CssMediaEnvironment.fallback(width)).copyWith(width: width),
);

/// The tokens of a `color-scheme` value.
List<String> colorSchemeTokens(String? value) =>
    (value ?? '').toLowerCase().split(RegExp(r'\s+'));

/// Whether a `color-scheme` value opts out of dark adaptation: `only light`.
bool isLightOnlyColorScheme(String? value) {
  final tokens = colorSchemeTokens(value);
  return tokens.contains('only') &&
      tokens.contains('light') &&
      !tokens.contains('dark');
}

/// The author's colour-scheme facts of a message: what the colour policy
/// decides from (and what `HtmlEmailAnalysis.colorScheme` reports).
@internal
typedef AuthorColorFacts = ({
  /// The root's `color-scheme` (CSS on `:root`/`html`/`body`, else the
  /// `color-scheme` or `supported-color-schemes` meta).
  String? rootScheme,

  /// The root scheme includes `dark`.
  bool authorDark,

  /// The root scheme is `only light`.
  bool onlyLight,

  /// Rules apply only under `prefers-color-scheme: dark` at the width.
  bool darkRules,

  /// Selectors test Outlook.com's dark-mode attributes (`data-ogsc`, …).
  bool outlookDarkSelectors,

  /// The author supplies dark styles: [authorDark], [darkRules] or
  /// [outlookDarkSelectors].
  bool supportsDark,
});

/// The author's colour-scheme facts of [document] at [width], with the
/// root scheme read through [resolver] and `@media` evaluated in [media].
/// Shared by the colour policy and the analysis, so both report the same
/// author support. Internal to the package.
@internal
AuthorColorFacts authorColorFacts(
  ParsedEmail document,
  StyleResolver resolver, {
  required double width,
  required CssMediaEnvironment media,
}) {
  final rootScheme = resolver.colorSchemeFor(document.root);
  final darkRules = hasDarkOnlyRules(
    document.stylesheet,
    width,
    environment: media,
  );
  final authorDark = colorSchemeTokens(rootScheme).contains('dark');
  final outlookDarkSelectors = document.stylesheet.rules.any(
    (rule) =>
        rule.selector.testsAttribute(EmailColorTransform.clientDarkMarkers),
  );
  return (
    rootScheme: rootScheme,
    authorDark: authorDark,
    onlyLight: isLightOnlyColorScheme(rootScheme),
    darkRules: darkRules,
    outlookDarkSelectors: outlookDarkSelectors,
    supportsDark: authorDark || darkRules || outlookDarkSelectors,
  );
}

EmailColorPolicy _resolveDarkPolicy(
  ParsedEmail document, {
  required double width,
  required HtmlRenderConfig config,
  required bool force,
  required EmailColorPolicy adapted,
  required CssMatchContext matchContext,
  required CssMediaEnvironment media,
}) {
  final base = HtmlStyle(
    fontSize: config.baseFontSize,
    color: const Color(0xff000000),
  );
  final resolver = StyleResolver(
    stylesheet: document.stylesheet,
    rootStyle: base,
    availableWidth: width,
    brightness: Brightness.dark,
    matchContext: matchContext,
    media: media,
    // A policy decided on partial styles is not trusted: fall back below.
    degradeOnMatchLimit: false,
    documentColorScheme: document.colorScheme,
    userStyles: CssUserStyles.of(config),
  );
  final (
    :darkRules,
    :onlyLight,
    :authorDark,
    :supportsDark,
    rootScheme: _,
    outlookDarkSelectors: _,
  ) = authorColorFacts(
    document,
    resolver,
    width: width,
    media: media,
  );
  EmailColorPolicy because(EmailColorPolicy policy, HtmlEmailColorReason why) =>
      policy._because(
        why,
        authorSupportsDark: supportsDark,
        senderPrefersLight: onlyLight,
      );
  const light = EmailColorPolicy(Brightness.light);
  // `color-scheme: dark` (or the meta) opts the canvas in: dark canvas and
  // light default text, as a browser renders it. The author's dark styles
  // are not transformed again.
  if (authorDark) {
    return because(
      EmailColorPolicy(
        Brightness.dark,
        canvas: config.darkBackgroundColor,
        treatment: HtmlEmailColorTreatment.authorDark,
      ),
      HtmlEmailColorReason.authorColorScheme,
    );
  }
  // The sender opts out of dark adaptation (`color-scheme: only light`).
  final honorsOptOut = switch (config.lightOnlyPolicy) {
    HtmlLightOnlyPolicy.honor => true,
    HtmlLightOnlyPolicy.honorInAuto => !force,
    HtmlLightOnlyPolicy.ignore => false,
  };
  // The message keeps its light canvas; like Chrome, its dark rules still
  // apply (the walk below looks for them).
  final optedOut = onlyLight && honorsOptOut;
  // A forced dark mode adapts every remaining outcome the same way (author
  // dark rules apply, and the colours they set are kept when readable), so
  // the document walk below cannot change its decision.
  if (force && !optedOut) {
    return because(adapted, HtmlEmailColorReason.forcedDark);
  }
  // Only `@media (prefers-color-scheme: dark)` rules: the author's dark
  // rules apply, but the canvas keeps its light scheme (CSS Color Adjust;
  // Chrome keeps it white). Such rules often only swap a logo or even set
  // `color:#000`, which a dark canvas would make unreadable.
  const mediaOnly = EmailColorPolicy(
    Brightness.dark,
    text: Color(0xff000000),
    treatment: HtmlEmailColorTreatment.authorDarkRules,
  );
  // Handlers that paint colours of their own keep the message light, for
  // the elements they render (their tags and `matches`).
  final registry = ElementRegistry.forHandlers(config.handlers);
  final lightOnlyHandlers = config.handlers.any(
    (handler) => !handler.supportsAutoDarkMode,
  );
  var simple = !optedOut;
  var why = optedOut
      ? HtmlEmailColorReason.senderPrefersLight
      : HtmlEmailColorReason.complexMessage;
  var hasText = false;
  final html = document.root.parent;
  if (darkRules && html != null && resolver.hasDarkStylesFor(html)) {
    return because(mediaOnly, HtmlEmailColorReason.authorDarkRules);
  }
  if (html != null && !_simpleStyle(resolver.resolve(html, base), base)) {
    simple = false;
  }
  final rootParent = resolver.documentParentStyle(document.root);
  final pending = <(dom.Element, HtmlStyle)>[
    if (rootParent.display != CssDisplay.none) (document.root, rootParent),
  ];
  while (pending.isNotEmpty) {
    // Complex mail without dark-only rules keeps its light presentation;
    // nothing later in the walk can change that.
    if (!simple && !darkRules) break;
    final (element, inherited) = pending.removeLast();
    final style = resolver.resolve(element, inherited.inheritedOnly());
    // Visibility itself may be the theme switch (light/dark logo variants).
    if (darkRules && resolver.hasDarkStylesFor(element)) {
      return because(mediaOnly, HtmlEmailColorReason.authorDarkRules);
    }
    if (style.display == CssDisplay.none ||
        style.visibilityHidden == true ||
        style.opacity == 0) {
      continue;
    }
    final tag = element.localName ?? '';
    if (lightOnlyHandlers &&
        registry.tryCustomHandlerFor(element)?.supportsAutoDarkMode == false) {
      simple = false;
      if (!optedOut) why = HtmlEmailColorReason.customHandler;
    } else if (tag == 'img') {
      if (!_minorImage(element, style, config)) simple = false;
      continue;
    } else if (!_simpleStyle(style, base)) {
      simple = false;
    }
    for (final child in element.nodes) {
      if (child is dom.Element) {
        pending.add((child, style));
      } else if (child is dom.Text && child.data.trim().isNotEmpty) {
        hasText = true;
      }
    }
  }
  if (simple && hasText) return because(adapted, adapted.reason);
  return because(light, why);
}

/// The largest box (logical px on a side) a signature logo, an avatar or
/// an inline icon is expected to have.
const double _minorImageSize = 320;

/// Whether the image [element] leaves the message simple: a tracking pixel
/// or spacer, or a small explicitly sized image (a signature logo, an
/// avatar). Its pixels are never adapted; an unsized or large image may be
/// the design's main content.
bool _minorImage(
  dom.Element element,
  HtmlStyle style,
  HtmlRenderConfig config,
) {
  double? side(CssLength? length, String attribute) {
    if (length != null && !length.isAuto) {
      if (length.unit == CssLengthUnit.percent) return null;
      return length.resolve(
        fontSize: style.resolvedFontSize,
        rootFontSize: config.baseFontSize,
      );
    }
    final value = element.attributes[attribute]?.trim();
    if (value == null || value.isEmpty || value.endsWith('%')) return null;
    return double.tryParse(value.replaceAll(RegExp(r'px$'), ''));
  }

  final width = side(style.width, 'width');
  final height = side(style.height, 'height');
  // Tracking pixels and spacers.
  if ((width != null && width <= 2) || (height != null && height <= 2)) {
    return true;
  }
  if (width == null && height == null) return false;
  return (width ?? 0) <= _minorImageSize && (height ?? 0) <= _minorImageSize;
}

/// Whether [style] leaves the message simple: no colourful or image
/// backgrounds, no flex layout, and no fixed box larger than a signature's
/// (a designed 600 px column makes a message a layout).
bool _simpleStyle(HtmlStyle style, HtmlStyle base) {
  final background = style.backgroundColor;
  if (style.backgroundImage != null ||
      (style.backgroundLayers?.images?.any((image) => image != null) ??
          false)) {
    return false;
  }
  if (background != null &&
      background.a != 0 &&
      HSLColor.fromColor(background).saturation >= 0.15) {
    return false;
  }
  // Any flex container: `flex`, `inline-flex` and the legacy WebKit boxes.
  if (style.isFlexContainer) return false;
  bool small(CssLength? length) {
    if (length == null || length.isAuto) return true;
    if (length.unit == CssLengthUnit.percent) return true;
    final value = length.resolve(
      fontSize: style.resolvedFontSize,
      rootFontSize: base.resolvedFontSize,
    );
    return value == null || value <= _minorImageSize;
  }

  return small(style.width) &&
      small(style.minWidth) &&
      small(style.maxWidth) &&
      small(style.height) &&
      small(style.minHeight) &&
      small(style.maxHeight);
}
