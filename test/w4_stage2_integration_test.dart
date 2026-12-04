// Cross-lane contracts of wave 4, stage 2: the controller, quoted text and
// plain-text bodies, and asynchronous preparation working together.
import 'package:flutter/material.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

const _quote =
    '<div class="gmail_quote"><div class="gmail_attr">On Mon, 3 Mar 2025 at '
    '10:00, Ann &lt;ann@example.com&gt; wrote:</div><blockquote '
    'class="gmail_quote">Lunch on Friday?</blockquote></div>';

const _reply = '<div>Thanks, see you then.</div>$_quote';

const _folding = HtmlRenderConfig(quotedText: HtmlQuotedTextConfig());

Widget _app(Widget view) => MaterialApp(
  home: Scaffold(
    body: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 400, child: SingleChildScrollView(child: view)),
    ),
  ),
);

Future<HtmlFindResult> _find(
  WidgetTester tester,
  HtmlEmailController controller,
  String query,
) async {
  final result = controller.find(query);
  await tester.pump();
  return result;
}

void main() {
  late HtmlEmailController controller;

  setUp(() => controller = HtmlEmailController());
  tearDown(() => controller.dispose());

  group('the controller and quoted text', () {
    testWidgets('the controller\'s quoted-text controller drives the folds', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          HtmlEmailView(html: _reply, config: _folding, controller: controller),
        ),
      );
      await tester.pump();
      final quotes = controller.quotedText;
      expect(quotes.sections, hasLength(1));
      expect(quotes.hasCollapsedSections, isTrue);
      expect((await _find(tester, controller, 'Friday')).matchCount, 0);

      quotes.expandAll();
      await tester.pump();
      await tester.pump();
      expect(quotes.isExpanded(quotes.sections.single), isTrue);
      expect((await _find(tester, controller, 'Friday')).matchCount, 1);
    });

    testWidgets('a view\'s quotedTextController takes precedence', (
      tester,
    ) async {
      final own = HtmlQuotedTextController();
      addTearDown(own.dispose);
      await tester.pumpWidget(
        _app(
          HtmlEmailView(
            html: _reply,
            config: _folding,
            controller: controller,
            quotedTextController: own,
          ),
        ),
      );
      await tester.pump();
      expect(own.sections, hasLength(1));
      expect(controller.quotedText.sections, isEmpty);

      // Dropping the view's own controller hands the sections to the
      // controller's, without a message build.
      final builds = HtmlEmailView.debugDocumentBuildCount;
      await tester.pumpWidget(
        _app(
          HtmlEmailView(html: _reply, config: _folding, controller: controller),
        ),
      );
      await tester.pump();
      expect(controller.quotedText.sections, hasLength(1));
      expect(HtmlEmailView.debugDocumentBuildCount, builds);
    });

    testWidgets('finds skip the toggle\'s label', (tester) async {
      await tester.pumpWidget(
        _app(
          HtmlEmailView(
            html: _reply,
            config: HtmlRenderConfig(
              quotedText: HtmlQuotedTextConfig(
                toggleBuilder: (context, info) => GestureDetector(
                  onTap: info.onToggle,
                  child: const Text('Show trimmed content'),
                ),
              ),
            ),
            controller: controller,
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Show trimmed content'), findsOneWidget);
      expect((await _find(tester, controller, 'trimmed')).matchCount, 0);
      expect((await _find(tester, controller, 'Thanks')).matchCount, 1);
    });
  });

  group('the controller and plain-text bodies', () {
    testWidgets('find, plain text and a new message', (tester) async {
      const first = 'Hello Ann,\n\nthe report is attached.\n\nBob';
      await tester.pumpWidget(
        _app(HtmlEmailView.plainText(first, controller: controller)),
      );
      await tester.pump();
      expect(controller.isAttached, isTrue);
      expect(controller.plainText, first);
      final result = await _find(tester, controller, 'report');
      expect(result.matchCount, 1);

      var notified = 0;
      controller.addListener(() => notified++);
      const second = 'Another message without the word.';
      await tester.pumpWidget(
        _app(HtmlEmailView.plainText(second, controller: controller)),
      );
      await tester.pump();
      expect(controller.findResult, HtmlFindResult.none);
      expect(controller.plainText, second);
      expect(notified, greaterThan(0));

      // A new format is a new message too.
      notified = 0;
      await tester.pumpWidget(
        _app(
          HtmlEmailView.plainText(
            second,
            format: HtmlPlainTextFormat.flowed,
            controller: controller,
          ),
        ),
      );
      await tester.pump();
      expect(notified, greaterThan(0));
    });

    testWidgets('a quoted plain-text reply folds through the controller', (
      tester,
    ) async {
      const text =
          'Sounds good.\n\nOn Mon, Ann <ann@example.com> wrote:\n'
          '> Lunch on Friday?\n';
      await tester.pumpWidget(
        _app(
          HtmlEmailView.plainText(
            text,
            config: _folding,
            controller: controller,
          ),
        ),
      );
      await tester.pump();
      expect(controller.quotedText.sections, isNotEmpty);
      expect((await _find(tester, controller, 'Friday')).matchCount, 0);
      controller.quotedText.expandAll();
      await tester.pump();
      await tester.pump();
      expect((await _find(tester, controller, 'Friday')).matchCount, 1);
    });
  });
}
