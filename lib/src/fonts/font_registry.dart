import 'dart:collection';

import 'package:flutter/services.dart';

import 'html_font_loader.dart';

/// Registers an engine family once per group of identical font files.
class HtmlFontRegistry {
  static final _registered = <String>{};
  static final _pending = <String, Future<String>>{};
  static final _knownGroups = Expando<LinkedHashMap<Object, String>>(
    'registered email fonts',
  );
  static const _maxBytes = 64 * 1024 * 1024;
  static const _maxKnownGroups = 256;
  static int _bytes = 0;

  static String? knownGroup(HtmlFontLoader loader, Object key) =>
      _knownGroups[loader]?[key];

  static void remember(HtmlFontLoader loader, Object key, String alias) {
    final known = _knownGroups[loader] ??= LinkedHashMap();
    known.remove(key);
    if (known.length == _maxKnownGroups) known.remove(known.keys.first);
    known[key] = alias;
  }

  static Future<String> register(List<Uint8List> files) {
    final digest = FontDigest();
    var bytes = 0;
    for (final file in files) {
      digest.addLength(file.length);
      digest.add(file);
      bytes += file.length;
    }
    final alias = 'fnh-${digest.hex}';
    if (_registered.contains(alias)) return Future.value(alias);
    final cached = _pending[alias];
    if (cached != null) return cached;
    if (_bytes + bytes > _maxBytes) {
      return Future.error(
        StateError(
          'The 64 MiB process limit for registered email fonts was reached.',
        ),
      );
    }
    _bytes += bytes;
    return _pending[alias] = _register(alias, files).then<String>(
      (name) {
        _pending.remove(alias);
        _registered.add(name);
        return name;
      },
      onError: (Object error, StackTrace stack) {
        _pending.remove(alias);
        _bytes -= bytes;
        Error.throwWithStackTrace(error, stack);
      },
    );
  }

  static Future<String> _register(String alias, List<Uint8List> files) async {
    final loader = FontLoader(alias);
    for (final bytes in files) {
      loader.addFont(Future.value(ByteData.sublistView(bytes)));
    }
    await loader.load();
    return alias;
  }
}

/// FNV-1a in two 32-bit halves, with exact arithmetic on the web too.
class FontDigest {
  int _high = 0xcbf29ce4;
  int _low = 0x84222325;

  void addByte(int byte) {
    final low = (_low ^ byte).toUnsigned(32);
    final product = low * 435;
    _low = product.toUnsigned(32);
    _high = (_high * 435 + low * 256 + product ~/ 0x100000000).toUnsigned(32);
  }

  void add(List<int> bytes) {
    for (final byte in bytes) {
      addByte(byte);
    }
  }

  void addLength(int length) {
    for (var shift = 0; shift < 32; shift += 8) {
      addByte((length >> shift) & 0xff);
    }
  }

  void addString(String value) {
    addLength(value.length);
    for (var index = 0; index < value.length; index++) {
      final code = value.codeUnitAt(index);
      addByte(code & 0xff);
      addByte(code >> 8);
    }
  }

  String get hex =>
      _high.toRadixString(16).padLeft(8, '0') +
      _low.toRadixString(16).padLeft(8, '0');
}
