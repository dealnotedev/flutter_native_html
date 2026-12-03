import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// The laid-out geometry of a rendered message, relative to the message's
/// top-left corner: every line of text, every image and every decorated
/// box, plus the message's extent. Two renderings with equal geometry put
/// every line, image and box at the same place.
@immutable
class HtmlGeometry {
  const HtmlGeometry._(this.lines, this.images, this.boxes, this.extent);

  /// Text lines: `(left, top, width, height, text)` rounded to 0.01 px.
  final List<String> lines;

  /// Images (`RenderImage`): their rects.
  final List<String> images;

  /// Decorated boxes (`RenderDecoratedBox`, `ColoredBox`): their rects
  /// and colours.
  final List<String> boxes;

  /// The height of the message.
  final double extent;

  /// Collects the geometry of the render objects under [root], relative to
  /// [origin] (the message's top-left corner, in global coordinates).
  static HtmlGeometry of(
    RenderObject root, {
    required Offset origin,
    required double extent,
    bool includeBoxes = true,
  }) {
    final lines = <String>[];
    final images = <String>[];
    final boxes = <String>[];
    String rect(Rect r) =>
        '${_r(r.left)},${_r(r.top)},${_r(r.width)},${_r(r.height)}';
    void visit(RenderObject object) {
      if (object is RenderBox && object.hasSize && object.attached) {
        final topLeft = object.localToGlobal(Offset.zero) - origin;
        if (object is RenderParagraph) {
          final text = object.text.toPlainText(includeSemanticsLabels: false);
          final boxesOfText = object.getBoxesForSelection(
            TextSelection(baseOffset: 0, extentOffset: text.length),
          );
          // One entry per line: the union of the line's boxes.
          final byLine = <double, Rect>{};
          for (final box in boxesOfText) {
            final r = box.toRect();
            final key = (r.top * 100).roundToDouble();
            byLine[key] = byLine[key]?.expandToInclude(r) ?? r;
          }
          for (final r in byLine.values) {
            lines.add('${rect(r.shift(topLeft))} ${text.length}');
          }
          if (byLine.isEmpty) {
            lines.add('${rect(topLeft & object.size)} empty');
          }
        } else if (object is RenderImage) {
          images.add(rect(topLeft & object.size));
        } else if (includeBoxes && object is RenderDecoratedBox) {
          final decoration = object.decoration;
          final color = decoration is BoxDecoration ? decoration.color : null;
          boxes.add('${rect(topLeft & object.size)} $color');
        }
      }
      object.visitChildren(visit);
    }

    visit(root);
    return HtmlGeometry._(lines, images, boxes, extent);
  }

  static String _r(double value) => (value * 100).round().toString();

  @override
  bool operator ==(Object other) =>
      other is HtmlGeometry &&
      listEquals(other.lines, lines) &&
      listEquals(other.images, images) &&
      listEquals(other.boxes, boxes) &&
      (other.extent - extent).abs() < 0.01;

  @override
  int get hashCode =>
      Object.hash(Object.hashAll(lines), Object.hashAll(images), extent);

  @override
  String toString() =>
      'HtmlGeometry(extent: $extent,\n  lines: ${lines.join('\n    ')},\n'
      '  images: $images,\n  boxes: ${boxes.join('\n    ')})';
}

/// The geometry of the first widget [finder] finds, relative to its own
/// top-left corner, with its height as the extent.
HtmlGeometry geometryOf(WidgetTester tester, Finder finder) {
  final box = tester.renderObject<RenderBox>(finder);
  return HtmlGeometry.of(
    box,
    origin: box.localToGlobal(Offset.zero),
    extent: box.size.height,
  );
}
