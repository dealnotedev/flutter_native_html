import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:html_email_renderer_mime/html_email_renderer_mime.dart';

void main() {
  const vectors = <(String, List<int>, String)>[
    ('utf-8', [0xef, 0xbb, 0xbf, 0xc3, 0xa9], 'é'),
    ('utf-16', [0xff, 0xfe, 0x3d, 0xd8, 0x00, 0xde], '😀'),
    ('utf-16le', [0xe9, 0x00], 'é'),
    ('utf-16be', [0x00, 0xe9], 'é'),
    ('windows-1250', [0xb9], 'ą'),
    ('windows-1251', [0xcf, 0xf0, 0xe8, 0xe2, 0xe5, 0xf2], 'Привет'),
    ('windows-1252', [0x93, 0x94, 0x80], '“”€'),
    ('windows-1253', [0xe1], 'α'),
    ('windows-1254', [0xf0], 'ğ'),
    ('windows-1255', [0xf9], 'ש'),
    ('windows-1256', [0xd4], 'ش'),
    ('windows-1257', [0xe2], 'ā'),
    ('windows-1258', [0xf0], 'đ'),
    ('windows-874', [0xa1], 'ก'),
    ('iso-8859-2', [0xb1], 'ą'),
    ('iso-8859-3', [0xa1], 'Ħ'),
    ('iso-8859-4', [0xe0], 'ā'),
    ('iso-8859-5', [0xb6], 'Ж'),
    ('iso-8859-6', [0xd4], 'ش'),
    ('iso-8859-7', [0xe1], 'α'),
    ('iso-8859-8', [0xf9], 'ש'),
    ('iso-8859-10', [0xa9], 'Đ'),
    ('iso-8859-13', [0xe0], 'ą'),
    ('iso-8859-14', [0xf0], 'ŵ'),
    ('iso-8859-15', [0xa4], '€'),
    ('iso-8859-16', [0xba], 'ș'),
    ('ibm866', [0x86], 'Ж'),
    ('koi8-r', [0xf0, 0xd2, 0xc9, 0xd7, 0xc5, 0xd4], 'Привет'),
    ('koi8-u', [0xa6], 'і'),
    ('gbk', [0xd6, 0xd0, 0xce, 0xc4], '中文'),
    ('gb18030', [0xd6, 0xd0, 0xce, 0xc4], '中文'),
    ('big5', [0xa4, 0xa4, 0xa4, 0xe5], '中文'),
    ('euc-kr', [0xc7, 0xd1, 0xb1, 0xdb], '한글'),
    ('euc-jp', [0xa5, 0xc6, 0xa5, 0xb9, 0xa5, 0xc8], 'テスト'),
    ('shift_jis', [0x83, 0x65, 0x83, 0x58, 0x83, 0x67], 'テスト'),
    (
      'iso-2022-jp',
      [0x1b, 0x24, 0x42, 0x25, 0x46, 0x25, 0x39, 0x25, 0x48, 0x1b, 0x28, 0x42],
      'テスト',
    ),
  ];

  test('includes an independent vector for every built-in charset', () {
    expect(
      vectors.map((vector) => vector.$1),
      unorderedEquals(MimeEmailCharsets.builtIn),
    );
  });
  for (final (label, bytes, text) in vectors) {
    test('decodes $label', () {
      expect(decodeMimeEmailText(bytes, charset: label), text);
    });
  }

  test('recognizes aliases and tolerates malformed legacy sequences', () {
    expect(MimeEmailCharsets.normalizeLabel(' GB_2312-80*zh '), 'gbk');
    expect(decodeMimeEmailText([0x93, 0x80], charset: 'ISO-8859-1'), '“€');
    expect(decodeMimeEmailText([0x83], charset: 'cp932'), '\ufffd');
    expect(
      decodeMimeEmailText([0x81, 0x30, 0x81, 0x30], charset: 'gb18030'),
      '\ufffd',
    );
    expect(decodeMimeEmailText([0xf1], charset: 'unknown'), 'ñ');
    expect(decodeMimeEmailHeader('=?ISO-2022-JP?B?GyRCJUYlOSVIGyhC?='), 'テスト');
  });

  test('HTML charset priority follows the MIME header, BOM and HTML prescan', () {
    final html = [
      ...ascii.encode(
        '<!-- <meta charset="utf-16"> -->'
        '<meta http-equiv="content-type" content="text/html; charset=windows-1251">',
      ),
      0xcf,
      0xf0,
      0xe8,
      0xe2,
      0xe5,
      0xf2,
    ];
    expect(decodeMimeEmailHtml(html), endsWith('Привет'));
    expect(
      decodeMimeEmailHtml(html, charset: 'windows-1252'),
      endsWith('Ïðèâåò'),
    );
    expect(
      decodeMimeEmailHtml([
        0xef,
        0xbb,
        0xbf,
        ...utf8.encode('<meta charset="windows-1251">é'),
      ]),
      endsWith('é'),
    );

    final mislabeled = parseMimeEmail(
      Uint8List.fromList(
        utf8.encode('Content-Type: text/plain; charset=us-ascii\n\nCafé'),
      ),
    );
    expect(mislabeled.plainText?.text, 'Café');
    expect(
      mislabeled.warnings.single.kind,
      MimeEmailWarningKind.charsetMismatch,
    );
  });
}
