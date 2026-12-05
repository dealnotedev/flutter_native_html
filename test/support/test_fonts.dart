import 'dart:io';

import 'package:flutter/services.dart';

const htmlTestSans = 'FnhTestSans';
const htmlTestMono = 'FnhTestMono';

Future<void>? _loadingFonts;

/// Loads explicitly named test faces without changing FlutterTest/Ahem fallback.
Future<void> loadHtmlTestFonts() => _loadingFonts ??= Future.wait([
  _load(htmlTestSans, const [
    'roboto-regular.ttf',
    'roboto-bold.ttf',
    'roboto-italic.ttf',
    'roboto-bolditalic.ttf',
  ]),
  _load(htmlTestMono, const ['RobotoMono-Regular.ttf']),
]);

Future<void> _load(String family, List<String> files) {
  final loader = FontLoader(family);
  for (final name in files) {
    final file = File('test/fonts/$name');
    if (!file.existsSync()) {
      throw StateError('Missing test font: ${file.path}');
    }
    loader.addFont(file.readAsBytes().then(ByteData.sublistView));
  }
  return loader.load();
}
