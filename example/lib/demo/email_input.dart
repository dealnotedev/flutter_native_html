import 'package:flutter/foundation.dart';
import 'package:html_email_renderer_mime/html_email_renderer_mime.dart';

import 'demo_mailbox.dart';

const maxEmailInputBytes = 20 * 1024 * 1024;
const emailInputExtensions = ['eml', 'html', 'htm', 'txt'];

DemoMailboxEntry decodeEmailFile((String, Uint8List) input) {
  final (name, bytes) = input;
  if (bytes.length > maxEmailInputBytes) {
    throw MimeEmailLimitException(
      MimeEmailLimit.messageBytes,
      observed: bytes.length,
      allowed: maxEmailInputBytes,
    );
  }
  final extension = name.split('.').last.toLowerCase();
  final mime = switch (extension) {
    'html' || 'htm' => MimeEmail.fromBodies(
      html: decodeMimeEmailHtml(bytes),
      subject: name,
    ),
    'txt' => MimeEmail.fromBodies(
      plainText: decodeMimeEmailText(bytes),
      subject: name,
    ),
    _ => parseMimeEmail(
      bytes,
      options: const MimeEmailParseOptions(
        maxMessageBytes: maxEmailInputBytes,
        decodeAttachments: false,
      ),
    ),
  };
  return DemoMailboxEntry.fromMime(mime, openedFile: name);
}

typedef DecodeDemoFile = Future<DemoMailboxEntry> Function((String, Uint8List));

/// Accepts results only from the newest open, drag, or platform request.
class DemoEmailInput {
  DemoEmailInput({
    required this.onDecoded,
    required this.onError,
    DecodeDemoFile? decode,
  }) : _decode = decode ?? _decodeInWorker;

  final ValueChanged<DemoMailboxEntry> onDecoded;
  final ValueChanged<String> onError;
  final DecodeDemoFile _decode;
  int _loadRevision = 0;

  int begin() => ++_loadRevision;
  int get revision => _loadRevision;
  void cancel() => _loadRevision++;

  Future<void> load(
    String name,
    Future<Uint8List> Function() read, {
    int? revision,
  }) async {
    final operation = revision ?? begin();
    try {
      final bytes = await read();
      if (operation != _loadRevision) return;
      final result = await _decode((name, bytes));
      if (operation != _loadRevision) return;
      if (!result.mime.hasHtml && !result.mime.hasPlainText) {
        onError('No HTML or text body found');
        return;
      }
      onDecoded(result);
    } on MimeEmailLimitException {
      if (operation == _loadRevision) {
        onError('File is too large to render safely');
      }
    } catch (_) {
      if (operation == _loadRevision) onError('Could not read the email file');
    }
  }
}

Future<DemoMailboxEntry> _decodeInWorker((String, Uint8List) input) =>
    compute(decodeEmailFile, input);
