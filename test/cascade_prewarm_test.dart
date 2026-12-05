import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/html_geometry.dart';

/// The test surface is 800 logical pixels wide.
const _width = 800.0;

Widget _host(Widget view) => MaterialApp(
  home: Material(child: SingleChildScrollView(child: view)),
);

const _responsive = '''
<style>
.wrap { max-width: 600px; margin: 0 auto; padding: 8px }
p { margin: 0 0 12px; line-height: 1.4 }
.title { font-size: 20px; color: #224 }
@media (max-width: 600px) { .wrap { padding: 2px } .title { font-size: 16px } }
</style>
<div class="wrap"><p class="title">Weekly update</p>
<p>First paragraph with <a href="https://example.com/a">a link</a>.</p>
<ul><li>One</li><li>Two</li></ul><p>Last words.</p></div>''';

Future<HtmlGeometry> _render(WidgetTester tester, Widget view) async {
  await tester.pumpWidget(_host(view));
  await tester.pump();
  return geometryOf(tester, find.byType(HtmlEmailView));
}

Future<PreparedHtmlEmail> _prepare(
  WidgetTester tester,
  String html, {
  HtmlRenderConfig config = const HtmlRenderConfig(),
  required HtmlPreparationHints hints,
}) async => (await tester.runAsync(
  () => prepareHtmlEmail(html, config: config, hints: hints),
))!;

void main() {
  testWidgets('with matching hints the first build matches no selector', (
    tester,
  ) async {
    final reference = await _render(
      tester,
      const HtmlEmailView(html: _responsive),
    );
    expect(HtmlEmailView.debugLastResolverStats!.selectorMatches, isNonZero);

    final prepared = await _prepare(
      tester,
      _responsive,
      hints: const HtmlPreparationHints(width: _width),
    );
    expect(prepared.hasPrewarmedCascade, isTrue);
    final geometry = await _render(
      tester,
      HtmlEmailView.prepared(prepared: prepared),
    );
    final stats = HtmlEmailView.debugLastResolverStats!;
    expect(stats.selectorMatches, 0);
    expect(stats.reusedCascades, greaterThan(0));
    expect(geometry, reference);
  });

  testWidgets('a hint in another @media interval matches on the UI isolate '
      'with the same result', (tester) async {
    final reference = await _render(
      tester,
      const HtmlEmailView(html: _responsive),
    );
    final prepared = await _prepare(
      tester,
      _responsive,
      // 375 px selects the narrow rules; the view lays out at 800.
      hints: const HtmlPreparationHints(width: 375),
    );
    final geometry = await _render(
      tester,
      HtmlEmailView.prepared(prepared: prepared),
    );
    expect(HtmlEmailView.debugLastResolverStats!.selectorMatches, isNonZero);
    expect(geometry, reference);
  });

  testWidgets('the synchronous preparation prewarms too', (tester) async {
    final reference = await _render(
      tester,
      const HtmlEmailView(html: _responsive),
    );
    final prepared = prepareHtmlEmailSync(
      _responsive,
      hints: const HtmlPreparationHints(width: _width),
    );
    final geometry = await _render(
      tester,
      HtmlEmailView.prepared(prepared: prepared),
    );
    expect(HtmlEmailView.debugLastResolverStats!.selectorMatches, 0);
    expect(geometry, reference);
  });

  group('a dark hint covers every colour decision', () {
    const dark = HtmlRenderConfig(brightness: Brightness.dark);
    const hints = HtmlPreparationHints(
      width: _width,
      brightness: Brightness.dark,
    );
    final cases = <String, (String, HtmlEmailColorTreatment)>{
      // Simple text: adapted (the client markers are emulated).
      'adapted': (
        '<style>p { margin: 0 0 8px }</style><p>Hello</p><p>Bye</p>',
        HtmlEmailColorTreatment.adapted,
      ),
      // A designed layout: the policy declines and keeps it light.
      'declined': (
        '<style>.box { background: #f06; width: 600px }</style>'
            '<div class="box"><p>Sale</p></div>',
        HtmlEmailColorTreatment.original,
      ),
      // The author's dark scheme.
      'author dark': (
        '<meta name="color-scheme" content="light dark">'
            '<style>p { color: #111 } '
            '@media (prefers-color-scheme: dark) { p { color: #eee } }'
            '</style><p>Themed</p>',
        HtmlEmailColorTreatment.authorDark,
      ),
      // Outlook.com dark selectors, matched with the emulated markers.
      'marker rules': (
        '<style>[data-ogsc] .t { color: #fafafa } .t { color: #111 }</style>'
            '<p class="t">Marked</p>',
        HtmlEmailColorTreatment.adapted,
      ),
    };
    for (final MapEntry(key: name, value: (html, treatment)) in cases.entries) {
      testWidgets(name, (tester) async {
        HtmlEmailColorDecision? decision;
        final config = dark.copyWith(onColorDecision: (d) => decision = d);
        final reference = await _render(
          tester,
          HtmlEmailView(html: html, config: config),
        );
        expect(decision?.treatment, treatment);
        final prepared = await _prepare(
          tester,
          html,
          config: config,
          hints: hints,
        );
        decision = null;
        final geometry = await _render(
          tester,
          HtmlEmailView.prepared(prepared: prepared, config: config),
        );
        expect(decision?.treatment, treatment);
        expect(HtmlEmailView.debugLastResolverStats!.selectorMatches, 0);
        expect(geometry, reference);
      });
    }
  });

  testWidgets('a pass over the selector budget ships no cascade', (
    tester,
  ) async {
    const config = HtmlRenderConfig(maxCssMatchVisits: 5);
    final html =
        '<style>div p span { color: red } .a .b .c { color: blue }</style>'
        '${'<div class="a"><p class="b"><span class="c">x</span></p></div>' * 30}';
    final prepared = await _prepare(
      tester,
      html,
      config: config,
      hints: const HtmlPreparationHints(width: _width),
    );
    expect(prepared.hasPrewarmedCascade, isFalse);
    expect(prepared.stats.prewarmedCascades, 0);
  });

  testWidgets('the prewarmed map survives the transfer from the worker', (
    tester,
  ) async {
    final prepared = await _prepare(
      tester,
      _responsive,
      hints: const HtmlPreparationHints(width: _width),
    );
    final cascade = prepared.debugCascades.single;
    final body = prepared.email.root;
    // Every element is found by identity after Isolate.exit.
    expect(cascade.length, body.querySelectorAll('*').length + 2);
    for (final element in body.querySelectorAll('*')) {
      expect(cascade[element], isNotNull);
    }
    expect(cascade[body.querySelector('.title')!]!.values['font-size'], '20px');
  });
}
