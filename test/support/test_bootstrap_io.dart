import 'package:flutter_test/flutter_test.dart';

import 'golden.dart';
import 'leak_testing.dart';
import 'test_environment.dart';
import 'test_fonts.dart';

Future<void> configureHtmlTests() async {
  await loadHtmlTestFonts();
  final comparator = goldenFileComparator;
  if (comparator is LocalFileComparator &&
      comparator is! HtmlGoldenComparator) {
    goldenFileComparator = HtmlGoldenComparator(
      comparator.basedir.resolve('test.dart'),
      tolerance: HtmlTestEnvironment.goldenTolerance,
    );
  }
  configureHtmlLeakTesting();
}
