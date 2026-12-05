import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

enum HtmlPaintKind { rect, rrect, drrect, oval, path, line, image, paragraph }

@immutable
class HtmlPaintedShape {
  const HtmlPaintedShape(
    this.kind,
    this.bounds, {
    this.color,
    this.style,
    this.strokeWidth,
  });

  final HtmlPaintKind kind;
  final Rect bounds;
  final Color? color;
  final PaintingStyle? style;
  final double? strokeWidth;

  @override
  bool operator ==(Object other) =>
      other is HtmlPaintedShape &&
      other.kind == kind &&
      other.bounds == bounds &&
      other.color == color &&
      other.style == style &&
      other.strokeWidth == strokeWidth;

  @override
  int get hashCode => Object.hash(kind, bounds, color, style, strokeWidth);

  @override
  String toString() => '${kind.name} $bounds $color $style $strokeWidth';
}

Iterable<HtmlPaintedShape> filledWith(
  Iterable<HtmlPaintedShape> shapes,
  Color color,
) => shapes.where(
  (shape) =>
      shape.style == PaintingStyle.fill &&
      shape.color?.toARGB32() == color.toARGB32(),
);

List<HtmlPaintedShape> paintedShapes(WidgetTester tester, Finder finder) {
  final renderObject = tester.renderObject(finder);
  final canvas = TestRecordingCanvas();
  final context = TestRecordingPaintingContext(canvas);
  try {
    renderObject.paint(context, Offset.zero);
    return _paintShapes(canvas.invocations);
  } finally {
    context.dispose();
  }
}

List<HtmlPaintedShape> _paintShapes(List<RecordedInvocation> invocations) {
  final shapes = <HtmlPaintedShape>[];
  var transform = Matrix4.identity();
  Rect? clip;
  final stack = <(Matrix4, Rect?)>[];

  void applyClip(Rect raw) {
    final painted = MatrixUtils.transformRect(transform, raw);
    clip = clip?.intersect(painted) ?? painted;
  }

  void draw(HtmlPaintKind kind, Rect raw, [Paint? paint]) {
    final stroke = paint?.style == PaintingStyle.stroke
        ? paint!.strokeWidth
        : null;
    final mapped = MatrixUtils.transformRect(
      transform,
      stroke == null ? raw : raw.inflate(stroke / 2),
    );
    final bounds = clip?.intersect(mapped) ?? mapped;
    if (bounds.isEmpty) return;
    shapes.add(
      HtmlPaintedShape(
        kind,
        bounds,
        color: paint?.color,
        style: paint?.style,
        strokeWidth: stroke,
      ),
    );
  }

  for (final recorded in invocations) {
    final call = recorded.invocation;
    final args = call.positionalArguments;
    switch (call.memberName) {
      case #save:
      case #saveLayer:
        stack.add((Matrix4.copy(transform), clip));
      case #restore:
        (transform, clip) = stack.removeLast();
      case #translate:
        transform.translateByDouble(args[0] as double, args[1] as double, 0, 1);
      case #scale:
        final dx = args[0] as double;
        final dy = args.length > 1 ? args[1] as double? : null;
        transform.scaleByDouble(dx, dy ?? dx, 1, 1);
      case #rotate:
        transform.rotateZ(args[0] as double);
      case #transform:
        transform.multiply(Matrix4.fromFloat64List(args[0] as Float64List));
      case #clipRect:
        applyClip(args[0] as Rect);
      case #clipRRect:
        applyClip((args[0] as RRect).outerRect);
      case #clipPath:
        applyClip((args[0] as Path).getBounds());
      case #drawRect:
        draw(HtmlPaintKind.rect, args[0] as Rect, args[1] as Paint);
      case #drawRRect:
        draw(
          HtmlPaintKind.rrect,
          (args[0] as RRect).outerRect,
          args[1] as Paint,
        );
      case #drawDRRect:
        draw(
          HtmlPaintKind.drrect,
          (args[0] as RRect).outerRect,
          args[2] as Paint,
        );
      case #drawOval:
        draw(HtmlPaintKind.oval, args[0] as Rect, args[1] as Paint);
      case #drawPath:
        draw(
          HtmlPaintKind.path,
          (args[0] as Path).getBounds(),
          args[1] as Paint,
        );
      case #drawLine:
        final paint = args[2] as Paint;
        draw(
          HtmlPaintKind.line,
          Rect.fromPoints(
            args[0] as Offset,
            args[1] as Offset,
          ).inflate(paint.strokeWidth > 0 ? paint.strokeWidth / 2 : 0.5),
          paint,
        );
      case #drawImageRect:
        draw(HtmlPaintKind.image, args[2] as Rect, args[3] as Paint);
      case #drawParagraph:
        final paragraph = args[0] as ui.Paragraph;
        draw(
          HtmlPaintKind.paragraph,
          (args[1] as Offset) & Size(paragraph.width, paragraph.height),
        );
    }
  }
  return shapes;
}
