import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// The memo of the outermost [cssDryBaselineOf] call in progress (debug
/// builds only); see [cssDryMemo].
Map<(RenderBox, Object, Object), Object?>? _scopeMemo;

/// The dry baseline of [box] under [constraints], or null when it has none.
///
/// Unlike a plain [RenderBox.getDryBaseline], content that cannot compute a
/// dry baseline counts as having no baseline in debug builds too. Flutter's
/// proxy boxes (semantics annotations, decorated boxes, ...) fall back to
/// [RenderBox.computeDryBaseline] when their child has no baseline or when
/// they have no child, and that fallback asserts in debug builds (release
/// builds get null). A table or flex container asks arbitrary cell content
/// for its baseline, so it must not abort layout when, say, a cell holds only
/// a linked image or an empty bordered box.
///
/// In debug builds the call runs with [RenderObject.debugCheckingIntrinsics]
/// set, which also turns Flutter's intrinsic and dry-layout caches off below
/// it; the render boxes of this package that a paragraph or table queries
/// more than once memoize their dry results for the duration of the call
/// ([cssDryMemo]), so nested content stays linear. Release builds are
/// unaffected.
double? cssDryBaselineOf(
  RenderBox box,
  BoxConstraints constraints,
  TextBaseline baseline,
) {
  var outermost = false;
  assert(() {
    // While Flutter checks intrinsics, a box that cannot compute a dry
    // baseline reports null instead of throwing.
    if (!RenderObject.debugCheckingIntrinsics) {
      RenderObject.debugCheckingIntrinsics = true;
      outermost = true;
      _scopeMemo = {};
    }
    return true;
  }());
  try {
    return cssDryMemo(
      box,
      baseline,
      constraints,
      () => box.getDryBaseline(constraints, baseline),
    );
  } finally {
    assert(() {
      if (outermost) {
        RenderObject.debugCheckingIntrinsics = false;
        _scopeMemo = null;
      }
      return true;
    }());
  }
}

/// [compute], remembered for [owner], [kind] and [key] while the outermost
/// [cssDryBaselineOf] call runs (Flutter's own caches are off then, and a
/// dry computation changes nothing, so the result cannot go stale);
/// otherwise simply [compute].
T cssDryMemo<T>(
  RenderBox owner,
  Object kind,
  Object key,
  T Function() compute,
) {
  final memo = _scopeMemo;
  if (memo == null) return compute();
  final entry = (owner, kind, key);
  if (memo.containsKey(entry)) return memo[entry] as T;
  final result = compute();
  memo[entry] = result;
  return result;
}

/// The child of a baseline-aligned `WidgetSpan`: its baseline is its
/// content's first baseline, or its bottom edge when the content has none
/// (CSS: an inline-block or inline table without a line box sits on its
/// bottom margin edge, which is also where Flutter puts a placeholder whose
/// baseline is unknown).
///
/// Flutter wraps every `WidgetSpan` child in a semantics proxy that asserts
/// in debug builds when the content has no dry baseline; this box always
/// reports one, so the paragraph's intrinsic and dry layouts work for any
/// content (a table whose cells hold only images, for example).
class CssInlineBaseline extends SingleChildRenderObjectWidget {
  /// Wraps [child].
  const CssInlineBaseline({super.key, required super.child});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderCssInlineBaseline();
}

class _RenderCssInlineBaseline extends RenderProxyBox {
  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) {
    final child = this.child;
    if (child == null) return null;
    return child.getDistanceToActualBaseline(baseline) ?? child.size.height;
  }

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) {
    final child = this.child;
    if (child == null) return constraints.smallest;
    return cssDryMemo(
      this,
      #dryLayout,
      constraints,
      () => child.getDryLayout(constraints),
    );
  }

  @override
  double? computeDryBaseline(
    covariant BoxConstraints constraints,
    TextBaseline baseline,
  ) {
    final child = this.child;
    if (child == null) return null;
    return cssDryBaselineOf(child, constraints, baseline) ??
        computeDryLayout(constraints).height;
  }
}
