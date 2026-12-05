import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/zoom_input.dart';

void main() {
  testWidgets('bounded zoom keeps layout and reuses its transform layer', (
    tester,
  ) async {
    final zoom = HtmlZoomController();
    addTearDown(zoom.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 400,
            height: 300,
            child: HtmlEmailZoom(
              config: const HtmlZoomConfig(),
              controller: zoom,
              child: const ColoredBox(color: Colors.blue),
            ),
          ),
        ),
      ),
    );
    final finder = find.byWidgetPredicate(
      (widget) => widget.runtimeType.toString() == '_EmailZoomBox',
    );
    final box = tester.renderObject<RenderBox>(finder);
    await zoom.zoomTo(2);
    await tester.pump(Duration.zero, EnginePhase.build);
    expect(box.debugNeedsLayout, isFalse);
    expect(box.debugNeedsPaint, isTrue);
    tester.binding.scheduleFrame();
    await tester.pump();
    Layer? transform() => (box.debugLayer! as ClipRectLayer).firstChild;
    final initial = transform();
    expect(initial, isA<TransformLayer>());
    for (var frame = 0; frame < 10; frame++) {
      await ctrlWheel(tester, const Offset(130, 80), 5);
      await tester.pump();
      expect(identical(transform(), initial), isTrue);
    }
    await zoom.reset();
    await tester.pump();
    expect(box.debugLayer, isNull);
  });
}
