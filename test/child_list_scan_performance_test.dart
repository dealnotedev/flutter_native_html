import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/preparation/prewarmed_cascade.dart';
import 'package:flutter_native_html/src/rendering/fragment_targets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/perf_budget.dart';

String _lines(int count, {String style = '', String trailing = ''}) =>
    '<div style="$style">${'Some line of text here<br>' * count}'
    '<a id="end">end</a></div>$trailing';

Widget _app(Widget child) => MaterialApp(home: Scaffold(body: child));

void main() {
  test(
    'fragment and cascade scans keep document order with 16,000 siblings',
    () {
      final parsed = HtmlEmailParser().parse(_lines(16000));
      final watch = Stopwatch()..start();
      final fragments = HtmlFragmentElements.of(parsed.root);
      expect(
        watch.elapsed,
        lessThan(perfBudget(const Duration(milliseconds: 150))),
      );
      expect(fragments.ids['end']?.single.text, 'end');
      watch.reset();
      final elements = cascadeElementsOf(parsed);
      expect(
        watch.elapsed,
        lessThan(perfBudget(const Duration(milliseconds: 150))),
      );
      expect(elements.take(3).map((node) => node.localName), [
        'html',
        'body',
        'div',
      ]);
      expect(elements.length, 16004);
      expect(identical(elements.last, fragments.ids['end']?.single), isTrue);
    },
    tags: perfTag,
  );

  test('preparation counts the same 16,000-sibling cascade', () async {
    final watch = Stopwatch()..start();
    final prepared = await prepareHtmlEmail(_lines(16000));
    expect(watch.elapsed, lessThan(perfBudget(const Duration(seconds: 2))));
    expect(prepared.stats.elements, 16004);
  }, tags: perfTag);

  testWidgets('a wide sibling list builds in linear time', (tester) async {
    Future<Duration> frame(int count, {String style = ''}) async {
      final watch = Stopwatch()..start();
      await tester.pumpWidget(
        _app(
          SingleChildScrollView(
            child: HtmlEmailView(html: _lines(count, style: style)),
          ),
        ),
      );
      await tester.pump();
      return watch.elapsed;
    }

    await frame(300);
    final small = await frame(8000);
    final large = await frame(16000);
    expect(large, lessThan(perfBudget(const Duration(milliseconds: 2500))));
    expect(large.inMicroseconds, lessThan(small.inMicroseconds * 3));
    final capitalized = await frame(16000, style: 'text-transform:capitalize');
    expect(
      capitalized,
      lessThan(perfBudget(const Duration(milliseconds: 2500))),
    );
    expect(
      find.textContaining('Some Line Of Text Here', findRichText: true),
      findsWidgets,
    );
  }, tags: perfTag);

  testWidgets('a wide sibling list with image prefetch builds a sliver', (
    tester,
  ) async {
    const pixel =
        'data:image/gif;base64,R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAA'
        'LAAAAAABAAEAAAIBRAA7';
    final watch = Stopwatch()..start();
    await tester.pumpWidget(
      _app(
        CustomScrollView(
          slivers: [
            SliverHtmlEmail(
              html: _lines(16000, trailing: '<img src="$pixel">'),
              config: const HtmlRenderConfig(
                imageResolver: DefaultHtmlImageResolver(
                  allowRemoteImages: true,
                ),
              ),
            ),
          ],
        ),
      ),
    );
    await tester.pump();
    expect(
      watch.elapsed,
      lessThan(perfBudget(const Duration(milliseconds: 2500))),
    );
    expect(tester.takeException(), isNull);
  }, tags: perfTag);
}
