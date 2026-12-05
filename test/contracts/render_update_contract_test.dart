import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoTheme, CupertinoThemeData;
import 'package:flutter/foundation.dart' show FlutterTimeline;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/hosts.dart';
import '../support/painted_shapes.dart';
import '../support/render_contract.dart';
import '../support/snapshots.dart';

const _updateExemptions = <String, String>{
  '_BandHost': 'Its owning State keeps one shared mutable targets set.',
};

const _flexItems =
    '<div style="width:70px;height:18px;background:#aabbcc">Alpha</div>'
    '<div style="width:70px;height:28px;background:#bbccaa">Beta</div>';
const _cells =
    '<tr><td style="background:#aabbcc">Alpha</td>'
    '<td style="background:#bbccaa">Beta</td></tr>';
const _wideTable =
    '<table style="width:800px;background:#efd382">$_cells</table>';
const _hostContent =
    '<body style="background:#fcf8ed"><p>Reading width and inherited settings '
    'change the way this synthetic line of text wraps.</p>'
    '<div style="padding:2.5px;background:#cad8ec">Second paragraph</div></body>';

typedef _Pump =
    Future<void> Function(
      WidgetTester tester,
      HtmlEmailController controller,
      bool after,
    );

void _checkUpdate(String name, _Pump pump, {bool observable = true}) {
  testWidgets('$name update and fresh build agree', (tester) async {
    final controller = HtmlEmailController();
    final view = find.byType(HtmlEmailView);
    ({String layout, String paint}) snapshot() => (
      layout: layoutSnapshot(tester, view),
      // Paragraph.width is the backing canvas width. The layout snapshot
      // compares the visible text runs, including wraps and offsets.
      paint: paintedShapes(
        tester,
        view,
      ).where((shape) => shape.kind != HtmlPaintKind.paragraph).join('\n'),
    );
    try {
      await pump(tester, controller, false);
      final state = tester.state(view);
      final initial = observable ? snapshot() : null;
      await pump(tester, controller, true);
      expect(tester.state(view), same(state));
      final updated = snapshot();
      if (initial != null) {
        expect(
          updated,
          isNot(initial),
          reason: 'The property should affect output.',
        );
      }
      await tester.pumpWidget(const SizedBox());
      await pump(tester, controller, true);
      final fresh = snapshot();
      expect(fresh.layout, updated.layout);
      expect(fresh.paint, updated.paint);
    } finally {
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    }
  });
}

void main() {
  final basicStyles = [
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
  for (final (property, before, after) in basicStyles) {
    _checkUpdate(property, (tester, controller, updated) async {
      final value = updated ? after : before;
      await pumpHtmlEmail(
        tester,
        '<div style="border:2px solid #334455;outline:1px solid #abcdef;$property:$value">'
        '<p>One row of synthetic text</p><span>Second label</span></div>',
        width: 375,
        controller: controller,
      );
    }, observable: false);
  }

  const structuralStyles = [
    ('table width', '<table width="@">$_cells</table>', '160', '290'),
    ('table cellspacing', '<table cellspacing="@">$_cells</table>', '0', '13'),
    (
      'table valign',
      '<table><tr><td valign="@" style="height:70px">Alpha</td>'
          '<td>One<br>Two<br>Three</td></tr></table>',
      'top',
      'bottom',
    ),
    (
      'flex direction',
      '<div style="display:flex;flex-direction:@">$_flexItems</div>',
      'row',
      'column',
    ),
    (
      'flex wrap',
      '<div style="display:flex;width:110px;flex-wrap:@">$_flexItems</div>',
      'nowrap',
      'wrap',
    ),
    (
      'flex gap',
      '<div style="display:flex;gap:@">$_flexItems</div>',
      '2px',
      '16px',
    ),
    (
      'flex justify',
      '<div style="display:flex;width:260px;justify-content:@">$_flexItems</div>',
      'flex-start',
      'space-between',
    ),
    (
      'flex alignment',
      '<div style="display:flex;height:70px;align-items:@">$_flexItems</div>',
      'flex-start',
      'flex-end',
    ),
    (
      'float side',
      '<div style="float:@;width:45px;height:34px;background:#cad8ec">Key</div>'
          '<p>The following text flows around the key.</p>',
      'left',
      'right',
    ),
    (
      'list marker',
      '<ol style="list-style-type:@"><li>Alpha</li><li>Beta</li></ol>',
      'decimal',
      'upper-roman',
    ),
    (
      'positioning scheme',
      '<p style="position:@;left:24px;background:#cad8ec">Offset row</p>',
      'static',
      'relative',
    ),
    (
      'relative horizontal offset',
      '<p style="position:relative;left:@;background:#cad8ec">Offset row</p>',
      '4px',
      '31px',
    ),
    (
      'absolute vertical offset',
      '<div style="position:relative;height:70px">'
          '<div style="position:absolute;left:14px;top:@;background:#cad8ec">'
          'Positioned row</div></div>',
      '4px',
      '30px',
    ),
    (
      'percentage padding',
      '<p style="width:230px;padding-left:@;background:#cad8ec">Padded row</p>',
      '2%',
      '15%',
    ),
  ];
  for (final (name, template, before, after) in structuralStyles) {
    _checkUpdate(name, (tester, controller, updated) async {
      await pumpHtmlEmail(
        tester,
        template.replaceFirst('@', updated ? after : before),
        width: 375,
        controller: controller,
      );
    });
  }

  const configUpdates = [
    (
      'overflow strategy',
      _wideTable,
      HtmlRenderConfig(overflow: HtmlOverflowStrategy.clip),
      HtmlRenderConfig(overflow: HtmlOverflowStrategy.fitToWidth),
    ),
    (
      'minimum fit scale',
      _wideTable,
      HtmlRenderConfig(
        overflow: HtmlOverflowStrategy.fitToWidth,
        fitToWidthMinScale: 0.25,
      ),
      HtmlRenderConfig(
        overflow: HtmlOverflowStrategy.fitToWidth,
        fitToWidthMinScale: 0.8,
      ),
    ),
    (
      'minimum zoom scale',
      _hostContent,
      HtmlRenderConfig(zoom: HtmlZoomConfig()),
      HtmlRenderConfig(zoom: HtmlZoomConfig(minScale: 1.5)),
    ),
    (
      'message color mode',
      _hostContent,
      HtmlRenderConfig(colorMode: HtmlEmailColorMode.original),
      HtmlRenderConfig(colorMode: HtmlEmailColorMode.dark),
    ),
  ];
  for (final (name, html, before, after) in configUpdates) {
    _checkUpdate(name, (tester, controller, updated) async {
      await pumpHtmlEmail(
        tester,
        html,
        width: 375,
        config: updated ? after : before,
        controller: controller,
      );
    });
  }

  const mediaContent =
      '<style>@media (min-resolution:2dppx){.density{padding-left:25px}}'
      '@media (prefers-color-scheme:dark){.density{background:#212939}}'
      '</style><div class="density" style="border:1px solid">'
      'Resolution and theme sample</div>';
  _checkUpdate('host theme', (tester, controller, updated) async {
    await tester.pumpWidget(
      htmlEmailTestHost(
        CupertinoTheme(
          data: CupertinoThemeData(
            brightness: updated ? Brightness.dark : Brightness.light,
          ),
          child: HtmlEmailView(
            html: mediaContent,
            config: const HtmlRenderConfig(colorMode: HtmlEmailColorMode.auto),
            controller: controller,
          ),
        ),
        width: 375,
      ),
    );
  });

  for (final (name, width, textScale, direction, dpr) in [
    ('host width', 680.0, 1.0, TextDirection.ltr, 1.0),
    ('host text scale', 375.0, 2.0, TextDirection.ltr, 1.0),
    ('host direction', 375.0, 1.0, TextDirection.rtl, 1.0),
    ('host DPR', 375.0, 1.0, TextDirection.ltr, 3.0),
  ]) {
    _checkUpdate(name, (tester, controller, updated) async {
      await pumpHtmlEmail(
        tester,
        name == 'host DPR' ? mediaContent : _hostContent,
        width: updated ? width : 375,
        textScale: updated ? textScale : 1,
        hostDirection: updated ? direction : TextDirection.ltr,
        devicePixelRatio: updated ? dpr : 1,
        controller: controller,
      );
    }, observable: name != 'host direction');
  }
  testWidgets('z-index updates the painted and hittable link order', (
    tester,
  ) async {
    final controller = HtmlEmailController();
    final taps = <String>[];
    final config = HtmlRenderConfig(
      links: HtmlLinkCallbacks(onTap: (link) => taps.add(link.uri!.path)),
    );
    Future<void> pump(int priority) async {
      await pumpHtmlEmail(
        tester,
        '<div style="position:relative;height:50px">'
        '<a href="https://example.test/blue" style="display:block;position:absolute;'
        'left:0;top:0;width:110px;height:28px;background:#b0c4de;z-index:2">Blue</a>'
        '<a href="https://example.test/green" style="display:block;position:absolute;'
        'left:0;top:0;width:110px;height:28px;background:#90ee90;z-index:$priority">'
        'Green</a></div>',
        width: 375,
        config: config,
        controller: controller,
      );
      await tester.tapAt(const Offset(10, 10));
    }

    try {
      final view = find.byType(HtmlEmailView);
      await pump(1);
      final state = tester.state(view);
      final before = paintedShapes(tester, view);
      expect(taps.single, '/blue');
      await pump(3);
      expect(tester.state(view), same(state));
      final updated = paintedShapes(tester, view);
      expect(updated, isNot(equals(before)));
      await tester.pumpWidget(const SizedBox());
      await pump(3);
      expect(paintedShapes(tester, view), updated);
      expect(taps, ['/blue', '/green', '/green']);
    } finally {
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    }
  });
  testWidgets('equal config rebuild does no renderer layout', (tester) async {
    const html =
        '$_hostContent$_wideTable'
        '<div style="display:flex;gap:3px">$_flexItems</div>'
        '<ol><li>One</li></ol><p>Text <a href="https://example.test/">link</a></p>';
    final config = HtmlRenderConfig();
    final controller = HtmlEmailController();
    addTearDown(controller.dispose);
    Future<void> pump(HtmlRenderConfig value) async {
      await pumpHtmlEmail(tester, html, config: value, controller: controller);
    }

    await pump(config);
    final wasProfiling = debugProfileLayoutsEnabled;
    final wasCollecting = FlutterTimeline.debugCollectionEnabled;
    debugProfileLayoutsEnabled = true;
    FlutterTimeline.debugCollectionEnabled = true;
    FlutterTimeline.debugReset();
    try {
      final equal = config.copyWith();
      expect(equal, equals(config));
      expect(equal, isNot(same(config)));
      await pump(equal);
      final timings = FlutterTimeline.debugCollect();
      final laidOut = {
        for (final type in declaredRenderClasses())
          if (timings.getAggregated(type).count > 0)
            type: timings.getAggregated(type).count,
      };
      expect(laidOut, isEmpty);
    } finally {
      FlutterTimeline.debugReset();
      FlutterTimeline.debugCollectionEnabled = wasCollecting;
      debugProfileLayoutsEnabled = wasProfiling;
    }
  });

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
