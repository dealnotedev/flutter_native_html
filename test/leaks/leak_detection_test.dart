@Tags(['leak'])
library;

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:leak_tracker_flutter_testing/leak_tracker_flutter_testing.dart';

import '../support/leak_testing.dart';

void main() {
  testWidgets('the leak reporter catches an undisposed tap recognizer', (
    tester,
  ) async {
    final recognizer = TapGestureRecognizer();
    final previous = LeakTesting.collectedLeaksReporter;
    LeakTesting.collectedLeaksReporter = (leaks) {
      try {
        expect(leaks.notDisposed.map((leak) => leak.type), [
          'TapGestureRecognizer',
        ]);
      } finally {
        recognizer.dispose();
        LeakTesting.collectedLeaksReporter = previous;
      }
    };
  }, experimentalLeakTesting: leakTracked());
}
