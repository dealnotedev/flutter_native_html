import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _pump(WidgetTester tester, String html, {double width = 600}) =>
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

/// The box of the [nth] occurrence of [char] in the first paragraph.
TextBox _box(WidgetTester tester, String char, {int nth = 0}) {
  final paragraph = _paragraph(tester);
  final text = paragraph.text.toPlainText(includeSemanticsLabels: false);
  var index = text.indexOf(char);
  for (var i = 0; i < nth; i++) {
    index = text.indexOf(char, index + 1);
  }
  return paragraph
      .getBoxesForSelection(
        TextSelection(baseOffset: index, extentOffset: index + 1),
      )
      .first;
}

/// The style of the first text run of the first paragraph.
TextStyle _style(WidgetTester tester) {
  TextStyle? found;
  _paragraph(tester).text.visitChildren((span) {
    if (span is TextSpan && (span.text?.trim().isNotEmpty ?? false)) {
      found = span.style;
      return false;
    }
    return true;
  });
  return found!;
}

Future<String?> _copyAll(WidgetTester tester) async {
  String? clipboard;
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'Clipboard.setData') {
      clipboard = (call.arguments as Map)['text'] as String;
    }
    return null;
  });
  addTearDown(
    () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
  );
  await tester.pumpAndSettle();
  tester
      .state<SelectableRegionState>(find.byType(SelectableRegion))
      .selectAll(SelectionChangedCause.keyboard);
  Actions.invoke(
    tester.element(find.byType(RichText).first),
    CopySelectionTextIntent.copy,
  );
  await tester.pump();
  return clipboard;
}

void main() {
  group('word-spacing', () {
    testWidgets('adds space after each space', (tester) async {
      // Chrome (14px Ahem-like font): "a" 14px, the space 14 + 10px, so
      // "b" starts at 38px.
      await _pump(tester, '<p style="word-spacing:10px">a b</p>');
      expect(_box(tester, 'b').left, 38);
    });

    testWidgets('em lengths resolve against the font size', (tester) async {
      await _pump(tester, '<p style="word-spacing:0.5em">a b</p>');
      expect(_style(tester).wordSpacing, 7);
    });

    testWidgets('a percentage is of the font size', (tester) async {
      // Chrome (Ahem 14px): `word-spacing:50%` makes "a b" 49px wide.
      await _pump(tester, '<p style="word-spacing:50%">a b</p>');
      expect(_style(tester).wordSpacing, 7);
      expect(_box(tester, 'b').left, 35);
    });

    testWidgets('normal and inherit', (tester) async {
      await _pump(
        tester,
        '<div style="word-spacing:4px"><p style="word-spacing:normal">a</p>'
        '<p style="word-spacing:inherit">b</p></div>',
      );
      final styles = [
        for (final p in tester.renderObjectList<RenderParagraph>(
          find.byType(RichText),
        ))
          (p.text as TextSpan).style!.wordSpacing,
      ];
      expect(styles, [0, 4]);
    });
  });

  group('letter-spacing', () {
    for (final (value, px) in [
      ('2px', 2.0),
      ('0.5em', 7.0),
      ('3pt', 4.0),
      // The root font size is the view's 14px default here.
      ('0.25rem', 3.5),
      ('-1px', -1.0),
      // A percentage is of the font size: Chrome's "abc" is 46.2px wide.
      ('10%', 1.4),
    ]) {
      testWidgets('$value is $px px', (tester) async {
        await _pump(tester, '<p style="letter-spacing:$value">abc</p>');
        expect(_style(tester).letterSpacing, closeTo(px, 0.001));
      });
    }
  });

  group('text-shadow', () {
    testWidgets('several shadows with offsets, blur and colours', (
      tester,
    ) async {
      await _pump(
        tester,
        '<p style="color:#123456;text-shadow:1px 2px 4px red, '
        '#00f -1px -1px, 0 0 0">Shadow</p>',
      );
      final shadows = _style(tester).shadows!;
      expect(shadows, hasLength(3));
      expect(shadows[0].color, const Color(0xffff0000));
      expect(shadows[0].offset, const Offset(1, 2));
      // CSS blur radius 4px is a Gaussian of deviation 2px, which Flutter
      // reaches with a blur radius of (2 - 0.5) / 0.57735.
      expect(shadows[0].blurSigma, closeTo(2, 0.001));
      expect(shadows[1].color, const Color(0xff0000ff));
      expect(shadows[1].offset, const Offset(-1, -1));
      // Without a colour: the text colour.
      expect(shadows[2].color, const Color(0xff123456));
    });

    testWidgets('none, an invalid value and hidden text draw none', (
      tester,
    ) async {
      await _pump(tester, '<p style="text-shadow:none">a</p>');
      expect(_style(tester).shadows, isNull);
      // An invalid value draws none.
      await _pump(tester, '<p style="text-shadow:1px">a</p>');
      expect(_style(tester).shadows, isNull);
      await _pump(
        tester,
        '<p style="visibility:hidden;text-shadow:1px 1px red">a</p>',
      );
      expect(_style(tester).shadows, isNull);
    });
  });

  group('font-variant', () {
    testWidgets('numeric values become OpenType features', (tester) async {
      await _pump(
        tester,
        '<p style="font-variant-numeric:tabular-nums oldstyle-nums '
        'diagonal-fractions ordinal slashed-zero">1/2</p>',
      );
      expect(
        _style(tester).fontFeatures,
        containsAll(const [
          FontFeature.enable('tnum'),
          FontFeature.enable('onum'),
          FontFeature.enable('frac'),
          FontFeature.enable('ordn'),
          FontFeature.enable('zero'),
        ]),
      );
    });

    testWidgets('lining and proportional figures', (tester) async {
      await _pump(
        tester,
        '<p style="font-variant-numeric:lining-nums proportional-nums">1</p>',
      );
      expect(
        _style(tester).fontFeatures,
        containsAll(const [
          FontFeature.enable('lnum'),
          FontFeature.enable('pnum'),
        ]),
      );
    });

    testWidgets('small caps the font lacks are synthesized', (tester) async {
      // The test font has no smcp feature. Chrome then draws the lower-case
      // letters as capitals at 70% of the font size.
      await _pump(tester, '<p style="font-variant:small-caps">Hello</p>');
      final paragraph = _paragraph(tester);
      expect(paragraph.text.toPlainText(), 'HELLO');
      expect(_box(tester, 'H').bottom - _box(tester, 'H').top, 14);
      // The small capitals are 9.8px glyphs.
      final e = paragraph.getBoxesForSelection(
        const TextSelection(baseOffset: 1, extentOffset: 2),
      );
      expect(e.single.right - e.single.left, closeTo(9.8, 0.01));
      // Copying gives the letters as written.
      expect(await _copyAll(tester), 'Hello');
    });

    testWidgets('all-small-caps shrinks the capitals too', (tester) async {
      await _pump(tester, '<p style="font-variant-caps:all-small-caps">Ab</p>');
      final paragraph = _paragraph(tester);
      final a = paragraph.getBoxesForSelection(
        const TextSelection(baseOffset: 0, extentOffset: 1),
      );
      expect(a.single.right - a.single.left, closeTo(9.8, 0.01));
    });
  });

  group('soft hyphens and hyphens', () {
    testWidgets('a soft hyphen takes no space where the line does not break', (
      tester,
    ) async {
      // Chrome: "supercali" is 9 letters (126px); the soft hyphen draws
      // nothing.
      await _pump(tester, '<p>super&shy;cali x</p>');
      expect(_box(tester, 'x').left, 140);
    });

    testWidgets('a soft hyphen is a break opportunity', (tester) async {
      // Chrome breaks after "super" and draws a hyphen there; Flutter breaks
      // at the same place but draws no hyphen (an engine limitation).
      await _pump(tester, '<p>super&shy;cali</p>', width: 100);
      final c = _box(tester, 'c');
      expect(c.left, 0);
      expect(c.top, greaterThan(0));
    });

    testWidgets('hyphens:auto renders without hyphenation', (tester) async {
      await _pump(
        tester,
        '<p style="hyphens:auto;-webkit-hyphens:auto" lang="en">'
        'internationalization</p>',
        width: 100,
      );
      expect(tester.takeException(), isNull);
      expect(_paragraph(tester).text.toPlainText(), 'internationalization');
    });
  });

  group('word-break', () {
    testWidgets('keep-all breaks Korean only between words', (tester) async {
      // Chrome (100px, 14px glyphs): "안녕하세요" (70px) fits, the space,
      // then "반갑습니다" moves whole to the second line. Without keep-all
      // the first line would take seven syllables.
      await _pump(
        tester,
        '<p style="word-break:keep-all">안녕하세요 반갑습니다</p>',
        width: 100,
      );
      final second = _box(tester, '반');
      expect(second.left, 0);
      expect(second.top, greaterThan(0));
      // The word joiners that keep the words whole are not copied.
      expect(await _copyAll(tester), '안녕하세요 반갑습니다');
    });

    testWidgets('without keep-all Korean breaks between syllables', (
      tester,
    ) async {
      await _pump(tester, '<p>안녕하세요 반갑습니다</p>', width: 100);
      expect(_box(tester, '반').top, 0);
    });

    testWidgets('break-all breaks a long word at the line end', (tester) async {
      // Chrome: 7 letters (98px) fit on the first line of 100px.
      await _pump(
        tester,
        '<p style="word-break:break-all">abcdefghijklmn</p>',
        width: 100,
      );
      final h = _box(tester, 'h');
      expect(h.left, 0);
      expect(h.top, greaterThan(0));
    });

    testWidgets('overflow-wrap:anywhere and break-word wrap a long word', (
      tester,
    ) async {
      for (final value in ['anywhere', 'break-word']) {
        await _pump(
          tester,
          '<p style="overflow-wrap:$value">abcdefghijklmn</p>',
          width: 100,
        );
        expect(_box(tester, 'h').left, 0, reason: value);
      }
    });
  });
}
