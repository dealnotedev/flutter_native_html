import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

// `<hr>` is an empty block box drawn by its borders and background, as in
// Chrome (`hr { border: 1px inset gray; margin: 0.5em auto }`). Measured in
// a 400px view with 16px text on 20px lines between two unmargined
// paragraphs, so the gap between them is the rule's margins and height.

Future<void> _pump(WidgetTester tester, String hr, {String css = ''}) async {
  tester.view.physicalSize = const Size(400, 1200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: Material(
        child: SingleChildScrollView(
          child: SizedBox(
            width: 400,
            child: HtmlEmailView(
              html:
                  '<style>p{margin:0}$css</style>'
                  '<div style="font-size:16px;line-height:20px">'
                  '<p>Above</p>$hr<p>Below</p></div>',
              config: const HtmlRenderConfig(enableTextSelection: false),
            ),
          ),
        ),
      ),
    ),
  );
}

/// The vertical space the rule takes, margins included.
double _gap(WidgetTester tester) =>
    tester.getRect(find.text('Below')).top -
    tester.getRect(find.text('Above')).bottom;

/// The rule's painted box: the decorated box between the paragraphs.
({Rect rect, BoxDecoration decoration}) _rule(WidgetTester tester) {
  final above = tester.getRect(find.text('Above')).bottom;
  final below = tester.getRect(find.text('Below')).top;
  final host = tester.getRect(find.byType(HtmlEmailView));
  for (final element in find.byType(DecoratedBox).evaluate()) {
    final box = element.widget as DecoratedBox;
    final decoration = box.decoration;
    if (decoration is! BoxDecoration) continue;
    final rect = tester.getRect(find.byWidget(box));
    if (rect.top >= above - 0.01 && rect.bottom <= below + 0.01) {
      return (rect: rect.shift(-host.topLeft), decoration: decoration);
    }
  }
  throw StateError('no rule found');
}

void main() {
  testWidgets('the default rule is 2px of gray with 8px margins', (
    tester,
  ) async {
    await _pump(tester, '<hr>');
    // Chrome: margin 8px + 1px top border + 1px bottom border + 8px.
    expect(_gap(tester), 18);
    final rule = _rule(tester);
    expect(rule.rect.height, 2);
    expect(rule.rect.width, 400);
    final border = rule.decoration.border! as Border;
    expect(border.top.width, 1);
    expect(border.bottom.width, 1);
    expect(border.top.color, const Color(0xff808080));
  });

  testWidgets('a percentage width is centred', (tester) async {
    await _pump(tester, '<hr width="50%">');
    // Chrome: margin-inline auto centres the rule (200px of content plus
    // 1px side borders there; the percentage box includes them here).
    final rule = _rule(tester);
    expect(rule.rect.width, 200);
    expect(rule.rect.left, 100);
  });

  testWidgets('align="left" with a pixel width sits at the left', (
    tester,
  ) async {
    await _pump(tester, '<hr width="120" align="left">');
    final rule = _rule(tester);
    // Chrome: the 120px content box plus the 1px side borders.
    expect(rule.rect.width, 122);
    expect(rule.rect.left, 0);
  });

  testWidgets('align="right" sits at the right', (tester) async {
    await _pump(tester, '<hr width="120" align="right">');
    expect(_rule(tester).rect.right, 400);
  });

  testWidgets('size sets the height between the borders', (tester) async {
    await _pump(tester, '<hr size="6">');
    // Chrome: height 4px + 1px + 1px, hollow (no background).
    expect(_gap(tester), 8 + 6 + 8);
    final rule = _rule(tester);
    expect(rule.rect.height, 6);
    expect(rule.decoration.color, isNull);
  });

  testWidgets('size="1" is one pixel', (tester) async {
    await _pump(tester, '<hr size="1">');
    // Chrome: border-bottom-width 0.
    expect(_gap(tester), 8 + 1 + 8);
  });

  testWidgets('noshade makes a solid gray bar', (tester) async {
    await _pump(tester, '<hr size="6" noshade>');
    // Chrome: a 6px solid gray bar.
    expect(_gap(tester), 8 + 6 + 8);
    final rule = _rule(tester);
    expect(rule.rect.height, 6);
    expect(rule.decoration.color, const Color(0xff808080));
    expect(
      (rule.decoration.border! as Border).top.color,
      const Color(0xff808080),
    );
  });

  testWidgets('color makes a solid bar of that colour', (tester) async {
    await _pump(tester, '<hr color="#ff0000" size="4">');
    final rule = _rule(tester);
    expect(rule.rect.height, 4);
    expect(rule.decoration.color, const Color(0xffff0000));
    final border = rule.decoration.border! as Border;
    expect(border.top.color, const Color(0xffff0000));
    expect(border.bottom.color, const Color(0xffff0000));
  });

  testWidgets('border-bottom alone draws the rule', (tester) async {
    await _pump(
      tester,
      '<hr>',
      css: 'hr{border:0;border-bottom:2px solid #ff0000}',
    );
    // Chrome: a 2px red line.
    expect(_gap(tester), 8 + 2 + 8);
    final border = _rule(tester).decoration.border! as Border;
    expect(border.top.width, 0);
    expect(border.bottom.width, 2);
    expect(border.bottom.color, const Color(0xffff0000));
  });

  testWidgets('the reset idiom draws a background bar', (tester) async {
    await _pump(
      tester,
      '<hr>',
      css: 'hr{border:none;height:2px;background:#e0e0e0;margin:12px 0}',
    );
    expect(_gap(tester), 12 + 2 + 12);
    final rule = _rule(tester);
    expect(rule.rect.height, 2);
    expect(rule.decoration.color, const Color(0xffe0e0e0));
  });

  testWidgets('border-top keeps the default bottom border', (tester) async {
    await _pump(tester, '<hr>', css: 'hr{border-top:1px solid #dddddd}');
    // Chrome: 1px #ddd on top of the user-agent 1px gray bottom border.
    final border = _rule(tester).decoration.border! as Border;
    expect(border.top.color, const Color(0xffdddddd));
    expect(border.bottom.color, const Color(0xff808080));
    expect(_gap(tester), 8 + 2 + 8);
  });
}
