import 'package:flutter_native_html/src/images/image_fetcher_io.dart';
import 'package:flutter_native_html/src/preparation/preparation_worker.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> expectNoLiveResources(
  WidgetTester tester, {
  Duration timeout = const Duration(seconds: 2),
}) async {
  final left = await tester.runAsync(() async {
    final timer = Stopwatch()..start();
    String? pending;
    do {
      final scheduler = PreparationScheduler.instance;
      final imageScopes = debugHtmlImageFetches
          .where((fetch) => fetch.scopes > 0)
          .length;
      final counts = [
        scheduler.debugRunningIsolates,
        scheduler.debugActiveJobs,
        scheduler.debugQueuedJobs,
        debugOpenPreparationPorts,
        imageScopes,
      ];
      if (counts.every((count) => count == 0)) return null;
      pending =
          'isolates ${counts[0]}, active jobs ${counts[1]}, '
          'queued jobs ${counts[2]}, ports ${counts[3]}, image scopes $imageScopes';
      await Future<void>.delayed(const Duration(milliseconds: 10));
    } while (timer.elapsed < timeout);
    return pending;
  });
  expect(
    left,
    isNull,
    reason: 'Renderer resources remained live after disposal',
  );
}
