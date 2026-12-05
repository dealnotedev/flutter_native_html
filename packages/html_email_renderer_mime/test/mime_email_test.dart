import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html_email_renderer_mime/html_email_renderer_mime.dart';
import 'package:html_email_renderer_mime/src/parsing/mime_email.dart'
    show MimeEmailParser;

Uint8List message(String value) => Uint8List.fromList(utf8.encode(value));

const related = '''From: Example Sender <reader@example.test>
To: Example Group: a@example.test, b@example.test;
Subject: =?UTF-8?Q?caf=C3?= =?UTF-8?Q?=A9?=
Date: 7 Jan 25 05:30 EST
Message-ID: <sample@example.test>
Content-Type: multipart/alternative; boundary=alt

--alt
Content-Type: text/plain; format=flowed; delsp=yes

An example
--alt
Content-Type: multipart/related; boundary=ref; start="<root>"

--ref
Content-Type: image/png; name="logo.png"
Content-ID: <Logo>
Content-Location: ./logo.png
Content-Transfer-Encoding: base64

AQID
--ref
Content-Type: text/html; charset=utf-8
Content-ID: <root>
Content-Location: https://example.test/issue/

<p>Example<img src="cid:LOGO"></p>
--ref--
--alt--
''';

void main() {
  test('reads nested alternatives and related parts in source order', () async {
    final bytes = message(related);
    final email = parseMimeEmail(bytes);
    expect(email.subject, 'café');
    expect(email.headers['subject'], startsWith('=?UTF-8'));
    expect(
      email.from.single,
      const MimeEmailAddress('reader@example.test', name: 'Example Sender'),
    );
    expect(email.to.map((address) => address.address), [
      'a@example.test',
      'b@example.test',
    ]);
    expect(email.date, DateTime.utc(2025, 1, 7, 10, 30));
    expect(email.messageId, 'sample@example.test');
    expect(email.bodyKind, MimeEmailBodyKind.html);
    expect(email.html, '<p>Example<img src="cid:LOGO"></p>');
    expect(email.htmlLocation, Uri.parse('https://example.test/issue/'));
    expect(email.plainText?.format, HtmlPlainTextFormat.flowed);
    expect(email.plainText?.delSp, isTrue);
    expect(email.root.children[1].children.last.path, '2.2');
    expect(email.inlineParts.single.contentId, 'Logo');
    expect(email.inlineParts.single.isReferenced, isTrue);
    expect(email.attachments, isEmpty);
    expect(email.toString(), isNot(contains('reader')));
    expect(await parseMimeEmailInBackground(bytes), email);
    expect(await parseMimeEmailStream(Stream.value(bytes)), email);
  });

  test(
    'uses local CID and Content-Location while remote loading is blocked',
    () {
      final email = parseMimeEmail(message(related));
      final resolver = email.imageResolver();
      expect(email.imageResolver(), resolver);
      expect(
        identical(
          email.imageResolver().inlineAttachments,
          resolver.inlineAttachments,
        ),
        isTrue,
      );
      expect(email.inlineImageBytes('cid:%4cOGO')?.bytes, [1, 2, 3]);
      expect(
        email
            .inlineImageBytes('https://EXAMPLE.test:443/issue/logo.png#unused')
            ?.bytes,
        [1, 2, 3],
      );
      final local = resolver.resolveRequest(
        const HtmlImageRequest(src: './logo.png'),
      );
      expect(local.hasImage, isTrue);
      expect(
        resolver
            .resolveRequest(
              const HtmlImageRequest(src: 'https://example.test/else.png'),
            )
            .blockedRemote,
        isTrue,
      );
      expect(
        email.toHtmlEmailView(preferPlainText: true)?.plainText,
        'An example',
      );
      expect(
        email.toSliverHtmlEmail(preferPlainText: true)?.prepared,
        same(email.toSliverHtmlEmail(preferPlainText: true)?.prepared),
      );
    },
  );

  test(
    'accepts the exact stream limit and cancels the first excess chunk',
    () async {
      var read = 0;
      var cancelled = false;
      Stream<List<int>> stream() async* {
        try {
          for (var n = 0; n < 3; n++) {
            read++;
            yield [n];
          }
        } finally {
          cancelled = true;
        }
      }

      expect(await readMimeEmailBytes(Stream.value([0, 1]), maxBytes: 2), [
        0,
        1,
      ]);
      expect(
        await readMimeEmailBytes(const Stream.empty(), maxBytes: 2),
        isEmpty,
      );
      await expectLater(
        readMimeEmailBytes(stream(), maxBytes: 1),
        throwsA(
          const MimeEmailLimitException(
            MimeEmailLimit.messageBytes,
            observed: 2,
            allowed: 1,
          ),
        ),
      );
      expect(read, 2);
      expect(cancelled, isTrue);
    },
  );

  test('composes mixed parts, skips unrelated files, and cleans filenames', () {
    final email = parseMimeEmail(
      message('''Content-Type: multipart/mixed; boundary=X

--X
Content-Type: text/html

<b>first</b>
--X
Content-Type: text/plain

<second> &
--X
Content-Type: image/png
Content-Disposition: inline
Content-Transfer-Encoding: base64

AQID
--X
Content-Type: application/pdf; name="fallback.pdf"
Content-Disposition: attachment; filename*0*=utf-8''%43%4F%4E; filename*1=.pdf

bytes
--X--
'''),
    );
    expect(email.isComposedBody, isTrue);
    expect(email.html, contains('<b>first</b>'));
    expect(email.html, contains('&lt;second&gt; &amp;'));
    expect(email.html, contains('<img src="cid:'));
    expect(email.inlineParts.single.bytes, [1, 2, 3]);
    expect(email.attachments.single.safeFileName, '_CON.pdf');
  });

  test('transfer encodings and character aliases behave independently', () {
    expect(decodeMimeEmailTransferEncoding('AAE/!\nAA'.codeUnits, 'base64'), [
      0,
      1,
      63,
      0,
    ]);
    expect(
      utf8.decode(
        decodeMimeEmailTransferEncoding(
          'link=3Dfirst=\r\nsecond  \nlast='.codeUnits,
          'quoted-printable',
        ),
      ),
      'link=firstsecond\nlast=',
    );
    expect(decodeMimeEmailText([0x80, 0x91], charset: 'us-ascii'), '€‘');
    expect(decodeMimeEmailText([0xcf, 0xf0], charset: 'windows-1251'), 'Пр');
    expect(
      decodeMimeEmailText([
        0x1b,
        0x24,
        0x42,
        0x24,
        0x22,
      ], charset: 'iso-2022-jp'),
      'あ',
    );
    expect(
      decodeMimeEmailHtml([
        ...'<meta charset=windows-1252><p>'.codeUnits,
        0x80,
      ]),
      endsWith('€'),
    );
    expect(decodeMimeEmailHtml([0xff, 0xfe, 0x43, 0, 0x61, 0]), 'Ca');
    expect(
      decodeMimeEmailHeader('=?UTF-8?Q?caf=C3?= \t =?UTF-8?Q?=A9?='),
      'café',
    );
    expect(decodeMimeEmailHeader('bad\r\nname\u007f'), 'bad  name');
  });

  test('quoted-printable preserves whitespace before soft breaks in HTML', () {
    final email = parseMimeEmail(
      message(
        'Content-Type: text/html; charset=utf-8\r\n'
        'Content-Transfer-Encoding: quoted-printable\r\n\r\n'
        '<table><tr><td =\r\n'
        'align=3D"center">Open =\n'
        'document</td></tr></table> \t\r\n'
        '<p>Footer</p>',
      ),
    );
    expect(
      email.html,
      '<table><tr><td align="center">Open document</td></tr></table>\r\n'
      '<p>Footer</p>',
    );
  });

  test(
    'malformed multipart and depth restrictions degrade without throwing',
    () {
      final missing = parseMimeEmail(
        message('Content-Type: multipart/mixed\n\nfallback'),
      );
      expect(missing.plainText?.text, 'fallback');
      expect(
        missing.warnings.map((x) => x.kind),
        contains(MimeEmailWarningKind.missingBoundary),
      );
      final stopped = parseMimeEmail(
        message(related),
        options: const MimeEmailParseOptions(
          maxDepth: 1,
          decodeAttachments: false,
        ),
      );
      expect(
        stopped.warnings.any((x) => x.limit == MimeEmailLimit.depth),
        isTrue,
      );
      expect(stopped.attachments.every((x) => x.bytes == null), isTrue);
    },
  );

  test('deterministic mutations stop at bounded scanner work', () {
    final random = Random(595);
    final seed = message(related);
    for (var sample = 0; sample < 2000; sample++) {
      final bytes = Uint8List.fromList(
        seed.sublist(
          0,
          sample.isEven ? seed.length : random.nextInt(seed.length),
        ),
      );
      for (var n = 0; n < 5 && bytes.isNotEmpty; n++) {
        bytes[random.nextInt(bytes.length)] = random.nextInt(256);
      }
      parseMimeEmail(bytes);
      expect(
        MimeEmailParser.debugBytesScanned,
        lessThanOrEqualTo(34 * bytes.length),
      );
    }
  });
}
