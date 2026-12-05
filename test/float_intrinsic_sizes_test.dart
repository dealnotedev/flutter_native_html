// A paragraph beside a float reports the same height from its dry layout
// and its intrinsic height as from its layout, also when they are asked
// before the flow first laid it out (a table or a flex container measuring
// a cell or an item): its lines wrap around the float line by line in all
// three, as in Chrome, instead of the whole paragraph being estimated as
// narrowed beside the float (or moved below it).

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/rendering/layout/float_flow.dart';
import 'package:flutter_native_html/src/rendering/layout/float_text_wrap.dart';
import 'package:flutter_test/flutter_test.dart';

/// Asks its child for its dry layout and max intrinsic height before the
/// child's first layout, as a table sizing its rows does.
class _MeasureFirst extends SingleChildRenderObjectWidget {
  const _MeasureFirst({required super.child});

  @override
  _RenderMeasureFirst createRenderObject(BuildContext context) =>
      _RenderMeasureFirst();
}

class _RenderMeasureFirst extends RenderProxyBox {
  Size? dry;
  double? intrinsic;

  @override
  void performLayout() {
    if (dry == null) {
      dry = child!.getDryLayout(constraints);
      intrinsic = child!.getMaxIntrinsicHeight(constraints.maxWidth);
    }
    super.performLayout();
  }
}

const _words =
    'Several short words that wrap around the float beside them and then go '
    'on below it at the full width of the column until the paragraph ends '
    'with a few more words of text';

Widget _flow(List<Widget> children, double width) => Directionality(
  textDirection: TextDirection.ltr,
  child: Align(
    alignment: Alignment.topLeft,
    child: SizedBox(
      width: width,
      child: _MeasureFirst(child: FloatFlow.column(children: children)),
    ),
  ),
);

Widget _paragraph(String text) =>
    FloatWrapText(paragraph: Text(text), text: Text(text));

void main() {
  for (final (name, children) in [
    (
      'a float shorter than the paragraph',
      [
        const FloatFlowItem(
          float: 'left',
          width: 100,
          child: SizedBox(width: 100, height: 40),
        ),
        _paragraph(_words),
      ],
    ),
    (
      'a right float and a paragraph after it',
      [
        const FloatFlowItem(
          float: 'right',
          width: 120,
          child: SizedBox(width: 120, height: 70),
        ),
        _paragraph('A first short paragraph'),
        _paragraph(_words),
      ],
    ),
    (
      'a float taller than the paragraph',
      [
        const FloatFlowItem(
          float: 'left',
          width: 150,
          child: SizedBox(width: 150, height: 400),
        ),
        _paragraph(_words),
      ],
    ),
    (
      'a block of two paragraphs beside a float',
      [
        const FloatFlowItem(
          float: 'left',
          width: 110,
          child: SizedBox(width: 110, height: 60),
        ),
        FloatFlow.column(
          children: [
            _paragraph('A first short paragraph of the block'),
            _paragraph(_words),
          ],
        ),
      ],
    ),
    (
      'a padded paragraph beside a float',
      [
        const FloatFlowItem(
          float: 'left',
          width: 90,
          child: SizedBox(width: 90, height: 50),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 6, 4, 8),
          child: _paragraph(_words),
        ),
      ],
    ),
  ]) {
    testWidgets('$name: dry layout and intrinsic height before the first '
        'layout match the layout', (tester) async {
      for (final width in [400.0, 260.0]) {
        debugCheckIntrinsicSizes = true;
        try {
          await tester.pumpWidget(_flow(children, width));
        } finally {
          debugCheckIntrinsicSizes = false;
        }
        expect(tester.takeException(), isNull);
        final flow = tester.renderObject<RenderFloatFlow>(
          find.byType(FloatFlow).first,
        );
        final probe = tester.renderObject<_RenderMeasureFirst>(
          find.byType(_MeasureFirst),
        );
        expect(probe.dry, flow.size, reason: '$width');
        expect(probe.intrinsic, closeTo(flow.size.height, 0.01));
        // A fresh tree for the next width.
        await tester.pumpWidget(const SizedBox());
      }
    });
  }

  testWidgets('the lines beside the float are counted, not the whole '
      'paragraph narrowed', (tester) async {
    // Chrome: the 40px float shortens the first lines only. The estimate
    // put the whole paragraph beside it, or below it when that was more
    // than twice the float's height.
    await tester.pumpWidget(
      _flow([
        const FloatFlowItem(
          float: 'left',
          width: 100,
          child: SizedBox(width: 100, height: 40),
        ),
        _paragraph(_words),
      ], 400),
    );
    final wrap = tester.renderObject<RenderFloatWrapText>(
      find.byType(FloatWrapText),
    );
    expect(wrap.debugRuns, isNotNull);
    final probe = tester.renderObject<_RenderMeasureFirst>(
      find.byType(_MeasureFirst),
    );
    expect(probe.dry!.height, wrap.size.height);
  });

  testWidgets('a message with a float in a flex row passes the intrinsic '
      'size checks', (tester) async {
    debugCheckIntrinsicSizes = true;
    try {
      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 400,
              child: HtmlEmailView(
                html:
                    '<div style="display:flex"><div style="width:300px">'
                    '<div style="float:left;width:100px;height:60px"></div>'
                    '<p style="margin:0">$_words</p></div><div style="width:'
                    '50px;background:#ff0000"></div></div>',
              ),
            ),
          ),
        ),
      );
    } finally {
      debugCheckIntrinsicSizes = false;
    }
    expect(tester.takeException(), isNull);
  });
}
