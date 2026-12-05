import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/widget/sliver/sliver_zoom.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/zoom_input.dart';

const _viewport = Size(400, 400);
const _zoomConfig = HtmlZoomConfig(
  maxScale: 4,
  animationDuration: Duration.zero,
  semanticsLabel: 'Message zoom',
);

Future<(HtmlZoomController, ScrollController)> _pumpHost(
  WidgetTester tester, {
  void Function(int)? built,
  VoidCallback? laidOut,
  VoidCallback? tapped,
}) async {
  tester.view.physicalSize = _viewport;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final zoom = HtmlZoomController();
  final scroll = ScrollController();
  addTearDown(zoom.dispose);
  addTearDown(scroll.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: Material(
        child: CustomScrollView(
          controller: scroll,
          scrollCacheExtent: const ScrollCacheExtent.pixels(0),
          slivers: [
            const SliverToBoxAdapter(child: SizedBox(height: 20)),
            HtmlSliverZoom(
              config: _zoomConfig,
              controller: zoom,
              direction: TextDirection.ltr,
              child: SliverFixedExtentList.builder(
                itemExtent: 100,
                itemCount: 100,
                itemBuilder: (context, i) {
                  built?.call(i);
                  return _CountLayout(
                    onLayout: laidOut,
                    child: Align(
                      alignment: const Alignment(.75, 0),
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: tapped,
                        child: SizedBox(
                          key: ValueKey(i),
                          width: 40,
                          height: 40,
                          child: Text('Row $i'),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 30)),
          ],
        ),
      ),
    ),
  );
  return (zoom, scroll);
}

void main() {
  testWidgets('sliver find and fragment navigation pan to offscreen text', (
    tester,
  ) async {
    tester.view.physicalSize = _viewport;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final controller = HtmlEmailController();
    addTearDown(controller.dispose);
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    final paragraphs = List.generate(
      100,
      (i) => '<p>Ordinary paragraph $i</p>',
    ).join();
    await tester.pumpWidget(
      MaterialApp(
        home: HtmlEmailScrollView(
          controller: controller,
          scrollController: scroll,
          header: const SizedBox(key: ValueKey('header'), height: 48),
          html:
              '<p>Beacon near start</p>$paragraphs'
              '<div style="padding-left:270px"><p id="beacon">Beacon</p></div>'
              '$paragraphs',
          config: const HtmlRenderConfig(zoom: _zoomConfig),
        ),
      ),
    );
    await controller.zoom.zoomTo(2);
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byKey(const ValueKey('header'))).height, 48);
    final search = controller.find('Beacon');
    await tester.pumpAndSettle();
    expect((await search).matchCount, 2);
    expect(controller.zoom.offsetX, 0);
    final next = controller.findNext();
    await tester.pumpAndSettle();
    expect((await next).currentIndex, 1);
    expect(controller.zoom.offsetX, greaterThan(200));
    expect(scroll.offset, greaterThan(200));
    expect(
      controller.debugHighlightRects.current.single.center.dx,
      inInclusiveRange(0, _viewport.width),
    );
    await controller.zoom.zoomTo(2);
    await tester.pumpAndSettle();
    expect(controller.zoom.offsetX, 0);
    final fragment = controller.scrollToFragment('beacon');
    await tester.pumpAndSettle();
    expect(await fragment, isTrue);
    expect(controller.zoom.offsetX, greaterThan(200));
  });

  testWidgets('a null zoom configuration leaves the public sliver unscaled', (
    tester,
  ) async {
    final zoom = HtmlZoomController();
    addTearDown(zoom.dispose);
    await zoom.zoomTo(2);
    await tester.pumpWidget(
      MaterialApp(
        home: HtmlEmailScrollView(
          html: '<p>Ordinary text</p>',
          zoomController: zoom,
        ),
      ),
    );
    expect(find.byType(HtmlSliverZoom), findsNothing);
  });
  testWidgets('shrinking the sliver clamps the controller and paint offset', (
    tester,
  ) async {
    final (zoom, _) = await _pumpHost(tester);
    await zoom.zoomTo(2);
    await tester.pump();
    await zoom.panTo(400);
    await tester.pump();
    expect(zoom.offsetX, 400);
    tester.view.physicalSize = const Size(250, 400);
    await tester.pumpAndSettle();
    expect(zoom.offsetX, 250);
  });
  testWidgets('scaled sliver geometry preserves width, laziness and layout', (
    tester,
  ) async {
    final built = <int>{};
    var layouts = 0;
    final (zoom, scroll) = await _pumpHost(
      tester,
      built: built.add,
      laidOut: () => layouts++,
    );
    final initialLayouts = layouts;
    expect(built, {0, 1, 2, 3});
    expect(scroll.position.maxScrollExtent, 9650);
    await zoom.zoomTo(2);
    await tester.pump();
    expect(scroll.position.maxScrollExtent, 19650);
    expect(layouts, initialLayouts);
    expect(built, {0, 1, 2, 3});
    expect(find.byKey(const ValueKey(2)), findsNothing);
    final render = tester.renderObject<RenderHtmlSliverZoom>(
      find.byType(HtmlSliverZoom),
    );
    expect(render.width, _viewport.width);
    expect(render.renderedChild!.constraints.crossAxisExtent, _viewport.width);
    expect(render.renderedChild!.constraints.remainingPaintExtent, 190);
  });

  testWidgets('two touches across chunks preserve the focal document point', (
    tester,
  ) async {
    final (zoom, scroll) = await _pumpHost(tester);
    const focal = Offset(160, 130);
    final first = await tester.startGesture(focal - const Offset(40, 40));
    final second = await tester.startGesture(focal + const Offset(40, 40));
    await first.moveTo(focal - const Offset(80, 80));
    await second.moveTo(focal + const Offset(80, 80));
    await tester.pump();
    expect(zoom.scale, closeTo(2, 1e-6));
    expect(zoom.offsetX, closeTo(focal.dx, .01));
    expect(scroll.offset, closeTo(focal.dy - 20, .01));
    await first.up();
    await second.up();
    await tester.pump(kDoubleTapTimeout);
  });

  testWidgets('pointer scale, wheel, trackpad and keyboard use the sliver', (
    tester,
  ) async {
    final (zoom, scroll) = await _pumpHost(tester);
    const focal = Offset(130, 130);
    await scaleSignal(tester, focal, 1.2);
    await tester.pump();
    expect(zoom.scale, closeTo(1.2, 1e-6));
    await ctrlWheel(tester, focal, -40);
    await tester.pump();
    expect(zoom.scale, greaterThan(1.4));
    await trackpadPinch(tester, focal, [1.2, 1.5], Offset.zero);
    expect(zoom.scale, greaterThan(2));
    expect(scroll.offset, greaterThan(0));
    await tester.tapAt(focal, kind: PointerDeviceKind.mouse);
    await tester.pump();
    await keyChord(tester, LogicalKeyboardKey.equal, control: true);
    final bigger = zoom.scale;
    expect(bigger, greaterThan(2.2));
    await keyChord(tester, LogicalKeyboardKey.minus, control: true);
    expect(zoom.scale, lessThan(bigger));
    await keyChord(tester, LogicalKeyboardKey.digit0, control: true);
    expect(zoom.scale, 1);
  });

  testWidgets('drag pans across the right side and hits a transformed link', (
    tester,
  ) async {
    var taps = 0;
    final (zoom, scroll) = await _pumpHost(tester, tapped: () => taps++);
    await zoom.zoomTo(2);
    await tester.pump();
    await tester.dragFrom(const Offset(300, 140), const Offset(-170, 0));
    await tester.pumpAndSettle();
    expect(zoom.offsetX, greaterThan(100));
    final render = tester.renderObject<RenderHtmlSliverZoom>(
      find.byType(HtmlSliverZoom),
    );
    render.panToReveal(const Rect.fromLTWH(315, 30, 40, 40), center: true);
    await tester.pump();
    expect(zoom.offsetX, 400);
    await tester.tapAt(const Offset(270, 120));
    await tester.pump(kDoubleTapTimeout);
    expect(taps, 1);
    await tester.dragFrom(const Offset(160, 245), const Offset(0, -120));
    await tester.pumpAndSettle();
    expect(scroll.offset, greaterThan(0));
  });

  testWidgets('double tap delays single taps and zoom actions are adjustable', (
    tester,
  ) async {
    var taps = 0;
    final handle = tester.ensureSemantics();

    final (zoom, _) = await _pumpHost(tester, tapped: () => taps++);
    const at = Offset(335, 70);
    await tester.tapAt(at);
    expect(taps, 0);
    await tester.pump(kDoubleTapTimeout);
    expect(taps, 1);
    await tester.tapAt(at);
    await tester.pump(kDoubleTapMinTime);
    await tester.tapAt(at);
    await tester.pump();
    expect(zoom.scale, _zoomConfig.doubleTapScale);
    expect(taps, 1);
    final node = tester.getSemantics(find.bySemanticsLabel('Message zoom'));
    final owner = node.owner!;
    owner.performAction(node.id, SemanticsAction.increase);
    await tester.pump();
    expect(zoom.scale, greaterThan(_zoomConfig.doubleTapScale!));
    owner.performAction(node.id, SemanticsAction.decrease);
    await tester.pump();
    expect(zoom.scale, lessThan(_zoomConfig.maxScale));
    await tester.pump(kDoubleTapTimeout);
    handle.dispose();
  });
}

class _CountLayout extends SingleChildRenderObjectWidget {
  const _CountLayout({required this.onLayout, required super.child});

  final VoidCallback? onLayout;

  @override
  RenderProxyBox createRenderObject(BuildContext context) =>
      _RenderCount(onLayout);
}

class _RenderCount extends RenderProxyBox {
  _RenderCount(this.onLayout);
  final VoidCallback? onLayout;

  @override
  void performLayout() {
    super.performLayout();
    onLayout?.call();
  }
}
