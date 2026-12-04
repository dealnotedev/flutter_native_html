import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Sequences UTF-8 text gets when its bytes are decoded as Windows-1252 and
/// encoded again: `â€¦` for `…`, `â€¢` for `•`, `â†’` for `→`, `Ã©` for
/// `é`, `Â ` for a no-break space.
final RegExp _doubleEncoded = RegExp(
  'â€|â†|Ã[\u0080-¿Œ-™]|'
  'Â[ -¿]',
);

void main() {
  test('library sources hold no double-encoded UTF-8', () {
    final offenders = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final lines = entity.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (_doubleEncoded.hasMatch(lines[i])) {
          offenders.add('${entity.path}:${i + 1}');
        }
      }
    }
    expect(offenders, isEmpty);
  });
}
