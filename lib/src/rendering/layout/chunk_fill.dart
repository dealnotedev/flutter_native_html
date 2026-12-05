import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// What paints the backgrounds of the frames its chunks lie in
/// ([HtmlChunkFill]): the chunk list of a `SliverHtmlEmail`. Internal.
@internal
abstract interface class HtmlChunkFillHost implements RenderObject {
  /// Paints [fill]'s background from now on.
  void addFill(RenderHtmlChunkFill fill);

  /// Stops painting [fill]'s background.
  void removeFill(RenderHtmlChunkFill fill);
}

/// The content box of a frame (a block container a long message is split
/// in) within one chunk, whose background [color] the chunk list paints
/// for all chunks at once, behind the content of every chunk, as the
/// frame paints it once behind all its content in a view: ink that
/// overflows a chunk (a glyph below its line box) then stays visible over
/// the next chunk instead of under its background. The frame's box is
/// decorated without the background; [insets] (its padding and borders in
/// this chunk) give the border box the background covers. Internal.
@internal
class HtmlChunkFill extends SingleChildRenderObjectWidget {
  /// The content box of a frame at [frameDepth] (0 for the body).
  const HtmlChunkFill({
    super.key,
    this.color,
    this.border,
    required this.frame,
    required this.frameDepth,
    required this.insets,
    required super.child,
  });

  /// The frame's background colour.
  final Color? color;
  final Border? border;
  final Object frame;

  /// How deep the frame is: deeper frames paint over outer ones.
  final int frameDepth;

  /// The frame's padding and borders around this box in the chunk.
  final EdgeInsets insets;

  @override
  RenderHtmlChunkFill createRenderObject(BuildContext context) =>
      RenderHtmlChunkFill(
        color: color,
        border: border,
        frame: frame,
        frameDepth: frameDepth,
        insets: insets,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    RenderHtmlChunkFill renderObject,
  ) {
    renderObject
      ..color = color
      ..border = border
      ..frame = frame
      ..frameDepth = frameDepth
      ..insets = insets;
  }
}

/// The render object of [HtmlChunkFill]. Internal.
@internal
class RenderHtmlChunkFill extends RenderProxyBox {
  /// Creates the content box of a frame in a chunk.
  RenderHtmlChunkFill({
    required this._color,
    required this._border,
    required this._frame,
    required this._frameDepth,
    required this._insets,
  });

  HtmlChunkFillHost? _host;

  Color? _color;
  Border? _border;
  Object _frame;

  Border? get border => _border;
  set border(Border? value) {
    if (value == _border) return;
    _border = value;
    _host?.markNeedsPaint();
  }

  Object get frame => _frame;
  set frame(Object value) {
    if (identical(value, _frame)) return;
    _frame = value;
    _host?.markNeedsPaint();
  }

  /// See [HtmlChunkFill.color].
  Color? get color => _color;
  set color(Color? value) {
    if (value == _color) return;
    _color = value;
    _host?.markNeedsPaint();
  }

  int _frameDepth;

  /// See [HtmlChunkFill.frameDepth].
  int get frameDepth => _frameDepth;
  set frameDepth(int value) {
    if (value == _frameDepth) return;
    _frameDepth = value;
    _host?.markNeedsPaint();
  }

  EdgeInsets _insets;

  /// See [HtmlChunkFill.insets].
  EdgeInsets get insets => _insets;
  set insets(EdgeInsets value) {
    if (value == _insets) return;
    _insets = value;
    _host?.markNeedsPaint();
  }

  /// The border box the background covers, in this box's coordinates.
  Rect get fillRect => insets.inflateRect(Offset.zero & size);

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    for (var node = parent; node != null; node = node.parent) {
      if (node is HtmlChunkFillHost) {
        _host = node;
        node.addFill(this);
        break;
      }
    }
  }

  @override
  void detach() {
    _host?.removeFill(this);
    _host = null;
    super.detach();
  }

  @override
  void performLayout() {
    super.performLayout();
    _host?.markNeedsPaint();
  }
}
