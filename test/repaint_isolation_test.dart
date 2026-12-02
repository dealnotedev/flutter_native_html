import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/widget/fit_to_width.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/dom.dart' as dom;

class _CountingPainter extends CustomPainter {
  int paints = 0;

  @override
  void paint(Canvas canvas, Size size) => paints++;

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Renders `<x-paint>` as a block that counts its paints.
class _PaintProbe extends HtmlElementHandler {
  final painter = _CountingPainter();

  @override
  Set<String> get tags => const {'x-paint'};

  @override
  List<HtmlBuildResult> build(dom.Element element, HtmlRenderContext context) =>
      [BlockResult(CustomPaint(painter: painter, size: const Size(100, 20)))];
}

final _longBody = [
  '<x-paint></x-paint>',
  for (var i = 0; i < 80; i++) '<p>Paragraph $i of an example.com message.</p>',
].join();

void main() {
  test('offscreen image animations pause by default', () {
    expect(const HtmlRenderConfig().pauseOffscreenImageAnimations, isTrue);
  });

  for (final selection in [false, true]) {
    testWidgets('scroll frames do not repaint the message '
        '(selection: $selection)', (tester) async {
      final probe = _PaintProbe();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: HtmlEmailView(
                html: _longBody,
                config: HtmlRenderConfig(
                  handlers: [probe],
                  enableTextSelection: selection,
                ),
              ),
            ),
          ),
        ),
      );
      final initial = probe.painter.paints;
      expect(initial, greaterThan(0));
      final scroll = tester.state<ScrollableState>(find.byType(Scrollable));
      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(SingleChildScrollView)),
      );
      for (var i = 0; i < 10; i++) {
        await gesture.moveBy(const Offset(0, -20));
        await tester.pump();
      }
      await gesture.up();
      await tester.pump();
      expect(scroll.position.pixels, greaterThan(100));
      // A selection region clears its (empty) selection once when the
      // pointer goes down; the scroll frames themselves reuse the picture.
      expect(
        probe.painter.paints,
        lessThanOrEqualTo(initial + (selection ? 1 : 0)),
      );
    });
  }

  testWidgets('zoom frames reuse the recorded message', (tester) async {
    final probe = _PaintProbe();
    final controller = HtmlZoomController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: HtmlEmailView(
              html: _longBody,
              zoomController: controller,
              config: HtmlRenderConfig(
                handlers: [probe],
                zoom: const HtmlZoomConfig(maxScale: 4),
              ),
            ),
          ),
        ),
      ),
    );
    final initial = probe.painter.paints;
    for (var i = 1; i <= 10; i++) {
      controller.zoomTo(1 + i * 0.2);
      await tester.pump();
    }
    expect(controller.scale, closeTo(3, 1e-9));
    expect(probe.painter.paints, initial);

    // Back at scale 1 the zoom box releases its clip and transform layers.
    controller.reset();
    await tester.pump();
    final zoomBox = tester.renderObject(
      find.byWidgetPredicate(
        (w) => w.runtimeType.toString() == '_EmailZoomBox',
      ),
    );
    expect(zoomBox.debugLayer, isNull);
  });

  testWidgets('the message root is a repaint boundary', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: HtmlEmailView(html: '<p>Hello</p>')),
    );
    final boundary = find.descendant(
      of: find.byType(HtmlEmailView),
      matching: find.byType(RepaintBoundary),
    );
    expect(boundary, findsWidgets);
    expect(tester.renderObject(boundary.first).isRepaintBoundary, isTrue);
  });

  testWidgets('fit-to-width keeps its min-content width across resizes', (
    tester,
  ) async {
    Future<void> pumpAt(double width) => tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: width,
            child: const SingleChildScrollView(
              child: HtmlEmailView(
                html:
                    '<div style="width:600px">'
                    '<p>Fixed-width example.com layout text.</p></div>',
                config: HtmlRenderConfig(
                  fitToWidth: true,
                  enableTextSelection: false,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await pumpAt(400);
    final fit = tester.renderObject<RenderFitToWidth>(find.byType(FitToWidth));
    expect(fit.scale, closeTo(400 / 600, 0.01));
    final computations = fit.debugRequiredWidthComputations;
    await pumpAt(390);
    await pumpAt(380);
    expect(
      tester.renderObject<RenderFitToWidth>(find.byType(FitToWidth)),
      same(fit),
    );
    expect(fit.scale, closeTo(380 / 600, 0.01));
    expect(fit.debugRequiredWidthComputations, computations);

    // Fitting content paints without a transform layer.
    await pumpAt(700);
    expect(
      tester.renderObject<RenderFitToWidth>(find.byType(FitToWidth)).debugLayer,
      isNull,
    );
  });
}
