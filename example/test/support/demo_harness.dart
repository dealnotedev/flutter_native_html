import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html_example/demo/demo_mailbox.dart';
import 'package:flutter_native_html_example/main.dart';
import 'package:flutter_test/flutter_test.dart';

final bundledMailbox = DemoMailbox.loadSync();

void demoWidgetTest(String description, WidgetTesterCallback run) {
  testWidgets(description, (tester) async {
    final attempts = <String>[];
    Never deny(String operation) {
      attempts.add(operation);
      throw StateError('Network attempted in the offline example test');
    }

    await HttpOverrides.runZoned(
      () => IOOverrides.runZoned(
        () => run(tester),
        socketConnect: (_, _, {sourceAddress, sourcePort = 0, timeout}) =>
            deny('Socket.connect'),
        socketStartConnect: (_, _, {sourceAddress, sourcePort = 0}) =>
            deny('Socket.startConnect'),
      ),
      createHttpClient: (_) => deny('HttpClient'),
    );
    expect(attempts, isEmpty);
  });
}

Future<void> pumpMailbox(
  WidgetTester tester, {
  Size size = const Size(390, 844),
  DemoMailbox? mailbox,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    FlutterHtmlDemoApp(mailbox: mailbox ?? bundledMailbox),
  );
  await tester.pumpAndSettle();
}

Finder inboxSubject(String subject) => find.byWidgetPredicate(
  (widget) =>
      widget is ListTile &&
      widget.title is Text &&
      (widget.title as Text).data?.contains(subject) == true,
);

Future<void> openMessage(WidgetTester tester, String subject) async {
  final row = inboxSubject(subject);
  await tester.scrollUntilVisible(
    row,
    170,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
  await tester.tap(row.first);
  await tester.pumpAndSettle();
}

Future<void> menuAction(WidgetTester tester, String label) async {
  await tester.tap(find.byTooltip('Message actions'));
  await tester.pumpAndSettle();
  await tester.tap(find.text(label).last);
  await tester.pumpAndSettle();
}
