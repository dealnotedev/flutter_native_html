import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

// The target details of a link: its scheme, and the parts of mailto:
// (RFC 6068) and tel: (RFC 3966) links. Parsing never fetches anything.

HtmlMailtoInfo _mailto(String href) =>
    HtmlMailtoInfo.tryParse(Uri.parse(href))!;

HtmlTelInfo? _tel(String href) => HtmlTelInfo.tryParse(Uri.parse(href));

void main() {
  group('HtmlMailtoInfo.tryParse', () {
    test('splits recipients, subject, body and other header fields', () {
      final mail = _mailto(
        'mailto:a@x.test,b@x.test?cc=c@x.test&bcc=d@x.test'
        '&subject=Hi%20there&body=L1%0D%0AL2&In-Reply-To=%3Cid%40x%3E',
      );
      expect(mail.to, ['a@x.test', 'b@x.test']);
      expect(mail.cc, ['c@x.test']);
      expect(mail.bcc, ['d@x.test']);
      expect(mail.subject, 'Hi there');
      expect(mail.body, 'L1\r\nL2');
      expect(mail.headers, {'in-reply-to': '<id@x>'});
    });

    test('appends to= fields, matched case-insensitively', () {
      final mail = _mailto('mailto:?To=a@x.test&to=b@x.test,%20c@x.test&CC=');
      expect(mail.to, ['a@x.test', 'b@x.test', 'c@x.test']);
      expect(mail.cc, isEmpty);
    });

    test('keeps + and malformed escapes literally', () {
      expect(_mailto('mailto:a+b@x.test').to, ['a+b@x.test']);
      expect(_mailto('mailto:x@x.test?subject=a+b').subject, 'a+b');
      expect(_mailto('mailto:x@x.test?subject=%E0%A4').subject, '%E0%A4');
      expect(_mailto('mailto:x@x.test?subject=caf%C3%A9').subject, 'café');
    });

    test('takes the first subject and body and the first of a header', () {
      final mail = _mailto(
        'mailto:x@x.test?subject=one&subject=two&body=a&body=b'
        '&X-Tag=1&x-tag=2',
      );
      expect(mail.subject, 'one');
      expect(mail.body, 'a');
      expect(mail.headers, {'x-tag': '1'});
    });

    test('never throws and is null for other schemes', () {
      expect(HtmlMailtoInfo.tryParse(Uri.parse('https://x.test')), isNull);
      expect(_mailto('mailto:').to, isEmpty);
      expect(_mailto('mailto:%%%?&&=&subject').to, ['%%%']);
    });

    test('is unmodifiable, compared by value, and hides the body', () {
      final mail = _mailto('mailto:a@x.test?body=secret&subject=S');
      expect(() => mail.to.add('b'), throwsUnsupportedError);
      expect(() => mail.headers['x'] = 'y', throwsUnsupportedError);
      expect(mail, _mailto('mailto:a@x.test?subject=S&body=secret'));
      expect(
        mail.hashCode,
        _mailto('mailto:a@x.test?subject=S&body=secret').hashCode,
      );
      expect(mail, isNot(_mailto('mailto:a@x.test?body=other&subject=S')));
      expect(mail.toString(), isNot(contains('secret')));
      expect(mail.toString(), contains('a@x.test'));
    });
  });

  group('HtmlTelInfo.tryParse', () {
    test('drops separators and reads the extension', () {
      final tel = _tel('tel:+1-201-555-0123;ext=1234')!;
      expect(tel.number, '+12015550123');
      expect(tel.extension, '1234');
      expect(tel.isGlobal, isTrue);
    });

    test('keeps the letters of vanity numbers, upper-cased', () {
      final tel = _tel('tel:1-800-flowers')!;
      expect(tel.number, '1800FLOWERS');
      expect(tel.isGlobal, isFalse);
      expect(tel.extension, isNull);
    });

    test('tolerates tel://, spaces and encoded separators', () {
      expect(_tel('tel://+44%2020%207946%200000')!.number, '+442079460000');
      expect(
        _tel('tel:(555)%20123.4567;phone-context=x.test')!.number,
        '5551234567',
      );
    });

    test('is null without a digit or for other schemes', () {
      expect(_tel('tel:'), isNull);
      expect(_tel('tel:abc'), isNull);
      expect(HtmlTelInfo.tryParse(Uri.parse('sms:+1555')), isNull);
    });
  });

  group('HtmlLinkInfo details', () {
    test('scheme is lower case and null for relative links', () {
      expect(HtmlLinkInfo.fromHref('HTTPS://x.test', text: '').scheme, 'https');
      expect(HtmlLinkInfo.fromHref('page.html', text: '').scheme, isNull);
      expect(HtmlLinkInfo.fromHref('#top', text: '').scheme, isNull);
    });

    test('mailto and tel are parsed only for their schemes', () {
      final mail = HtmlLinkInfo.fromHref(
        'mailto:help@x.test?subject=Hi',
        text: 'Write',
      );
      expect(mail.mailto!.to, ['help@x.test']);
      expect(mail.mailto!.subject, 'Hi');
      expect(mail.tel, isNull);
      final tel = HtmlLinkInfo.fromHref('tel:+15550100', text: 'Call');
      expect(tel.tel!.number, '+15550100');
      expect(tel.mailto, isNull);
      // sms: and callto: are not parsed; the uri is there.
      final sms = HtmlLinkInfo.fromHref('sms:+15550100', text: 'Text');
      expect(sms.tel, isNull);
      expect(sms.mailto, isNull);
      expect(sms.scheme, 'sms');
    });

    test('the details are computed once', () {
      final link = HtmlLinkInfo.fromHref('mailto:a@x.test', text: 'a');
      expect(identical(link.mailto, link.mailto), isTrue);
      // A copy with a rect has equal details.
      expect(link.withGlobalRect(Rect.zero).mailto, link.mailto);
    });
  });

  testWidgets('a tapped mailto link reports its parts', (tester) async {
    final taps = <HtmlLinkInfo>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 400,
            child: HtmlEmailView(
              html:
                  '<p><a href="mailto:team@x.test?cc=boss@x.test'
                  '&subject=Report">Write to us</a></p>',
              config: HtmlRenderConfig(
                links: HtmlLinkCallbacks(onTap: taps.add),
              ),
            ),
          ),
        ),
      ),
    );
    final paragraph = tester.renderObject<RenderParagraph>(
      find.byType(RichText).first,
    );
    await tester.tapAt(paragraph.localToGlobal(const Offset(10, 7)));
    await tester.pump(const Duration(milliseconds: 500));
    expect(taps.single.mailto, isNotNull);
    expect(taps.single.mailto!.to, ['team@x.test']);
    expect(taps.single.mailto!.cc, ['boss@x.test']);
    expect(taps.single.mailto!.subject, 'Report');
  });
}
