import 'package:flutter_native_html/src/widget/controller/find_document.dart';
import 'package:flutter_test/flutter_test.dart';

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
}
