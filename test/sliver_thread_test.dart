import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/dom.dart' as dom;

/// Counts the messages it sanitizes (one call per parse).
class _CountingSanitizer extends HtmlSanitizer {
  const _CountingSanitizer(this.parsed);

  final Set<String> parsed;

  @override
  dom.Element sanitize(dom.Element root) {
    final id = root.querySelector('[data-message]')?.attributes['data-message'];
    if (id != null) parsed.add(id);
    return super.sanitize(root);
  }

  @override
  bool operator ==(Object other) => identical(this, other);

  @override
  int get hashCode => identityHashCode(this);
}

/// Counts the image requests of each message.
class _CountingImages extends HtmlImageResolver {
  _CountingImages(this.requests);

  final Map<String, int> requests;

  @override
  HtmlImageResolution resolve(String src, Map<String, String> attributes) {
    final message = Uri.tryParse(src)?.queryParameters['m'] ?? '?';
    requests[message] = (requests[message] ?? 0) + 1;
    return const HtmlImageResolution.unavailable();
  }
}

String _message(int index) =>
    '<div data-message="$index">'
    '<img src="https://images.example.com/logo.png?m=$index" width="20" '
    'height="20" alt="">'
    '${[for (var p = 0; p < 30; p++) '<p>Message $index paragraph $p with a few words.</p>'].join()}'
    '</div>';

Widget _thread(
  ScrollController controller,
  HtmlRenderConfig config, {
  int messages = 20,
}) => MaterialApp(
  home: Material(
    child: CustomScrollView(
      controller: controller,
      slivers: [
        for (var i = 0; i < messages; i++) ...[
          SliverToBoxAdapter(
            child: SizedBox(height: 40, child: Text('Header $i')),
          ),
          SliverHtmlEmail(html: _message(i), config: config),
        ],
      ],
    ),
  ),
);

void main() {
  testWidgets('only messages near the cache region parse, and unreached '
      'messages request nothing', (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    final parsed = <String>{};
    final requests = <String, int>{};
    final config = HtmlRenderConfig(
      sanitizer: _CountingSanitizer(parsed),
      imageResolver: _CountingImages(requests),
    );
    await tester.pumpWidget(_thread(controller, config));
    await tester.pump();
    // Message 0 fills the viewport (600 px) and the cache extent (250
    // px); the next ones, within one more viewport, are prepared.
    expect(parsed, contains('0'));
    expect(parsed.length, inInclusiveRange(1, 4));
    // Only the planned message requested its image.
    expect(requests.keys, everyElement(isIn(parsed)));
    expect(requests['0'], greaterThan(0));
    for (var i = 5; i < 20; i++) {
      expect(parsed, isNot(contains('$i')));
      expect(requests['$i'], isNull);
    }
  });

  testWidgets('estimate corrections keep the visible text in place when '
      'scrolling up after a jump', (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(_thread(controller, const HtmlRenderConfig()));
    // Jump far down: every message above is unreached and estimated.
    controller.jumpTo(controller.position.maxScrollExtent);
    await tester.pump();
    controller.jumpTo(controller.position.maxScrollExtent);
    await tester.pump();
    final reachedBefore = find
        .textContaining('Message 15 ', findRichText: true, skipOffstage: false)
        .evaluate()
        .length;
    expect(reachedBefore, 0);
    var checked = 0;
    final seen = <String?>{};
    for (var step = 0; step < 50; step++) {
      // A paragraph on screen now.
      final visible = find
          .textContaining('paragraph', findRichText: true)
          .evaluate()
          .map((element) => element.renderObject! as RenderBox)
          .where((box) {
            final y = box.localToGlobal(Offset.zero).dy;
            return y > 100 && y < 500;
          })
          .toList();
      expect(visible, isNotEmpty);
      for (final box in visible) {
        final text = (box as RenderParagraph).text.toPlainText();
        seen.add(RegExp(r'Message (\d+)').firstMatch(text)?.group(1));
      }
      final box = visible.first;
      final before = box.localToGlobal(Offset.zero).dy;
      controller.jumpTo(controller.offset - 120);
      await tester.pump();
      if (!box.attached) continue;
      final after = box.localToGlobal(Offset.zero).dy;
      expect(after - before, closeTo(120, 0.5), reason: 'step $step');
      checked++;
      if (controller.offset < 200) break;
    }
    // The scroll went up through estimated messages, which were built and
    // corrected on the way.
    expect(checked, greaterThan(30));
    expect(seen.length, greaterThanOrEqualTo(4));
  });
  testWidgets('estimate corrections keep the visible text in place in a '
      'thread of messages of different lengths', (tester) async {
    // Messages alternate between 6 and 80 paragraphs of varying length:
    // estimates are replaced by extents that differ widely, also after the
    // first correction of a message and for messages far above.
    final (:checked, :jumps) = await _scrollUpThread(tester, 97, const [6, 80]);
    expect(checked, greaterThan(100));
    expect(jumps, isEmpty);
  });

  testWidgets('the visible text stays in place at every scroll step', (
    tester,
  ) async {
    // Reaching a long message's first chunk, whose place came from the
    // estimates, laid the chunks out from the message's start again: the
    // text moved by the estimates' error (2 to 37 px) at most steps.
    for (final (step, counts) in const [
      (60.0, [6, 80]),
      (150.0, [6, 80]),
      (200.0, [6, 80]),
      (251.0, [6, 80, 30]),
      (500.0, [6, 80, 30]),
    ]) {
      final (:checked, :jumps) = await _scrollUpThread(tester, step, counts);
      expect(checked, greaterThan(10), reason: '$step $counts');
      expect(jumps, isEmpty, reason: '$step $counts');
    }
  });
}

/// Scrolls a thread of 16 messages (of [counts] paragraphs in turn, with a
/// header before each) up from its end by [step] each frame, following a
/// paragraph on screen: the steps where it did not move by [step].
Future<({int checked, List<String> jumps})> _scrollUpThread(
  WidgetTester tester,
  double step,
  List<int> counts,
) async {
  String message(int index) {
    final count = counts[index % counts.length];
    return '<style>.m$index p { margin: 0 0 ${4 + index % 5}px }</style>'
        '<div class="m$index" style="padding:8px;background:#f8f8f8">'
        '${[for (var p = 0; p < count; p++) '<p>Message $index paragraph $p ${'word ' * (1 + (p * 7) % 23)}</p>'].join()}'
        '</div>';
  }

  final controller = ScrollController();
  addTearDown(controller.dispose);
  await tester.pumpWidget(const SizedBox());
  await tester.pumpWidget(
    MaterialApp(
      home: Material(
        child: CustomScrollView(
          controller: controller,
          slivers: [
            for (var i = 0; i < 16; i++) ...[
              SliverToBoxAdapter(
                child: SizedBox(height: 40, child: Text('Header $i')),
              ),
              SliverHtmlEmail(html: message(i)),
            ],
          ],
        ),
      ),
    ),
  );
  controller.jumpTo(controller.position.maxScrollExtent);
  await tester.pump();
  controller.jumpTo(controller.position.maxScrollExtent);
  await tester.pump();
  var checked = 0;
  final jumps = <String>[];
  for (var i = 0; i < 2000 && controller.offset > step + 200; i++) {
    final visible = find
        .textContaining('paragraph', findRichText: true)
        .evaluate()
        .map((element) => element.renderObject! as RenderBox)
        .where((box) {
          final y = box.localToGlobal(Offset.zero).dy;
          return y > 100 && y < 500;
        })
        .toList();
    if (visible.isEmpty) {
      controller.jumpTo(controller.offset - step);
      await tester.pump();
      continue;
    }
    final box = visible.first;
    final before = box.localToGlobal(Offset.zero).dy;
    controller.jumpTo(controller.offset - step);
    await tester.pump();
    if (!box.attached) continue;
    final moved = box.localToGlobal(Offset.zero).dy - before;
    if ((moved - step).abs() > 0.5) {
      jumps.add(
        'step $i: ${(box as RenderParagraph).text.toPlainText().substring(0, 24)} moved $moved',
      );
    }
    checked++;
  }
  return (checked: checked, jumps: jumps);
}
