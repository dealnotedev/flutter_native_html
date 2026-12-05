import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:html_email_renderer_mime/html_email_renderer_mime.dart';
import 'package:html_email_renderer_mime/src/parsing/mime_email.dart'
    show MimeEmailParser;

Uint8List _bytes(String source) => Uint8List.fromList(ascii.encode(source));

String _mixed(int parts) =>
    'Content-Type: multipart/mixed; boundary=split\n\n'
    '${'--split\n\nBody\n' * parts}--split--\n';

String _nested(int depth) {
  final message = StringBuffer();
  for (var i = 0; i < depth; i++) {
    final boundary = 'b${i.toString().padLeft(5, '0')}';
    message.write(
      'Content-Type: multipart/mixed; boundary=$boundary\n\n--$boundary\n',
    );
  }
  message.write('\nBody\n');
  for (var i = depth - 1; i >= 0; i--) {
    message.writeln('--b${i.toString().padLeft(5, '0')}--');
  }
  return message.toString();
}

void main() {
  test('retains useful results when every nonfatal limit is exceeded', () {
    final cases = <(String, MimeEmailParseOptions, MimeEmailLimit)>[
      (
        'X-First: Good\nX-Long: ${'x' * 40}\n\nBody',
        const MimeEmailParseOptions(maxHeaderBytes: 24),
        MimeEmailLimit.headerBytes,
      ),
      (
        'X-First: Good\nX-Next: Excess\n\nBody',
        const MimeEmailParseOptions(maxHeaders: 1),
        MimeEmailLimit.headers,
      ),
      (
        _mixed(3),
        const MimeEmailParseOptions(maxParts: 2),
        MimeEmailLimit.parts,
      ),
      (
        _nested(4),
        const MimeEmailParseOptions(maxDepth: 2),
        MimeEmailLimit.depth,
      ),
      (
        'Content-Type: application/octet-stream; name*0=a; name*1=b; name*2=c\n\nBody',
        const MimeEmailParseOptions(maxParameterSections: 2),
        MimeEmailLimit.parameterSections,
      ),
    ];
    for (final (source, options, exceeded) in cases) {
      final message = parseMimeEmail(_bytes(source), options: options);
      expect(
        message.warnings.any(
          (warning) =>
              warning.kind == MimeEmailWarningKind.limitReached &&
              warning.limit == exceeded,
        ),
        isTrue,
        reason: exceeded.name,
      );
    }
    expect(
      () => parseMimeEmail(
        _bytes('Too big'),
        options: const MimeEmailParseOptions(maxMessageBytes: 3),
      ),
      throwsA(
        const MimeEmailLimitException(
          MimeEmailLimit.messageBytes,
          observed: 7,
          allowed: 3,
        ),
      ),
    );
  });

  final workloads = <String, String Function(int)>{
    'encoded subject': (n) => 'Subject: ${'=?utf-8?b?YQ==?= ' * n}\n\nBody',
    'nested multiparts': _nested,
    'wide multipart': _mixed,
    'header continuations': (n) => 'Subject: lead\n${' x\n' * n}\nBody',
    'MIME parameters': (n) =>
        'Content-Type: application/octet-stream; '
        'name*99999=${'x' * n}\n\nBody',
    'nested address comments': (n) =>
        'To: reader@example.test ${'(' * n}name${')' * n}\n\nBody',
    'longer boundary candidate': (n) =>
        'Content-Type: multipart/mixed; '
        'boundary=split\n\n--split\n\n${'--split-wrong\n' * n}--split--',
    'invalid base64': (n) => 'Content-Transfer-Encoding: base64\n\n${'!' * n}',
    'partial quoted-printable': (n) =>
        'Content-Transfer-Encoding: quoted-printable\n\n${'x' * n}=',
  };
  const sizes = [
    15000,
    5000,
    50000,
    500000,
    20000,
    50000,
    15000,
    10 << 20,
    10 << 20,
  ];
  for (final (index, MapEntry(:key, :value)) in workloads.entries.indexed) {
    test('bounds scanner work for $key', () {
      int scans(int size) {
        final source = _bytes(value(size));
        parseMimeEmail(source);
        final scanned = MimeEmailParser.debugBytesScanned;
        expect(scanned, lessThanOrEqualTo(34 * source.length));
        return scanned;
      }

      final small = scans(sizes[index]);
      // The first bounded nesting levels have a fixed header cost.
      expect(scans(sizes[index] * 2), lessThanOrEqualTo(small * 2 + 64 * 1024));
    });
  }
}
