import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Marks text the view draws that is not the message's own text (list
/// markers, a quote toggle's label): `HtmlEmailController.find` never
/// searches it, also when text selection is disabled. Internal.
///
/// It adds one proxy render object and changes nothing in layout, paint,
/// hit testing or semantics.
class HtmlFindExclusion extends SingleChildRenderObjectWidget {
  /// Excludes [child] from finds.
  const HtmlFindExclusion({super.key, required Widget super.child});

  @override
  RenderFindExclusion createRenderObject(BuildContext context) =>
      RenderFindExclusion();
}

/// The render object of [HtmlFindExclusion]: the find index skips its
/// subtree.
class RenderFindExclusion extends RenderProxyBox {}
