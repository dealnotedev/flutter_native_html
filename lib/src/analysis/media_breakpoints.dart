import '../css/css_stylesheet.dart';

/// The width breakpoints of a stylesheet's `@media` rules.
///
/// Two widths with equal [signature]s select exactly the same width-dependent
/// `@media` rules, so the CSS cascade (and everything derived from it alone)
/// is identical at both widths. Internal to the package.
class HtmlMediaBreakpoints {
  HtmlMediaBreakpoints._(this._mins, this._maxes);

  /// The (cached) breakpoints of [stylesheet].
  factory HtmlMediaBreakpoints.of(CssStylesheet stylesheet) =>
      _cache[stylesheet] ??= _collect(stylesheet);

  static final _cache = Expando<HtmlMediaBreakpoints>('HtmlMediaBreakpoints');

  static HtmlMediaBreakpoints _collect(CssStylesheet stylesheet) {
    final mins = <double>{};
    final maxes = <double>{};
    final seen = Set<CssMediaQuery>.identity();
    for (final rule in stylesheet.rules) {
      final media = rule.media;
      if (media == null || !seen.add(media)) continue;
      for (final clause in media.clauses) {
        if (clause.minWidth case final min?) mins.add(min);
        if (clause.maxWidth case final max?) maxes.add(max);
      }
    }
    return HtmlMediaBreakpoints._(
      mins.toList()..sort(),
      maxes.toList()..sort(),
    );
  }

  final List<double> _mins;
  final List<double> _maxes;

  /// Whether the stylesheet has no width-dependent `@media` rule.
  bool get isEmpty => _mins.isEmpty && _maxes.isEmpty;

  /// A value-comparable key of the `@media` interval that contains [width].
  ///
  /// `min-width: m` matches when `width >= m` and `max-width: m` when
  /// `width <= m`, so the interval is fully described by how many minimums
  /// are at most [width] and how many maximums are below it.
  (int, int) signature(double width) => (
    _countWhere(_mins, (m) => m <= width),
    _countWhere(_maxes, (m) => m < width),
  );

  /// Counts the prefix of the sorted [values] that satisfies [test] (which is
  /// monotonic over a sorted list) with a binary search.
  static int _countWhere(List<double> values, bool Function(double) test) {
    var low = 0;
    var high = values.length;
    while (low < high) {
      final mid = (low + high) >> 1;
      if (test(values[mid])) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    return low;
  }
}
