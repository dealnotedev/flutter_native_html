import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/analysis/media_breakpoints.dart';
import 'package:flutter_native_html/src/css/css_parser.dart';
import 'package:flutter_native_html/src/css/css_stylesheet.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/dom.dart' as dom;

/// A portrait phone-sized frame: 500 x 800, a pixel ratio of 2, a coarse
/// pointer without hover, light scheme, no motion or contrast preference.
const _phone = CssMediaEnvironment(
  width: 500,
  height: 800,
  devicePixelRatio: 2,
  pointer: HtmlPointerAccuracy.coarse,
);

bool _matches(String query, [CssMediaEnvironment environment = _phone]) =>
    CssMediaQuery.parse(query).matches(environment);

/// The font size of the text span that contains [marker].
double? _fontSizeOf(WidgetTester tester, String marker) {
  double? size;
  for (final text in tester.widgetList<RichText>(find.byType(RichText))) {
    text.text.visitChildren((span) {
      if (span is TextSpan && (span.text ?? '').contains(marker)) {
        size = span.style?.fontSize;
        return false;
      }
      return true;
    });
  }
  return size;
}

Widget _host(
  String html, {
  double width = 400,
  MediaQueryData? media,
  HtmlRenderConfig config = const HtmlRenderConfig(enableTextSelection: false),
}) => MaterialApp(
  builder: media == null
      ? null
      : (context, child) => MediaQuery(data: media, child: child!),
  home: Align(
    alignment: Alignment.topLeft,
    child: SizedBox(
      width: width,
      child: SingleChildScrollView(
        child: HtmlEmailView(html: html, config: config),
      ),
    ),
  ),
);

void main() {
  testWidgets('user media queries reuse layout inside a matching interval', (
    tester,
  ) async {
    const config = HtmlRenderConfig(
      userStyleSheet: '@media (min-width: 420px) { p { font-size: 18px; } }',
    );
    const html = '<p>Wait for the width</p>';
    await tester.pumpWidget(_host(html, width: 400, config: config));
    final count = HtmlEmailView.debugDocumentBuildCount;
    await tester.pumpWidget(_host(html, width: 401, config: config));
    expect(HtmlEmailView.debugDocumentBuildCount, count);
    await tester.pumpWidget(_host(html, width: 420, config: config));
    expect(HtmlEmailView.debugDocumentBuildCount, count + 1);
    expect(_fontSizeOf(tester, 'Wait for the width'), 18);
  });

  // Expected results are what Chrome reports for `matchMedia(query).matches`
  // in a 500x800 viewport at devicePixelRatio 2 with touch emulation.
  group('Media Queries Level 4 evaluation', () {
    for (final (query, expected) in <(String, bool)>[
      // Media types, `only` and `not`.
      ('', true),
      ('all', true),
      ('screen', true),
      ('SCREEN', true),
      ('print', false),
      ('not print', true),
      ('not screen', false),
      ('only screen', true),
      ('tv', false),
      ('not tv', true),
      ('only screen and (max-width: 600px)', true),
      ('not all and (max-width: 400px)', true),
      ('not screen and (max-width: 600px)', false),
      ('print and (max-width: 600px)', false),
      // Comma-separated lists: any query matching is enough.
      ('print, screen and (max-width: 600px)', true),
      ('print, tv', false),
      ('(unknown-feature), (max-width: 600px)', true),
      ('screen and, (max-width: 600px)', true),
      // Range syntax and min-/max- prefixes.
      ('(width >= 600px)', false),
      ('(width < 600px)', true),
      ('(width = 500px)', true),
      ('(600px <= width)', false),
      ('(600px > width)', true),
      ('(400px < width <= 800px)', true),
      ('(500px <= width <= 500px)', true),
      ('(800px > width > 600px)', false),
      ('(400px < width > 300px)', false),
      ('(min-width: 30em)', true),
      ('(max-width: 30em)', false),
      ('(max-width: 499.5px)', false),
      ('(min-width: 0)', true),
      ('(max-width: 600)', false),
      ('(height > 700px)', true),
      ('(max-height: 7.5in)', false),
      ('(device-width: 500px)', true),
      ('(min-device-height: 800px)', true),
      ('(max-device-width: 480px)', false),
      // Aspect ratio and orientation (width / height = 5 / 8).
      ('(aspect-ratio: 5/8)', true),
      ('(aspect-ratio: 10 / 16)', true),
      ('(min-aspect-ratio: 1/1)', false),
      ('(max-aspect-ratio: 1)', true),
      ('(aspect-ratio > 1/2)', true),
      ('(device-aspect-ratio: 5/8)', true),
      ('(orientation: portrait)', true),
      ('(orientation: landscape)', false),
      ('(orientation)', true),
      ('(orientation: sideways)', false),
      // Resolution.
      ('(min-resolution: 2dppx)', true),
      ('(min-resolution: 192dpi)', true),
      ('(min-resolution: 2x)', true),
      ('(resolution: 3dppx)', false),
      ('(max-resolution: 1.5dppx)', false),
      ('(resolution >= 1dppx)', true),
      ('(min-resolution: 2)', false),
      ('(-webkit-min-device-pixel-ratio: 1.5)', true),
      ('(-webkit-max-device-pixel-ratio: 1)', false),
      ('(-webkit-device-pixel-ratio: 2)', true),
      // User preferences.
      ('(prefers-color-scheme: light)', true),
      ('(prefers-color-scheme: dark)', false),
      ('(prefers-color-scheme)', true),
      ('(prefers-reduced-motion: reduce)', false),
      ('(prefers-reduced-motion: no-preference)', true),
      ('(prefers-reduced-motion)', false),
      ('(prefers-contrast: more)', false),
      ('(prefers-contrast: no-preference)', true),
      // Interaction.
      ('(hover: hover)', false),
      ('(hover: none)', true),
      ('(hover)', false),
      ('(any-hover: hover)', false),
      ('(pointer: coarse)', true),
      ('(pointer: fine)', false),
      ('(any-pointer: coarse)', true),
      ('(pointer)', true),
      // Constant features of a screen without scripts.
      ('(color)', true),
      ('(min-color: 8)', true),
      ('(color: 8)', true),
      ('(color-index)', false),
      ('(monochrome)', false),
      ('(monochrome: 0)', true),
      ('(grid)', false),
      ('(grid: 0)', true),
      ('(min-grid: 0)', false),
      ('(update)', true),
      ('(update: fast)', true),
      ('(scripting: none)', true),
      ('(scripting)', false),
      ('(scripting: enabled)', false),
      ('(forced-colors: active)', false),
      // and / or / not in any nesting.
      ('(max-width: 600px) and (orientation: landscape)', false),
      ('(max-width: 600px) or (orientation: landscape)', true),
      ('((max-width: 600px) and (min-width: 400px))', true),
      ('not (max-width: 400px)', true),
      ('not ((width > 600px) or (hover))', true),
      ('(not (hover)) and (pointer: coarse)', true),
      ('screen and (not (hover))', true),
      // Syntax errors turn only their own query into `not all`.
      ('screen and (max-width: 600px) or (hover)', false),
      ('(max-width: 600px) and (hover) or (pointer)', false),
      ('screen and', false),
      ('and (max-width: 600px)', false),
      ('only (max-width: 600px)', false),
      ('not not screen', false),
      ('screen (max-width: 600px)', false),
      ('(max-width: 600px) (min-width: 1px)', false),
      // Unknown features are unknown, and so is their negation.
      ('(unknown-feature)', false),
      ('not (unknown-feature)', false),
      ('(unknown-feature: 1px)', false),
      ('(min-unknown: 1px)', false),
      ('(unknown-feature) or (hover: none)', true),
      ('(unknown-feature) and (hover: none)', false),
      ('(max-width: 600px', true),
      ('foo(bar)', false),
      ('(width: 500px) and foo(bar)', false),
    ]) {
      test(query.isEmpty ? '(empty)' : query, () {
        expect(_matches(query), expected);
      });
    }

    test('features that need the height are unknown without one', () {
      const unknownHeight = CssMediaEnvironment(width: 500);
      for (final query in [
        '(height > 1px)',
        'not (height > 1px)',
        '(orientation: portrait)',
        'not (orientation: portrait)',
        '(aspect-ratio > 0)',
      ]) {
        expect(_matches(query, unknownHeight), isFalse, reason: query);
      }
      expect(_matches('(width > 1px)', unknownHeight), isTrue);
    });

    test('a square viewport is portrait', () {
      // Media Queries 4: portrait when height >= width.
      const square = CssMediaEnvironment(width: 600, height: 600);
      expect(_matches('(orientation: portrait)', square), isTrue);
      expect(_matches('(aspect-ratio: 1/1)', square), isTrue);
    });

    test('the environment changes the result', () {
      const desktop = CssMediaEnvironment(
        width: 1280,
        height: 720,
        devicePixelRatio: 1,
        colorScheme: Brightness.dark,
        reducedMotion: true,
        highContrast: true,
        pointer: HtmlPointerAccuracy.fine,
        hover: true,
      );
      for (final query in [
        '(orientation: landscape)',
        '(min-aspect-ratio: 16/9)',
        '(prefers-color-scheme: dark)',
        '(prefers-reduced-motion: reduce)',
        '(prefers-reduced-motion)',
        '(prefers-contrast: more)',
        '(hover: hover)',
        '(any-hover: hover)',
        '(pointer: fine)',
        '(max-resolution: 1dppx)',
        '(min-width: 1024px) and (hover)',
      ]) {
        expect(_matches(query, desktop), isTrue, reason: query);
      }
    });

    test('dependencies name the environment values a query reads', () {
      int bits(String query) => CssMediaQuery.parse(query).dependencies;
      expect(bits('screen'), 0);
      expect(bits('print, (color)'), 0);
      expect(bits('(width < 600px)'), CssMediaDependency.width);
      expect(bits('(max-height: 600px)'), CssMediaDependency.height);
      expect(
        bits('(orientation: portrait)'),
        CssMediaDependency.width | CssMediaDependency.height,
      );
      expect(
        bits('(min-aspect-ratio: 1/1)'),
        CssMediaDependency.width | CssMediaDependency.height,
      );
      expect(bits('(min-resolution: 2dppx)'), CssMediaDependency.resolution);
      expect(
        bits('(prefers-color-scheme: dark), (hover)'),
        CssMediaDependency.colorScheme | CssMediaDependency.hover,
      );
    });
  });

  group('media environment', () {
    test('the fallback pointer and hover follow the platform', () {
      for (final platform in TargetPlatform.values) {
        final environment = CssMediaEnvironment.fallback(
          400,
          platform: platform,
        );
        final mobile =
            platform == TargetPlatform.android ||
            platform == TargetPlatform.iOS ||
            platform == TargetPlatform.fuchsia;
        expect(
          environment.pointer,
          mobile ? HtmlPointerAccuracy.coarse : HtmlPointerAccuracy.fine,
          reason: '$platform',
        );
        expect(environment.hover, !mobile, reason: '$platform');
      }
    });

    test('overrides win over the host values', () {
      final environment = CssMediaEnvironment.resolve(
        width: 400,
        height: 900,
        devicePixelRatio: 3,
        disableAnimations: false,
        highContrast: false,
        platform: TargetPlatform.android,
        overrides: const HtmlMediaFeatures(
          viewportHeight: 300,
          deviceWidth: 1024,
          deviceHeight: 768,
          devicePixelRatio: 1,
          prefersReducedMotion: true,
          prefersHighContrast: true,
          pointer: HtmlPointerAccuracy.fine,
          hover: true,
        ),
      );
      expect(environment.height, 300);
      expect(environment.effectiveDeviceWidth, 1024);
      expect(environment.effectiveDeviceHeight, 768);
      expect(environment.devicePixelRatio, 1);
      expect(environment.reducedMotion, isTrue);
      expect(environment.highContrast, isTrue);
      expect(environment.pointer, HtmlPointerAccuracy.fine);
      expect(environment.hover, isTrue);
      expect(_matches('(orientation: landscape)', environment), isTrue);
      expect(_matches('(device-aspect-ratio: 4/3)', environment), isTrue);
    });

    test('without overrides the host values apply', () {
      final environment = CssMediaEnvironment.resolve(
        width: 400,
        height: 900,
        devicePixelRatio: 3,
        disableAnimations: true,
        highContrast: true,
        platform: TargetPlatform.iOS,
      );
      expect(environment.height, 900);
      expect(environment.effectiveDeviceWidth, 400);
      expect(environment.effectiveDeviceHeight, 900);
      expect(environment.devicePixelRatio, 3);
      expect(environment.reducedMotion, isTrue);
      expect(environment.highContrast, isTrue);
      expect(environment.pointer, HtmlPointerAccuracy.coarse);
      expect(environment.hover, isFalse);
    });
  });

  group('HtmlMediaFeatures', () {
    test('compares by value', () {
      const a = HtmlMediaFeatures(devicePixelRatio: 2, hover: true);
      const b = HtmlMediaFeatures(devicePixelRatio: 2, hover: true);
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a, isNot(const HtmlMediaFeatures(devicePixelRatio: 2)));
      expect(const HtmlMediaFeatures(), const HtmlMediaFeatures());
      expect(a.toString(), contains('devicePixelRatio: 2'));
    });

    test('copyWith keeps, replaces and clears fields', () {
      const features = HtmlMediaFeatures(
        viewportHeight: 700,
        pointer: HtmlPointerAccuracy.fine,
      );
      expect(features.copyWith(), features);
      final replaced = features.copyWith(viewportHeight: 500, hover: true);
      expect(replaced.viewportHeight, 500);
      expect(replaced.hover, isTrue);
      expect(replaced.pointer, HtmlPointerAccuracy.fine);
      final cleared = replaced.copyWith(
        clearViewportHeight: true,
        clearPointer: true,
        clearHover: true,
      );
      expect(cleared, const HtmlMediaFeatures());
    });

    test('is part of HtmlRenderConfig equality and copyWith', () {
      const base = HtmlRenderConfig();
      const features = HtmlMediaFeatures(prefersReducedMotion: true);
      final withFeatures = base.copyWith(mediaFeatures: features);
      expect(withFeatures.mediaFeatures, features);
      expect(withFeatures, isNot(base));
      expect(
        withFeatures,
        const HtmlRenderConfig(
          mediaFeatures: HtmlMediaFeatures(prefersReducedMotion: true),
        ),
      );
      expect(
        withFeatures.hashCode,
        const HtmlRenderConfig(mediaFeatures: features).hashCode,
      );
      expect(withFeatures.copyWith().mediaFeatures, features);
      expect(withFeatures.copyWith(clearMediaFeatures: true), base);
    });
  });

  group('media breakpoints', () {
    HtmlMediaBreakpoints breakpoints(String css) =>
        HtmlMediaBreakpoints.of(CssParser.parseStylesheet(css));

    test('range syntax splits widths into intervals', () {
      final points = breakpoints(
        '@media (width < 600px) { p { color: red } } '
        '@media (400px < width <= 800px) { p { color: blue } }',
      );
      HtmlMediaSignature at(double width) =>
          points.signature(CssMediaEnvironment(width: width));
      expect(at(300), at(400));
      expect(at(401), at(599));
      expect(at(400), isNot(at(401)));
      expect(at(599), isNot(at(600)));
      expect(at(600), at(800));
      expect(at(800), isNot(at(801)));
    });

    test('orientation and aspect ratio follow width and height', () {
      final points = breakpoints(
        '@media (orientation: landscape) { p { color: red } } '
        '@media (min-aspect-ratio: 2/1) { p { color: blue } }',
      );
      HtmlMediaSignature at(double width, double height) =>
          points.signature(CssMediaEnvironment(width: width, height: height));
      expect(at(300, 600), at(500, 600));
      expect(at(600, 600), isNot(at(601, 600)));
      expect(at(700, 600), at(1199, 600));
      expect(at(1199, 600), isNot(at(1200, 600)));
      expect(at(700, 600), isNot(at(700, 800)));
      expect(points.dependsOn(CssMediaDependency.height), isTrue);
    });

    test('constant queries add no breakpoints', () {
      final points = breakpoints(
        '@media print { p { color: red } } @media screen { p { color: blue } }',
      );
      expect(points.isEmpty, isTrue);
      expect(points.dependsOn(CssMediaDependency.size), isFalse);
    });
  });

  group('the view evaluates media queries in its host environment', () {
    const html =
        '<style>'
        '@media (orientation: portrait) { .o { font-size: 21px } }'
        '@media (min-resolution: 2dppx) { .r { font-size: 22px } }'
        '@media (prefers-reduced-motion: reduce) { .m { font-size: 23px } }'
        '@media (prefers-contrast: more) { .c { font-size: 24px } }'
        '@media (hover: hover) and (pointer: fine) { .h { font-size: 25px } }'
        '@media print { .p { font-size: 26px } }'
        '@media not print { .np { font-size: 27px } }'
        '</style>'
        '<p class="o">orientation</p><p class="r">resolution</p>'
        '<p class="m">motion</p><p class="c">contrast</p>'
        '<p class="h">hover</p><p class="p">printed</p>'
        '<p class="np">not printed</p>';

    testWidgets('MediaQuery supplies height, ratio and preferences', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          html,
          media: const MediaQueryData(
            size: Size(400, 900),
            devicePixelRatio: 3,
            disableAnimations: true,
            highContrast: true,
          ),
        ),
      );
      expect(_fontSizeOf(tester, 'orientation'), 21);
      expect(_fontSizeOf(tester, 'resolution'), 22);
      expect(_fontSizeOf(tester, 'motion'), 23);
      expect(_fontSizeOf(tester, 'contrast'), 24);
      // Tests run as Android: a coarse pointer without hover.
      expect(_fontSizeOf(tester, 'hover'), isNot(25));
      expect(_fontSizeOf(tester, 'printed'), isNot(26));
      expect(_fontSizeOf(tester, 'not printed'), 27);
    });

    testWidgets('a desktop platform has a fine pointer with hover', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      try {
        await tester.pumpWidget(_host(html));
        expect(_fontSizeOf(tester, 'hover'), 25);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets('HtmlRenderConfig.mediaFeatures overrides the host', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          html,
          media: const MediaQueryData(
            size: Size(400, 900),
            devicePixelRatio: 3,
            disableAnimations: true,
            highContrast: true,
          ),
          config: const HtmlRenderConfig(
            enableTextSelection: false,
            mediaFeatures: HtmlMediaFeatures(
              viewportHeight: 200,
              devicePixelRatio: 1,
              prefersReducedMotion: false,
              prefersHighContrast: false,
              pointer: HtmlPointerAccuracy.fine,
              hover: true,
            ),
          ),
        ),
      );
      expect(_fontSizeOf(tester, 'orientation'), isNot(21));
      expect(_fontSizeOf(tester, 'resolution'), isNot(22));
      expect(_fontSizeOf(tester, 'motion'), isNot(23));
      expect(_fontSizeOf(tester, 'contrast'), isNot(24));
      expect(_fontSizeOf(tester, 'hover'), 25);
    });
  });

  group('the view rebuilds exactly when a media query result changes', () {
    testWidgets('range syntax width breakpoints', (tester) async {
      const html =
          '<style>@media (400px < width <= 600px) { .lead { font-size: 20px } }'
          '</style><p class="lead">Lead</p>';
      await tester.pumpWidget(_host(html, width: 450));
      expect(_fontSizeOf(tester, 'Lead'), 20);
      final builds = HtmlEmailView.debugDocumentBuildCount;
      await tester.pumpWidget(_host(html, width: 600));
      expect(HtmlEmailView.debugDocumentBuildCount, builds);
      await tester.pumpWidget(_host(html, width: 601));
      expect(HtmlEmailView.debugDocumentBuildCount, builds + 1);
      expect(_fontSizeOf(tester, 'Lead'), isNot(20));
      await tester.pumpWidget(_host(html, width: 900));
      expect(HtmlEmailView.debugDocumentBuildCount, builds + 1);
      await tester.pumpWidget(_host(html, width: 400));
      expect(HtmlEmailView.debugDocumentBuildCount, builds + 1);
      await tester.pumpWidget(_host(html, width: 401));
      expect(HtmlEmailView.debugDocumentBuildCount, builds + 2);
      expect(_fontSizeOf(tester, 'Lead'), 20);
    });

    testWidgets('orientation follows the width against the height', (
      tester,
    ) async {
      const html =
          '<style>@media (orientation: landscape) { .lead { font-size: 20px } }'
          '</style><p class="lead">Lead</p>';
      const media = MediaQueryData(size: Size(800, 500));
      await tester.pumpWidget(_host(html, width: 300, media: media));
      expect(_fontSizeOf(tester, 'Lead'), isNot(20));
      final builds = HtmlEmailView.debugDocumentBuildCount;
      // 500 >= 500 is still portrait.
      await tester.pumpWidget(_host(html, width: 500, media: media));
      expect(HtmlEmailView.debugDocumentBuildCount, builds);
      await tester.pumpWidget(_host(html, width: 501, media: media));
      expect(HtmlEmailView.debugDocumentBuildCount, builds + 1);
      expect(_fontSizeOf(tester, 'Lead'), 20);
      // A taller window turns the same width back to portrait.
      await tester.pumpWidget(
        _host(
          html,
          width: 501,
          media: const MediaQueryData(size: Size(800, 600)),
        ),
      );
      expect(HtmlEmailView.debugDocumentBuildCount, builds + 2);
      expect(_fontSizeOf(tester, 'Lead'), isNot(20));
      // A height change that keeps every result reuses the tree.
      await tester.pumpWidget(
        _host(
          html,
          width: 501,
          media: const MediaQueryData(size: Size(800, 700)),
        ),
      );
      expect(HtmlEmailView.debugDocumentBuildCount, builds + 2);
    });

    testWidgets('aspect-ratio breakpoints', (tester) async {
      const html =
          '<style>@media (min-aspect-ratio: 1/2) { .lead { font-size: 20px } }'
          '</style><p class="lead">Lead</p>';
      const config = HtmlRenderConfig(
        enableTextSelection: false,
        mediaFeatures: HtmlMediaFeatures(viewportHeight: 800),
      );
      await tester.pumpWidget(_host(html, width: 300, config: config));
      expect(_fontSizeOf(tester, 'Lead'), isNot(20));
      final builds = HtmlEmailView.debugDocumentBuildCount;
      await tester.pumpWidget(_host(html, width: 399, config: config));
      expect(HtmlEmailView.debugDocumentBuildCount, builds);
      await tester.pumpWidget(_host(html, width: 400, config: config));
      expect(HtmlEmailView.debugDocumentBuildCount, builds + 1);
      expect(_fontSizeOf(tester, 'Lead'), 20);
    });

    testWidgets('media feature overrides rebuild only on a changed result', (
      tester,
    ) async {
      const html =
          '<style>@media (min-resolution: 2dppx) { .lead { font-size: 20px } }'
          '</style><p class="lead">Lead</p>';
      HtmlRenderConfig at(double ratio) => HtmlRenderConfig(
        enableTextSelection: false,
        mediaFeatures: HtmlMediaFeatures(devicePixelRatio: ratio),
      );
      await tester.pumpWidget(_host(html, config: at(1)));
      final builds = HtmlEmailView.debugDocumentBuildCount;
      await tester.pumpWidget(_host(html, config: at(1.5)));
      expect(HtmlEmailView.debugDocumentBuildCount, builds);
      expect(_fontSizeOf(tester, 'Lead'), isNot(20));
      await tester.pumpWidget(_host(html, config: at(2)));
      expect(HtmlEmailView.debugDocumentBuildCount, builds + 1);
      expect(_fontSizeOf(tester, 'Lead'), 20);
      await tester.pumpWidget(_host(html, config: at(3)));
      expect(HtmlEmailView.debugDocumentBuildCount, builds + 1);
    });

    testWidgets('host changes no query reads never rebuild', (tester) async {
      const config = HtmlRenderConfig(
        accessibility: HtmlAccessibilityConfig(
          highContrast: HtmlHighContrastMode.never,
        ),
        enableTextSelection: false,
      );
      const html =
          '<style>@media (max-width: 600px) { .lead { font-size: 20px } }'
          '</style><p class="lead">Lead</p>';
      await tester.pumpWidget(
        _host(
          html,
          config: config,
          media: const MediaQueryData(size: Size(400, 800)),
        ),
      );
      final builds = HtmlEmailView.debugDocumentBuildCount;
      await tester.pumpWidget(
        _host(
          html,
          config: config,
          media: const MediaQueryData(
            size: Size(400, 300),
            devicePixelRatio: 3,
            highContrast: true,
            disableAnimations: true,
          ),
        ),
      );
      expect(HtmlEmailView.debugDocumentBuildCount, builds);
    });

    testWidgets('handlers see the configured media features', (tester) async {
      final probe = _MediaFeaturesProbe();
      HtmlRenderConfig at(double ratio) => HtmlRenderConfig(
        enableTextSelection: false,
        handlers: [probe],
        mediaFeatures: HtmlMediaFeatures(devicePixelRatio: ratio),
      );
      const html =
          '<style>@media (min-resolution: 2dppx) { p { font-size: 20px } }'
          '</style><p>Lead</p><x-probe></x-probe>';
      await tester.pumpWidget(_host(html, config: at(1)));
      expect(probe.seen, [const HtmlMediaFeatures(devicePixelRatio: 1)]);
      // A changed result rebuilds with the current overrides.
      await tester.pumpWidget(_host(html, config: at(2)));
      expect(probe.seen.last, const HtmlMediaFeatures(devicePixelRatio: 2));
      expect(probe.seen, hasLength(2));
    });
  });

  test('the public layout estimates honour mediaFeatures', () {
    final document = HtmlEmailParser().parse(
      '<style>@media (min-resolution: 2dppx) '
      '{ div { padding: 30px } }</style><div>Hello</div>',
    );
    HtmlRenderConfig at(double ratio) => HtmlRenderConfig(
      mediaFeatures: HtmlMediaFeatures(devicePixelRatio: ratio),
    );
    EdgeInsets? insets(HtmlRenderConfig config) => estimateHtmlDocumentInsets(
      document,
      availableWidth: 360,
      config: config,
    ).insets;
    expect(insets(const HtmlRenderConfig()), EdgeInsets.zero);
    expect(insets(at(1)), EdgeInsets.zero);
    expect(insets(at(2)), const EdgeInsets.all(30));
    // An authored gutter is a page layout.
    expect(
      hasNoHtmlPageLayout(document, availableWidth: 360, config: at(1)),
      isTrue,
    );
    expect(
      hasNoHtmlPageLayout(document, availableWidth: 360, config: at(2)),
      isFalse,
    );
  });

  test('nested @media conditions all apply', () {
    final sheet = CssParser.parseStylesheet(
      '@media screen { @media (max-width: 600px) { p { color: red } } }',
    );
    expect(sheet.rules.single.media!.matches(_phone), isTrue);
    expect(
      sheet.rules.single.media!.matches(const CssMediaEnvironment(width: 700)),
      isFalse,
    );
    expect(sheet.mediaDependencies, CssMediaDependency.width);
  });

  test('<style media> lists use the same parser', () {
    final sheet = CssParser.parseStyleBlocks([
      ('p { color: red }', 'not print'),
      ('p { color: blue }', 'print'),
      ('p { color: green }', '(unknown), (max-width: 600px)'),
    ]);
    expect(
      [for (final rule in sheet.rules) rule.media!.matches(_phone)],
      [true, false, true],
    );
  });
}

/// Records the media features of the config each `<x-probe>` is built with.
class _MediaFeaturesProbe extends HtmlElementHandler {
  final seen = <HtmlMediaFeatures?>[];

  @override
  Set<String> get tags => const {'x-probe'};

  @override
  List<HtmlBuildResult> build(dom.Element element, HtmlRenderContext context) {
    seen.add(context.config.mediaFeatures);
    return const [];
  }
}
