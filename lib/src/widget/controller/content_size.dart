import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Tells [onLayout] the size [child] lays out at, after each layout (never
/// an intrinsic or dry one). Internal: the view reports the size of its
/// error and content-limit fallbacks with it. Changes nothing in layout,
/// paint or hit testing.
class HtmlContentSizeReporter extends SingleChildRenderObjectWidget {
  /// Reports the size of [child].
  const HtmlContentSizeReporter({
    super.key,
    required this.onLayout,
    required Widget super.child,
  });

  /// Called during layout with the child's size.
  final ValueChanged<Size> onLayout;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderContentSizeReporter(onLayout);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    (renderObject as _RenderContentSizeReporter).onLayout = onLayout;
  }
}

class _RenderContentSizeReporter extends RenderProxyBox {
  _RenderContentSizeReporter(this.onLayout);

  ValueChanged<Size> onLayout;

  @override
  void performLayout() {
    super.performLayout();
    onLayout(size);
  }
}
