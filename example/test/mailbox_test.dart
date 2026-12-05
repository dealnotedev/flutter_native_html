import 'package:flutter_native_html_example/demo/demo_images.dart';
import 'package:flutter_native_html_example/demo/demo_mailbox.dart';
import 'package:flutter_native_html_example/demo/demo_messages.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('bundled EML stays ASCII and parses into readable messages', () {
    final mailbox = DemoMailbox.loadSync();
    expect(mailbox.messages, hasLength(demoMessages.length));
    expect(
      demoMessages.every(
        (source) => source.codeUnits.every((unit) => unit < 128),
      ),
      isTrue,
    );
    expect(
      mailbox.messages.every(
        (entry) => entry.mime.hasHtml || entry.mime.hasPlainText,
      ),
      isTrue,
    );
    for (final (id, text) in [
      ('russian', '\u041f\u0440\u0438\u0432\u0435\u0442'),
      ('japanese', '\u30c6\u30b9\u30c8'),
      ('hebrew', '\u05e9\u05dc\u05d5\u05dd'),
    ]) {
      final entry = mailbox.messages.singleWhere(
        (entry) => entry.mime.messageId == '$id@example.com',
      );
      expect(entry.subject, text);
      expect(entry.analysis.plainText, contains(text));
    }

    final thread = mailbox.threads.singleWhere(
      (group) => group.messages.length == 4,
    );
    expect(thread.newest.mime.messageId, 'workshop-4@example.com');
    expect(thread.messages[2].mime.hasPlainText, isTrue);
  });

  test('only synthetic hosts appear and images are cached locally', () async {
    final mailbox = DemoMailbox.loadSync();
    for (final entry in mailbox.messages) {
      final uris = [
        for (final link in entry.analysis.links) link.resolvedUri,
        for (final resource in entry.analysis.resources) resource.uri,
      ];
      for (final uri in uris.whereType<Uri>()) {
        final host = uri.host;
        if (host.isEmpty) continue;
        expect(
          host == 'example.com' ||
              host.endsWith('.example.com') ||
              host.endsWith('.example') ||
              host.endsWith('.test'),
          isTrue,
        );
        if (host == 'img.demo.example') {
          expect(await demoImageCache.read(uri), isNotNull);
        }
      }
    }
  });
}
