import 'test_environment.dart';

/// Tag for tests with wall-clock performance budgets.
const String perfTag = 'perf';

/// Scales the local budget to match the test runner's declared capacity.
Duration perfBudget(Duration base) {
  return Duration(
    microseconds: (base.inMicroseconds * HtmlTestEnvironment.perfBudgetScale)
        .round(),
  );
}
