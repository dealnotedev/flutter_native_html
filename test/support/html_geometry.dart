import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_native_html/src/rendering/layout/chunk_fill.dart';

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
    final painted = <(Rect, Object?)>[];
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
        } else if (includeBoxes && object is RenderHtmlChunkFill) {
          // A frame background a sliver's chunk list paints for its chunks.
          painted.add((object.fillRect.shift(topLeft), object.color));
        } else if (includeBoxes && object is RenderDecoratedBox) {
          final decoration = object.decoration;
          final box = topLeft & object.size;
          final border = decoration is BoxDecoration ? decoration.border : null;
          if (decoration is BoxDecoration &&
              decoration.image == null &&
              decoration.gradient == null &&
              (decoration.boxShadow?.isEmpty ?? true) &&
              (border == null || border is Border)) {
            // What a plain decoration paints: its fill and the band of
            // each visible border side.
            if (decoration.color case final color?) painted.add((box, color));
            if (border is Border) {
              void band(BorderSide side, Rect rect) {
                if (side.style != BorderStyle.none && side.width > 0) {
                  painted.add((rect, side.color));
                }
              }

              band(
                border.top,
                Rect.fromLTWH(box.left, box.top, box.width, border.top.width),
              );
              band(
                border.bottom,
                Rect.fromLTWH(
                  box.left,
                  box.bottom - border.bottom.width,
                  box.width,
                  border.bottom.width,
                ),
              );
              band(
                border.left,
                Rect.fromLTWH(box.left, box.top, border.left.width, box.height),
              );
              band(
                border.right,
                Rect.fromLTWH(
                  box.right - border.right.width,
                  box.top,
                  border.right.width,
                  box.height,
                ),
              );
            }
          } else {
            painted.add((box, decoration));
          }
        }
      }
      object.visitChildren(visit);
    }

    visit(root);
    // A box cut into pieces stacked without a gap (the background of a
    // frame split between chunks) paints the same area as the whole box.
    painted.sort((a, b) {
      final byColor = '${a.$2}'.compareTo('${b.$2}');
      if (byColor != 0) return byColor;
      final byLeft = a.$1.left.compareTo(b.$1.left);
      if (byLeft != 0) return byLeft;
      final byWidth = a.$1.width.compareTo(b.$1.width);
      if (byWidth != 0) return byWidth;
      return a.$1.top.compareTo(b.$1.top);
    });
    final merged = <(Rect, Object?)>[];
    for (final (r, paint) in painted) {
      if (merged.isNotEmpty) {
        final (last, lastPaint) = merged.last;
        if ('$lastPaint' == '$paint' &&
            (last.left - r.left).abs() < 0.01 &&
            (last.width - r.width).abs() < 0.01 &&
            (last.bottom - r.top).abs() < 0.01) {
          merged[merged.length - 1] = (
            Rect.fromLTRB(last.left, last.top, last.right, r.bottom),
            paint,
          );
          continue;
        }
      }
      merged.add((r, paint));
    }
    final boxes = [for (final (r, paint) in merged) '${rect(r)} $paint'];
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
