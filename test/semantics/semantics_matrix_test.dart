import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fixtures.dart';
import '../support/hosts.dart';

List<String> _labels(WidgetTester tester) => tester.semantics
    .simulatedAccessibilityTraversal()
    .map((node) => node.getSemanticsData().label)
    .where((label) => label.isNotEmpty)
    .toList();

void main() {
  const link = '<a href="https://example.test/link">Find <b>route</b></a>';
  final contexts = <String, String>{
    'table cell': '<table><tr><td>$link</td></tr></table>',
    'nowrap run': '<p><nobr>$link</nobr></p>',
    'flex item': '<div style="display:flex"><span>$link</span></div>',
    'list item': '<ul><li>$link</li></ul>',
    'inline button':
        '<a href="https://example.test/link" style="display:inline-block;padding:8px">Find <b>route</b></a>',
    'wrapped link': '<p style="width:72px">$link</p>',
    'shifted span': '<p><span style="vertical-align:middle">$link</span></p>',
    'float':
        '<div style="float:left;width:120px">$link</div><p>Other region</p>',
    'absolute position':
        '<div style="position:relative;height:40px"><div style="position:absolute;top:3px">$link</div></div>',
  };

  for (final entry in contexts.entries) {
    testWidgets('${entry.key} exposes one accessible link', (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        final tapped = <HtmlLinkInfo>[];
        await pumpHtmlEmail(
          tester,
          entry.value,
          config: HtmlRenderConfig(links: HtmlLinkCallbacks(onTap: tapped.add)),
        );
        final links = tester.semantics
            .simulatedAccessibilityTraversal()
            .map((node) => node.getSemanticsData())
            .where((node) => node.flagsCollection.isLink)
            .toList();
        expect(links, hasLength(1));
        expect(links.single.label, 'Find route');
        expect(links.single.hasAction(ui.SemanticsAction.tap), isTrue);
        tester.semantics.tap(find.semantics.byLabel('Find route'));
        expect(tapped.single.text, 'Find route');
      } finally {
        semantics.dispose();
      }
    });
  }

  testWidgets('content that is hidden or collapsed is omitted from traversal', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    try {
      await pumpHtmlEmail(
        tester,
        '''
<p>Visible opening</p><p hidden>Hidden attribute</p>
<p style="display:none">Hidden display</p>
<p style="visibility:hidden">Hidden visibility</p>
<div style="opacity:0;max-height:0;overflow:hidden">Hidden preheader</div>
<img src="https://img.example.test/blocked.png" alt="Readable caption">
<img src="https://img.example.test/decorative.png" alt="">
<details><summary>Toggle details</summary><p>Hidden details</p></details>
<blockquote type="cite">Hidden quote marker</blockquote>
''',
        config: const HtmlRenderConfig(
          quotedText: HtmlQuotedTextConfig(collapse: HtmlQuoteCollapse.all),
        ),
      );
      final traversal = _labels(tester).join('\n');
      expect(traversal, contains('Visible opening'));
      expect(traversal, contains('Readable caption'));
      for (final hidden in [
        'Hidden attribute',
        'Hidden display',
        'Hidden visibility',
        'Hidden preheader',
        'Hidden details',
        'Hidden quote marker',
      ]) {
        expect(traversal, isNot(contains(hidden)), reason: hidden);
      }
    } finally {
      semantics.dispose();
    }
  });

  for (final fixture in [
    'tables_layout',
    'rtl_document',
    'inline_text_decoration',
    'block_box_model',
    'dark_light_newsletter',
    'responsive_columns',
  ]) {
    testWidgets(
      '$fixture labels and reading order survive an increase in text size',
      (tester) async {
        final semantics = tester.ensureSemantics();
        try {
          final html = readSyntheticFixture('$fixture.html');
          await pumpHtmlEmail(tester, html, width: 375);
          final original = _labels(tester);
          await pumpHtmlEmail(tester, html, width: 375, textScale: 2);
          expect(_labels(tester), original);
        } finally {
          semantics.dispose();
        }
      },
    );
  }

  for (final fixture in [
    'inline_text_decoration',
    'tables_layout',
    'rtl_document',
    'flexbox',
    'responsive_columns',
    'dark_light_newsletter',
  ]) {
    testWidgets(
      '$fixture uses the same labels for raw, document, prepared and lazy views',
      (tester) async {
        final semantics = tester.ensureSemantics();
        try {
          final html = readSyntheticFixture('$fixture.html');
          await pumpHtmlEmail(tester, html);
          final raw = _labels(tester);
          await tester.pumpWidget(
            htmlEmailTestHost(
              HtmlEmailView.document(document: HtmlEmailParser().parse(html)),
            ),
          );
          expect(_labels(tester), raw);
          final prepared = prepareHtmlEmailSync(html);
          await tester.pumpWidget(
            htmlEmailTestHost(HtmlEmailView.prepared(prepared: prepared)),
          );
          expect(_labels(tester), raw);
          await tester.pumpWidget(
            htmlEmailTestHost(
              HtmlEmailView.future(future: Future.value(prepared)),
            ),
          );
          await tester.pump();
          expect(_labels(tester), raw);
          tester.view.physicalSize = const Size(800, 2400);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          await tester.pumpWidget(
            htmlEmailTestHost(
              HtmlEmailScrollView(html: html),
              scrollable: false,
            ),
          );
          expect(_labels(tester), raw);
        } finally {
          semantics.dispose();
        }
      },
    );
  }
}
