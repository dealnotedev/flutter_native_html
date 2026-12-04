import '../rendering/link_detector.dart' show stripInvisibleBreaks;
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../analysis/html_document_insets.dart';

/// Supplies missing side gutters using laid-out text boxes, including the
/// renderer's fit-to-width transform. Image-only content is left unchanged.
///
/// The gutter decision is made once per layout width and remembered until
/// [decisionKey] changes (a new document, config or colour policy), so a
/// relayout after an image load or a parent rebuild neither re-runs the CSS
/// estimate nor re-probes (and rebuilds) the document at another width. The
/// gutters are painted with [canvasColor], the message's canvas.
class HtmlFallbackHorizontalPadding extends SingleChildRenderObjectWidget {
  const HtmlFallbackHorizontalPadding({
    super.key,
    required this.padding,
    required this.estimateInsets,
    required this.decisionKey,
    this.canvasColor,
    required super.child,
  });

  /// Estimates the document's own insets at a layout width. Only called
  /// when [decisionKey] changed or for a width without a decision yet.
  final HtmlDocumentInsetsEstimate Function(double width) estimateInsets;

  /// The gutter added to a side without authored spacing.
  final double padding;

  /// Identifies the inputs of [estimateInsets]; a different key discards the
  /// remembered decisions.
  final Object decisionKey;

  /// The colour the gutters are painted with. Null leaves them transparent.
  final ValueListenable<Color?>? canvasColor;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      RenderHtmlFallbackHorizontalPadding(
        estimateInsets,
        padding,
        decisionKey,
        canvasColor,
      );

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    (renderObject as RenderHtmlFallbackHorizontalPadding)
      ..estimateInsets = estimateInsets
      ..fallbackPadding = padding
      ..decisionKey = decisionKey
      ..canvasColor = canvasColor;
  }
}

/// The render object of [HtmlFallbackHorizontalPadding].
class RenderHtmlFallbackHorizontalPadding extends RenderShiftedBox {
  RenderHtmlFallbackHorizontalPadding(
    this._estimateInsets,
    this._gutter,
    this._decisionKey,
    this._canvasColor,
  ) : super(null);

  double _gutter;
  static const _tolerance = 0.5;
  HtmlDocumentInsetsEstimate Function(double width) _estimateInsets;
  Object _decisionKey;
  ValueListenable<Color?>? _canvasColor;
  EdgeInsets _padding = EdgeInsets.zero;

  /// Gutter decisions by layout width for the current [decisionKey].
  final _decisions = <double, EdgeInsets>{};

  /// How many gutter decisions were computed (each may probe the child at
  /// up to two widths). Exposed for tests.
  @visibleForTesting
  int debugDecisionCount = 0;

  /// The padding applied by the last layout.
  EdgeInsets get appliedPadding => _padding;

  set fallbackPadding(double value) {
    if (_gutter == value) return;
    _gutter = value;
    _decisions.clear();
    markNeedsLayout();
  }

  set estimateInsets(HtmlDocumentInsetsEstimate Function(double width) value) {
    // The function is recreated with every build; [decisionKey] identifies
    // its inputs.
    _estimateInsets = value;
  }

  set decisionKey(Object value) {
    if (identical(_decisionKey, value)) return;
    _decisionKey = value;
    _decisions.clear();
    markNeedsLayout();
  }

  set canvasColor(ValueListenable<Color?>? value) {
    if (identical(_canvasColor, value)) return;
    if (attached) {
      _canvasColor?.removeListener(markNeedsPaint);
      value?.addListener(markNeedsPaint);
    }
    _canvasColor = value;
    markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _canvasColor?.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _canvasColor?.removeListener(markNeedsPaint);
    super.detach();
  }

  /// Whether [paragraph] draws text: not only white space, inline boxes
  /// and the invisible characters placed around them.
  static bool _hasText(RenderParagraph paragraph) => stripInvisibleBreaks(
    paragraph.text.toPlainText(includePlaceholders: false),
  ).trim().isNotEmpty;

  bool _containsText(RenderObject node) {
    if (node is RenderParagraph && _hasText(node)) return true;
    var found = false;
    node.visitChildren((child) => found = found || _containsText(child));
    return found;
  }

  Rect? _textBounds(RenderBox root) {
    Rect? bounds;
    void visit(RenderObject node) {
      if (node is RenderOffstage && node.offstage ||
          node is RenderOpacity && node.opacity == 0) {
        return;
      }
      final fittedText = node is RenderFittedBox && _containsText(node);
      final translatedText =
          node is RenderFractionalTranslation && _containsText(node);
      if (node is RenderBox &&
          (fittedText ||
              translatedText ||
              node is RenderParagraph && _hasText(node))) {
        // A render object may only read its immediate child's size during
        // layout. Paragraph dry layout uses the same final text constraints.
        final textSize = node.getDryLayout(node.constraints);
        var localBounds = Offset.zero & textSize;
        if (node is RenderFractionalTranslation) {
          localBounds = localBounds.shift(
            Offset(
              node.translation.dx * textSize.width,
              node.translation.dy * textSize.height,
            ),
          );
        }
        final rect = MatrixUtils.transformRect(
          node.getTransformTo(root),
          localBounds,
        );
        if (!rect.isEmpty && rect.isFinite) {
          bounds = bounds?.expandToInclude(rect) ?? rect;
        }
        // The fitted box owns the text's scale and alignment. Its outer box is
        // the allocated text area; descendants need not be inspected again.
        if (fittedText || translatedText) return;
      }
      node.visitChildren(visit);
    }

    visit(root);
    return bounds;
  }

  /// Gutters missing at [constraints]' width. Lays [child] out at that width
  /// only when the CSS estimate leaves a side unknown.
  EdgeInsets _missingGutters(RenderBox child, BoxConstraints constraints) {
    final width = constraints.maxWidth;
    final insets = _estimateInsets(width);
    if (!insets.hasContent) return EdgeInsets.zero;
    // Known CSS insets distinguish short final lines from authored right space.
    // Fixed-width and spanning tables need the actual scaled text allocation.
    Rect? bounds;
    if (insets.left == null || insets.right == null) {
      child.layout(constraints, parentUsesSize: true);
      bounds = _textBounds(child);
    }
    final left = insets.left ?? bounds?.left;
    final right =
        insets.right ?? (bounds == null ? null : width - bounds.right);
    return EdgeInsets.only(
      left: left != null && left <= _tolerance ? _gutter : 0,
      right: right != null && right <= _tolerance ? _gutter : 0,
    );
  }

  EdgeInsets _decide(RenderBox child, BoxConstraints constraints) {
    final width = constraints.maxWidth;
    if (!width.isFinite || width <= 2 * _gutter) return EdgeInsets.zero;
    debugDecisionCount++;
    final missing = _missingGutters(child, constraints);
    if (missing == EdgeInsets.zero) return EdgeInsets.zero;
    final stillMissing = _missingGutters(child, constraints.deflate(missing));
    // Narrowing the viewport can activate responsive author spacing. Keep
    // that document at its original width instead of stacking both gutters.
    if (missing.left > 0 && stillMissing.left == 0 ||
        missing.right > 0 && stillMissing.right == 0) {
      return EdgeInsets.zero;
    }
    return missing;
  }

  /// The padding for a width without laying anything out (intrinsics and dry
  /// layout): a remembered decision, or one from known CSS insets only.
  EdgeInsets _paddingWithoutLayout(double width) {
    final known = _decisions[width];
    if (known != null) return known;
    if (!width.isFinite || width <= 2 * _gutter) return EdgeInsets.zero;
    final insets = _estimateInsets(width);
    final left = insets.left;
    final right = insets.right;
    if (!insets.hasContent || left == null || right == null) {
      return EdgeInsets.zero;
    }
    return EdgeInsets.only(
      left: left <= _tolerance ? _gutter : 0,
      right: right <= _tolerance ? _gutter : 0,
    );
  }

  @override
  void performLayout() {
    final child = this.child;
    if (child == null) {
      _padding = EdgeInsets.zero;
      size = constraints.smallest;
      return;
    }
    final width = constraints.maxWidth;
    var padding = _decisions[width];
    if (padding == null) {
      padding = _decide(child, constraints);
      if (_decisions.length > 8) _decisions.clear();
      _decisions[width] = padding;
    }
    _padding = padding;
    // A no-op when the probe already laid the child out at this width.
    child.layout(constraints.deflate(padding), parentUsesSize: true);
    (child.parentData! as BoxParentData).offset = Offset(padding.left, 0);
    size = constraints.constrain(
      Size(child.size.width + padding.horizontal, child.size.height),
    );
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final color = _canvasColor?.value;
    if (color != null && color.a > 0 && _padding != EdgeInsets.zero) {
      final paint = Paint()..color = color;
      final canvas = context.canvas;
      if (_padding.left > 0) {
        canvas.drawRect(
          Rect.fromLTWH(offset.dx, offset.dy, _padding.left, size.height),
          paint,
        );
      }
      if (_padding.right > 0) {
        canvas.drawRect(
          Rect.fromLTWH(
            offset.dx + size.width - _padding.right,
            offset.dy,
            _padding.right,
            size.height,
          ),
          paint,
        );
      }
    }
    super.paint(context, offset);
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final padding = _paddingWithoutLayout(constraints.maxWidth);
    final childSize = child?.getDryLayout(constraints.deflate(padding));
    return constraints.constrain(
      Size(
        (childSize?.width ?? 0) + padding.horizontal,
        childSize?.height ?? 0,
      ),
    );
  }

  // Fallback gutters are optional (they are dropped when the view is too
  // narrow), so they do not raise the minimum width.
  @override
  double computeMinIntrinsicWidth(double height) =>
      child?.getMinIntrinsicWidth(height) ?? 0;

  @override
  double computeMaxIntrinsicWidth(double height) =>
      (child?.getMaxIntrinsicWidth(height) ?? 0) + 2 * _gutter;

  @override
  double computeMinIntrinsicHeight(double width) =>
      child?.getMinIntrinsicHeight(
        (width - _paddingWithoutLayout(width).horizontal).clamp(
          0,
          double.infinity,
        ),
      ) ??
      0;

  @override
  double computeMaxIntrinsicHeight(double width) =>
      child?.getMaxIntrinsicHeight(
        (width - _paddingWithoutLayout(width).horizontal).clamp(
          0,
          double.infinity,
        ),
      ) ??
      0;

  @override
  double? computeDryBaseline(
    BoxConstraints constraints,
    TextBaseline baseline,
  ) => child?.getDryBaseline(
    constraints.deflate(_paddingWithoutLayout(constraints.maxWidth)),
    baseline,
  );
}
