import 'dart:typed_data';

/// The error an image provider of the package fails with when its bytes are
/// SVG markup, which the platform cannot decode. The image slot catches it
/// and hands the markup to the host's `HtmlRenderConfig.svgBuilder`.
class HtmlSvgPayload implements Exception {
  const HtmlSvgPayload(this.bytes);

  /// The SVG document's bytes (UTF-8).
  final Uint8List bytes;

  @override
  String toString() => 'HtmlSvgPayload(${bytes.length} bytes)';
}
