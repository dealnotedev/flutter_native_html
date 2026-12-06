import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/html_geometry.dart';

Widget _host(Widget view) => MaterialApp(
  home: Material(child: SingleChildScrollView(child: view)),
);

PreparedHtmlEmail _prepared(String html) => prepareHtmlEmailSync(html);

Widget _placeholder(BuildContext context) => const Text('Loading message');

/// A failed future, marked handled until the view listens to it (pumping
/// may run microtasks first).
Future<PreparedHtmlEmail> _failing(Object error) =>
    Future<PreparedHtmlEmail>.error(error)..ignore();

void main() {
  testWidgets('a prepared message renders like the html view', (tester) async {
    const html =
        '<style>p { margin: 0 0 10px } .b { font-weight: bold }</style>'
        '<p>One <span class="b">two</span></p><blockquote><p>Three</p>'
        '</blockquote>';
    await tester.pumpWidget(_host(const HtmlEmailView(html: html)));
    final reference = geometryOf(tester, find.byType(HtmlEmailView));
    await tester.pumpWidget(
      _host(HtmlEmailView.prepared(prepared: _prepared(html))),
    );
    expect(geometryOf(tester, find.byType(HtmlEmailView)), reference);
    // The same prepared message in two views at once.
    final shared = _prepared(html);
    await tester.pumpWidget(
      _host(
        Column(
          children: [
            HtmlEmailView.prepared(prepared: shared),
            HtmlEmailView.prepared(prepared: shared),
          ],
        ),
      ),
    );
    expect(find.textContaining('One'), findsNWidgets(2));
  });

  testWidgets('a pending future shows the placeholder without wrappers, then '
      'the message', (tester) async {
    final completer = Completer<PreparedHtmlEmail>();
    await tester.pumpWidget(
      _host(
        HtmlEmailView.future(
          future: completer.future,
          config: const HtmlRenderConfig(
            zoom: HtmlZoomConfig(),
            fallbackHorizontalPadding: 16,
          ),
          placeholderBuilder: _placeholder,
        ),
      ),
    );
    expect(find.text('Loading message'), findsOneWidget);
    expect(find.byType(HtmlEmailZoom), findsNothing);
    expect(find.byType(SelectableRegion), findsNothing);
    completer.complete(_prepared('<p>Arrived</p>'));
    await tester.pump();
    expect(find.text('Loading message'), findsNothing);
    expect(find.textContaining('Arrived'), findsOneWidget);
    expect(find.byType(HtmlEmailZoom), findsOneWidget);
  });

  testWidgets('without a placeholder builder nothing is shown', (tester) async {
    final completer = Completer<PreparedHtmlEmail>();
    await tester.pumpWidget(
      _host(HtmlEmailView.future(future: completer.future)),
    );
    expect(tester.getSize(find.byType(HtmlEmailView)), const Size(800, 0));
  });

  testWidgets('a SynchronousFuture renders in the first frame', (tester) async {
    await tester.pumpWidget(
      _host(
        HtmlEmailView.future(
          future: SynchronousFuture(_prepared('<p>At once</p>')),
          placeholderBuilder: _placeholder,
        ),
      ),
    );
    expect(find.textContaining('At once'), findsOneWidget);
    expect(find.text('Loading message'), findsNothing);
  });

  testWidgets('futures compare by identity; a new one shows the placeholder '
      'and a superseded result is ignored', (tester) async {
    final first = Completer<PreparedHtmlEmail>();
    final firstFuture = first.future;
    Widget view(Future<PreparedHtmlEmail> future) => _host(
      HtmlEmailView.future(future: future, placeholderBuilder: _placeholder),
    );
    await tester.pumpWidget(view(firstFuture));
    first.complete(_prepared('<p>First message</p>'));
    await tester.pump();
    final builds = HtmlEmailView.debugDocumentBuildCount;
    // The same future again: nothing is built again.
    await tester.pumpWidget(view(firstFuture));
    expect(HtmlEmailView.debugDocumentBuildCount, builds);
    expect(find.textContaining('First message'), findsOneWidget);

    final second = Completer<PreparedHtmlEmail>();
    final third = Completer<PreparedHtmlEmail>();
    await tester.pumpWidget(view(second.future));
    // Never the previous message.
    expect(find.textContaining('First message'), findsNothing);
    expect(find.text('Loading message'), findsOneWidget);
    await tester.pumpWidget(view(third.future));
    third.complete(_prepared('<p>Third message</p>'));
    await tester.pump();
    second.complete(_prepared('<p>Second message</p>'));
    await tester.pump();
    expect(find.textContaining('Third message'), findsOneWidget);
    expect(find.textContaining('Second message'), findsNothing);
  });

  group('errors', () {
    late List<Object> reported;
    late HtmlRenderConfig config;
    setUp(() {
      reported = [];
      config = HtmlRenderConfig(
        onError: (error, _) => reported.add(error),
        errorBuilder: (context, error, plainText) =>
            Text('error ${error.runtimeType} [$plainText]'),
      );
    });

    testWidgets('a content limit shows the limit notice', (tester) async {
      const exception = HtmlContentLimitException(
        HtmlContentLimit.preparationTime,
        observed: 12000,
        allowed: 10000,
      );
      await tester.pumpWidget(
        _host(
          HtmlEmailView.future(
            future: _failing(exception),
            config: config.copyWith(contentLimitMessage: 'Too slow'),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Too slow'), findsOneWidget);
      expect(reported, [exception]);
      final limits = <HtmlContentLimitException>[];
      await tester.pumpWidget(
        _host(
          HtmlEmailView.future(
            future: _failing(exception),
            config: config.copyWith(
              contentLimitBuilder: (context, error) {
                limits.add(error);
                return const Text('custom limit');
              },
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('custom limit'), findsOneWidget);
      expect(limits, [exception]);
    });

    testWidgets('an HtmlPreparationException shows its error and plain '
        'text', (tester) async {
      final failure = HtmlPreparationException(
        StateError('broken'),
        'Plain words',
      );
      await tester.pumpWidget(
        _host(HtmlEmailView.future(future: _failing(failure), config: config)),
      );
      await tester.pump();
      expect(find.text('error StateError [Plain words]'), findsOneWidget);
      expect(reported, [failure]);
      // Without an error builder: the plain text.
      await tester.pumpWidget(
        _host(
          HtmlEmailView.future(
            future: _failing(failure),
            config: config.copyWith(clearErrorBuilder: true),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Plain words'), findsOneWidget);
    });

    testWidgets('a cancellation keeps the placeholder and reports nothing', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          HtmlEmailView.future(
            future: _failing(const HtmlPreparationCancelledException()),
            config: config,
            placeholderBuilder: _placeholder,
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Loading message'), findsOneWidget);
      expect(reported, isEmpty);
    });

    testWidgets('any other error goes to onError and the error builder', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          HtmlEmailView.future(
            future: _failing(const FormatException('odd')),
            config: config,
          ),
        ),
      );
      await tester.pump();
      expect(find.text('error FormatException []'), findsOneWidget);
      expect(reported.single, isA<FormatException>());
    });
  });

  testWidgets('a completion after dispose is ignored', (tester) async {
    final completer = Completer<PreparedHtmlEmail>();
    await tester.pumpWidget(
      _host(HtmlEmailView.future(future: completer.future)),
    );
    await tester.pumpWidget(const SizedBox());
    completer.complete(_prepared('<p>Late</p>'));
    await tester.pump();
    expect(tester.takeException(), isNull);
    final failed = Completer<PreparedHtmlEmail>();
    await tester.pumpWidget(_host(HtmlEmailView.future(future: failed.future)));
    await tester.pumpWidget(const SizedBox());
    failed.completeError(StateError('late failure'));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('a new message resets the zoom and reports its colour '
      'decision again', (tester) async {
    final decisions = <HtmlEmailColorDecision>[];
    final config = HtmlRenderConfig(
      zoom: const HtmlZoomConfig(),
      onColorDecision: decisions.add,
    );
    Widget view(PreparedHtmlEmail prepared) => MaterialApp(
      home: Material(
        child: HtmlEmailView.prepared(prepared: prepared, config: config),
      ),
    );
    await tester.pumpWidget(
      view(_prepared('<p>First paragraph of the message</p>')),
    );
    await tester.pump();
    expect(decisions, hasLength(1));
    final at = tester.getCenter(find.textContaining('First paragraph'));
    await tester.tapAt(at);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tapAt(at);
    await tester.pumpAndSettle();
    final zoomed = find.textContaining('First paragraph');
    expect(
      tester.getRect(zoomed).width,
      greaterThan(tester.renderObject<RenderBox>(zoomed).size.width + 1),
    );

    await tester.pumpWidget(view(_prepared('<p>Second message</p>')));
    await tester.pumpAndSettle();
    final text = find.textContaining('Second message');
    expect(
      tester.getRect(text).width,
      closeTo(tester.renderObject<RenderBox>(text).size.width, 0.5),
    );
    // The same decision, reported again for the new message.
    expect(decisions, hasLength(2));
    expect(decisions[1], decisions[0]);
  });
}
