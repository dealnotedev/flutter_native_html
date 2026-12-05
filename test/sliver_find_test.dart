import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/widget/controller/find_document.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/sliver_parity.dart';

void main() {
  test('find orders lazy segment matches and folds diacritics', () {
    final index = HtmlFindDocumentIndex();
    final result = index.search(
      [
        HtmlFindSegment(index: 0, readModel: () => ['A café, then a café.']),
        HtmlFindSegment(index: 1, readModel: () => ['One CAFE.']),
      ],
      'cafe',
      caseSensitive: false,
      wholeWord: true,
    );
    expect(result.truncated, isFalse);
    expect(result.matches.map((match) => (match.segment, match.at)), [
      (0, 2),
      (0, 15),
      (1, 4),
    ]);
    expect(result.matches.every((match) => match.parts.isEmpty), isTrue);
  });

  test('only invalidated lazy segments rebuild their text model', () {
    final index = HtmlFindDocumentIndex();
    final reads = <int, int>{};
    final segments = [
      for (final i in [0, 1])
        HtmlFindSegment(
          index: i,
          readModel: () {
            reads.update(i, (value) => value + 1, ifAbsent: () => 1);
            return ['word word.'];
          },
        ),
    ];
    index.search(segments, 'word', caseSensitive: false, wholeWord: true);
    index.invalidate([1]);
    final result = index.search(
      segments,
      'word',
      caseSensitive: false,
      wholeWord: true,
    );
    expect(result.matches, hasLength(4));
    expect(reads, {0: 1, 1: 2});
  });

  test('the 10,000 cap applies across segment boundaries', () {
    final index = HtmlFindDocumentIndex();
    final result = index.search(
      [
        HtmlFindSegment(index: 0, readModel: () => ['word ' * 6000]),
        HtmlFindSegment(index: 1, readModel: () => ['word ' * 5000]),
      ],
      'word',
      caseSensitive: false,
      wholeWord: true,
    );
    expect(result.matches, hasLength(10000));
    expect(result.matches.last.segment, 1);
    expect(result.truncated, isTrue);
  });

  for (final width in [375.0, 800.0]) {
    for (final brightness in Brightness.values) {
      testWidgets(
        'lazy document find matches the box at $width px, ${brightness.name}',
        (tester) async {
          final box = HtmlEmailController();
          final sliver = HtmlEmailController();
          addTearDown(box.dispose);
          addTearDown(sliver.dispose);
          final paragraphs = List.generate(
            140,
            (i) => '<p>Paragraph $i</p>',
          ).join();
          final html =
              '<p>wo<b>rd</b> first</p><p>line<br>break</p>$paragraphs'
              '<p style="display:none">word</p>'
              '<details><summary>Summary</summary><p>word</p></details>'
              '<p style="text-transform:uppercase">word last</p>'
              '<p>line\n break</p><p>wordplay</p>';

          await pumpSliverParity(
            tester,
            html: html,
            controller: box,
            asSliver: false,
            width: width,
            brightness: brightness,
          );
          final wholeWord = await box.find('word', wholeWord: true);
          expect(wholeWord.matchCount, 2);
          final lineBreak = await box.find('line break');
          expect(lineBreak.matchCount, 2);

          await pumpSliverParity(
            tester,
            html: html,
            controller: sliver,
            asSliver: true,
            width: width,
            brightness: brightness,
          );
          final initialBuilds = SliverHtmlEmail.debugChunkBuildCount;
          expect(await sliver.find('word', wholeWord: true), wholeWord);
          expect(await sliver.find('line break'), lineBreak);
          expect(SliverHtmlEmail.debugChunkBuildCount, initialBuilds);
        },
      );
    }
  }
}
