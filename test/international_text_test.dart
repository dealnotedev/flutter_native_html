import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/rendering/text_wrapping.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _pump(WidgetTester tester, String html, {double width = 300}) =>
    tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: width,
            child: HtmlEmailView(html: html),
          ),
        ),
      ),
    );

RenderParagraph _paragraph(WidgetTester tester) =>
    tester.renderObjectList<RenderParagraph>(find.byType(RichText)).first;

List<TextBox> _boxes(WidgetTester tester) {
  final paragraph = _paragraph(tester);
  final length = paragraph.text
      .toPlainText(includeSemanticsLabels: false)
      .length;
  return paragraph.getBoxesForSelection(
    TextSelection(baseOffset: 0, extentOffset: length),
  );
}

void main() {
  group('right-to-left scripts', () {
    testWidgets('a Hebrew paragraph lays out right to left', (tester) async {
      // Chrome: dir=rtl aligns the line to the right edge.
      await _pump(
        tester,
        '<p dir="rtl">\u05e9\u05dc\u05d5\u05dd \u05e2\u05d5\u05dc\u05dd</p>',
      );
      final paragraph = _paragraph(tester);
      expect(paragraph.textDirection, TextDirection.rtl);
      final boxes = _boxes(tester);
      expect(boxes.last.right, closeTo(300, 0.5));
      expect(tester.takeException(), isNull);
    });

    testWidgets('an Arabic paragraph with harakat wraps within its width', (
      tester,
    ) async {
      await _pump(
        tester,
        '<p dir="rtl">\u0645\u064e\u0631\u0652\u062d\u064e\u0628\u064b\u0627 \u0628\u0650\u0643\u064f\u0645\u0652 \u0641\u0650\u064a \u0627\u0644\u0646\u064e\u0651\u0634\u0652\u0631\u064e\u0629\u0650 \u0627\u0644\u0625\u0650\u062e\u0652\u0628\u064e\u0627\u0631\u0650\u064a\u064e\u0651\u0629\u0650 '
        '\u0627\u0644\u0623\u064f\u0633\u0652\u0628\u064f\u0648\u0639\u0650\u064a\u064e\u0651\u0629\u0650 \u0644\u0650\u0647\u064e\u0630\u064e\u0627 \u0627\u0644\u0634\u064e\u0651\u0647\u0652\u0631\u0650</p>',
        width: 150,
      );
      for (final box in _boxes(tester)) {
        expect(box.left, greaterThanOrEqualTo(-0.5));
        expect(box.right, lessThanOrEqualTo(150.5));
      }
      expect(_paragraph(tester).size.height, greaterThan(14));
      expect(tester.takeException(), isNull);
    });

    testWidgets('an RTL block in an LTR message keeps its own direction', (
      tester,
    ) async {
      await _pump(
        tester,
        '<div>Hello</div><div dir="rtl">\u0645\u0631\u062d\u0628\u0627</div>',
      );
      final paragraphs = tester
          .renderObjectList<RenderParagraph>(find.byType(RichText))
          .toList();
      expect(paragraphs.first.textDirection, TextDirection.ltr);
      expect(paragraphs.last.textDirection, TextDirection.rtl);
    });
  });

  group('CJK', () {
    testWidgets('Japanese text breaks between characters without spaces', (
      tester,
    ) async {
      // Chrome: ideographs and kana break anywhere; no line overflows the
      // 100px block.
      await _pump(
        tester,
        '<p>\u65e5\u672c\u8a9e\u306e\u30c6\u30ad\u30b9\u30c8\u306f\u5358\u8a9e\u306e\u9593\u306b\u30b9\u30da\u30fc\u30b9\u304c\u306a\u304f\u3066\u3082\u6539\u884c\u3067\u304d\u307e\u3059</p>',
        width: 100,
      );
      final boxes = _boxes(tester);
      expect(boxes.map((box) => box.top).toSet().length, greaterThan(2));
      for (final box in boxes) {
        expect(box.right, lessThanOrEqualTo(100.5));
      }
    });

    testWidgets('lang selects the locale of Han characters', (tester) async {
      await _pump(
        tester,
        '<p lang="ja">\u6f22\u5b57</p><p lang="zh-CN">\u6c49\u5b57</p>',
      );
      final locales = [
        for (final paragraph in tester.renderObjectList<RenderParagraph>(
          find.byType(RichText),
        ))
          (paragraph.text as TextSpan).style?.locale?.languageCode,
      ];
      expect(locales, ['ja', 'zh']);
    });
  });

  group('emoji and combining marks', () {
    const family = '\u{1F468}\u200d\u{1F469}\u200d\u{1F467}';
    const thumb = '\u{1F44D}\u{1F3FD}';

    test('break-all never splits an emoji ZWJ sequence or a modifier', () {
      const text = '$family$thumb';
      final wrap = ParagraphWrap(
        const WrappingTextSpan(wrapping: TextWrapping.breakAll, text: text),
      );
      // One opportunity, between the two clusters.
      expect(wrap.minContentBreaks, [family.length]);
    });

    test('break-all keeps a combining mark with its letter', () {
      final wrap = ParagraphWrap(
        const WrappingTextSpan(
          wrapping: TextWrapping.breakAll,
          text: 'e\u0301a',
        ),
      );
      // Between "e" + U+0301 (two code units) and "a" only, counted in the
      // text with the soft break inserted there (one more code unit).
      expect(wrap.minContentBreaks, [3]);
    });

    testWidgets('emoji sequences render whole and copy intact', (tester) async {
      await _pump(tester, '<p>Hi $family $thumb!</p>');
      expect(_paragraph(tester).text.toPlainText(), 'Hi $family $thumb!');
      expect(tester.takeException(), isNull);
    });

    testWidgets('uppercase keeps combining marks and emoji', (tester) async {
      await _pump(
        tester,
        '<p style="text-transform:uppercase">e\u0301t\u00e9 $family</p>',
      );
      expect(_paragraph(tester).text.toPlainText(), 'E\u0301T\u00c9 $family');
    });
  });
}
