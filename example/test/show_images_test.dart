import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html_example/demo/demo_mailbox.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html_email_renderer_mime/html_email_renderer_mime.dart';

import 'support/demo_harness.dart';

void main() {
  demoWidgetTest('consent loads bundled images without remounting the reader', (
    tester,
  ) async {
    await pumpMailbox(tester);
    await openMessage(tester, 'December newsletter');
    expect(
      find.text('Images are hidden to protect your privacy'),
      findsOneWidget,
    );
    expect(find.textContaining('Always for'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('message-color-mode')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Original').last);
    await tester.pumpAndSettle();
    final view = find.byType(HtmlEmailView);
    final initial = tester.state(view);
    final controller = tester.widget<HtmlEmailView>(view).controller!;
    final builds = HtmlEmailView.debugDocumentBuildCount;
    await tester.tap(find.text('Show images'));
    await tester.pumpAndSettle();
    expect(controller.remoteImagesLoaded, isTrue);
    expect(identical(initial, tester.state(view)), isTrue);
    expect(HtmlEmailView.debugDocumentBuildCount, builds);
    expect(find.text('1 tracking images blocked'), findsOneWidget);
  });

  demoWidgetTest('opened files never offer trust for an unverified sender', (
    tester,
  ) async {
    final opened = DemoMailboxEntry.fromMime(
      MimeEmail.fromBodies(
        subject: 'Unverified file',
        html:
            '<p>An opened file.</p><img src="https://example.test/remote.png" width="80" height="30">',
      ),
      openedFile: 'unverified.html',
    );
    await pumpMailbox(tester, mailbox: bundledMailbox.withOpenedFile(opened));
    await openMessage(tester, 'Unverified file');
    expect(find.text('Show images'), findsOneWidget);
    expect(find.textContaining('Always for'), findsNothing);
  });
}
