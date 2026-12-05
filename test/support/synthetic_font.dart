import 'dart:convert';
import 'dart:typed_data';

/// A small TrueType face with one rectangular glyph for printable ASCII.
/// Its default advance is two em, so its text is twice as wide as Ahem.
Uint8List syntheticFont({int advance = 2000}) {
  final head = ByteData(54)
    ..setUint32(0, 0x00010000)
    ..setUint32(4, 0x00010000)
    ..setUint32(12, 0x5f0f3cf5)
    ..setUint16(16, 3)
    ..setUint16(18, 1000)
    ..setInt16(40, 500)
    ..setInt16(42, 700)
    ..setUint16(46, 8)
    ..setInt16(48, 2);
  final hhea = ByteData(36)
    ..setUint32(0, 0x00010000)
    ..setInt16(4, 800)
    ..setInt16(6, -200)
    ..setUint16(10, advance)
    ..setInt16(14, advance - 500)
    ..setInt16(16, 500)
    ..setInt16(18, 1)
    ..setUint16(34, 2);
  final hmtx = ByteData(8)
    ..setUint16(0, advance)
    ..setUint16(4, advance);
  final maxp = ByteData(32)
    ..setUint32(0, 0x00010000)
    ..setUint16(4, 2)
    ..setUint16(6, 4)
    ..setUint16(8, 1)
    ..setUint16(14, 2);
  final glyph = ByteData(34)
    ..setInt16(0, 1)
    ..setInt16(6, 500)
    ..setInt16(8, 700)
    ..setUint16(10, 3);
  for (var index = 0; index < 4; index++) {
    glyph.setUint8(14 + index, 1);
  }
  glyph
    ..setInt16(20, 500)
    ..setInt16(24, -500)
    ..setInt16(30, 700);
  final os2 = ByteData(78)
    ..setInt16(2, advance)
    ..setUint16(4, 400)
    ..setUint16(6, 5)
    ..setUint32(42, 1)
    ..setUint32(58, 0x53594e54) // SYNT
    ..setUint16(62, 64)
    ..setUint16(64, 32)
    ..setUint16(66, 126)
    ..setInt16(68, 800)
    ..setInt16(70, -200)
    ..setUint16(74, 800)
    ..setUint16(76, 200);
  final loca = ByteData(6)..setUint16(4, glyph.lengthInBytes ~/ 2);
  final post = ByteData(32)..setUint32(0, 0x00030000);
  final tables = {
    'OS/2': os2,
    'cmap': _cmap(),
    'glyf': glyph,
    'head': head,
    'hhea': hhea,
    'hmtx': hmtx,
    'loca': loca,
    'maxp': maxp,
    'name': _name(),
    'post': post,
  };
  final directoryBytes = 12 + tables.length * 16;
  final length = tables.values.fold(
    directoryBytes,
    (total, table) => total + _padded(table.lengthInBytes),
  );
  final font = ByteData(length)
    ..setUint32(0, 0x00010000)
    ..setUint16(4, tables.length)
    ..setUint16(6, 128)
    ..setUint16(8, 3)
    ..setUint16(10, tables.length * 16 - 128);
  var record = 12;
  var offset = directoryBytes;
  var headOffset = 0;
  for (final MapEntry(key: tag, value: table) in tables.entries) {
    final byteCount = table.lengthInBytes;
    final bytes = table.buffer.asUint8List();
    final tagBytes = ascii.encode(tag);
    final tagValue = ByteData.sublistView(
      Uint8List.fromList(tagBytes),
    ).getUint32(0);
    font
      ..setUint32(record, tagValue)
      ..setUint32(record + 8, offset)
      ..setUint32(record + 12, byteCount);
    font.buffer.asUint8List().setRange(offset, offset + byteCount, bytes);
    font.setUint32(record + 4, _checksum(font, offset, _padded(byteCount)));
    if (tag == 'head') headOffset = offset;
    record += 16;
    offset += _padded(byteCount);
  }
  font.setUint32(
    headOffset + 8,
    (0xb1b0afba - _checksum(font, 0, length)).toUnsigned(32),
  );
  return font.buffer.asUint8List();
}

int _padded(int size) => (size + 3) & ~3;

int _checksum(ByteData bytes, int from, int length) {
  var sum = 0;
  for (var index = from; index < from + length; index += 4) {
    sum = (sum + bytes.getUint32(index)).toUnsigned(32);
  }
  return sum;
}

ByteData _cmap() {
  const count = 95;
  const tableLength = 32 + count * 2;
  final cmap = ByteData(12 + tableLength)
    ..setUint16(2, 1)
    ..setUint16(4, 3)
    ..setUint16(6, 1)
    ..setUint32(8, 12)
    ..setUint16(12, 4)
    ..setUint16(14, tableLength)
    ..setUint16(18, 4)
    ..setUint16(20, 4)
    ..setUint16(22, 1)
    ..setUint16(26, 126)
    ..setUint16(28, 0xffff)
    ..setUint16(32, 32)
    ..setUint16(34, 0xffff)
    ..setUint16(38, 1)
    ..setUint16(40, 4);
  for (var glyph = 0; glyph < count; glyph++) {
    cmap.setUint16(44 + 2 * glyph, 1);
  }
  return cmap;
}

ByteData _name() {
  const names = {
    1: 'Synthetic Wide',
    2: 'Regular',
    4: 'Synthetic Wide Regular',
    6: 'SyntheticWide-Regular',
  };
  final prefix = 6 + names.length * 12;
  final length = names.values.fold(
    prefix,
    (total, name) => total + 2 * name.length,
  );
  final name = ByteData(length)
    ..setUint16(2, names.length)
    ..setUint16(4, prefix);
  var record = 6;
  var offset = 0;
  for (final MapEntry(:key, :value) in names.entries) {
    name
      ..setUint16(record, 3)
      ..setUint16(record + 2, 1)
      ..setUint16(record + 4, 0x0409)
      ..setUint16(record + 6, key)
      ..setUint16(record + 8, value.length * 2)
      ..setUint16(record + 10, offset);
    for (final code in value.codeUnits) {
      name.setUint16(prefix + offset, code);
      offset += 2;
    }
    record += 12;
  }
  return name;
}
