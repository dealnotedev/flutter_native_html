# Wave 5 renderer tests

Added synthetic fixtures, PNG goldens, exact geometry and accessibility
snapshots, fuzzing, offline privacy and accessibility matrices, leak tests,
performance benchmarks, and render-object contract tests. The test bootstrap
loads two new font aliases. Existing font families continue to use the test
runner's default fonts. The linked-image underline check uses FnhTestSans.
The public API is unchanged.

Select dedicated suites with `--tags golden`, `--tags fuzz`, `--tags perf`,
or `--tags leak`. Run
`flutter test --update-goldens test/golden test/snapshot` for intentional
rendering changes. Use `--dart-define` with `FNH_GOLDEN_TOLERANCE`,
`FNH_FUZZ_SEEDS`, `FNH_FUZZ_SEED`, `FNH_FUZZ_MAX_BYTES`,
`FNH_PERF_BUDGET_SCALE`, `FNH_PERF_REPORT`, and `FNH_LEAK_TRACKING`.
The default fuzz count is 50. See the test README for an example.

The sorted runtime names of all 191 original render fixes tests match the
191 passing tests in the split files. The PNGs and text snapshots were
generated after stage 1 and checked against renderer output on Windows.
The golden, snapshot, and email layout regression run passed all 191 tests.
A per-fixture visual comparison with Chrome remains pending.

The 19 performance tests passed in 49 seconds on Windows using debug Flutter
3.47.1 and an Intel Core i7-13700K. Measured medians and final absolute budgets
are listed together in `test/perf/perf_budgets.dart`. Existing owned tests
with elapsed-time thresholds now share the `perf` tag and budget scale.

## Renamed tests and fixtures

| Former test file | Current test file |
| --- | --- |
| `twitch_chart_regression_test.dart` | `percent_height_chart_bars_test.dart` |
| `twitch_login_padding_regression_test.dart` | `cell_alignment_gutters_test.dart` |
| `notion_layout_regression_test.dart` | `flex_email_layout_test.dart` |
| `astra_footer_regression_test.dart` | `responsive_footer_badges_test.dart` |
| `testflight_alignment_test.dart` | `inline_alignment_overrides_test.dart` |
| `visual_smoke_test.dart` | `cta_emoji_cell_geometry_test.dart` |
| `audit_regression_test.dart` | `css_cascade_regression_test.dart` |
| `project_audit_regression_test.dart` | `css_engine_limits_regression_test.dart` |

| Former fixture | Current fixture |
| --- | --- |
| `twitch_viewer_chart.html` | `percent_height_chart_bars.html` |
| `twitch_visual_regression.html` | `cta_emoji_cell_geometry.html` |
| `astra_responsive_footer.html` | `responsive_footer_badges.html` |

| Former test name | Current test name |
| --- | --- |
| Twitch viewer bars stay visible at `$width` px, gap `$spacing` | Percentage-height chart bars stay visible at `$width` px, gap `$spacing` |
| Twitch login text keeps symmetric gutters at `$width` px | Aligned cell text keeps symmetric gutters at `$width` px |
| Astra footer adapts text and store badges at `$width` px | Responsive footer adapts text and store badges at `$width` px |
| TestFlight inline alignment overrides stylesheet justification | Inline alignment overrides stylesheet justification |
| twitch visual fixture keeps CTA and emoji cell geometry | CTA and emoji keep their cell geometry |

The 15 cases with the `audit: ` prefix keep their names after dropping
that prefix.

## Open defects found at the stage 2 base

- `nowrap-rich-link-semantics`. Render a link with a bold child inside
  `<nobr>`. The semantics tree supplies no link node. The individual
  nowrap case in the semantics matrix retains the assertion and is skipped.
- `inline-block-link-cursor`. Hover over a padded inline-block link's text.
  The text cursor appears instead of the click cursor. The hover-only case
  is skipped, and the same fixture still gates tap and long press.
- `routed-image-frame`. In a paginated view, the image slot's listener owns
  an undisposed `ImageInfo` frame and its `Image` clone. Only the paginated
  leak test allows the six pairs seen in the reference run.
