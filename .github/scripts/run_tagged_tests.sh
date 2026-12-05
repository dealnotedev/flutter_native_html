#!/usr/bin/env bash
set -euo pipefail

tag=${1:?usage: run_tagged_tests.sh tag [flutter test options]}
shift
status=0
flutter test --tags "$tag" "$@" || status=$?
if [[ "$status" == 79 ]]; then
  printf '::notice::No tests tagged %s yet\n' "$tag"
  exit 0
fi
exit "$status"
