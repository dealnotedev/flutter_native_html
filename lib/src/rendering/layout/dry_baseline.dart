import 'package:flutter/rendering.dart';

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
double? cssDryBaselineOf(
  RenderBox box,
  BoxConstraints constraints,
  TextBaseline baseline,
) {
  var wasChecking = false;
  assert(() {
    // While Flutter checks intrinsics, a box that cannot compute a dry
    // baseline reports null instead of throwing.
    wasChecking = RenderObject.debugCheckingIntrinsics;
    RenderObject.debugCheckingIntrinsics = true;
    return true;
  }());
  try {
    return box.getDryBaseline(constraints, baseline);
  } finally {
    assert(() {
      RenderObject.debugCheckingIntrinsics = wasChecking;
      return true;
    }());
  }
}
