#!/usr/bin/env bash
set -euo pipefail

reporter=expanded
if flutter test --help | grep -F 'github' >/dev/null; then
  reporter=github
fi
mkdir -p build
status=0
flutter test --no-pub --exclude-tags 'perf || fuzz || golden' \
  --reporter "$reporter" --file-reporter json:build/test-results.json \
  "$@" | tee build/test-output.txt || status=$?
if [[ -n "${GITHUB_STEP_SUMMARY:-}" ]]; then
  grep -i 'test randomization seed' build/test-output.txt >> "$GITHUB_STEP_SUMMARY" || true
fi
exit "$status"
