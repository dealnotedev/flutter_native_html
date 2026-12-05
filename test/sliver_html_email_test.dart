import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart' show PointerDeviceKind;
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/preparation/preparation_worker.dart'
    show PreparationScheduler;
import 'package:flutter_native_html/src/widget/sliver_html_email.dart'
    show HtmlSliverChunkAccess;
import 'package:flutter_test/flutter_test.dart';
import 'package:html/dom.dart' as dom;

String _paragraphs(int count, {bool links = false}) => [
  for (var i = 0; i < count; i++)
    links
        ? '<p>Paragraph $i with <a href="https://example.com/$i">a link</a>.</p>'
        : '<p>Paragraph $i with some words.</p>',
].join();

Widget _thread(
  Widget sliver, {
  ScrollController? controller,
  double width = 800,
  ThemeData? theme,
  bool selectable = false,
}) {
  Widget scroll = CustomScrollView(controller: controller, slivers: [sliver]);
  if (selectable) scroll = SelectionArea(child: scroll);
  return MaterialApp(
    theme: theme,
    home: Material(
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(width: width, height: 600, child: scroll),
      ),
    ),
  );
}

/// Chunks inflated now (laid out or kept alive), counted by their text.
int _inflated(WidgetTester tester) => find
    .textContaining('Paragraph', findRichText: true, skipOffstage: false)
    .evaluate()
    .length;

State<SliverHtmlEmail> _state(WidgetTester tester) =>
    tester.state<State<SliverHtmlEmail>>(find.byType(SliverHtmlEmail));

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

/// A handler whose output reads the theme of the build context.
class _ThemedHandler extends HtmlElementHandler {
  const _ThemedHandler();

  @override
  Set<String> get tags => const {'x-themed'};

  @override
  List<HtmlBuildResult> build(dom.Element element, HtmlRenderContext context) {
    final color = Theme.of(context.builder.buildContext).colorScheme.primary;
    return [
      context.decorateBlock(
        Text('Themed block', style: TextStyle(color: color)),
      ),
    ];
  }
}

void main() {
  testWidgets('a long message builds only the chunks near the viewport', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    final html = _paragraphs(2000);
    final before = SliverHtmlEmail.debugChunkBuildCount;
    await tester.pumpWidget(
      _thread(SliverHtmlEmail(html: html), controller: controller),
    );
    expect(SliverHtmlEmail.debugLastPlanChunks, 2000);
    // About 600 px of paragraphs plus the 250 px cache extent.
    final built = SliverHtmlEmail.debugChunkBuildCount - before;
    expect(built, inInclusiveRange(10, 60));
    expect(_inflated(tester), lessThanOrEqualTo(built));
    expect(find.textContaining('Paragraph 0 '), findsOneWidget);

    final beforeJump = SliverHtmlEmail.debugChunkBuildCount;
    final plans = SliverHtmlEmail.debugPlanCount;
    controller.jumpTo(controller.position.maxScrollExtent);
    await tester.pump();
    controller.jumpTo(controller.position.maxScrollExtent);
    await tester.pump();
    // Scrolling never plans the message again.
    expect(SliverHtmlEmail.debugPlanCount, plans);
    // The chunks at the end and the ones their gaps read, not the 2,000
    // in between.
    final afterJump = SliverHtmlEmail.debugChunkBuildCount - beforeJump;
    expect(afterJump, lessThan(150));
    expect(find.textContaining('Paragraph 1999 '), findsOneWidget);
    expect(_inflated(tester), lessThan(80));
  });

  testWidgets('a frame of a long message costs the same before and after '
      'many chunks were laid out', (tester) async {
    // The estimate of the chunks not laid out yet read every known extent
    // for each of them: quadratic in the message midway through a first
    // pass (18 ms a frame for 3,000 paragraphs in debug, against 2 ms).
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _thread(SliverHtmlEmail(html: _paragraphs(3000)), controller: controller),
    );
    Future<double> nudge() async {
      final watch = Stopwatch()..start();
      for (var i = 0; i < 10; i++) {
        controller.jumpTo(controller.offset + (i.isEven ? 2 : -2));
        await tester.pump();
      }
      return watch.elapsedMicroseconds / 10000;
    }

    await nudge();
    final early = await nudge();
    // Through the first half, building every chunk on the way.
    while (controller.offset < controller.position.maxScrollExtent / 2) {
      controller.jumpTo(controller.offset + 700);
      await tester.pump();
    }
    await nudge();
    final midway = await nudge();
    expect(
      midway,
      lessThan(math.max(early * 3, 5.0)),
      reason: 'early $early ms, midway $midway ms a frame',
    );
  });

  testWidgets('fallback gutters are sliver padding around the chunks', (
    tester,
  ) async {
    const config = HtmlRenderConfig(fallbackHorizontalPadding: 16);
    final html = _paragraphs(2000);
    final before = SliverHtmlEmail.debugChunkBuildCount;
    await tester.pumpWidget(
      _thread(SliverHtmlEmail(html: html, config: config), width: 400),
    );
    // Still built lazily.
    expect(SliverHtmlEmail.debugLastPlanChunks, 2000);
    expect(SliverHtmlEmail.debugChunkBuildCount - before, lessThan(60));
    final sliver = tester.getTopLeft(
      find.textContaining('Paragraph 1 ', findRichText: true),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 400,
              height: 600,
              child: SingleChildScrollView(
                child: HtmlEmailView(html: html, config: config),
              ),
            ),
          ),
        ),
      ),
    );
    // Where the view puts the text: inside the same gutters.
    expect(
      tester.getTopLeft(
        find.textContaining('Paragraph 1 ', findRichText: true),
      ),
      sliver,
    );
    expect(sliver.dx, 16);
  });

  testWidgets('a width inside the @media interval reuses the plan; a '
      'breakpoint plans again', (tester) async {
    final html =
        '<style>@media (max-width: 500px) { p { margin: 2px 0 } }</style>'
        '${_paragraphs(30)}';
    await tester.pumpWidget(_thread(SliverHtmlEmail(html: html), width: 700));
    final plans = SliverHtmlEmail.debugPlanCount;
    await tester.pumpWidget(_thread(SliverHtmlEmail(html: html), width: 650));
    expect(SliverHtmlEmail.debugPlanCount, plans);
    await tester.pumpWidget(_thread(SliverHtmlEmail(html: html), width: 400));
    expect(SliverHtmlEmail.debugPlanCount, plans + 1);
  });

  testWidgets('the recognizers of evicted chunks are disposed', (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _thread(
        SliverHtmlEmail(
          html: _paragraphs(300, links: true),
          config: HtmlRenderConfig(
            links: HtmlLinkCallbacks(onTap: (_) {}),
            memoryBudget: const HtmlMemoryBudget(maxCachedChunks: 8),
          ),
        ),
        controller: controller,
      ),
    );
    for (var i = 0; i < 20; i++) {
      controller.jumpTo(controller.offset + 400);
      await tester.pump();
    }
    final usage = SliverHtmlEmail.debugUsageOf(_state(tester));
    // At most eight remembered chunks besides the inflated ones; one link
    // (one recognizer) per paragraph.
    expect(
      usage.cachedChunks,
      lessThanOrEqualTo(math.max(8, usage.aliveChunks) + 1),
    );
    expect(
      SliverHtmlEmail.debugRecognizerCount(_state(tester)),
      usage.cachedChunks,
    );
    // The others were built and released.
    expect(usage.builtChunks, greaterThan(usage.cachedChunks + 100));
  });

  testWidgets('keep-alive none releases chunks; visited keeps up to '
      'maxAliveChunks', (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    final html = _paragraphs(200);
    Future<int> scrollThrough(HtmlSliverKeepAlive keepAlive) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        _thread(
          SliverHtmlEmail(
            html: html,
            keepAlive: keepAlive,
            config: const HtmlRenderConfig(
              memoryBudget: HtmlMemoryBudget(maxAliveChunks: 12),
            ),
          ),
          controller: controller,
        ),
      );
      for (var i = 0; i < 12; i++) {
        controller.jumpTo(controller.offset + 300);
        await tester.pump();
      }
      // The budget is applied after a frame, and released chunks leave
      // with the next layout.
      await tester.pump();
      await tester.pump();
      return _inflated(tester);
    }

    final none = await scrollThrough(HtmlSliverKeepAlive.none);
    final visited = await scrollThrough(HtmlSliverKeepAlive.visited);
    expect(visited, greaterThan(none));
    expect(visited, lessThanOrEqualTo(none + 12));
  });

  testWidgets('a chunk with selected text stays alive and copies', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await tester.pumpWidget(
      _thread(
        SliverHtmlEmail(html: _paragraphs(200)),
        controller: controller,
        selectable: true,
      ),
    );
    final first = find.textContaining('Paragraph 0 ', findRichText: true);
    final gesture = await tester.startGesture(
      tester.getTopLeft(first) + const Offset(2, 5),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await gesture.moveTo(tester.getBottomRight(first) - const Offset(2, 5));
    await tester.pump();
    await gesture.up();
    await tester.pump();
    controller.jumpTo(3000);
    await tester.pump();
    expect(
      find.textContaining('Paragraph 0 ', skipOffstage: false),
      findsOneWidget,
    );
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(copied, contains('Paragraph 0'));
  });

  testWidgets('a theme change plans again; a handler reading the theme is '
      'built again', (tester) async {
    const config = HtmlRenderConfig(handlers: [_ThemedHandler()]);
    final html = '<x-themed></x-themed>${_paragraphs(10)}';
    ThemeData theme(Color seed, Brightness brightness) => ThemeData(
      colorScheme: ColorScheme.fromSeed(
        seedColor: seed,
        brightness: brightness,
      ),
    );
    await tester.pumpWidget(
      _thread(
        const SliverHtmlEmail(html: '', config: config),
        theme: theme(Colors.red, Brightness.light),
      ),
    );
    await tester.pumpWidget(
      _thread(
        SliverHtmlEmail(html: html, config: config),
        theme: theme(Colors.red, Brightness.light),
      ),
    );
    Color? colorOf() =>
        tester.widget<Text>(find.text('Themed block')).style?.color;
    final red = colorOf();
    final plans = SliverHtmlEmail.debugPlanCount;
    await tester.pumpWidget(
      _thread(
        SliverHtmlEmail(html: html, config: config),
        theme: theme(Colors.blue, Brightness.light),
      ),
    );
    // The app's theme animates to the new one.
    await tester.pumpAndSettle();
    expect(colorOf(), isNot(red));
    expect(colorOf(), theme(Colors.blue, Brightness.light).colorScheme.primary);
    expect(SliverHtmlEmail.debugPlanCount, greaterThan(plans));
    // The appearance is an input of the message: a dark theme plans again.
    final light = SliverHtmlEmail.debugPlanCount;
    await tester.pumpWidget(
      _thread(
        SliverHtmlEmail(html: html, config: config),
        theme: theme(Colors.blue, Brightness.dark),
      ),
    );
    await tester.pumpAndSettle();
    expect(SliverHtmlEmail.debugPlanCount, greaterThan(light));
  });

  /// Pumps frames until [future] completes.
  Future<T> pumpUntil<T>(WidgetTester tester, Future<T> future) async {
    var done = false;
    future.whenComplete(() => done = true).ignore();
    for (var i = 0; i < 40 && !done; i++) {
      await tester.pump();
    }
    expect(done, isTrue);
    return future;
  }

  testWidgets('a node deep in the message is found and revealed', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _thread(SliverHtmlEmail(html: _paragraphs(2000)), controller: controller),
    );
    final access = _state(tester) as HtmlSliverChunkAccess;
    expect(access.chunkCount, 2000);
    final paragraphs = access.document!.root.querySelectorAll('p');
    final target = paragraphs[1500];
    expect(access.chunkIndexOf(target), 1500);
    // The text inside maps to its paragraph's chunk; a node of another
    // document to none.
    expect(access.chunkIndexOf(target.nodes.first), 1500);
    expect(access.chunkIndexOf(dom.Element.tag('p')), isNull);
    expect(access.chunkBox(1500), isNull);

    expect(await pumpUntil(tester, access.revealNode(target)), isTrue);
    final box = access.chunkBox(1500)!;
    // Its top is at the top of the viewport.
    expect(box.localToGlobal(Offset.zero).dy, closeTo(0, 0.5));
    expect(find.textContaining('Paragraph 1500 '), findsOneWidget);
    expect(find.textContaining('Paragraph 1400 '), findsNothing);
    expect(access.scrollExtent, greaterThan(controller.offset));

    // Centred, going back up.
    await pumpUntil(tester, access.revealChunk(20, alignment: 0.5));
    final centred = access.chunkBox(20)!;
    // Centred as Scrollable.ensureVisible centres: half the space the
    // 600 px viewport leaves around it above it.
    expect(
      centred.localToGlobal(Offset.zero).dy,
      closeTo((600 - centred.size.height) / 2, 0.5),
    );
  });

  testWidgets('an unreached message is reached by revealing it; a message '
      'built in one piece is one chunk', (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    final key = GlobalKey<State<SliverHtmlEmail>>();
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: CustomScrollView(
            controller: controller,
            slivers: [
              const SliverToBoxAdapter(child: SizedBox(height: 5000)),
              SliverHtmlEmail(
                key: key,
                html: _paragraphs(5),
                config: const HtmlRenderConfig(
                  overflow: HtmlOverflowStrategy.fitToWidth,
                ),
              ),
              const SliverToBoxAdapter(child: SizedBox(height: 1000)),
            ],
          ),
        ),
      ),
    );
    final access = key.currentState! as HtmlSliverChunkAccess;
    // Not reached: not parsed, nothing to show.
    expect(access.document, isNull);
    expect(access.chunkCount, 0);
    await pumpUntil(tester, access.revealChunk(0));
    expect(access.chunkCount, 1);
    final target = access.document!.root.querySelectorAll('p')[3];
    expect(access.chunkIndexOf(target), 0);
    final box = access.chunkBox(0)!;
    expect(box.localToGlobal(Offset.zero).dy, closeTo(0, 0.5));
    expect(find.textContaining('Paragraph 4 '), findsOneWidget);
  });

  group('HtmlEmailScrollView', () {
    String? copied;
    setUp(() => copied = null);

    void mockClipboard(WidgetTester tester) {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String?;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
    }

    Future<String?> selectAllAndCopy(WidgetTester tester, Finder text) async {
      copied = null;
      await tester.tap(text);
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      return copied;
    }

    testWidgets('scrolls a long message by itself', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: HtmlEmailScrollView(
              html: _paragraphs(500),
              header: const Text('Header block'),
              footer: const Text('Footer block'),
            ),
          ),
        ),
      );
      expect(find.text('Header block'), findsOneWidget);
      expect(find.textContaining('Paragraph 0 '), findsOneWidget);
      // Fewer chunks than the message's 500 are built.
      expect(SliverHtmlEmail.debugLastPlanChunks, 500);
      expect(_inflated(tester), lessThan(80));

      await tester.fling(
        find.byType(HtmlEmailScrollView),
        const Offset(0, -3000),
        5000,
      );
      await tester.pumpAndSettle();
      expect(find.text('Header block'), findsNothing);
      expect(find.textContaining('Paragraph 0 '), findsNothing);
      expect(
        find.textContaining('Paragraph', findRichText: true),
        findsWidgets,
      );

      final scrollable = tester.state<ScrollableState>(find.byType(Scrollable));
      scrollable.position.jumpTo(scrollable.position.maxScrollExtent);
      await tester.pump();
      scrollable.position.jumpTo(scrollable.position.maxScrollExtent);
      await tester.pump();
      expect(find.text('Footer block'), findsOneWidget);
      expect(find.textContaining('Paragraph 499 '), findsOneWidget);
    });

    testWidgets('select-all copies the message as HtmlEmailView does, with '
        'the header and footer', (tester) async {
      mockClipboard(tester);
      const html =
          '<p>First paragraph.</p><blockquote style="border-left:2px '
          'solid #ccc"><p>Quoted line.</p></blockquote>'
          '<table><tr><td>Cell A</td><td>Cell B</td></tr></table>'
          '<p>Last paragraph.</p>';
      await tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: SingleChildScrollView(child: HtmlEmailView(html: html)),
          ),
        ),
      );
      final fromView = await selectAllAndCopy(
        tester,
        find.textContaining('First', findRichText: true),
      );
      expect(fromView, contains('Cell A\tCell B'));

      await tester.pumpWidget(
        const MaterialApp(
          home: Material(
            child: HtmlEmailScrollView(
              html: html,
              header: Text('Header block'),
              footer: Text('Footer block'),
            ),
          ),
        ),
      );
      final fromScrollView = await selectAllAndCopy(
        tester,
        find.textContaining('First', findRichText: true),
      );
      expect(fromScrollView, startsWith('Header block'));
      expect(fromScrollView, contains(fromView!));
      expect(fromScrollView, endsWith('Footer block'));
    });

    testWidgets('without selection there is no selection area; a prepared '
        'message renders', (tester) async {
      final prepared = prepareHtmlEmailSync('<p>Prepared text</p>');
      await tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: HtmlEmailScrollView.prepared(
              prepared: prepared,
              config: const HtmlRenderConfig(enableTextSelection: false),
            ),
          ),
        ),
      );
      expect(find.textContaining('Prepared text'), findsOneWidget);
      expect(find.byType(SelectableRegion), findsNothing);
      expect(find.byType(SelectionArea), findsNothing);

      await tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: HtmlEmailScrollView.prepared(prepared: prepared),
          ),
        ),
      );
      expect(find.byType(SelectionArea), findsOneWidget);
    });
  });

  testWidgets('a scroll view that does not scroll down is refused', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: CustomScrollView(
            reverse: true,
            slivers: [SliverHtmlEmail(html: _paragraphs(3))],
          ),
        ),
      ),
    );
    expect(
      tester.takeException(),
      isA<FlutterError>().having(
        (error) => error.message,
        'message',
        contains('AxisDirection.down'),
      ),
    );
  });

  group('prepared messages', () {
    String styled() =>
        '<style>p { margin: 4px 0 } .x { color: #345 }</style>'
        '${[for (var i = 0; i < 40; i++) '<p class="x">Paragraph $i with some words.</p>'].join()}';

    testWidgets('a prepared cascade is adopted; a completed one is reused', (
      tester,
    ) async {
      final prepared = prepareHtmlEmailSync(
        styled(),
        hints: const HtmlPreparationHints(width: 800),
      );
      expect(prepared.hasPrewarmedCascade, isTrue);
      final passes = SliverHtmlEmail.debugCascadePassCount;
      await tester.pumpWidget(
        _thread(SliverHtmlEmail.prepared(prepared: prepared)),
      );
      expect(SliverHtmlEmail.debugLastPlanChunks, 40);
      // Planning and the chunks built matched no selector.
      expect(SliverHtmlEmail.debugCascadePassCount, passes);
      expect(SliverHtmlEmail.debugLastResolverStats!.selectorMatches, 0);
      expect(find.textContaining('Paragraph 0 '), findsOneWidget);

      // Without a prewarm the sliver completes the cascade itself, once:
      // planning again (memory pressure) reuses it.
      final plain = PreparedHtmlEmail.fromParsed(
        HtmlEmailParser().parse(styled()),
      );
      await tester.pumpWidget(
        _thread(SliverHtmlEmail.prepared(prepared: plain)),
      );
      expect(SliverHtmlEmail.debugCascadePassCount, passes + 1);
      final plans = SliverHtmlEmail.debugPlanCount;
      tester.binding.handleMemoryPressure();
      await tester.pump();
      expect(SliverHtmlEmail.debugPlanCount, plans + 1);
      expect(SliverHtmlEmail.debugCascadePassCount, passes + 1);
      expect(SliverHtmlEmail.debugLastResolverStats!.selectorMatches, 0);
    });

    testWidgets('a future shows the placeholder, then the message', (
      tester,
    ) async {
      final completer = Completer<PreparedHtmlEmail>();
      await tester.pumpWidget(
        _thread(
          SliverHtmlEmail.future(
            future: completer.future,
            placeholderBuilder: (_) => const Text('Loading message'),
          ),
        ),
      );
      expect(find.text('Loading message'), findsOneWidget);
      completer.complete(prepareHtmlEmailSync(_paragraphs(30)));
      await tester.pump();
      await tester.pump();
      expect(find.text('Loading message'), findsNothing);
      expect(find.textContaining('Paragraph 0 '), findsOneWidget);
      expect(SliverHtmlEmail.debugLastPlanChunks, 30);
    });

    testWidgets('turning the preparation on or off for the message shown '
        'parses nothing again', (tester) async {
      final scheduler = PreparationScheduler.instance;
      final sanitizer = _CountingSanitizer();
      final plain = HtmlRenderConfig(sanitizer: sanitizer);
      final prepared = plain.copyWith(
        preparation: const HtmlPreparationConfig(minCharacters: 64),
      );
      Widget sliver(String html, HtmlRenderConfig config) =>
          _thread(SliverHtmlEmail(html: html, config: config));
      final html = _paragraphs(40);
      await tester.pumpWidget(sliver(html, plain));
      expect(sanitizer.calls, 1);
      await tester.pumpWidget(sliver(html, prepared));
      expect(find.textContaining('Paragraph 0 '), findsOneWidget);
      expect(scheduler.debugActiveJobs + scheduler.debugQueuedJobs, 0);
      expect(sanitizer.calls, 1);

      final next = '<p>Prepared first</p>${_paragraphs(40)}';
      await tester.pumpWidget(sliver(next, prepared));
      for (var i = 0; i < 500; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)),
        );
        await tester.pump();
        if (scheduler.debugActiveJobs == 0 && scheduler.debugQueuedJobs == 0) {
          await tester.pump();
          break;
        }
      }
      expect(find.textContaining('Prepared first'), findsOneWidget);
      await tester.pumpWidget(sliver(next, plain));
      expect(find.textContaining('Prepared first'), findsOneWidget);
      expect(sanitizer.calls, 1);
    });

    testWidgets('a viewport height the stylesheet ignores does not plan a '
        'prepared message again', (tester) async {
      final scheduler = PreparationScheduler.instance;
      Widget app(double height) => MediaQuery(
        data: MediaQueryData(size: Size(800, height)),
        child: _thread(
          SliverHtmlEmail(
            html: _paragraphs(40),
            config: const HtmlRenderConfig(
              preparation: HtmlPreparationConfig(minCharacters: 64),
            ),
          ),
        ),
      );
      await tester.pumpWidget(app(600));
      for (var i = 0; i < 500; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)),
        );
        await tester.pump();
        if (scheduler.debugActiveJobs == 0 && scheduler.debugQueuedJobs == 0) {
          await tester.pump();
          break;
        }
      }
      expect(find.textContaining('Paragraph 0 '), findsOneWidget);
      final plans = SliverHtmlEmail.debugPlanCount;
      final chunks = SliverHtmlEmail.debugChunkBuildCount;
      await tester.pumpWidget(app(500));
      await tester.pump();
      expect(SliverHtmlEmail.debugPlanCount, plans);
      expect(SliverHtmlEmail.debugChunkBuildCount, chunks);
    });

    testWidgets('SliverHtmlEmail(html:) prepares long messages in the '
        'background with the sliver\'s hints', (tester) async {
      final scheduler = PreparationScheduler.instance;
      final passes = SliverHtmlEmail.debugCascadePassCount;
      await tester.pumpWidget(
        _thread(
          SliverHtmlEmail(
            html: styled(),
            config: HtmlRenderConfig(
              preparation: HtmlPreparationConfig(
                minCharacters: 64,
                placeholderBuilder: (_) => const Text('Preparing'),
              ),
            ),
          ),
        ),
      );
      expect(find.text('Preparing'), findsOneWidget);
      for (var i = 0; i < 500; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)),
        );
        await tester.pump();
        if (scheduler.debugActiveJobs == 0 && scheduler.debugQueuedJobs == 0) {
          await tester.pump();
          break;
        }
      }
      expect(find.text('Preparing'), findsNothing);
      expect(find.textContaining('Paragraph 0 '), findsOneWidget);
      // The worker computed the cascade for the sliver's width.
      expect(SliverHtmlEmail.debugCascadePassCount, passes);
      expect(SliverHtmlEmail.debugLastResolverStats!.selectorMatches, 0);
    });
  });
}
