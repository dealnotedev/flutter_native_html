import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';

import 'perf_budget.dart';
import 'test_environment.dart';

class HtmlPerfSample {
  HtmlPerfSample(
    this.scenario,
    this.metric,
    this.size,
    List<Duration> runs, {
    this.width,
  }) : runs = List.unmodifiable(runs) {
    if (runs.isEmpty) {
      throw ArgumentError('Performance samples need at least one run');
    }
  }

  final String scenario;
  final String metric;
  final int size;
  final int? width;
  final List<Duration> runs;

  Duration get median {
    final sorted = runs.map((run) => run.inMicroseconds).toList()..sort();
    final middle = sorted.length ~/ 2;
    final value = sorted.length.isOdd
        ? sorted[middle]
        : (sorted[middle - 1] + sorted[middle]) ~/ 2;
    return Duration(microseconds: value);
  }

  String get key => '$scenario.$metric.$size.${width ?? 0}';
}

Future<HtmlPerfSample> measure(
  String scenario,
  String metric,
  int size,
  Future<Duration> Function() run, {
  int warmUp = 1,
  int runs = 5,
  int? width,
}) async {
  for (var index = 0; index < warmUp; index++) {
    await run();
  }
  final samples = [for (var index = 0; index < runs; index++) await run()];
  return HtmlPerfSample(scenario, metric, size, samples, width: width);
}

void expectWithinBudget(HtmlPerfSample sample, Duration budget) {
  final scaled = perfBudget(budget);
  final report = HtmlTestEnvironment.perfReportPath;
  if (report != null) {
    final file = File(report);
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(
      '${jsonEncode({'scenario': sample.scenario, 'metric': sample.metric, 'size': sample.size, 'width': sample.width, 'medianMicros': sample.median.inMicroseconds, 'budgetMicros': scaled.inMicroseconds, 'runsMicros': sample.runs.map((run) => run.inMicroseconds).toList(), 'platform': Platform.operatingSystem})}\n',
      mode: FileMode.append,
    );
  }
  expect(sample.median, lessThanOrEqualTo(scaled), reason: sample.key);
}

void expectScalesLinearly(
  HtmlPerfSample small,
  HtmlPerfSample large, {
  required double sizeRatio,
  double slack = 1.6,
  Duration floor = const Duration(milliseconds: 20),
}) {
  final allowed = max(
    floor.inMicroseconds,
    (small.median.inMicroseconds * sizeRatio * slack).ceil(),
  );
  expect(
    large.median,
    lessThanOrEqualTo(Duration(microseconds: allowed)),
    reason: '${small.key} ${small.median} → ${large.key} ${large.median}',
  );
}
