import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/rendering/layout/shifted_text.dart';
import 'package:flutter_native_html/src/rendering/paint/css_box_decoration.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _view(String html) => MaterialApp(
  home: Scaffold(body: HtmlEmailView(html: html)),
);

void main() {
  testWidgets('relative text moves in paint without moving the next line', (
    tester,
  ) async {
    await tester.pumpWidget(
      _view(
        '<div><span style="position:relative;left:22px;top:5px">Shift</span> held</div>'
        '<div>After</div>',
      ),
    );
    final overlay = tester.renderObject<RenderShiftedTextOverlay>(
      find.byType(ShiftedTextOverlay),
    );
    expect(overlay.debugOffsets, [const Offset(22, 5)]);
    expect(tester.getTopLeft(find.text('After')).dy, 14);
  });

  testWidgets('the legend spans the fieldset border with a gap for its width', (
    tester,
  ) async {
    await tester.pumpWidget(
      _view(
        '<div style="height:32px"></div>'
        '<fieldset><legend>Name</legend><div>Details</div></fieldset>',
      ),
    );
    final fieldset = find.byWidgetPredicate(
      (widget) =>
          widget is DecoratedBox &&
          widget.decoration is CssBoxDecoration &&
          (widget.decoration as CssBoxDecoration).legendGap != null,
    );
    final legend = tester.getRect(find.text('Name'));
    final body = tester.getRect(find.text('Details'));
    final bounds = tester.getRect(fieldset);
    final decoration =
        tester.widget<DecoratedBox>(fieldset).decoration as CssBoxDecoration;
    final borderGap = decoration.legendGap!.across(
      bounds,
      decoration.borderInsets.top,
    );
    expect(borderGap.left, lessThanOrEqualTo(legend.left));
    expect(borderGap.right, greaterThanOrEqualTo(legend.right));
    expect(legend.center.dy, closeTo(borderGap.center.dy, 0.01));
    expect(body.top, greaterThanOrEqualTo(legend.bottom));
  });
}
