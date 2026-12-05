#!/usr/bin/env bash
set -euo pipefail

constraint=$(awk '
  /^environment:/ { environment = 1; next }
  /^[^[:space:]#]/ { environment = 0 }
  environment && /^  flutter:/ {
    sub(/^  flutter:[[:space:]]*/, "")
    sub(/[[:space:]]*#.*/, "")
    gsub(/["\047]/, "")
    sub(/[[:space:]]*$/, "")
    print
    exit
  }' pubspec.yaml)
version='[0-9]+\.[0-9]+\.[0-9]+'
simple="^(\^|>=)?($version)$"
range="^>=($version)[[:space:]]+<($version)$"
if [[ "$constraint" =~ $simple ]]; then
  lower=${BASH_REMATCH[2]}
elif [[ "$constraint" =~ $range ]]; then
  lower=${BASH_REMATCH[1]}
else
  printf 'Invalid Flutter lower bound in pubspec.yaml: %s\n' "$constraint" >&2
  exit 1
fi
printf 'version=%s\n' "$lower" >> "${GITHUB_OUTPUT:?}"
