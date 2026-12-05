// What screen readers and the clipboard get from lists: the list and its
// items carry the list and list-item roles; a number is read with its
// item's text and a bullet is not read; and, as in Chrome, copied text has
// the items on lines of their own without their markers (Chrome 156's
// selection of `<ul><li>One<li>Two</ul><ol><li>Three<li>Four</ol>` reads
// "One\nTwo\nThree\nFour").

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host(String html, {bool selectable = false}) => MaterialApp(
  home: Scaffold(
    body: Align(
      alignment: Alignment.topLeft,
      child: SingleChildScrollView(
        child: SizedBox(
          width: 600,
          child: HtmlEmailView(
            html: html,
            config: HtmlRenderConfig(enableTextSelection: selectable),
          ),
        ),
      ),
    ),
  ),
);

List<SemanticsNode> _withRole(SemanticsRole role) => find.semantics
    .byPredicate((node) => node.getSemanticsData().role == role)
    .evaluate()
    .toList();

/// The labels of [node] and its descendants, depth first.
List<String> _labels(SemanticsNode node) {
  final labels = <String>[];
  void visit(SemanticsNode node) {
    final label = node.getSemanticsData().label;
    if (label.isNotEmpty) labels.add(label);
    node.visitChildren((child) {
      visit(child);
      return true;
    });
  }

  visit(node);
  return labels;
}

Future<String?> _copyAll(WidgetTester tester, String html) async {
  String? clipboard;
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'Clipboard.setData') {
      clipboard = (call.arguments as Map)['text'] as String;
    }
    return null;
  });
  addTearDown(
    () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
  );
  await tester.pumpWidget(_host(html, selectable: true));
  await tester.pumpAndSettle();
  tester
      .state<SelectableRegionState>(find.byType(SelectableRegion))
      .selectAll(SelectionChangedCause.keyboard);
  Actions.invoke(
    tester.element(find.byType(RichText).first),
    CopySelectionTextIntent.copy,
  );
  await tester.pump();
  return clipboard;
}

void main() {
  group('semantics', () {
    testWidgets('a list and its items have their roles', (tester) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(
        _host('<ul><li>One</li><li>Two</li></ul><p>After</p>'),
      );
      final lists = _withRole(SemanticsRole.list);
      expect(lists, hasLength(1));
      final items = _withRole(SemanticsRole.listItem);
      expect(items, hasLength(2));
      for (final item in items) {
        expect(item.parent, lists.single);
      }
      // A bullet is not read.
      expect(_labels(items[0]), ['One']);
      expect(_labels(items[1]), ['Two']);
      semantics.dispose();
    });

    testWidgets('a number is read with its item', (tester) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(
        _host('<ol start="3"><li>Milk</li><li>Eggs</li></ol>'),
      );
      final items = _withRole(SemanticsRole.listItem);
      expect(items, hasLength(2));
      expect(
        _labels(items[0]).join(' '),
        allOf(contains('3.'), contains('Milk')),
      );
      expect(
        _labels(items[1]).join(' '),
        allOf(contains('4.'), contains('Eggs')),
      );
      semantics.dispose();
    });

    testWidgets('nested lists nest their roles', (tester) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(
        _host('<ul><li>Outer<ol><li>Inner</li></ol></li></ul>'),
      );
      final lists = _withRole(SemanticsRole.list);
      final items = _withRole(SemanticsRole.listItem);
      expect(lists, hasLength(2));
      expect(items, hasLength(2));
      for (final item in items) {
        expect(lists, contains(item.parent));
      }
      semantics.dispose();
    });

    testWidgets('items away from a list keep plain nodes', (tester) async {
      final semantics = tester.ensureSemantics();
      // A stray item, an item in a table cell inside a list and a
      // list-item div: Flutter requires a list-item node's parent to be a
      // list, so these get no list-item role (and nothing throws).
      await tester.pumpWidget(
        _host(
          '<li>Stray</li>'
          '<ul><table><tr><td><li>In a cell</li></td></tr></table></ul>'
          '<div style="display:list-item">Div item</div>',
        ),
      );
      expect(tester.takeException(), isNull);
      for (final item in _withRole(SemanticsRole.listItem)) {
        expect(item.parent!.getSemanticsData().role, SemanticsRole.list);
      }
      expect(find.semantics.byLabel('Stray'), findsOneWidget);
      expect(find.semantics.byLabel('Div item'), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('a link in an item stays its own node', (tester) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: HtmlEmailView(
              html:
                  '<ul><li>See <a href="https://example.com/a">the page</a>'
                  '</li></ul>',
              config: HtmlRenderConfig(
                enableTextSelection: false,
                links: HtmlLinkCallbacks(onTap: (_) {}),
              ),
            ),
          ),
        ),
      );
      final item = _withRole(SemanticsRole.listItem).single;
      expect(_labels(item).join(' '), contains('the page'));
      semantics.dispose();
    });
  });

  group('copied text', () {
    testWidgets('bullets are not copied', (tester) async {
      expect(
        await _copyAll(
          tester,
          '<ul style="margin:0"><li>One</li><li>Two</li></ul>',
        ),
        'One\nTwo',
      );
    });

    testWidgets('numbers are not copied', (tester) async {
      expect(
        await _copyAll(
          tester,
          '<ol style="margin:0"><li>Three</li><li>Four</li></ol>',
        ),
        'Three\nFour',
      );
    });

    testWidgets('inside markers are not copied', (tester) async {
      expect(
        await _copyAll(
          tester,
          '<ol style="margin:0;list-style-position:inside"><li>Five</li>'
          '<li>Six</li></ol>'
          '<ul style="margin:0;list-style-position:inside"><li>Seven</li>'
          '</ul>',
        ),
        'Five\nSix\nSeven',
      );
    });
  });
}
