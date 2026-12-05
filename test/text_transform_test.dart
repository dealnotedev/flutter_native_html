import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _pump(WidgetTester tester, String html) => tester.pumpWidget(
  MaterialApp(
    home: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 600, child: HtmlEmailView(html: html)),
    ),
  ),
);

/// The plain text of the first paragraph.
String _text(WidgetTester tester) => tester
    .renderObjectList<RenderParagraph>(find.byType(RichText))
    .first
    .text
    .toPlainText(includeSemanticsLabels: false);

void main() {
  group('Chrome special casing and word boundaries', () {
    // Chrome's innerText for each transform.
    for (final (transform, input, chrome) in const [
      ('capitalize', 'a.b.c', 'A.B.C'),
      ('capitalize', 'x_y', 'X_y'),
      ('capitalize', '\u01c6ungla', '\u01c5ungla'),
      ('capitalize', '\ufb01sh', 'Fish'),
      ('uppercase', '\ufb01ne', 'FINE'),
      ('uppercase', '\u0149', '\u02bcN'),
      ('lowercase', '\u0391\u03a3.\u0392', '\u03b1\u03c3.\u03b2'),
      ('lowercase', '\u0130', 'i\u0307'),
    ]) {
      testWidgets('$transform $input', (tester) async {
        await _pump(tester, '<p style="text-transform:$transform">$input</p>');
        expect(_text(tester), chrome);
      });
    }
  });

  group('uppercase', () {
    testWidgets('German sharp s becomes SS', (tester) async {
      // Chrome: "STRASSE".
      await _pump(
        tester,
        '<p style="text-transform:uppercase">Stra\u00dfe</p>',
      );
      expect(_text(tester), 'STRASSE');
    });

    testWidgets('Turkish i keeps its dot with lang=tr', (tester) async {
      // Chrome: "İSTANBUL" in Turkish, "ISTANBUL" otherwise.
      await _pump(
        tester,
        '<p lang="tr" style="text-transform:uppercase">istanbul</p>',
      );
      expect(_text(tester), '\u0130STANBUL');
      await _pump(tester, '<p style="text-transform:uppercase">istanbul</p>');
      expect(_text(tester), 'ISTANBUL');
    });

    testWidgets('Cyrillic and Greek letters', (tester) async {
      await _pump(
        tester,
        '<p style="text-transform:uppercase">\u043f\u0440\u0438\u0432\u0435\u0442 \u03b1\u03b2\u03b3</p>',
      );
      expect(
        _text(tester),
        '\u041f\u0420\u0418\u0412\u0415\u0422 \u0391\u0392\u0393',
      );
    });
  });

  group('lowercase', () {
    testWidgets('Greek capital sigma at the end of a word is final', (
      tester,
    ) async {
      // Chrome: "οδυσσευς" ends with the final sigma U+03C2.
      await _pump(
        tester,
        '<p style="text-transform:lowercase">\u039f\u0394\u03a5\u03a3\u03a3\u0395\u03a5\u03a3 \u03a3\u0391</p>',
      );
      expect(
        _text(tester),
        '\u03bf\u03b4\u03c5\u03c3\u03c3\u03b5\u03c5\u03c2 \u03c3\u03b1',
      );
    });

    testWidgets('Turkish dotless i with lang=tr', (tester) async {
      await _pump(
        tester,
        '<p lang="tr" style="text-transform:lowercase">ISPARTA \u0130ZM\u0130R</p>',
      );
      expect(_text(tester), '\u0131sparta izmir');
    });
  });

  group('capitalize', () {
    testWidgets('non-ASCII words are capitalized once', (tester) async {
      // The ASCII \b\w pattern capitalized the letter after "é" and never
      // capitalized Cyrillic words. Chrome: "Élan Été Привет Мир".
      await _pump(
        tester,
        '<p style="text-transform:capitalize">\u00e9lan \u00e9t\u00e9 \u043f\u0440\u0438\u0432\u0435\u0442 \u043c\u0438\u0440</p>',
      );
      expect(
        _text(tester),
        '\u00c9lan \u00c9t\u00e9 \u041f\u0440\u0438\u0432\u0435\u0442 \u041c\u0438\u0440',
      );
    });

    testWidgets('apostrophes stay inside words, full stops do not', (
      tester,
    ) async {
      // Chrome 159: "Don't Stop E.G. L'été" ("a.b.c" is "A.B.C").
      await _pump(
        tester,
        "<p style=\"text-transform:capitalize\">don't stop e.g. l'\u00e9t\u00e9</p>",
      );
      expect(_text(tester), "Don't Stop E.G. L'\u00e9t\u00e9");
    });

    testWidgets('a word split by an inline element is one word', (
      tester,
    ) async {
      // Chrome: "Hello World", not "Hello WoRld".
      await _pump(
        tester,
        '<p style="text-transform:capitalize">hello wo<b>rld</b> '
        '<i>again</i></p>',
      );
      expect(_text(tester), 'Hello World Again');
    });

    testWidgets('a block or a line break starts a new word', (tester) async {
      await _pump(
        tester,
        '<div style="text-transform:capitalize">one<br>two</div>',
      );
      expect(_text(tester), 'One\nTwo');
    });

    testWidgets('numbers and hyphens', (tester) async {
      // Chrome: "3rd Well-Known".
      await _pump(
        tester,
        '<p style="text-transform:capitalize">3rd well-known</p>',
      );
      expect(_text(tester), '3rd Well-Known');
    });
  });

  testWidgets('full-width maps ASCII to the full-width forms', (tester) async {
    await _pump(tester, '<p style="text-transform:full-width">Ab 12!</p>');
    expect(_text(tester), '\uff21\uff42\u3000\uff11\uff12\uff01');
  });
}
