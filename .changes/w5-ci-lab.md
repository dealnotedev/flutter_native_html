### Wave 5 CI and browser parity

- CI now checks formatting and analysis, runs the renderer on Linux, macOS
  and Windows, tests the minimum Flutter and Dart SDK bounds and lowest
  dependencies, and verifies the example on Flutter web and Android. It also
  checks package publishing and any companion packages in the workspace.
  Scheduled jobs build the remaining native platforms, raise the fuzz seed
  count, and compare only the committed synthetic calibration pages.
- The Ubuntu test leg publishes LCOV and checks these line coverage floors.
  Local Windows coverage measured 90.18% overall (89% floor), CSS 91.28%
  (90%), parsing 94.41% (93%), rendering layout 87.08% (86%), images 88.97%
  (87%), and widgets 88.58% (87%). The coverage run reported 4,194 passing
  tests and one timing failure in the existing controller scroller test.
  Shuffled tests report their seed in a non-blocking job until repeated
  shuffled runs establish a stable baseline.
- Dedicated jobs run perf with a scaled budget and a JSON report, leak
  tracking, platform-specific goldens, and fuzzing. A tag with no matching
  suite exits with a notice. The privacy guard rejects tracked local corpus,
  automation and generated test paths, and checks indexed line endings.
- The web example loads local resources and sets its referrer policy to
  no-referrer. Chrome-only tests cover browser image transport, consent,
  attachments, and phased preparation and analysis.
- The public e-mail corpus harness requires an explicit public-corpus opt-in
  before downloading assets. It checks each destination and redirect,
  keeps the inspected IP for connections, skips tracking-size images, and
  supports an independent temporary corpus store. The runners compare
  normal CSS line height, measure content and painted box overflow
  independently, segment CJK text by grapheme, and keep font aliases stable
  across corpora. The gates now report alignment timeouts, cumulative score
  drift and low-contrast regressions. The package-defaults and fit-to-width
  options participate in cache keys.

### Validation

- Resolved GitHub Actions pins from upstream tags and validated both workflows
  with actionlint. Checked the minimum SDK script, placeholder workspace
  package path, staged privacy guard and coverage fixtures (pass and fail).
- All 20 public harness tests passed. The synthetic calibration produced 10
  capture pairs with no failed capture or alignment timeout. Dart analysis
  passed for the harness, CI scripts and browser suites. Both release web
  builds and the package publication dry-run passed.
- All 12 browser tests passed in Chromium on Windows using a temporary runner
  with URL separators preserved for CanvasKit and test routes. The installed
  Flutter 3.47.1 runner returns 404 for its local CanvasKit route on Windows.
  The GitHub Actions browser job uses the standard runner on Ubuntu.
- The package archive omits the transport test carrying a synthetic loopback
  TLS key. That test remains in the repository and the CI test suite.
