@TestOn('browser')
@Tags(['web'])
library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

const _html =
    '<p>Message <a href="https://mail.example.test/link">link</a></p>';
final _longHtml = '<p>Repeated text</p>' * 5000;

void main() {
  test('prepareHtmlEmail runs on the calling isolate on the web', () async {
    final prepared = await prepareHtmlEmail(_html);
    expect(prepared.stats.backgroundIsolate, isFalse);
    expect(
      prepared.email.root.outerHtml,
      prepareHtmlEmailSync(_html).email.root.outerHtml,
    );
  });

  test('analyze: true equals analyzeParsedEmail', () async {
    final prepared = await prepareHtmlEmail(_html, analyze: true);
    expect(prepared.analysis, analyzeParsedEmail(prepared.email));
  });

  test('cancelling fails with HtmlPreparationCancelledException', () async {
    final cancelled = HtmlPreparationCancelToken()..cancel();
    await expectLater(
      prepareHtmlEmail(_html, cancelToken: cancelled),
      throwsA(isA<HtmlPreparationCancelledException>()),
    );

    final inProgress = HtmlPreparationCancelToken();
    final completion = expectLater(
      prepareHtmlEmail(_longHtml, cancelToken: inProgress),
      throwsA(isA<HtmlPreparationCancelledException>()),
    );
    await Future<void>.delayed(Duration.zero);
    inProgress.cancel();
    await completion;
  });

  test('a job past its timeout fails with preparationTime', () async {
    await expectLater(
      prepareHtmlEmail(_longHtml, timeout: const Duration(microseconds: 1)),
      throwsA(
        isA<HtmlContentLimitException>().having(
          (error) => error.limit,
          'limit',
          HtmlContentLimit.preparationTime,
        ),
      ),
    );
  });

  test(
    'analyzeHtmlEmailInIsolate completes on the web and equals analyzeHtmlEmail',
    () async {
      expect(await analyzeHtmlEmailInIsolate(_html), analyzeHtmlEmail(_html));
    },
  );

  testWidgets(
    'HtmlEmailView.future shows the placeholder, then the prepared message',
    (tester) async {
      final completer = Completer<PreparedHtmlEmail>();
      await tester.pumpWidget(
        MaterialApp(
          home: HtmlEmailView.future(
            future: completer.future,
            placeholderBuilder: (_) => const Text('Preparing'),
          ),
        ),
      );
      expect(find.text('Preparing'), findsOneWidget);
      completer.complete(prepareHtmlEmailSync('<p>Arrived</p>'));
      await tester.pump();
      expect(find.text('Preparing'), findsNothing);
      expect(find.text('Arrived'), findsOneWidget);
    },
  );

  testWidgets(
    'HtmlRenderConfig.preparation prepares a long message in phases',
    (tester) async {
      final html = '<p>Prepared document</p>${'<p>Filler paragraph</p>' * 20}';
      await tester.pumpWidget(
        MaterialApp(
          home: SingleChildScrollView(
            child: HtmlEmailView(
              html: html,
              config: HtmlRenderConfig(
                preparation: HtmlPreparationConfig(
                  minCharacters: 64,
                  placeholderBuilder: (_) => const Text('Preparing'),
                ),
              ),
            ),
          ),
        ),
      );
      expect(find.text('Preparing'), findsOneWidget);
      // Each web preparation phase yields to an event-loop turn before
      // scheduling the next one. A quiet frame can precede completion.
      for (
        var frame = 0;
        frame < 20 && find.text('Preparing').evaluate().isNotEmpty;
        frame++
      ) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(find.text('Preparing'), findsNothing);
      expect(find.text('Prepared document'), findsOneWidget);
    },
  );
}
