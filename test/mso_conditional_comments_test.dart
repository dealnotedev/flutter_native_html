import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

/// Outlook-only markup in a message: conditional comments, ghost tables and
/// VML. Chrome (and every non-Outlook client) treats the `[if mso]` branch
/// as a comment and shows the downlevel-revealed `[if !mso]` branch.
Future<void> _pump(WidgetTester tester, String html) => tester.pumpWidget(
  MaterialApp(
    home: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 400,
        child: HtmlEmailView(
          html: html,
          config: const HtmlRenderConfig(enableTextSelection: false),
        ),
      ),
    ),
  ),
);

double _height(WidgetTester tester) =>
    tester.getSize(find.byType(HtmlEmailView)).height;

const _body = '<p style="margin:0">Hello reader</p>';

const _ghostTable =
    '<!--[if mso]><table role="presentation" width="600"><tr>'
    '<td style="height:80px">Ghost</td></tr></table><![endif]-->';

const _vmlButton =
    '<!--[if mso]><v:roundrect xmlns:v="urn:schemas-microsoft-com:vml" '
    'href="https://example.com" style="height:40px;width:200px" '
    'arcsize="10%" fillcolor="#0055aa"><w:anchorlock/>'
    '<center>Button</center></v:roundrect><![endif]-->';

const _downlevelRevealed =
    '<!--[if !mso]><!--><p style="margin:0">Visible</p><!--<![endif]-->';

const _officeHead =
    '<head><!--[if gte mso 9]><xml><o:OfficeDocumentSettings>'
    '<o:AllowPNG/><o:PixelsPerInch>96</o:PixelsPerInch>'
    '</o:OfficeDocumentSettings></xml><![endif]--></head>';

void main() {
  testWidgets('an [if mso] ghost table renders nothing and adds no height', (
    tester,
  ) async {
    await _pump(tester, _body);
    final expected = _height(tester);
    await _pump(tester, '$_ghostTable$_body');
    // Chrome: the comment has no box, so the body keeps its height.
    expect(_height(tester), expected);
    expect(find.textContaining('Ghost'), findsNothing);
  });

  testWidgets('VML inside a conditional comment renders nothing', (
    tester,
  ) async {
    await _pump(tester, _body);
    final expected = _height(tester);
    await _pump(tester, '$_vmlButton$_body');
    expect(_height(tester), expected);
    expect(find.textContaining('Button'), findsNothing);
  });

  testWidgets('the downlevel-revealed [if !mso] branch renders', (
    tester,
  ) async {
    await _pump(tester, '$_downlevelRevealed$_body');
    expect(find.textContaining('Visible'), findsOneWidget);
    expect(find.textContaining('Hello reader'), findsOneWidget);
  });

  testWidgets('an Office settings block in the head is ignored', (
    tester,
  ) async {
    await _pump(tester, '<body>$_body</body>');
    final expected = _height(tester);
    await _pump(tester, '<html>$_officeHead<body>$_body</body></html>');
    expect(_height(tester), expected);
    expect(find.textContaining('96'), findsNothing);
  });

  group('document facts', () {
    HtmlDocumentFacts facts(String html) => HtmlEmailParser().parse(html).facts;

    test('report conditional comments, VML and Word markup', () {
      expect(facts(_ghostTable).hasMsoConditionalComments, isTrue);
      expect(facts(_downlevelRevealed).hasMsoConditionalComments, isTrue);
      expect(
        facts(
          '<html>$_officeHead<body></body></html>',
        ).hasMsoConditionalComments,
        isTrue,
      );
      expect(facts(_vmlButton).hasVml, isTrue);
      expect(facts('<html>$_officeHead<body></body></html>').hasVml, isTrue);
      expect(
        facts('<v:rect style="width:10px"></v:rect>').hasVml,
        isTrue,
        reason: 'a VML element outside a comment',
      );
      expect(
        facts(
          '<html xmlns:v="urn:schemas-microsoft-com:vml"><body></body></html>',
        ).hasVml,
        isTrue,
      );
      expect(
        facts('<p class="MsoNormal">Word text<o:p></o:p></p>').isWordHtml,
        isTrue,
      );
      expect(
        facts(
          '<html><head><meta name="Generator" '
          'content="Microsoft Word 15 (filtered medium)"></head>'
          '<body><p>x</p></body></html>',
        ).isWordHtml,
        isTrue,
      );
      expect(
        facts(
          '<html xmlns:w="urn:schemas-microsoft-com:office:word">'
          '<body></body></html>',
        ).isWordHtml,
        isTrue,
      );
    });

    test('are all false for a plain message', () {
      final plain = facts(
        '<html><head><title>Hi</title></head><body><!-- a comment -->'
        '<p class="Message">Hello <b>world</b></p></body></html>',
      );
      expect(plain.hasMsoConditionalComments, isFalse);
      expect(plain.hasVml, isFalse);
      expect(plain.isWordHtml, isFalse);
    });

    test('an [if IE] comment counts, other conditions do not', () {
      expect(
        facts('<!--[if IE]><p>old</p><![endif]-->').hasMsoConditionalComments,
        isTrue,
      );
      expect(facts('<!--[if gte vml 1]><v:shape/><![endif]-->').hasVml, isTrue);
      expect(
        facts('<!--[if lt Iexplorer]>x<![endif]-->').hasMsoConditionalComments,
        isFalse,
      );
    });
  });
}
