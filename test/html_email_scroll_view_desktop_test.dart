import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/zoom_input.dart';

void main() {
  for (final selection in [true, false]) {
    testWidgets('keyboard scrolls the message with selection $selection', (
      tester,
    ) async {
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: HtmlEmailScrollView(
              html: zoomMessage,
              scrollController: scroll,
              config: HtmlRenderConfig(enableTextSelection: selection),
            ),
          ),
        ),
      );
      await tester.tapAt(const Offset(115, 120), kind: PointerDeviceKind.mouse);
      await tester.pump();
      Future<void> press(LogicalKeyboardKey key) async {
        await tester.sendKeyEvent(key);
        await tester.pumpAndSettle();
      }

      await press(LogicalKeyboardKey.pageDown);
      expect(
        scroll.offset,
        closeTo(scroll.position.viewportDimension * 0.8, 1),
      );
      final before = scroll.offset;
      await press(LogicalKeyboardKey.arrowDown);
      expect(scroll.offset, closeTo(before + 50, 1));
      await press(LogicalKeyboardKey.end);
      expect(scroll.offset, scroll.position.maxScrollExtent);
      await press(LogicalKeyboardKey.home);
      expect(scroll.offset, 0);
    });
  }

  testWidgets('disabling keyboard scrolling does not focus the viewport', (
    tester,
  ) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: HtmlEmailScrollView(
            html: zoomMessage,
            scrollController: scroll,
            config: const HtmlRenderConfig(enableTextSelection: false),
            keyboardScrolling: false,
          ),
        ),
      ),
    );
    await tester.tapAt(const Offset(115, 120), kind: PointerDeviceKind.mouse);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await tester.pumpAndSettle();
    expect(scroll.offset, 0);
  });
}
