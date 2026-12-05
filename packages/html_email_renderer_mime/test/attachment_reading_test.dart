import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:html_email_renderer_mime/html_email_renderer_mime.dart';
import 'package:html_email_renderer_mime/src/parsing/mime_email.dart'
    show MimeEmailParser;

const _metadata = MimeEmailParseOptions(decodeAttachments: false);
const _retain = MimeEmailParseOptions(
  decodeAttachments: false,
  retainAttachmentSource: true,
);

Uint8List _bytes(String source) => Uint8List.fromList(ascii.encode(source));

String _attachment(String name, String encoding, String body) =>
    'Content-Type: application/octet-stream\r\n'
    'Content-Disposition: attachment; filename="$name"\r\n'
    'Content-Transfer-Encoding: $encoding\r\n\r\n$body';

Uint8List _message() => _bytes(
  'Content-Type: multipart/mixed; boundary=split\r\n\r\n'
  '--split\r\nContent-Type: text/plain\r\n\r\nHello\r\n'
  '--split\r\n${_attachment('first.bin', 'base64', 'AP\r\n8=')}\r\n'
  '--split\r\n${_attachment('second.bin', 'quoted-printable', 'Z=00=FF')}\r\n'
  '--split--\r\nIgnored trailer',
);

void main() {
  test('retains only explicit on-demand reads and snapshots caller bytes', () {
    final input = _message();
    final metadata = parseMimeEmail(input, options: _metadata);
    final scanWithMetadata = MimeEmailParser.debugBytesScanned;
    final lazy = parseMimeEmail(input, options: _retain);
    expect(MimeEmailParser.debugBytesScanned, scanWithMetadata);

    input.fillRange(0, input.length, 0);
    expect(lazy.plainText?.text, 'Hello');
    expect(lazy.attachments.map((part) => part.partPath), ['2', '3']);
    expect(lazy.attachments.map((part) => part.safeFileName), [
      'first.bin',
      'second.bin',
    ]);
    expect(metadata.attachments.every((part) => !part.canReadBytes), isTrue);
    expect(metadata.attachments.map((part) => part.readBytes()), [null, null]);
    expect(lazy.attachments.every((part) => part.canReadBytes), isTrue);
    expect(lazy.attachments.map((part) => part.readBytes()), [
      [0, 255],
      [90, 0, 255],
    ]);
    expect(lazy.attachments.map((part) => part.bytes), [null, null]);
    final bytes = lazy.attachments.first.readBytes()!;
    expect(() => bytes[0] = 1, throwsUnsupportedError);
    expect(lazy.attachments.first.readBytes(), [0, 255]);
  });

  test(
    'roundtrips lazy source through stream and isolate entry points',
    () async {
      final input = _message();
      final expected = parseMimeEmail(input, options: _retain);
      final background = await parseMimeEmailInBackground(
        input,
        options: _retain,
      );
      final stream = await parseMimeEmailStream(
        Stream.value(input),
        options: _retain,
      );

      expect(background, expected);
      expect(stream, expected);
      expect(stream.hashCode, expected.hashCode);
      expect(background.attachments.last.readBytes(), [90, 0, 255]);
      expect(_metadata.copyWith(retainAttachmentSource: true), _retain);
      expect(_metadata, isNot(_retain));
    },
  );

  test('uses the same decoded byte cap across transfer encodings', () {
    for (final (encoding, encoded, decoded) in [
      ('base64', 'AP\r\n8=', [0, 255]),
      ('quoted-printable', ' Z\t  \r\n=00=FF   ', [32, 90, 13, 10, 0, 255]),
      ('quoted-printable', '=20=\r\nZ', [32, 90]),
      ('binary', 'Plain bytes', 'Plain bytes'.codeUnits),
      ('x-unknown', 'Unknown', 'Unknown'.codeUnits),
    ]) {
      final input = _bytes(_attachment('one.bin', encoding, encoded));
      final lazy = parseMimeEmail(input, options: _retain).attachments.single;
      final eager = parseMimeEmail(input).attachments.single;
      for (final part in [lazy, eager]) {
        expect(part.readBytes(maxDecodedBytes: decoded.length), decoded);
        expect(
          () => part.readBytes(maxDecodedBytes: decoded.length - 1),
          throwsA(
            MimeEmailLimitException(
              MimeEmailLimit.attachmentBytes,
              allowed: decoded.length - 1,
              observed: decoded.length,
            ),
          ),
        );
      }
    }
  });

  test('keeps eager bytes and accepts zero-length reads', () {
    final input = _bytes(_attachment('empty.bin', 'base64', ' \r\n'));
    final eager = parseMimeEmail(input).attachments.single;
    final retainedEager = parseMimeEmail(
      input,
      options: _retain.copyWith(decodeAttachments: true),
    ).attachments.single;
    final lazy = parseMimeEmail(input, options: _retain).attachments.single;

    expect(retainedEager, eager);
    expect(eager.readBytes(), same(eager.bytes));
    expect(lazy.canReadBytes, isTrue);
    expect(lazy.readBytes(maxDecodedBytes: 0), isEmpty);
    expect(() => lazy.readBytes(maxDecodedBytes: -1), throwsRangeError);
  });
}
