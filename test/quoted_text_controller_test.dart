import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

const _quote =
    '<div class="gmail_quote"><div class="gmail_attr">On Mon, 3 Mar 2025 at '
    '10:00, Ann &lt;ann@example.com&gt; wrote:</div><blockquote '
    'class="gmail_quote">Lunch on Friday?</blockquote></div>';

const _reply =
    '<style>@media (max-width: 300px) { .reply { font-size: 12px } }</style>'
    '<div class="reply">Thanks, see you then.</div>$_quote';

/// Two quotes, both folded in `all` mode.
const _twoQuotes =
    '<div>Before</div><blockquote type="cite">First quote</blockquote>'
    '<div>Between</div><blockquote type="cite">Second quote</blockquote>';

const _all = HtmlRenderConfig(
  quotedText: HtmlQuotedTextConfig(collapse: HtmlQuoteCollapse.all),
);

Widget _app(
  Widget view, {
  double width = 400,
  Brightness brightness = Brightness.light,
}) => MaterialApp(
  theme: ThemeData(brightness: brightness),
  themeAnimationDuration: Duration.zero,
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(platformBrightness: brightness),
    child: child!,
  ),
  home: Scaffold(
    body: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: width,
        child: SingleChildScrollView(child: view),
      ),
    ),
  ),
);

List<String> _texts(WidgetTester tester) => [
  for (final paragraph in {
    for (final object in tester.allRenderObjects)
      if (object is RenderParagraph) object,
  })
    paragraph.text.toPlainText(),
];

Finder get _toggles => find.byType(HtmlQuoteToggle);

Future<void> _expandFirst(WidgetTester tester) async {
  await tester.tap(_toggles.first);
  await tester.pump();
  await tester.pump();
}

void main() {
  group('expansion survives rebuilds of the same message', () {
    testWidgets('a configuration change, a resize across @media and a '
        'brightness change keep the section expanded', (tester) async {
      Future<void> show({
        Color? linkColor,
        double width = 400,
        Brightness brightness = Brightness.light,
      }) async {
        await tester.pumpWidget(
          _app(
            HtmlEmailView(
              html: _reply,
              config: HtmlRenderConfig(
                linkColor: linkColor,
                quotedText: const HtmlQuotedTextConfig(),
              ),
            ),
            width: width,
            brightness: brightness,
          ),
        );
        await tester.pump();
      }

      await show();
      await _expandFirst(tester);
      expect(_texts(tester), contains('Lunch on Friday?'));
      var builds = HtmlEmailView.debugDocumentBuildCount;
      await show(linkColor: const Color(0xff006600));
      expect(HtmlEmailView.debugDocumentBuildCount - builds, 1);
      expect(_texts(tester), contains('Lunch on Friday?'));
      builds = HtmlEmailView.debugDocumentBuildCount;
      await show(linkColor: const Color(0xff006600), width: 250);
      expect(HtmlEmailView.debugDocumentBuildCount - builds, 1);
      expect(_texts(tester), contains('Lunch on Friday?'));
      builds = HtmlEmailView.debugDocumentBuildCount;
      await show(
        linkColor: const Color(0xff006600),
        width: 250,
        brightness: Brightness.dark,
      );
      expect(HtmlEmailView.debugDocumentBuildCount - builds, 1);
      expect(_texts(tester), contains('Lunch on Friday?'));
      expect(
        tester.getSemantics(_toggles).label,
        'Hide quoted text',
        reason: 'the toggle shows the expanded state',
      );
    });

    testWidgets('a new message folds again with the view\'s own controller', (
      tester,
    ) async {
      const config = HtmlRenderConfig(quotedText: HtmlQuotedTextConfig());
      await tester.pumpWidget(
        _app(const HtmlEmailView(html: _reply, config: config)),
      );
      await tester.pump();
      await _expandFirst(tester);
      expect(_texts(tester), contains('Lunch on Friday?'));
      await tester.pumpWidget(
        _app(
          const HtmlEmailView(
            html: '<div>Another reply.</div>$_quote',
            config: config,
          ),
        ),
      );
      await tester.pump();
      expect(_texts(tester), ['Another reply.']);
      expect(_toggles, findsOneWidget);
    });
  });

  group('a host controller', () {
    testWidgets('lists the sections after a frame and expands or collapses '
        'them all', (tester) async {
      final controller = HtmlQuotedTextController();
      addTearDown(controller.dispose);
      expect(controller.sections, isEmpty);
      expect(controller.hasCollapsedSections, isFalse);
      await tester.pumpWidget(
        _app(
          HtmlEmailView(
            html: _twoQuotes,
            config: _all,
            quotedTextController: controller,
          ),
        ),
      );
      // Published by a post-frame callback of the frame that built it.
      expect(controller.sections, hasLength(2));
      expect(
        () => controller.sections.add(controller.sections.first),
        throwsUnsupportedError,
      );
      expect(controller.hasCollapsedSections, isTrue);
      expect(_texts(tester), ['Before', 'Between']);

      controller.expandAll();
      await tester.pump();
      await tester.pump();
      expect(_texts(tester), [
        'Before',
        'First quote',
        'Between',
        'Second quote',
      ]);
      expect(controller.hasCollapsedSections, isFalse);
      expect(controller.sections.every(controller.isExpanded), isTrue);

      controller.collapseAll();
      await tester.pump();
      expect(_texts(tester), ['Before', 'Between']);

      final second = controller.sections.last;
      controller.expand(second);
      await tester.pump();
      expect(_texts(tester), ['Before', 'Between', 'Second quote']);
      expect(controller.isExpanded(second), isTrue);
      expect(controller.isExpanded(controller.sections.first), isFalse);
      controller.toggle(second);
      await tester.pump();
      expect(_texts(tester), ['Before', 'Between']);
      controller.toggle(second);
      controller.collapse(second);
      await tester.pump();
      expect(_texts(tester), ['Before', 'Between']);
    });

    testWidgets('notifies once per change, synchronously', (tester) async {
      final controller = HtmlQuotedTextController();
      addTearDown(controller.dispose);
      var notifications = 0;
      controller.addListener(() => notifications++);
      await tester.pumpWidget(
        _app(
          HtmlEmailView(
            html: _twoQuotes,
            config: _all,
            quotedTextController: controller,
          ),
        ),
      );
      await tester.pump();
      expect(notifications, 1, reason: 'the sections were published');
      // A rebuild with the same sections publishes nothing new.
      await tester.pumpWidget(
        _app(
          HtmlEmailView(
            html: _twoQuotes,
            config: _all.copyWith(linkColor: const Color(0xff123456)),
            quotedTextController: controller,
          ),
        ),
      );
      await tester.pump();
      expect(notifications, 1);
      final first = controller.sections.first;
      controller.expand(first);
      expect(notifications, 2);
      controller.expand(first);
      expect(notifications, 2, reason: 'already expanded');
      controller.collapse(first);
      expect(notifications, 3);
      controller.collapseAll();
      expect(notifications, 3, reason: 'nothing was expanded');
      controller.expandAll();
      expect(notifications, 4);
      controller.expandAll();
      expect(notifications, 4);
      await tester.pump();
      await tester.pump();
    });

    testWidgets('a new controller instance takes effect without building '
        'the message again', (tester) async {
      final first = HtmlQuotedTextController();
      final second = HtmlQuotedTextController();
      addTearDown(first.dispose);
      addTearDown(second.dispose);
      Future<void> show(HtmlQuotedTextController controller) async {
        await tester.pumpWidget(
          _app(
            HtmlEmailView(
              html: _twoQuotes,
              config: _all,
              quotedTextController: controller,
            ),
          ),
        );
        await tester.pump();
      }

      await show(first);
      first.expandAll();
      await tester.pump();
      await tester.pump();
      expect(_texts(tester), contains('First quote'));
      final builds = HtmlEmailView.debugDocumentBuildCount;
      await show(second);
      expect(HtmlEmailView.debugDocumentBuildCount, builds);
      expect(_texts(tester), ['Before', 'Between']);
      expect(second.sections, hasLength(2));
      second.expand(second.sections.last);
      await tester.pump();
      expect(_texts(tester), ['Before', 'Between', 'Second quote']);
      expect(HtmlEmailView.debugDocumentBuildCount, builds);
    });

    testWidgets('keeps its state for the same document in another view and '
        'drops it for another document', (tester) async {
      final controller = HtmlQuotedTextController();
      addTearDown(controller.dispose);
      final document = HtmlEmailParser().parse(_twoQuotes);
      Widget view(Key key, ParsedEmail document) => HtmlEmailView.document(
        key: key,
        document: document,
        config: _all,
        quotedTextController: controller,
      );
      await tester.pumpWidget(_app(view(const ValueKey(1), document)));
      await tester.pump();
      controller.expand(controller.sections.first);
      await tester.pump();
      await tester.pump();
      expect(_texts(tester), contains('First quote'));
      // Another view of the same document.
      await tester.pumpWidget(_app(view(const ValueKey(2), document)));
      await tester.pump();
      await tester.pump();
      expect(_texts(tester), contains('First quote'));
      // Another document: the old state is dropped.
      await tester.pumpWidget(
        _app(view(const ValueKey(3), HtmlEmailParser().parse(_twoQuotes))),
      );
      await tester.pump();
      await tester.pump();
      expect(_texts(tester), ['Before', 'Between']);
      expect(controller.hasCollapsedSections, isTrue);
    });

    testWidgets('lists nothing for a new message without sections', (
      tester,
    ) async {
      final controller = HtmlQuotedTextController();
      addTearDown(controller.dispose);
      Future<void> show(String html) async {
        await tester.pumpWidget(
          _app(
            HtmlEmailView(
              html: html,
              config: _all,
              quotedTextController: controller,
            ),
          ),
        );
        await tester.pump();
      }

      await show(_twoQuotes);
      controller.expandAll();
      await tester.pump();
      expect(controller.sections, hasLength(2));
      await show('<div>No quotes here.</div>');
      expect(controller.sections, isEmpty);
      expect(controller.hasCollapsedSections, isFalse);
      // A message over a parse limit renders nothing to fold either.
      await show(_twoQuotes);
      expect(controller.sections, hasLength(2));
      expect(controller.hasCollapsedSections, isTrue);
      await tester.pumpWidget(
        _app(
          HtmlEmailView(
            html: _twoQuotes * 2,
            config: _all.copyWith(maxHtmlCharacters: 100),
            quotedTextController: controller,
          ),
        ),
      );
      await tester.pump();
      expect(controller.sections, isEmpty);
    });

    testWidgets('is not used after the view is disposed', (tester) async {
      final controller = HtmlQuotedTextController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _app(
          HtmlEmailView(
            html: _twoQuotes,
            config: _all,
            quotedTextController: controller,
          ),
        ),
      );
      await tester.pump();
      expect(controller.sections, hasLength(2));
      await tester.pumpWidget(_app(const SizedBox()));
      await tester.pump();
      // ignore: invalid_use_of_protected_member
      expect(controller.hasListeners, isFalse);
      controller.expandAll();
      controller.collapseAll();
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    test('without a message it has no sections', () {
      final controller = HtmlQuotedTextController();
      const section = HtmlQuotedSection(
        detector: 'gmail',
        range: HtmlDomRange(HtmlDomBoundary([0], 0), HtmlDomBoundary([0], 1)),
      );
      expect(controller.isExpanded(section), isFalse);
      controller.expand(section);
      expect(controller.isExpanded(section), isFalse);
      expect(controller.hasCollapsedSections, isFalse);
      controller.dispose();
    });
  });
}
