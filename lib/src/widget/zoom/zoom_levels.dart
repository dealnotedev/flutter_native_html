/// Finds the next valid stop from [scale], using both finite bounds as stops.
double? htmlZoomStepTarget(
  double scale,
  double minimum,
  double maximum,
  List<double> levels, {
  required bool increase,
}) {
  const tolerance = 1.001;
  final limit = increase ? scale * tolerance : scale / tolerance;
  double? next;
  for (final level in [...levels, minimum, maximum]) {
    if (!level.isFinite || level <= 0 || level < minimum || level > maximum) {
      continue;
    }
    if (increase ? level <= limit : level >= limit) continue;
    if (next == null || (increase ? level < next : level > next)) {
      next = level;
    }
  }
  return next;
}
