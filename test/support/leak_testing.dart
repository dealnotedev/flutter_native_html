import 'dart:io';

import 'package:leak_tracker_flutter_testing/leak_tracker_flutter_testing.dart';

import 'test_environment.dart';

const Map<String, String> kKnownHtmlLeaks = {
  'ImageInfo': 'open: routed-image-frame — the slot listener retains a frame',
  'Image': 'open: routed-image-frame — the retained frame owns an image clone',
};

void configureHtmlLeakTesting() {
  LeakTesting.enable();
  final trackAll = HtmlTestEnvironment.trackAllLeaks;
  LeakTesting.settings = trackAll
      ? LeakTesting.settings.withTrackedAll()
      : LeakTesting.settings.withIgnoredAll();
  if (trackAll) {
    LeakTesting.collectedLeaksReporter = (leaks) {
      if (leaks.total > 0) {
        stdout.writeln(
          'Leak audit: ${leaks.notDisposed.length} not disposed, '
          '${leaks.notGCed.length} not collected, ${leaks.gcedLate.length} collected late',
        );
      }
    };
  }
}

LeakTesting leakTracked({Map<String, int?> knownNotDisposed = const {}}) =>
    LeakTesting.settings.withTrackedAll().withIgnored(
      allNotGCed: true,
      notDisposed: knownNotDisposed,
    );
