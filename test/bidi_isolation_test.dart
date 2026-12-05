import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _pump(WidgetTester tester, String html) => tester.pumpWidget(
  MaterialApp(
    home: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 600, child: HtmlEmailView(html: html)),
    ),
  ),
);

RenderParagraph _paragraph(WidgetTester tester) =>
    tester.renderObjectList<RenderParagraph>(find.byType(RichText)).first;

/// The left edge of the first [char] in the first paragraph.
double _x(WidgetTester tester, String char) {
  final paragraph = _paragraph(tester);
  final text = paragraph.text.toPlainText(includeSemanticsLabels: false);
  final index = text.indexOf(char);
  return paragraph
      .getBoxesForSelection(
        TextSelection(baseOffset: index, extentOffset: index + 1),
      )
      .first
      .left;
}

Future<String?> _copyAll(WidgetTester tester) async {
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
  // The HTML specification's example: an Arabic user name followed by a
  // number. Without isolation the number joins the Arabic run and is drawn
  // before (left of) the name.
  const name = 'إيان';

  testWidgets('without isolation the number joins the right-to-left run', (
    tester,
  ) async {
    await _pump(tester, '<p>User $name: 3 posts.</p>');
    expect(_x(tester, '3'), lessThan(_x(tester, name[0])));
  });

  testWidgets('<bdi> isolates the name: the number stays after it', (
    tester,
  ) async {
    // Chrome: "User إيان: 3 posts." with the 3 to the right of the name.
    await _pump(tester, '<p>User <bdi>$name</bdi>: 3 posts.</p>');
    expect(_x(tester, '3'), greaterThan(_x(tester, name[0])));
  });

  testWidgets('a span with dir isolates its text too', (tester) async {
    await _pump(tester, '<p>User <span dir="rtl">$name</span>: 3 posts.</p>');
    expect(_x(tester, '3'), greaterThan(_x(tester, name[0])));
  });

  testWidgets('unicode-bidi:isolate on a span', (tester) async {
    await _pump(
      tester,
      '<p>User <span style="unicode-bidi:isolate">$name</span>: 3 posts.</p>',
    );
    expect(_x(tester, '3'), greaterThan(_x(tester, name[0])));
  });

  testWidgets('<bdo dir=rtl> draws its letters right to left', (tester) async {
    // Chrome: "abc" overridden right-to-left reads "cba".
    await _pump(tester, '<p>x <bdo dir="rtl">abc</bdo> y</p>');
    expect(_x(tester, 'a'), greaterThan(_x(tester, 'c')));
    expect(_x(tester, 'y'), greaterThan(_x(tester, 'a')));
  });

  testWidgets('unicode-bidi:bidi-override with direction', (tester) async {
    await _pump(
      tester,
      '<p><span style="unicode-bidi:bidi-override;direction:rtl">abc</span>'
      '</p>',
    );
    expect(_x(tester, 'a'), greaterThan(_x(tester, 'c')));
  });

  testWidgets('the controls take no space and copy as nothing', (tester) async {
    await _pump(tester, '<p>a<bdi>b</bdi>c</p>');
    // Chrome: "abc" as three adjacent 14px letters.
    expect(_x(tester, 'c'), 28);
    expect(await _copyAll(tester), 'abc');
  });

  testWidgets('screen readers do not read the controls', (tester) async {
    final semantics = tester.ensureSemantics();
    await _pump(tester, '<p>a<bdi>b</bdi>c</p>');
    expect(find.bySemanticsLabel('abc'), findsOneWidget);
    semantics.dispose();
  });
}
