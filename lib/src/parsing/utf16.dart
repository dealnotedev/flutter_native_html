import 'package:flutter/foundation.dart' show internal;

/// Clamps [index] to the text and moves a cut between surrogate halves back.
@internal
int htmlSafeCutIndex(String text, int index) {
  final cut = index.clamp(0, text.length);
  if (cut > 0 &&
      cut < text.length &&
      _isHighSurrogate(text.codeUnitAt(cut - 1)) &&
      _isLowSurrogate(text.codeUnitAt(cut))) {
    return cut - 1;
  }
  return cut;
}

/// A prefix of at most [maxLength] UTF-16 units that preserves whole pairs.
@internal
String htmlSafePrefix(String text, int maxLength) => maxLength >= text.length
    ? text
    : text.substring(0, htmlSafeCutIndex(text, maxLength));

/// Replaces unpaired UTF-16 surrogates with U+FFFD and preserves offsets.
@internal
String htmlWellFormed(String text) {
  StringBuffer? result;
  var start = 0;
  for (var index = 0; index < text.length; index++) {
    final unit = text.codeUnitAt(index);
    if (_isHighSurrogate(unit)) {
      if (index + 1 < text.length &&
          _isLowSurrogate(text.codeUnitAt(index + 1))) {
        index++;
        continue;
      }
    } else if (!_isLowSurrogate(unit)) {
      continue;
    }
    (result ??= StringBuffer())
      ..write(text.substring(start, index))
      ..writeCharCode(0xfffd);
    start = index + 1;
  }
  if (result == null) return text;
  result.write(text.substring(start));
  return result.toString();
}

bool _isHighSurrogate(int unit) => unit >= 0xd800 && unit <= 0xdbff;
bool _isLowSurrogate(int unit) => unit >= 0xdc00 && unit <= 0xdfff;
