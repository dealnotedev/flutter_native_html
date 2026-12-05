import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/preparation/preparation_worker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/dom.dart' as dom;

import 'support/html_geometry.dart';

PreparationScheduler get _scheduler => PreparationScheduler.instance;

/// Counts the sanitizations on this isolate (a worker counts its own copy).
class _CountingSanitizer extends HtmlSanitizer {
  _CountingSanitizer();

  // A sanitizer is immutable: the count lives in a mutable holder.
  final _count = [0];

  int get calls => _count[0];

  @override
  dom.Element sanitize(dom.Element root) {
    _count[0]++;
    return super.sanitize(root);
  }
}

Widget _host(Widget view) => MaterialApp(
  home: Material(child: SingleChildScrollView(child: view)),
);

Widget _placeholder(BuildContext context) => const Text('Preparing');

/// Background preparation for messages of at least 64 characters.
const _preparation = HtmlPreparationConfig(
  minCharacters: 64,
  placeholderBuilder: _placeholder,
);

String _message(String words, {int rows = 1}) =>
    '<style>p { margin: 0 0 6px } .lead { font-size: 18px }</style>'
    '<p class="lead">$words</p>${'<p>Row of filler text.</p>' * rows}';

/// Lets the background jobs finish (real time) and the view rebuild (fake
/// time).
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 500; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump();
    if (_scheduler.debugActiveJobs == 0 && _scheduler.debugQueuedJobs == 0) {
      await tester.pump();
      return;
    }
  }
  fail('the background jobs did not finish');
}

void main() {
  group('values', () {
    test('HtmlPreparationConfig compares by value, its placeholder by '
        'presence', () {
      Widget other(BuildContext context) => const SizedBox();
      expect(const HtmlPreparationConfig(), const HtmlPreparationConfig());
      expect(
        const HtmlPreparationConfig().hashCode,
        const HtmlPreparationConfig().hashCode,
      );
      expect(
        const HtmlPreparationConfig().timeout,
        HtmlPreparationConfig.defaultTimeout,
      );
      expect(const HtmlPreparationConfig().minCharacters, 32 * 1024);
      for (final different in [
        const HtmlPreparationConfig(timeout: null),
        const HtmlPreparationConfig(timeout: Duration(seconds: 1)),
        const HtmlPreparationConfig(minCharacters: 10),
        const HtmlPreparationConfig(placeholderBuilder: _placeholder),
      ]) {
        expect(different, isNot(const HtmlPreparationConfig()));
      }
      expect(
        const HtmlPreparationConfig(placeholderBuilder: _placeholder),
        HtmlPreparationConfig(placeholderBuilder: other),
      );
      expect(
        const HtmlPreparationConfig(placeholderBuilder: _placeholder).hashCode,
        HtmlPreparationConfig(placeholderBuilder: other).hashCode,
      );
      expect(_preparation.toString(), contains('minCharacters: 64'));
    });

    test('HtmlRenderConfig.preparation takes part in ==, hashCode and '
        'copyWith', () {
      const plain = HtmlRenderConfig();
      expect(plain.preparation, isNull);
      final prepared = plain.copyWith(preparation: _preparation);
      expect(prepared.preparation, _preparation);
      expect(prepared, isNot(plain));
      expect(prepared, const HtmlRenderConfig(preparation: _preparation));
      expect(
        prepared.hashCode,
        const HtmlRenderConfig(preparation: _preparation).hashCode,
      );
      // Unchanged unless given; cleared with the flag.
      expect(prepared.copyWith(baseFontSize: 15).preparation, _preparation);
      expect(prepared.copyWith(clearPreparation: true).preparation, isNull);
      expect(prepared.copyWith(clearPreparation: true), plain);
    });
  });

  testWidgets('a long message shows the placeholder, then renders as the '
      'synchronous view would', (tester) async {
    final html = _message('Background message', rows: 5);
    await tester.pumpWidget(_host(HtmlEmailView(html: html)));
    final reference = geometryOf(tester, find.byType(HtmlEmailView));

    await tester.pumpWidget(
      _host(
        HtmlEmailView(
          key: const ValueKey('background'),
          html: html,
          config: const HtmlRenderConfig(preparation: _preparation),
        ),
      ),
    );
    expect(find.text('Preparing'), findsOneWidget);
    expect(find.textContaining('Background message'), findsNothing);
    await _settle(tester);
    expect(find.text('Preparing'), findsNothing);
    expect(geometryOf(tester, find.byType(HtmlEmailView)), reference);
    // Prepared with the view's width and appearance: the first build
    // adopted the cascade.
    expect(HtmlEmailView.debugLastResolverStats!.selectorMatches, 0);
  });

  testWidgets('shorter messages and over-limit lengths are handled '
      'synchronously, without a placeholder frame', (tester) async {
    await tester.pumpWidget(
      _host(
        const HtmlEmailView(
          html: '<p>Short</p>',
          config: HtmlRenderConfig(preparation: _preparation),
        ),
      ),
    );
    expect(find.textContaining('Short'), findsOneWidget);
    expect(find.text('Preparing'), findsNothing);
    expect(_scheduler.debugActiveJobs, 0);

    await tester.pumpWidget(
      _host(
        HtmlEmailView(
          html: _message('Too long', rows: 20),
          config: const HtmlRenderConfig(
            preparation: _preparation,
            maxHtmlCharacters: 100,
            maxDataUriCharacters: 0,
            contentLimitMessage: 'Over the limit',
          ),
        ),
      ),
    );
    expect(find.text('Over the limit'), findsOneWidget);
    expect(find.text('Preparing'), findsNothing);
    expect(_scheduler.debugActiveJobs, 0);
  });

  testWidgets('a new message cancels the running job', (tester) async {
    final slow = _message('Slow message', rows: 20000);
    const config = HtmlRenderConfig(
      preparation: _preparation,
      maxDomNodes: 400000,
    );
    await tester.pumpWidget(_host(HtmlEmailView(html: slow, config: config)));
    expect(find.text('Preparing'), findsOneWidget);
    expect(_scheduler.debugActiveJobs, 1);
    await tester.pumpWidget(
      _host(
        HtmlEmailView(
          html: _message('Second message', rows: 3),
          config: config,
        ),
      ),
    );
    // The new message shows the placeholder, never the old one.
    expect(find.text('Preparing'), findsOneWidget);
    await _settle(tester);
    expect(find.textContaining('Second message'), findsOneWidget);
    expect(find.textContaining('Slow message'), findsNothing);
  });

  testWidgets('a parse setting change restarts the job; another change '
      'does not', (tester) async {
    final html = _message('Restarted', rows: 3);
    var config = const HtmlRenderConfig(preparation: _preparation);
    await tester.pumpWidget(_host(HtmlEmailView(html: html, config: config)));
    await _settle(tester);
    expect(find.textContaining('Restarted'), findsOneWidget);
    // A styling change rebuilds the message without preparing it again.
    config = config.copyWith(baseFontSize: 16);
    await tester.pumpWidget(_host(HtmlEmailView(html: html, config: config)));
    expect(find.text('Preparing'), findsNothing);
    expect(_scheduler.debugActiveJobs, 0);
    // The sanitizer decides the DOM: prepared again.
    config = config.copyWith(
      sanitizer: const HtmlSanitizer(allowDataUriImages: false),
    );
    await tester.pumpWidget(_host(HtmlEmailView(html: html, config: config)));
    expect(find.text('Preparing'), findsOneWidget);
    await _settle(tester);
    expect(find.textContaining('Restarted'), findsOneWidget);
  });

  testWidgets('turning the preparation on or off for the message shown '
      'parses nothing again', (tester) async {
    final sanitizer = _CountingSanitizer();
    final html = _message('Toggled', rows: 3);
    final plain = HtmlRenderConfig(sanitizer: sanitizer);
    final prepared = plain.copyWith(preparation: _preparation);
    await tester.pumpWidget(_host(HtmlEmailView(html: html, config: plain)));
    expect(sanitizer.calls, 1);
    // On: the message parsed in the frame stays, without a job.
    await tester.pumpWidget(_host(HtmlEmailView(html: html, config: prepared)));
    expect(find.text('Preparing'), findsNothing);
    expect(find.textContaining('Toggled'), findsOneWidget);
    expect(_scheduler.debugActiveJobs + _scheduler.debugQueuedJobs, 0);
    expect(sanitizer.calls, 1);

    // A message prepared in the background stays when it is turned off.
    final next = _message('Prepared first', rows: 3);
    await tester.pumpWidget(_host(HtmlEmailView(html: next, config: prepared)));
    expect(find.text('Preparing'), findsOneWidget);
    await _settle(tester);
    expect(find.textContaining('Prepared first'), findsOneWidget);
    await tester.pumpWidget(_host(HtmlEmailView(html: next, config: plain)));
    expect(find.textContaining('Prepared first'), findsOneWidget);
    expect(sanitizer.calls, 1);
    // So does it across a threshold change.
    await tester.pumpWidget(
      _host(
        HtmlEmailView(
          html: next,
          config: plain.copyWith(
            preparation: const HtmlPreparationConfig(minCharacters: 1 << 20),
          ),
        ),
      ),
    );
    expect(find.textContaining('Prepared first'), findsOneWidget);
    expect(sanitizer.calls, 1);
  });

  testWidgets('a viewport height the stylesheet ignores does not build a '
      'prepared message again', (tester) async {
    Widget app(double height) => MediaQuery(
      data: MediaQueryData(size: Size(800, height)),
      child: _host(
        HtmlEmailView(
          html: _message('Hello there', rows: 3),
          config: const HtmlRenderConfig(preparation: _preparation),
        ),
      ),
    );
    await tester.pumpWidget(app(600));
    await _settle(tester);
    expect(find.textContaining('Hello there'), findsOneWidget);
    final builds = HtmlEmailView.debugDocumentBuildCount;
    await tester.pumpWidget(app(500));
    await tester.pump();
    expect(HtmlEmailView.debugDocumentBuildCount, builds);
  });

  testWidgets('dispose cancels the job', (tester) async {
    await tester.pumpWidget(
      _host(
        HtmlEmailView(
          html: _message('Disposed', rows: 20000),
          config: const HtmlRenderConfig(
            preparation: _preparation,
            maxDomNodes: 400000,
          ),
        ),
      ),
    );
    expect(_scheduler.debugActiveJobs, 1);
    await tester.pumpWidget(const SizedBox());
    expect(_scheduler.debugActiveJobs, 0);
    await _settle(tester);
    await tester.runAsync(() async {
      for (var i = 0; i < 400 && debugOpenPreparationPorts > 0; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    });
    expect(debugOpenPreparationPorts, 0);
    expect(_scheduler.debugRunningIsolates, 0);
  });

  testWidgets('a job over the timeout shows the content limit notice', (
    tester,
  ) async {
    final errors = <Object>[];
    await tester.pumpWidget(
      _host(
        HtmlEmailView(
          html: _message('Timed out', rows: 20000),
          config: HtmlRenderConfig(
            preparation: const HtmlPreparationConfig(
              minCharacters: 64,
              timeout: Duration(milliseconds: 1),
            ),
            maxDomNodes: 400000,
            contentLimitMessage: 'Took too long',
            onError: (error, _) => errors.add(error),
          ),
        ),
      ),
    );
    // The deadline's timer runs in the test's clock.
    await tester.pump(const Duration(milliseconds: 5));
    await _settle(tester);
    expect(find.text('Took too long'), findsOneWidget);
    expect(
      errors.single,
      isA<HtmlContentLimitException>().having(
        (e) => e.limit,
        'limit',
        HtmlContentLimit.preparationTime,
      ),
    );
  });
}
