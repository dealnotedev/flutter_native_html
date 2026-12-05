part of 'mime_email.dart';

Uint8List _asBytes(List<int> bytes) =>
    bytes is Uint8List ? bytes : Uint8List.fromList(bytes);

/// Decodes a transfer-encoded MIME body part. Unknown encodings pass through.
Uint8List decodeMimeEmailTransferEncoding(
  List<int> encoded,
  String? transferEncoding,
) => _transfer(encoded, transferEncoding?.trim().toLowerCase() ?? '7bit').$1;

(Uint8List, MimeEmailWarningKind?) _transfer(
  List<int> bytes,
  String name, {
  int? maxDecodedBytes,
}) {
  switch (name) {
    case 'base64':
      final (decoded, alphabetError) = _decodeBase64(
        bytes,
        maxDecodedBytes: maxDecodedBytes,
      );
      return (
        decoded,
        alphabetError ? MimeEmailWarningKind.invalidTransferEncoding : null,
      );
    case 'quoted-printable':
      final (decoded, error) = _quotedPrintable(
        bytes,
        maxDecodedBytes: maxDecodedBytes,
      );
      return (
        decoded,
        error ? MimeEmailWarningKind.invalidTransferEncoding : null,
      );
    case '' || '7bit' || '8bit' || 'binary':
      _checkAttachmentSize(bytes.length, maxDecodedBytes);
      return (_asBytes(bytes), null);
    default:
      _checkAttachmentSize(bytes.length, maxDecodedBytes);
      return (_asBytes(bytes), MimeEmailWarningKind.unknownTransferEncoding);
  }
}

void _checkAttachmentSize(int observed, int? allowed) {
  if (allowed != null && observed > allowed) {
    throw MimeEmailLimitException(
      MimeEmailLimit.attachmentBytes,
      observed: observed,
      allowed: allowed,
    );
  }
}

int _outputCapacity(int upperBound, int? limit) =>
    limit == null || upperBound <= limit ? upperBound : limit;

(Uint8List, bool) _decodeBase64(List<int> input, {int? maxDecodedBytes}) {
  final output = Uint8List(
    _outputCapacity((input.length * 3 + 3) ~/ 4, maxDecodedBytes),
  );
  var cursor = 0;
  var bits = 0;
  var window = 0;
  var malformed = false;
  for (final byte in input) {
    if (byte == 61) break;
    final symbol = switch (byte) {
      >= 65 && <= 90 => byte - 65,
      >= 97 && <= 122 => byte - 71,
      >= 48 && <= 57 => byte + 4,
      43 => 62,
      47 => 63,
      _ => -1,
    };
    if (symbol == -1) {
      if (!_space(byte)) malformed = true;
      continue;
    }
    window = ((window << 6) | symbol) & 0xffff;
    bits += 6;
    if (bits >= 8) {
      bits -= 8;
      if (cursor < output.length) output[cursor] = (window >> bits) & 255;
      cursor++;
    }
  }
  _checkAttachmentSize(cursor, maxDecodedBytes);
  return (Uint8List.sublistView(output, 0, cursor), malformed || bits == 6);
}

(Uint8List, bool) _quotedPrintable(
  List<int> input, {
  bool header = false,
  int? maxDecodedBytes,
}) {
  final output = Uint8List(_outputCapacity(input.length, maxDecodedBytes));
  var cursor = 0;
  var trailing = 0;
  var malformed = false;
  for (var index = 0; index < input.length; index++) {
    final byte = input[index];
    if (byte == 61) {
      final a = index + 1 < input.length ? input[index + 1] : -1;
      final b = index + 2 < input.length ? input[index + 2] : -1;
      if (!header && (a == 10 || (a == 13 && b == 10))) {
        index += a == 10 ? 1 : 2;
        // Whitespace before '=' belongs to the continued logical line.
        trailing = 0;
        continue;
      }
      final first = _hex(a);
      final second = _hex(b);
      if (first >= 0 && second >= 0) {
        if (cursor < output.length) output[cursor] = (first << 4) | second;
        cursor++;
        index += 2;
        trailing = 0;
        continue;
      }
      malformed = true;
    }
    // Keep counting past the capped buffer. Trailing literal whitespace can
    // still be dropped before a line break or at the end of the part.
    if (!header && (byte == 10 || byte == 13)) cursor -= trailing;
    if (cursor < output.length) {
      output[cursor] = header && byte == 95 ? 32 : byte;
    }
    cursor++;
    trailing = !header && _white(byte) ? trailing + 1 : 0;
  }
  cursor -= trailing;
  _checkAttachmentSize(cursor, maxDecodedBytes);
  return (Uint8List.sublistView(output, 0, cursor), malformed);
}
