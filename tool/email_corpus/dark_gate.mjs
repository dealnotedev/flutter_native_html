/** Low-contrast gate over jobs with a browser reference for author dark mode. */
export function darkGate(results, { margin = 0.02, baseline } = {}) {
  if (!Number.isFinite(margin) || margin < 0) throw new RangeError('Invalid --low-margin');
  const summarize = (rows) => {
    const measured = rows.filter((row) => row.darkSupport &&
      Number.isFinite(row.chromeLow) && Number.isFinite(row.flutterLow));
    return {
      keys: measured
        .filter((row) => row.flutterLow - row.chromeLow - margin > 1e-9)
        .map((row) => row.key),
      mean: measured.length
        ? measured.reduce((sum, row) => sum + row.flutterLow, 0) / measured.length
        : null,
    };
  };
  const current = summarize(results);
  const past = baseline == null ? null : summarize(baseline);
  return {
    ...current,
    baseline: past,
    failed: past == null
      ? current.keys.length > 0
      : current.keys.length > past.keys.length ||
        (current.mean != null && past.mean != null && current.mean - past.mean > 1e-9),
  };
}
