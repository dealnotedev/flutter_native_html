import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'html_geometry.dart';

String layoutSnapshot(WidgetTester tester, Finder finder) {
  final box = tester.renderObject<RenderBox>(finder);
  final geometry = HtmlGeometry.of(
    box,
    origin: box.localToGlobal(Offset.zero),
    extent: box.size.height,
  );
  String strip(String line) => line.replaceAll(RegExp(r'#[0-9a-f]{5}\b'), '');
  final lines = [
    'extent ${geometry.extent.toStringAsFixed(2)}',
    for (final line in geometry.lines) 'line ${strip(line)}',
    for (final image in geometry.images) 'image ${strip(image)}',
    for (final painted in geometry.boxes) 'box ${strip(painted)}',
  ];
  return '${lines.join('\n')}\n';
}

String semanticsSnapshot(WidgetTester tester, Finder finder) {
  final root = tester.getSemantics(finder);
  bool inRoot(SemanticsNode node) {
    for (
      SemanticsNode? current = node;
      current != null;
      current = current.parent
    ) {
      if (identical(current, root)) return true;
    }
    return false;
  }

  final out = StringBuffer();
  for (final node in tester.semantics.simulatedAccessibilityTraversal().where(
    inRoot,
  )) {
    final data = node.getSemanticsData();
    final state = data.flagsCollection;
    final flags = [
      if (state.isLink) 'isLink',
      if (state.isHeader) 'isHeader',
      if (state.isButton) 'isButton',
      if (state.isImage) 'isImage',
      if (state.isTextField) 'isTextField',
      if (state.isReadOnly) 'isReadOnly',
      if (state.isHidden) 'isHidden',
      if (state.isLiveRegion) 'isLiveRegion',
      if (state.isMultiline) 'isMultiline',
      if (state.hasImplicitScrolling) 'hasImplicitScrolling',
      if (state.isExpanded != ui.Tristate.none)
        'isExpanded=${state.isExpanded.name}',
      if (state.isChecked != ui.CheckedState.none)
        'isChecked=${state.isChecked.name}',
      if (state.isSelected != ui.Tristate.none)
        'isSelected=${state.isSelected.name}',
      if (state.isEnabled != ui.Tristate.none)
        'isEnabled=${state.isEnabled.name}',
    ];
    final actions = ui.SemanticsAction.values
        .where(data.hasAction)
        .map((action) => action.toString().split('.').last);
    final rect = node.rect;
    final bounds = [
      rect.left,
      rect.top,
      rect.width,
      rect.height,
    ].map((value) => value.round()).join(',');
    out.writeln(
      'label=${jsonEncode(data.label)} value=${jsonEncode(data.value)} hint=${jsonEncode(data.hint)} '
      'flags=${flags.join(",")} actions=${actions.join(",")} rect=$bounds',
    );
  }
  return out.toString();
}

void expectSnapshot(
  String actual,
  String name, {
  String directory = 'test/snapshot/snapshots',
  bool Function(String expected, String actual)? matchesLine,
}) {
  final file = File('$directory/$name.txt');
  if (autoUpdateGoldenFiles) {
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(actual);
    return;
  }
  if (!file.existsSync()) throw TestFailure('Missing snapshot ${file.path}');
  final expected = file.readAsStringSync().replaceAll('\r\n', '\n');
  if (expected == actual) return;
  final from = const LineSplitter().convert(expected);
  final to = const LineSplitter().convert(actual);
  final lines = from.length > to.length ? from.length : to.length;
  final diff = StringBuffer('Snapshot "$name" differs:');
  var differences = 0;
  for (var index = 0; index < lines && differences < 20; index++) {
    final old = index < from.length ? from[index] : '';
    final next = index < to.length ? to[index] : '';
    if (old == next || matchesLine?.call(old, next) == true) continue;
    diff.writeln('\n${index + 1}\n- $old\n+ $next');
    differences++;
  }
  if (differences == 0 &&
      from.length == to.length &&
      expected.endsWith('\n') == actual.endsWith('\n')) {
    return;
  }
  throw TestFailure(diff.toString());
}

final _textLine = RegExp(r'^line (-?\d+),(-?\d+),(\d+),(\d+) (\d+|empty)$');

/// Compares text boxes with a per-coordinate tolerance in hundredths of a pixel.
/// The paragraph length, number and order of lines, and all other rows are exact.
bool textLineWithin(
  String expected,
  String actual, {
  int left = 0,
  int top = 0,
  int width = 0,
  int height = 0,
}) {
  final old = _textLine.firstMatch(expected);
  final next = _textLine.firstMatch(actual);
  if (old == null || next == null || old[5] != next[5]) return false;
  final tolerance = [left, top, width, height];
  for (var index = 0; index < tolerance.length; index++) {
    final delta = int.parse(old[index + 1]!) - int.parse(next[index + 1]!);
    if (delta.abs() > tolerance[index]) return false;
  }
  return true;
}
