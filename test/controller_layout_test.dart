import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final sliver in [false, true]) {
    testWidgets(
      'waits for layout and cancels on replacement (sliver: $sliver)',
      (tester) async {
        final controller = HtmlEmailController();
        addTearDown(controller.dispose);
        Future<void> show(Future<PreparedHtmlEmail> future) =>
            tester.pumpWidget(
              MaterialApp(
                home: sliver
                    ? CustomScrollView(
                        slivers: [
                          SliverHtmlEmail.future(
                            future: future,
                            controller: controller,
                          ),
                        ],
                      )
                    : HtmlEmailView.future(
                        future: future,
                        controller: controller,
                      ),
              ),
            );

        expect(await controller.waitForLayout(), isFalse);
        final old = Completer<PreparedHtmlEmail>();
        await show(old.future);
        expect(controller.isLaidOut, isFalse);
        final oldLayout = controller.waitForLayout();
        final active = Completer<PreparedHtmlEmail>();
        await show(active.future);
        expect(await oldLayout, isFalse);

        final layout = controller.waitForLayout();
        old.complete(prepareHtmlEmailSync('<p>Stale message</p>'));
        active.complete(prepareHtmlEmailSync('<p>Current message</p>'));
        await tester.pumpAndSettle();
        expect(await layout, isTrue);
        expect(controller.isLaidOut, isTrue);
        expect(find.text('Current message'), findsOneWidget);
        expect(find.text('Stale message'), findsNothing);

        final pending = Completer<PreparedHtmlEmail>();
        await show(pending.future);
        final detached = controller.waitForLayout();
        await tester.pumpWidget(const SizedBox());
        expect(await detached, isFalse);
      },
    );
  }

  testWidgets('a rejected prepared view completes pending layout operations', (
    tester,
  ) async {
    final controller = HtmlEmailController();
    addTearDown(controller.dispose);
    final source = Completer<PreparedHtmlEmail>();
    await tester.pumpWidget(
      MaterialApp(
        home: HtmlEmailView.future(
          future: source.future,
          controller: controller,
        ),
      ),
    );
    final layout = controller.waitForLayout();
    final findResult = controller.find('Missing message');
    source.completeError(
      const HtmlContentLimitException(
        HtmlContentLimit.htmlCharacters,
        observed: 4,
        allowed: 3,
      ),
    );
    await tester.pumpAndSettle();
    expect(await layout, isTrue);
    expect((await findResult).matchCount, 0);
  });
}
