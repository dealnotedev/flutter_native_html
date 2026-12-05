// Row sizing of tables, display:table rows and flex rows: widths are shared
// like browsers share them, nothing overflows the line, and nothing in a
// table is silently dropped.

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/rendering/layout/percent_boxes.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/dom.dart' as dom;

Widget _host(
  String html, {
  double width = 600,
  List<HtmlElementHandler> handlers = const [],
}) => MaterialApp(
  home: Scaffold(
    body: SingleChildScrollView(
      child: SizedBox(
        width: width,
        child: HtmlEmailView(
          html: html,
          config: HtmlRenderConfig(
            enableTextSelection: false,
            handlers: handlers,
          ),
        ),
      ),
    ),
  ),
);

Finder _text(String text) => find.textContaining(text, findRichText: true);

/// Renders a table whose text sits directly in the table and in a row, as a
/// DOM edited after parsing can leave it.
class _LooseTableHandler extends HtmlElementHandler {
  const _LooseTableHandler();

  @override
  Set<String> get tags => const {'x-loose-table'};

  @override
  List<HtmlBuildResult> build(dom.Element element, HtmlRenderContext context) {
    final cell = dom.Element.tag('td')..append(dom.Text('Cell text'));
    final row = dom.Element.tag('tr')
      ..append(dom.Text('Loose in row'))
      ..append(cell);
    final table = dom.Element.tag('table')
      ..append(dom.Text('Loose in table'))
      ..append(row);
    return context.builder.buildNodes([table], context.childInherited);
  }
}

const _longText =
    'Lorem ipsum dolor sit amet, consectetur adipiscing elit, sed do eiusmod '
    'tempor incididunt ut labore et dolore magna aliqua. Ut enim ad minim '
    'veniam, quis nostrud exercitation ullamco laboris nisi ut aliquip.';

void main() {
  group('content outside the table grid', () {
    testWidgets('text hoisted into a table by the depth limit still renders', (
      tester,
    ) async {
      // 508 wrappers put the table's row group at the parser's depth limit,
      // which hoists the row, cell and text up into the table as siblings.
      final html =
          '${'<div>' * 508}<table><tr><td>Deep <b>text</b></td></tr></table>'
          '${'</div>' * 508}<p>After</p>';
      await tester.pumpWidget(_host(html));
      expect(tester.takeException(), isNull);
      expect(_text('Deep'), findsOneWidget);
      expect(_text('text'), findsOneWidget);
      expect(
        tester.getTopLeft(_text('Deep')).dy,
        lessThan(tester.getTopLeft(_text('After')).dy),
      );
    });

    testWidgets('text directly in a table or row is shown before the table', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          '<x-loose-table></x-loose-table>',
          handlers: const [_LooseTableHandler()],
        ),
      );
      expect(tester.takeException(), isNull);
      expect(_text('Loose in table'), findsOneWidget);
      expect(_text('Loose in row'), findsOneWidget);
      expect(_text('Cell text'), findsOneWidget);
      expect(
        tester.getTopLeft(_text('Loose in table')).dy,
        lessThan(tester.getTopLeft(_text('Cell text')).dy),
      );
    });
  });

  group('rows never overflow', () {
    testWidgets('flex items with fixed widths shrink to fit the line', (
      tester,
    ) async {
      // Browsers shrink fixed-width flex items (flex-shrink:1) to fit; a
      // plain Row overflowed and cut the second item off.
      await tester.pumpWidget(
        _host(
          '<div style="display:flex">'
          '<div style="width:250px">First item text</div>'
          '<div style="width:250px">Second item text</div></div>',
          width: 320,
        ),
      );
      expect(tester.takeException(), isNull);
      final first = tester.getRect(_text('First'));
      final second = tester.getRect(_text('Second'));
      expect(second.left, greaterThanOrEqualTo(first.right - 0.5));
      expect(second.right, lessThanOrEqualTo(320.5));
      expect(second.top, closeTo(first.top, 0.5));
    });

    testWidgets('a fixed display:table-cell beside an auto cell shrinks', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          '<div style="display:table">'
          '<div style="display:table-cell;width:300px">Fixed cell text</div>'
          '<div style="display:table-cell">Auto cell</div></div>',
          width: 320,
        ),
      );
      expect(tester.takeException(), isNull);
      final fixed = tester.getRect(_text('Fixed'));
      final auto = tester.getRect(_text('Auto'));
      // `display:table-cell` boxes align on their first baselines (the
      // initial vertical-align), so both cells start on the same line.
      expect(auto.top, closeTo(fixed.top, 0.5));
      expect(auto.left, greaterThanOrEqualTo(fixed.left + 10));
      expect(auto.right, lessThanOrEqualTo(320.5));
    });

    testWidgets('fixed and auto display:table-cells keep their widths when '
        'they fit', (tester) async {
      await tester.pumpWidget(
        _host(
          '<div style="display:table">'
          '<div style="display:table-cell;width:300px">Fixed</div>'
          '<div style="display:table-cell">Auto</div></div>',
          width: 600,
        ),
      );
      expect(tester.takeException(), isNull);
      expect(tester.getTopLeft(_text('Auto')).dx, closeTo(300, 0.5));
    });
  });

  group('display:table rows share widths like a CSS table', () {
    testWidgets('a percentage cell keeps its share beside long auto text', (
      tester,
    ) async {
      // The auto cell used to be measured at the full row width, so the row
      // overflowed and every cell was scaled: 30% became about 23%.
      await tester.pumpWidget(
        _host(
          '<div style="display:table;width:100%">'
          '<div style="display:table-cell;width:30%;background:#ff0000">'
          'Share</div>'
          '<div style="display:table-cell;background:#00ff00">$_longText'
          '</div></div>',
          width: 600,
        ),
      );
      expect(tester.takeException(), isNull);
      final share = tester.getRect(_text('Share'));
      final long = tester.getRect(_text('Lorem'));
      expect(long.left, closeTo(180, 0.5));
      expect(share.left, closeTo(0, 0.5));
      // The auto cell got the rest of the row, and the row is tall enough
      // for its wrapped text (nothing clipped).
      expect(long.right, lessThanOrEqualTo(600.5));
      final cells = tester
          .renderObjectList<RenderDecoratedBox>(find.byType(DecoratedBox))
          .where((box) {
            final decoration = box.decoration;
            return decoration is BoxDecoration &&
                (decoration.color == const Color(0xffff0000) ||
                    decoration.color == const Color(0xff00ff00));
          })
          .toList();
      expect(cells, hasLength(2));
      expect(cells[0].size.width, closeTo(180, 0.5));
      expect(cells[1].size.width, closeTo(420, 0.5));
      expect(cells[0].size.height, closeTo(cells[1].size.height, 0.01));
      expect(cells[1].size.height, greaterThanOrEqualTo(long.height));
    });
  });

  group('percentage boxes measure what they lay out', () {
    testWidgets('PercentMaxWidthBox intrinsic height uses its width factor', (
      tester,
    ) async {
      await _withIntrinsicChecks(
        () => tester.pumpWidget(
          const Directionality(
            textDirection: TextDirection.ltr,
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 600,
                child: IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Flexible(
                        child: PercentMaxWidthBox(
                          widthFactor: 0.5,
                          maxWidth: 500,
                          child: Text(_longText),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      final text = tester.getRect(find.text(_longText));
      final row = tester.getRect(find.byType(IntrinsicHeight));
      // Measured at 50% (300px), not at 500px: the row is as tall as the
      // wrapped text instead of clipping it.
      expect(text.width, closeTo(300, 0.5));
      expect(row.height, closeTo(text.height, 0.5));
    });

    testWidgets('PercentPadding intrinsic height includes its insets', (
      tester,
    ) async {
      await _withIntrinsicChecks(
        () => tester.pumpWidget(
          const Directionality(
            textDirection: TextDirection.ltr,
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 400,
                child: IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: PercentPadding(
                          fractions: EdgeInsets.fromLTRB(0.1, 0.05, 0.1, 0.05),
                          child: Text(_longText),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      final text = tester.getRect(find.text(_longText));
      final row = tester.getRect(find.byType(IntrinsicHeight));
      // 10% side padding of 400px leaves the text 320px; 5% top and bottom
      // padding add 40px around it.
      expect(text.width, closeTo(320, 0.5));
      expect(text.top - row.top, closeTo(20, 0.5));
      expect(row.height, closeTo(text.height + 40, 0.5));
    });

    test('PercentPadding intrinsic widths leave the content its own', () {
      final box =
          PercentPadding(
                fractions: const EdgeInsets.symmetric(horizontal: 0.1),
                child: const SizedBox(width: 80, height: 10),
              ).createRenderObject(_FakeContext())
              as RenderBox;
      final child = RenderConstrainedBox(
        additionalConstraints: const BoxConstraints.tightFor(
          width: 80,
          height: 10,
        ),
      );
      (box as RenderObjectWithChildMixin<RenderBox>).child = child;
      // 80px of content inside 10% + 10% padding needs a 100px box.
      expect(box.getMaxIntrinsicWidth(double.infinity), closeTo(100, 1e-9));
      expect(box.getMinIntrinsicWidth(double.infinity), closeTo(100, 1e-9));
    });
  });

  group('rows without cells', () {
    // Chrome 156, 16px/20px lines: an empty <tr> is still a row of the
    // grid, as tall as its height and spaced like the others (template
    // spacer rows such as <tr style="height:28px"></tr>); a table of such
    // rows only is as tall as they are, without spacing.
    for (final (name, table, b, c) in [
      (
        'a spacer row with a height',
        '<table style="border-spacing:0 4px;width:100%"><tr style="height:'
            '28px"></tr><tr><td style="padding:0">B</td></tr></table>',
        56.0,
        80.0,
      ),
      (
        'an empty row',
        '<table style="border-spacing:0 4px;width:100%"><tr></tr><tr><td '
            'style="padding:0">B</td></tr></table>',
        28.0,
        52.0,
      ),
      (
        'a spacer row in a collapsed table',
        '<table style="border-collapse:collapse;width:100%"><tr style="'
            'height:28px"></tr><tr><td style="padding:0">B</td></tr></table>',
        48.0,
        68.0,
      ),
      (
        'a spacer row last',
        '<table style="border-spacing:0 4px;width:100%"><tr><td style="'
            'padding:0">B</td></tr><tr style="height:28px"></tr></table>',
        24.0,
        80.0,
      ),
      (
        'only a spacer row',
        '<table style="border-spacing:0 4px;width:100%"><tr style="height:'
            '28px"></tr></table>',
        null,
        48.0,
      ),
    ]) {
      testWidgets(name, (tester) async {
        await tester.pumpWidget(
          _host(
            '<div style="font-size:16px;line-height:20px"><p style="margin:0">'
            'A</p>$table<p style="margin:0">C</p></div>',
            width: 400,
          ),
        );
        double top(String text) {
          final paragraph = tester.renderObject<RenderParagraph>(_text(text));
          return paragraph.localToGlobal(Offset.zero).dy;
        }

        if (b != null) expect(top('B'), b, reason: name);
        expect(top('C'), c, reason: name);
      });
    }
  });
}

class _FakeContext extends Fake implements BuildContext {}

/// Runs [body] with Flutter's intrinsic/dry-layout consistency checks on.
/// The flag must be reset before the test ends (not in a tear-down).
Future<void> _withIntrinsicChecks(Future<void> Function() body) async {
  debugCheckIntrinsicSizes = true;
  try {
    await body();
  } finally {
    debugCheckIntrinsicSizes = false;
  }
}
