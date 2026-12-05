/// Tag for tests with wall-clock performance budgets.
const String perfTag = 'perf';

/// Scales the local budget to match the test runner's declared capacity.
Duration perfBudget(Duration base) {
  const configured = String.fromEnvironment('FNH_PERF_BUDGET_SCALE');
  final value = double.tryParse(configured);
  return value != null && value.isFinite && value > 0
      ? Duration(microseconds: (base.inMicroseconds * value).round())
      : base;
}
