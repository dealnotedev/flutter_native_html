import 'package:material_ui/material_ui.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host(String html, HtmlRenderConfig config) => MaterialApp(
  home: Scaffold(
    body: SingleChildScrollView(
      child: HtmlEmailView(html: html, config: config),
    ),
  ),
);

/// The link nodes assistive technology sees (nodes merged into an ancestor
/// are part of that ancestor's node).
List<SemanticsNode> _links() => find.semantics
    .byFlag(SemanticsFlag.isLink)
    .evaluate()
    .where((node) => !node.isMergedIntoParent)
    .toList();

void main() {
  testWidgets('one styled link is one link node labelled with its text', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final taps = <HtmlLinkInfo>[];
    await tester.pumpWidget(
      _host(
        '<p>Please <a href="https://example.com/x">click <b>here</b> '
        '<i>now</i></a> to continue</p>',
        HtmlRenderConfig(links: HtmlLinkCallbacks(onTap: taps.add)),
      ),
    );
    final links = _links();
    expect(links, hasLength(1));
    final data = links.single.getSemanticsData();
    expect(data.label, 'click here now');
    expect(data.hasAction(SemanticsAction.tap), isTrue);

    // A screen reader's activation reaches the host's callback.
    tester.semantics.tap(find.semantics.byLabel('click here now'));
    await tester.pump();
    expect(taps.single.url, 'https://example.com/x');
    expect(taps.single.globalRect, isNull);
    semantics.dispose();
  });

  testWidgets('aria-label names the link node', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      _host(
        '<p><a href="https://example.com/i" aria-label="Open invoice 42">'
        'Open <b>invoice</b></a></p>',
        HtmlRenderConfig(links: HtmlLinkCallbacks(onTap: (_) {})),
      ),
    );
    expect(_links().single.getSemanticsData().label, 'Open invoice 42');
    semantics.dispose();
  });

  testWidgets('a block link is one node with the text of its blocks', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      _host(
        '<a href="https://example.com/card" style="display:block">'
        '<p>Card title</p><p>Card subtitle</p></a>',
        HtmlRenderConfig(links: HtmlLinkCallbacks(onTap: (_) {})),
      ),
    );
    final links = _links();
    expect(links, hasLength(1));
    final label = links.single.getSemanticsData().label;
    expect(label, contains('Card title'));
    expect(label, contains('Card subtitle'));
    semantics.dispose();
  });

  testWidgets('a button cell and its link are one node', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      _host(
        '<table><tr><td style="padding:16px;background:#3366cc">'
        '<a href="https://example.com/cta" style="color:#ffffff">'
        'Get <b>started</b></a></td></tr></table>',
        HtmlRenderConfig(links: HtmlLinkCallbacks(onTap: (_) {})),
      ),
    );
    final links = _links();
    expect(links, hasLength(1));
    expect(links.single.getSemanticsData().label, 'Get started');
    semantics.dispose();
  });

  testWidgets('auto-detected links are separate nodes without <wbr> marks', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      _host(
        '<p>Mail a@example.com or open https://example.com/very<wbr>long</p>',
        HtmlRenderConfig(links: HtmlLinkCallbacks(onTap: (_) {})),
      ),
    );
    expect(_links().map((node) => node.getSemanticsData().label), [
      'a@example.com',
      'https://example.com/verylong',
    ]);
    semantics.dispose();
  });

  testWidgets('without link handlers, links are not interactive nodes', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      _host(
        '<p><a href="https://example.com/x">click <b>here</b></a></p>',
        const HtmlRenderConfig(),
      ),
    );
    expect(_links(), isEmpty);
    semantics.dispose();
  });
}
