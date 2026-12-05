import 'dart:math' as math;

/// Interpolates visual magnification while holding the horizontal content
/// point implied by the endpoints still.
class HtmlZoomAnimation {
  const HtmlZoomAnimation({
    required this.startScale,
    required this.endScale,
    required this.startOffset,
    required this.endOffset,
  });

  final double startScale;
  final double endScale;
  final double startOffset;
  final double endOffset;

  ({double scale, double offset}) at(double progress) {
    final scale =
        startScale * math.pow(endScale / startScale, progress).toDouble();
    final fraction = startScale == endScale
        ? progress
        : (scale - startScale) / (endScale - startScale);
    return (
      scale: scale,
      offset: startOffset + (endOffset - startOffset) * fraction,
    );
  }
}
