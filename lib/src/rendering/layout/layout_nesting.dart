/// Tracks how many layout containers (tables, CSS tables, flex rows) enclose
/// the element a tree builder is building.
///
/// Every container level adds layout and intrinsic-sizing work, and hostile
/// or machine-generated mail can nest tables far deeper than any design
/// needs. Past `HtmlRenderConfig.maxLayoutNesting` the renderers fall back to
/// plain block flow, which keeps all content readable at linear cost.
library;

final Expando<_Depth> _depths = Expando<_Depth>('layoutNesting');

class _Depth {
  int value = 0;

  /// Whether a container was refused its own layout at some point.
  bool exceeded = false;
}

/// The number of layout containers open around the element [builder] is
/// building now.
int layoutNestingOf(Object builder) => _depths[builder]?.value ?? 0;

/// Whether one more layout container may open at the current build position
/// without exceeding [limit]. A refusal is remembered (see
/// [layoutNestingExceeded]).
bool canNestLayout(Object builder, int limit) {
  final allowed = layoutNestingOf(builder) < limit;
  if (!allowed) (_depths[builder] ??= _Depth()).exceeded = true;
  return allowed;
}

/// Whether [canNestLayout] refused a container for [builder]: some tables
/// or flex containers were rendered as block flow
/// (`HtmlContentLimit.layoutNesting`).
bool layoutNestingExceeded(Object builder) =>
    _depths[builder]?.exceeded ?? false;

/// Runs [build] with one more layout container open for [builder].
T nestLayout<T>(Object builder, T Function() build) {
  final depth = _depths[builder] ??= _Depth();
  depth.value++;
  try {
    return build();
  } finally {
    depth.value--;
  }
}
