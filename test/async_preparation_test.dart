import 'dart:async';
import 'dart:isolate';

import 'package:flutter/widgets.dart' show Brightness;
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/preparation/preparation_worker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/dom.dart' as dom;

PreparationScheduler get _scheduler => PreparationScheduler.instance;

/// A message large enough to keep a worker busy for a while.
String _slowHtml(int blocks) =>
    '<style>p { color: #333 } .row p { margin: 1px } '
    '@media (max-width: 500px) { .row { padding: 2px } }</style>'
    '${'<div class="row"><p>Paragraph text <b>bold</b></p></div>' * blocks}';

const _bigConfig = HtmlRenderConfig(maxDomNodes: 400000);

/// A sanitizer whose state cannot be sent to another isolate.
class _PortSanitizer extends HtmlSanitizer {
  // A port cannot be const: that is the point.
  // ignore: prefer_const_constructors_in_immutables
  _PortSanitizer(this.port);
  final ReceivePort port;
}

/// A sanitizer that fails.
class _FailingSanitizer extends HtmlSanitizer {
  const _FailingSanitizer();

  @override
  dom.Element sanitize(dom.Element root) =>
      throw StateError('sanitizer failed');
}

/// Waits (in real time) until [condition] holds.
Future<void> _until(bool Function() condition) async {
  final deadline = DateTime.now().add(const Duration(seconds: 20));
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      throw TimeoutException('condition not met');
    }
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

/// Nothing runs, waits or listens any more. Jobs and their slots end at
/// once; an isolate still being spawned when its job was cancelled is
/// killed (and its port closed) as soon as it exists.
Future<void> _expectIdle() async {
  expect(_scheduler.debugActiveJobs, 0);
  expect(_scheduler.debugQueuedJobs, 0);
  await _until(
    () =>
        _scheduler.debugRunningIsolates == 0 && debugOpenPreparationPorts == 0,
  );
}

Future<Object?> _errorOf(Future<Object?> future) async {
  try {
    await future;
  } catch (error) {
    return error;
  }
  return null;
}

void main() {
  tearDown(() {
    _scheduler
      ..debugMaxWorkers = null
      ..debugForceCallingIsolate = false;
  });

  testWidgets('a job over its timeout is killed and fails with '
      'preparationTime', (tester) async {
    await tester.runAsync(() async {
      var results = 0;
      final future = prepareHtmlEmail(
        _slowHtml(20000),
        config: _bigConfig,
        timeout: const Duration(milliseconds: 1),
      ).whenComplete(() => results++);
      final error = await _errorOf(future);
      expect(error, isA<HtmlContentLimitException>());
      final limit = error! as HtmlContentLimitException;
      expect(limit.limit, HtmlContentLimit.preparationTime);
      expect(limit.allowed, 1);
      expect(limit.observed, greaterThanOrEqualTo(1));
      expect(limit.message, startsWith('Preparation time limit exceeded'));
      // No late result arrives.
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(results, 1);
      await _expectIdle();
    });
  });

  testWidgets('a null timeout disables the deadline', (tester) async {
    await tester.runAsync(() async {
      final prepared = await prepareHtmlEmail(_slowHtml(50), timeout: null);
      expect(prepared.email.root.children, hasLength(50));
      await _expectIdle();
    });
  });

  testWidgets('cancel drops a queued job and kills a running one', (
    tester,
  ) async {
    await tester.runAsync(() async {
      _scheduler.debugMaxWorkers = 1;
      final running = HtmlPreparationCancelToken();
      final queued = HtmlPreparationCancelToken();
      final first = _errorOf(
        prepareHtmlEmail(
          _slowHtml(20000),
          config: _bigConfig,
          timeout: null,
          cancelToken: running,
        ),
      );
      final second = _errorOf(
        prepareHtmlEmail(_slowHtml(10), cancelToken: queued),
      );
      await _until(() => _scheduler.debugRunningIsolates == 1);
      expect(_scheduler.debugQueuedJobs, 1);
      queued.cancel();
      expect(await second, isA<HtmlPreparationCancelledException>());
      expect(_scheduler.debugQueuedJobs, 0);
      running.cancel();
      expect(await first, isA<HtmlPreparationCancelledException>());
      await _expectIdle();
    });
  });

  testWidgets('one token covers several jobs; a cancelled token fails new '
      'jobs and cancelling after completion changes nothing', (tester) async {
    await tester.runAsync(() async {
      final done = HtmlPreparationCancelToken();
      final prepared = await prepareHtmlEmail('<p>a</p>', cancelToken: done);
      done.cancel();
      expect(prepared.email.root.text, 'a');
      expect(done.isCancelled, isTrue);

      final shared = HtmlPreparationCancelToken();
      final a = _errorOf(
        prepareHtmlEmail(
          _slowHtml(20000),
          config: _bigConfig,
          timeout: null,
          cancelToken: shared,
        ),
      );
      final b = _errorOf(
        prepareHtmlEmail(
          _slowHtml(20000),
          config: _bigConfig,
          timeout: null,
          cancelToken: shared,
        ),
      );
      shared.cancel();
      expect(await a, isA<HtmlPreparationCancelledException>());
      expect(await b, isA<HtmlPreparationCancelledException>());
      expect(
        await _errorOf(prepareHtmlEmail('<p>c</p>', cancelToken: shared)),
        isA<HtmlPreparationCancelledException>(),
      );
      await _expectIdle();
    });
  });

  testWidgets('eight jobs never run more than the worker limit at once', (
    tester,
  ) async {
    await tester.runAsync(() async {
      _scheduler.debugResetPeak();
      final limit = _scheduler.maxWorkers;
      expect(limit, inInclusiveRange(1, 3));
      final jobs = [
        for (var i = 0; i < 8; i++)
          prepareHtmlEmail(
            _slowHtml(200 + i),
            hints: const HtmlPreparationHints(width: 400),
          ),
      ];
      expect(_scheduler.debugActiveJobs, lessThanOrEqualTo(limit));
      final results = await Future.wait(jobs);
      expect(_scheduler.debugPeakActiveJobs, lessThanOrEqualTo(limit));
      for (var i = 0; i < 8; i++) {
        expect(results[i].email.root.children, hasLength(200 + i));
        expect(results[i].stats.backgroundIsolate, isTrue);
      }
      await _expectIdle();
    });
  });

  testWidgets('an unsendable sanitizer prepares on the calling isolate', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final port = ReceivePort();
      addTearDown(port.close);
      final config = HtmlRenderConfig(sanitizer: _PortSanitizer(port));
      const html = '<p onclick="x()">Hello <script>bad()</script>world</p>';
      final prepared = await prepareHtmlEmail(
        html,
        config: config,
        hints: const HtmlPreparationHints(width: 400),
      );
      expect(prepared.stats.backgroundIsolate, isFalse);
      expect(
        prepared.email.root.outerHtml,
        HtmlEmailParser.fromConfig(config).parse(html).root.outerHtml,
      );
      await _expectIdle();
    });
  });

  testWidgets('the calling-isolate path runs in phases and checks the '
      'deadline between them', (tester) async {
    await tester.runAsync(() async {
      _scheduler.debugForceCallingIsolate = true;
      var turns = 0;
      final ticker = Timer.periodic(Duration.zero, (_) => turns++);
      final prepared = await prepareHtmlEmail(
        _slowHtml(3000),
        hints: const HtmlPreparationHints(width: 400),
        timeout: null,
      );
      ticker.cancel();
      expect(prepared.stats.backgroundIsolate, isFalse);
      expect(prepared.hasPrewarmedCascade, isTrue);
      // Parse, facts, and the cascade in slices of 2,000 elements: the
      // event loop ran between them.
      expect(turns, greaterThanOrEqualTo(4));

      final error = await _errorOf(
        prepareHtmlEmail(
          _slowHtml(20000),
          config: _bigConfig,
          hints: const HtmlPreparationHints(width: 400),
          timeout: const Duration(milliseconds: 1),
        ),
      );
      expect(
        (error! as HtmlContentLimitException).limit,
        HtmlContentLimit.preparationTime,
      );
      await _expectIdle();
    });
  });

  testWidgets('the length check runs before any worker starts', (tester) async {
    await tester.runAsync(() async {
      _scheduler.debugResetPeak();
      const config = HtmlRenderConfig(
        maxHtmlCharacters: 100,
        maxDataUriCharacters: 0,
      );
      final future = prepareHtmlEmail('<p>${'x' * 200}</p>', config: config);
      expect(_scheduler.debugActiveJobs, 0);
      expect(_scheduler.debugQueuedJobs, 0);
      final error = await _errorOf(future);
      expect(error, isA<HtmlContentLimitException>());
      expect(
        (error! as HtmlContentLimitException).limit,
        HtmlContentLimit.htmlCharacters,
      );
      expect(_scheduler.debugPeakActiveJobs, 0);
      expect(
        () => prepareHtmlEmailSync('<p>${'x' * 200}</p>', config: config),
        throwsA(isA<HtmlContentLimitException>()),
      );
    });
  });

  testWidgets('other failures arrive as HtmlPreparationException with the '
      'plain text', (tester) async {
    await tester.runAsync(() async {
      const config = HtmlRenderConfig(sanitizer: _FailingSanitizer());
      const html = '<div>First line</div><p>Second &amp; last</p>';
      final error = await _errorOf(prepareHtmlEmail(html, config: config));
      expect(error, isA<HtmlPreparationException>());
      final failure = error! as HtmlPreparationException;
      expect(failure.error, isA<StateError>());
      expect(failure.plainText, 'First line\nSecond & last');
      expect(failure.stackTrace, isNotNull);
      expect(
        () => prepareHtmlEmailSync(html, config: config),
        throwsA(
          isA<HtmlPreparationException>().having(
            (e) => e.plainText,
            'plainText',
            'First line\nSecond & last',
          ),
        ),
      );
      await _expectIdle();
    });
  });

  testWidgets('stats describe the preparation', (tester) async {
    await tester.runAsync(() async {
      const html =
          '<style>p { color: red } .a { margin: 0 }</style>'
          '<div class="a"><p>One</p><p>Two</p></div>';
      final light = await prepareHtmlEmail(
        html,
        hints: const HtmlPreparationHints(width: 400),
      );
      final stats = light.stats;
      expect(stats.backgroundIsolate, isTrue);
      expect(stats.queued, greaterThanOrEqualTo(Duration.zero));
      expect(stats.parse, greaterThan(Duration.zero));
      // html, body, div and two paragraphs.
      expect(stats.elements, 5);
      expect(stats.stylesheetRules, 2);
      expect(stats.prewarmedCascades, 1);
      expect(light.hasPrewarmedCascade, isTrue);
      expect(light.hints, const HtmlPreparationHints(width: 400));

      // A dark appearance in auto mode: the dark scheme, the adapted
      // variant (sharing its map) and light.
      final dark = await prepareHtmlEmail(
        html,
        hints: const HtmlPreparationHints(
          width: 400,
          brightness: Brightness.dark,
        ),
      );
      expect(dark.stats.prewarmedCascades, 3);

      // Without hints, nothing is prewarmed.
      final plain = await prepareHtmlEmail(html);
      expect(plain.stats.prewarmedCascades, 0);
      expect(plain.hasPrewarmedCascade, isFalse);
      expect(plain.hints, isNull);

      // A closure taking part in the cascade disables the prewarm.
      final hooked = await prepareHtmlEmail(
        html,
        config: HtmlRenderConfig(customStylesBuilder: (_) => const {}),
        hints: const HtmlPreparationHints(width: 400),
      );
      expect(hooked.hasPrewarmedCascade, isFalse);

      expect(
        PreparedHtmlEmail.fromParsed(HtmlEmailParser().parse(html)).stats,
        const HtmlPreparationStats(stylesheetRules: 2),
      );
      await _expectIdle();
    });
  });
}
