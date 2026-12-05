import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

String _paragraphs(int count) => [
  for (var i = 0; i < count; i++) '<p>Paragraph $i with some words.</p>',
].join();

Widget _thread(Widget sliver, {ScrollController? controller}) => MaterialApp(
  home: Material(
    child: CustomScrollView(controller: controller, slivers: [sliver]),
  ),
);

HtmlMemoryUsage _usage(WidgetTester tester) => SliverHtmlEmail.debugUsageOf(
  tester.state<State<SliverHtmlEmail>>(find.byType(SliverHtmlEmail)),
);

/// Scrolls [controller] down by [step] [times] times, one frame each.
Future<void> _scroll(
  WidgetTester tester,
  ScrollController controller, {
  int times = 30,
  double step = 300,
}) async {
  for (var i = 0; i < times; i++) {
    controller.jumpTo(controller.offset + step);
    await tester.pump();
  }
}

void main() {
  group('values', () {
    test('HtmlMemoryBudget compares by value, its callback by presence', () {
      void a(HtmlMemoryUsage _) {}
      void b(HtmlMemoryUsage _) {}
      expect(const HtmlMemoryBudget(), const HtmlMemoryBudget());
      expect(
        const HtmlMemoryBudget().hashCode,
        const HtmlMemoryBudget().hashCode,
      );
      expect(
        const HtmlMemoryBudget(maxCachedChunks: 8),
        isNot(const HtmlMemoryBudget()),
      );
      expect(
        const HtmlMemoryBudget(maxAliveChunks: 4),
        isNot(const HtmlMemoryBudget()),
      );
      expect(
        const HtmlMemoryBudget(releaseOnMemoryPressure: false),
        isNot(const HtmlMemoryBudget()),
      );
      expect(HtmlMemoryBudget(onUsage: a), HtmlMemoryBudget(onUsage: b));
      expect(
        HtmlMemoryBudget(onUsage: a).hashCode,
        HtmlMemoryBudget(onUsage: b).hashCode,
      );
      expect(HtmlMemoryBudget(onUsage: a), isNot(const HtmlMemoryBudget()));
      expect(const HtmlMemoryBudget().toString(), contains('cached: 128'));
    });

    test('HtmlMemoryUsage compares by value', () {
      const usage = HtmlMemoryUsage(
        chunks: 10,
        builtChunks: 4,
        cachedChunks: 3,
        aliveChunks: 2,
      );
      const same = HtmlMemoryUsage(
        chunks: 10,
        builtChunks: 4,
        cachedChunks: 3,
        aliveChunks: 2,
      );
      expect(usage, same);
      expect(usage.hashCode, same.hashCode);
      for (final other in const [
        HtmlMemoryUsage(
          chunks: 11,
          builtChunks: 4,
          cachedChunks: 3,
          aliveChunks: 2,
        ),
        HtmlMemoryUsage(
          chunks: 10,
          builtChunks: 5,
          cachedChunks: 3,
          aliveChunks: 2,
        ),
        HtmlMemoryUsage(
          chunks: 10,
          builtChunks: 4,
          cachedChunks: 4,
          aliveChunks: 2,
        ),
        HtmlMemoryUsage(
          chunks: 10,
          builtChunks: 4,
          cachedChunks: 3,
          aliveChunks: 3,
        ),
      ]) {
        expect(usage, isNot(other));
      }
      expect(usage.toString(), contains('chunks: 10'));
    });

    test('HtmlRenderConfig.memoryBudget takes part in ==, hashCode and '
        'copyWith', () {
      const plain = HtmlRenderConfig();
      expect(plain.memoryBudget, isNull);
      final budgeted = plain.copyWith(
        memoryBudget: const HtmlMemoryBudget(maxCachedChunks: 8),
      );
      expect(budgeted.memoryBudget, const HtmlMemoryBudget(maxCachedChunks: 8));
      expect(budgeted, isNot(plain));
      expect(
        budgeted,
        const HtmlRenderConfig(
          memoryBudget: HtmlMemoryBudget(maxCachedChunks: 8),
        ),
      );
      expect(
        budgeted.hashCode,
        const HtmlRenderConfig(
          memoryBudget: HtmlMemoryBudget(maxCachedChunks: 8),
        ).hashCode,
      );
      // Unchanged unless given; cleared with the flag.
      expect(budgeted.copyWith(baseFontSize: 15).memoryBudget, isNotNull);
      expect(budgeted.copyWith(clearMemoryBudget: true).memoryBudget, isNull);
      expect(budgeted.copyWith(clearMemoryBudget: true), plain);
    });
  });

  testWidgets('remembered chunks stay within maxCachedChunks', (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _thread(
        SliverHtmlEmail(
          html: _paragraphs(400),
          config: const HtmlRenderConfig(
            memoryBudget: HtmlMemoryBudget(maxCachedChunks: 20),
          ),
        ),
        controller: controller,
      ),
    );
    var built = 0;
    for (var i = 0; i < 30; i++) {
      controller.jumpTo(controller.offset + 300);
      await tester.pump();
      final usage = _usage(tester);
      // Chunks on screen are never dropped.
      expect(
        usage.cachedChunks,
        lessThanOrEqualTo(math.max(20, usage.aliveChunks)),
      );
      expect(usage.aliveChunks, greaterThan(0));
      built = usage.builtChunks;
    }
    expect(built, greaterThan(100));
    expect(_usage(tester).chunks, 400);
  });

  testWidgets('onUsage is called after a frame that changed the usage, at '
      'most once per frame', (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    final reports = <HtmlMemoryUsage>[];
    final config = HtmlRenderConfig(
      memoryBudget: HtmlMemoryBudget(onUsage: reports.add),
    );
    await tester.pumpWidget(
      _thread(
        SliverHtmlEmail(html: _paragraphs(300), config: config),
        controller: controller,
      ),
    );
    await tester.pump();
    expect(reports, hasLength(1));
    expect(reports.last, _usage(tester));
    expect(reports.last.chunks, 300);

    // No change, no report.
    await tester.pump();
    await tester.pump();
    expect(reports, hasLength(1));

    // Several jumps within one frame: one report.
    for (var i = 0; i < 5; i++) {
      controller.jumpTo(controller.offset + 400);
    }
    await tester.pump();
    await tester.pump();
    expect(reports, hasLength(2));
    expect(reports.last, _usage(tester));
    expect(reports.last.builtChunks, greaterThan(reports.first.builtChunks));

    // A new budget object with the same values changes nothing.
    await tester.pumpWidget(
      _thread(
        SliverHtmlEmail(
          html: _paragraphs(300),
          config: HtmlRenderConfig(
            memoryBudget: HtmlMemoryBudget(onUsage: reports.add),
          ),
        ),
        controller: controller,
      ),
    );
    await tester.pump();
    expect(reports, hasLength(2));
  });

  testWidgets('memory pressure drops the chunks off screen and the style '
      'caches', (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _thread(SliverHtmlEmail(html: _paragraphs(400)), controller: controller),
    );
    await _scroll(tester, controller);
    final before = _usage(tester);
    expect(before.cachedChunks, greaterThan(before.aliveChunks));
    final plans = SliverHtmlEmail.debugPlanCount;
    final visible = find.textContaining('Paragraph', findRichText: true);
    final shown = visible.evaluate().length;
    final offset = controller.offset;

    tester.binding.handleMemoryPressure();
    await tester.pump();
    final after = _usage(tester);
    // Only the chunks laid out are remembered (and the leaf before the
    // first, built for its leading gap), built again by a new plan (a new
    // build session) that adopted the message's cascade.
    expect(after.cachedChunks, lessThanOrEqualTo(after.aliveChunks + 1));
    expect(after.cachedChunks, lessThan(before.cachedChunks));
    expect(SliverHtmlEmail.debugPlanCount, plans + 1);
    expect(visible.evaluate().length, shown);
    expect(controller.offset, offset);
  });

  testWidgets('releaseOnMemoryPressure false keeps them', (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _thread(
        SliverHtmlEmail(
          html: _paragraphs(400),
          config: const HtmlRenderConfig(
            memoryBudget: HtmlMemoryBudget(releaseOnMemoryPressure: false),
          ),
        ),
        controller: controller,
      ),
    );
    await _scroll(tester, controller);
    final before = _usage(tester);
    final plans = SliverHtmlEmail.debugPlanCount;
    tester.binding.handleMemoryPressure();
    await tester.pump();
    expect(_usage(tester), before);
    expect(SliverHtmlEmail.debugPlanCount, plans);
  });

  testWidgets('an exception thrown by onUsage goes to onError', (tester) async {
    final errors = <Object>[];
    await tester.pumpWidget(
      _thread(
        SliverHtmlEmail(
          html: _paragraphs(50),
          config: HtmlRenderConfig(
            memoryBudget: HtmlMemoryBudget(
              onUsage: (_) => throw StateError('usage'),
            ),
            onError: (error, _) => errors.add(error),
          ),
        ),
      ),
    );
    await tester.pump();
    // Reported as the view reports a throwing callback: to onError and
    // to FlutterError.
    expect(errors, [isA<StateError>()]);
    expect(tester.takeException(), isA<StateError>());
    expect(find.textContaining('Paragraph 0 '), findsOneWidget);
  });
}
