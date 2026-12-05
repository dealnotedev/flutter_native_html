import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _pump(WidgetTester tester, String html) => tester.pumpWidget(
  MaterialApp(
    home: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 400, child: HtmlEmailView(html: html)),
    ),
  ),
);

double _height(WidgetTester tester) =>
    tester.getSize(find.byType(HtmlEmailView)).height;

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

/// A preheader's text followed by the zero-width spam run marketing mail
/// pads it with (so the inbox preview shows no body text).
final _spam = List.filled(60, '&zwnj;&nbsp;').join();

const _body = '<p style="margin:0">Hello reader</p>';

void main() {
  // Variants that hide the preheader without taking space in Chrome.
  for (final (name, style) in [
    ('display:none', 'display:none'),
    ('display:none with mso-hide', 'display:none;mso-hide:all'),
    (
      'the classic combination',
      'display:none;font-size:1px;color:#ffffff;line-height:1px;'
          'max-height:0px;max-width:0px;opacity:0;overflow:hidden',
    ),
    ('max-height:0', 'max-height:0;overflow:hidden'),
    ('height:0', 'height:0;overflow:hidden'),
    ('font-size:0', 'font-size:0;line-height:0'),
  ]) {
    testWidgets('a preheader hidden by $name takes no space and is not '
        'copied', (tester) async {
      await _pump(tester, _body);
      final expected = _height(tester);
      await _pump(
        tester,
        '<div style="$style">Preview of the newsletter $_spam</div>$_body',
      );
      expect(tester.takeException(), isNull);
      // Chrome: the body starts at the top.
      expect(_height(tester), closeTo(expected, 0.5));
      final copied = await _copyAll(tester);
      expect(copied, isNot(contains('Preview')));
      expect(copied!.trim(), 'Hello reader');
    });
  }

  testWidgets('an opacity:0 preheader takes its space but shows and copies '
      'nothing', (tester) async {
    // Chrome: opacity does not remove the box from layout.
    await _pump(
      tester,
      '<div style="opacity:0">Preview of the newsletter</div>$_body',
    );
    expect(tester.takeException(), isNull);
    final opacity = tester.widgetList<Opacity>(find.byType(Opacity));
    expect(opacity.any((widget) => widget.opacity == 0), isTrue);
    final copied = await _copyAll(tester);
    expect(copied!.trim(), 'Hello reader');
  });

  testWidgets('text coloured like its background stays laid out', (
    tester,
  ) async {
    // Chrome draws (and copies) it: it is ordinary text.
    await _pump(
      tester,
      '<div style="color:#ffffff;background:#ffffff">Preview</div>$_body',
    );
    expect(tester.takeException(), isNull);
    expect(
      tester.renderObjectList<RenderParagraph>(find.byType(RichText)).length,
      2,
    );
  });

  testWidgets('a visible zero-width spam run wraps without overflow', (
    tester,
  ) async {
    await _pump(tester, '<p>Text $_spam end</p>');
    expect(tester.takeException(), isNull);
    final paragraph = tester.renderObject<RenderParagraph>(
      find.byType(RichText),
    );
    expect(paragraph.size.width, lessThanOrEqualTo(400));
    // No visible glyph beyond the words: the joiners have no width.
    expect(paragraph.text.toPlainText(), startsWith('Text '));
  });
}
