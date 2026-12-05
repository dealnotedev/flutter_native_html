import 'package:flutter/material.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/hosts.dart';
import '../support/render_contract.dart';
import '../support/snapshots.dart';

typedef _Update = (String, String, String);

const _updateExemptions = <String, String>{
  '_BandHost': 'Its owning State keeps one shared mutable targets set.',
};

void main() {
  final pairs = <_Update>[
    for (final prop in [
      'color',
      'background-color',
      'border-color',
      'outline-color',
    ])
      (prop, '#234567', '#bb8821'),
    for (final prop in [
      'width',
      'min-width',
      'max-width',
      'padding',
      'border-width',
      'border-radius',
      'margin',
      'text-indent',
      'letter-spacing',
      'word-spacing',
      'line-height',
    ])
      (prop, '2px', '8px'),
    ('border-style', 'solid', 'dashed'),
    ('outline-style', 'solid', 'double'),
    ('white-space', 'normal', 'nowrap'),
    ('text-align', 'left', 'right'),
    ('direction', 'ltr', 'rtl'),
    ('vertical-align', 'top', 'bottom'),
    ('background-position', 'left top', 'right bottom'),
  ];
  for (final (property, before, after) in pairs) {
    testWidgets('$property update and fresh build have equal layout', (
      tester,
    ) async {
      String html(String value) =>
          '<div style="border:2px solid #334455;outline:1px solid #abcdef;$property:$value">'
          '<p>One row of synthetic text</p><span>Second label</span></div>';
      final controller = HtmlEmailController();
      try {
        await pumpHtmlEmail(
          tester,
          html(before),
          width: 375,
          controller: controller,
        );
        await pumpHtmlEmail(
          tester,
          html(after),
          width: 375,
          controller: controller,
        );
        final reused = layoutSnapshot(tester, find.byType(HtmlEmailView));
        await tester.pumpWidget(const SizedBox());
        await pumpHtmlEmail(
          tester,
          html(after),
          width: 375,
          controller: controller,
        );
        expect(layoutSnapshot(tester, find.byType(HtmlEmailView)), reused);
      } finally {
        await tester.pumpWidget(const SizedBox());
        controller.dispose();
      }
    });
  }

  test('update scanner flags only widgets with fields that omit updates', () {
    const source = '''
class TestWidget extends SingleChildRenderObjectWidget {
  final int width;
}
class TestWidgetWithoutFields extends LeafRenderObjectWidget {
}
class TestWidgetWithUpdate extends MultiChildRenderObjectWidget {
  final int width;
  void updateRenderObject() {}
}
''';
    expect(widgetsMissingUpdateIn(source), {'TestWidget'});
  });

  test('render widgets with fields update their render objects', () {
    final missing = widgetsMissingUpdate()
      ..removeWhere((name, _) => _updateExemptions.containsKey(name));
    expect(missing, isEmpty);
  });
}
