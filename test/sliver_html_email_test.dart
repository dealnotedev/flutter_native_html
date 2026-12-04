import 'dart:math' as math;

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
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
    controller.jumpTo(controller.position.maxScrollExtent);
    await tester.pump();
    controller.jumpTo(controller.position.maxScrollExtent);
    await tester.pump();
    // The chunks at the end and the ones their gaps read, not the 2,000
    // in between.
    final afterJump = SliverHtmlEmail.debugChunkBuildCount - beforeJump;
    expect(afterJump, lessThan(150));
    expect(find.textContaining('Paragraph 1999 '), findsOneWidget);
    expect(_inflated(tester), lessThan(80));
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
}
