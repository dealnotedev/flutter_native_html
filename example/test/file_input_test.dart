import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_native_html_example/demo/demo_mailbox.dart';
import 'package:flutter_native_html_example/demo/email_input.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html_email_renderer_mime/html_email_renderer_mime.dart';

Uint8List bytes(String text) => Uint8List.fromList(text.codeUnits);

void main() {
  test('decodes MIME, declared HTML charset and plain text inputs', () {
    final html = decodeEmailFile((
      'test.HTML',
      Uint8List.fromList([
        ...'<meta charset="windows-1251"><p>'.codeUnits,
        0xcf,
        0xf0,
        0xe8,
        0xe2,
        0xe5,
        0xf2,
        ...'</p>'.codeUnits,
      ]),
    ));
    expect(html.mime.html, contains('\u041f\u0440\u0438\u0432\u0435\u0442'));
    expect(html.bundled, isFalse);
    final eml = decodeEmailFile((
      'test.eml',
      bytes('Content-Type: text/plain\r\n\r\nhello'),
    ));
    expect(eml.mime.plainText?.text, 'hello');
    final txt = decodeEmailFile(('test.txt', bytes('A plain message.')));
    expect(txt.mime.plainText?.text, 'A plain message.');
  });

  test('bounded streams report the size limit and cancel upstream', () async {
    var chunks = 0;
    Stream<List<int>> input() async* {
      for (final chunk in [
        [1, 2],
        [3, 4],
        [5, 6],
      ]) {
        chunks++;
        yield chunk;
      }
    }

    await expectLater(
      readMimeEmailBytes(input(), maxBytes: 3),
      throwsA(isA<MimeEmailLimitException>()),
    );
    expect(chunks, 2);
  });

  test('a newer decode wins when the earlier decode finishes last', () async {
    final firstStarted = Completer<void>();
    final first = Completer<DemoMailboxEntry>();
    final second = Completer<DemoMailboxEntry>();
    final results = <DemoMailboxEntry>[];
    final input = DemoEmailInput(
      onDecoded: results.add,
      onError: fail,
      decode: (data) {
        if (data.$1 == 'first.txt') {
          firstStarted.complete();
          return first.future;
        }
        return second.future;
      },
    );
    final inputBytes = bytes('body');
    final old = input.load('first.txt', () async => inputBytes);
    await firstStarted.future;
    final newest = input.load('second.txt', () async => inputBytes);
    second.complete(decodeEmailFile(('second.txt', inputBytes)));
    await newest;
    first.complete(decodeEmailFile(('first.txt', inputBytes)));
    await old;
    expect(results.single.openedFile, 'second.txt');
  });
}
