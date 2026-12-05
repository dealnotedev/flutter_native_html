import 'dart:ui' show SemanticsAction;

import 'package:flutter/widgets.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/accessibility/document_accessibility.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/zoom_input.dart';

void main() {
  testWidgets('zoom control announces the next step and invokes it', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final zoom = HtmlZoomController();
    addTearDown(zoom.dispose);
    await pumpZoom(
      tester,
      zoom,
      config: const HtmlZoomConfig(semanticsLabel: 'Zoom'),
      direction: TextDirection.rtl,
    );
    final finder = find.bySemanticsLabel('Zoom');
    final node = tester.getSemantics(finder);
    expect(find.byType(HtmlDocumentSemantics), findsOneWidget);
    expect(tester.getSemantics(find.byType(HtmlDocumentSemantics)), same(node));
    expect(node.getSemanticsData().textDirection, TextDirection.rtl);
    expect(node.getSemanticsData().value, '100%');
    expect(node.getSemanticsData().increasedValue, '110%');
    expect(
      node.getSemanticsData().hasAction(SemanticsAction.decrease),
      isFalse,
    );
    node.owner!.performAction(node.id, SemanticsAction.increase);
    await tester.pumpAndSettle();
    expect(zoom.scale, 1.1);
    expect(tester.getSemantics(finder).getSemanticsData().value, '110%');
    semantics.dispose();
  });

  testWidgets('horizontal accessibility actions follow the pan edges', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final zoom = HtmlZoomController();
    addTearDown(zoom.dispose);
    await pumpZoom(tester, zoom);
    final box = find.byType(HtmlDocumentSemantics);
    expect(
      tester
          .getSemantics(box)
          .getSemanticsData()
          .hasAction(SemanticsAction.scrollLeft),
      isFalse,
    );
    await zoom.zoomTo(2);
    await tester.pump();
    final start = tester.getSemantics(box);
    expect(
      start.getSemanticsData().hasAction(SemanticsAction.scrollLeft),
      isTrue,
    );
    expect(
      start.getSemanticsData().hasAction(SemanticsAction.scrollRight),
      isFalse,
    );
    start.owner!.performAction(start.id, SemanticsAction.scrollLeft);
    await tester.pump();
    expect(zoom.offsetX, 320);
    await zoom.panTo(400);
    await tester.pump();
    final end = tester.getSemantics(box).getSemanticsData();
    expect(end.hasAction(SemanticsAction.scrollLeft), isFalse);
    expect(end.hasAction(SemanticsAction.scrollRight), isTrue);
    expect(find.bySemanticsLabel('Zoom'), findsNothing);
    semantics.dispose();
  });
}
