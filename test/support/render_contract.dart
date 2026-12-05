import 'dart:io';

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

Iterable<File> rendererFiles() => Directory('lib/src')
    .listSync(recursive: true)
    .whereType<File>()
    .where((file) => file.path.endsWith('.dart'));

Set<String> renderClassesIn(String source) => {
  for (final item in RegExp(
    r'\bclass\s+(_?Render\w+)\s+extends\s+Render\w+',
  ).allMatches(source))
    item[1]!,
};

Set<String> declaredRenderClasses() => {
  for (final file in rendererFiles())
    ...renderClassesIn(file.readAsStringSync()),
};

Set<String> widgetsMissingUpdateIn(String source) {
  final declaration = RegExp(
    r'\bclass\s+(\w+)\s+extends\s+(?:SingleChild|MultiChild|Leaf)RenderObjectWidget\b',
  );
  final hasWidgetField = RegExp(r'^  final [^\n;]+;', multiLine: true);
  return {
    for (final widget in declaration.allMatches(source))
      if (_missingUpdate(source, widget, hasWidgetField)) widget[1]!,
  };
}

bool _missingUpdate(String source, RegExpMatch widget, RegExp hasField) {
  // A class body ends at a closing brace in column zero. Methods and
  // constructors in this source format indent every nested closing brace.
  final close =
      RegExp(
        r'^}',
        multiLine: true,
      ).allMatches(source, widget.end).firstOrNull?.start ??
      source.length;
  final body = source.substring(widget.end, close);
  return hasField.hasMatch(body) &&
      !RegExp(r'\bupdateRenderObject\s*\(').hasMatch(body);
}

Map<String, String> widgetsMissingUpdate() => {
  for (final file in rendererFiles())
    for (final type in widgetsMissingUpdateIn(file.readAsStringSync()))
      type: file.path,
};

void checkBoxContract(
  RenderBox box, {
  bool checkDryLayout = true,
  bool checkIntrinsicHeight = true,
}) {
  final constraints = box.constraints;
  final size = box.size;
  expect(size.isFinite, isTrue);
  if (!constraints.hasBoundedWidth ||
      constraints.minHeight != 0 ||
      constraints.hasBoundedHeight) {
    return;
  }
  final minWidth = box.getMinIntrinsicWidth(double.infinity);
  final maxWidth = box.getMaxIntrinsicWidth(double.infinity);
  final minHeight = box.getMinIntrinsicHeight(size.width);
  final maxHeight = box.getMaxIntrinsicHeight(size.width);
  for (final value in [minWidth, maxWidth, minHeight, maxHeight]) {
    expect(
      value.isFinite && value >= 0,
      isTrue,
      reason: box.runtimeType.toString(),
    );
  }
  expect(
    minWidth,
    lessThanOrEqualTo(maxWidth + 0.5),
    reason: box.runtimeType.toString(),
  );
  if (checkIntrinsicHeight) {
    expect(
      minHeight,
      closeTo(size.height, 0.5),
      reason: box.runtimeType.toString(),
    );
    expect(
      maxHeight,
      closeTo(size.height, 0.5),
      reason: box.runtimeType.toString(),
    );
  }
  if (checkDryLayout) {
    final dry = box.getDryLayout(constraints);
    expect(
      dry.width,
      closeTo(size.width, 0.5),
      reason: box.runtimeType.toString(),
    );
    expect(
      dry.height,
      closeTo(size.height, 0.5),
      reason: box.runtimeType.toString(),
    );
    final dryBaseline = box.getDryBaseline(
      constraints,
      TextBaseline.alphabetic,
    );
    final previous = RenderObject.debugCheckingIntrinsics;
    RenderObject.debugCheckingIntrinsics = true;
    final double? baseline;
    try {
      baseline = box.getDistanceToBaseline(
        TextBaseline.alphabetic,
        onlyReal: true,
      );
    } finally {
      RenderObject.debugCheckingIntrinsics = previous;
    }
    if (dryBaseline != null && baseline != null) {
      expect(dryBaseline, closeTo(baseline, 0.5));
    }
  }
}
