#!/usr/bin/env bash
set -euo pipefail
shopt -s nullglob

pubspecs=(packages/*/pubspec.yaml)
if (( ${#pubspecs[@]} == 0 )); then
  echo '::notice::No workspace packages'
  exit 0
fi

failed=0
for pubspec in "${pubspecs[@]}"; do
  echo "::group::${pubspec%/pubspec.yaml}"
  if ! (
    cd "${pubspec%/pubspec.yaml}" || exit 1
    if grep -Eq '^[[:space:]]+sdk:[[:space:]]*flutter([[:space:]]|$)' pubspec.yaml; then
      sdk=flutter
    else
      sdk=dart
    fi
    "$sdk" pub get &&
      dart format --output=none --set-exit-if-changed . &&
      "$sdk" analyze --fatal-infos &&
      { [[ ! -d test ]] || "$sdk" test; } &&
      { grep -Eq "^[[:space:]]*publish_to:[[:space:]]*['\"]?none(['\"]|[[:space:]]|$)" pubspec.yaml ||
        dart pub publish --dry-run; }
  ); then
    failed=1
  fi
  echo '::endgroup::'
done
exit "$failed"
