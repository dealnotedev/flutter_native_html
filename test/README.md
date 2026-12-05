# Renderer tests

Run `flutter test` for the package suite. The CI matrix runs behavior and text
snapshots. Dedicated jobs select `golden`, `perf`, `fuzz`, `leak` and browser
tests. The images and messages in `fixtures/synthetic` are synthetic.

Use `flutter test --update-goldens test/golden test/snapshot` to regenerate
visual and text baselines for intentional renderer changes. Review every
changed file. The default golden tolerance is 0.5% of pixels, set by
`--dart-define=FNH_GOLDEN_TOLERANCE=0.005`.

A failed fuzz seed can be repeated with
`flutter test --dart-define=FNH_FUZZ_SEED=51 test/fuzz/html_fuzz_test.dart`.
`FNH_FUZZ_SEEDS` controls the number of seeds and defaults to 50.
`FNH_FUZZ_MAX_BYTES` limits generated input bytes.

Use `FNH_PERF_BUDGET_SCALE` to scale time budgets on shared runners and
`FNH_PERF_REPORT` to write JSON lines with samples and limits.
`FNH_LEAK_TRACKING=true` audits leak tracking across the selected suite.
Pass each setting through `--dart-define`.
