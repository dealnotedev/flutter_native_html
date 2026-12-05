#!/usr/bin/env bash
set -euo pipefail

constraint=$(awk '
  /^environment:/ { environment = 1; next }
  /^[^[:space:]#]/ { environment = 0 }
  environment && /^  sdk:/ {
    if (match($0, /[0-9]+\.[0-9]+\.[0-9]+/)) print substr($0, RSTART, RLENGTH)
    exit
  }' pubspec.yaml)
installed=$(dart --version 2>&1)
version_regex='Dart SDK version: ([0-9]+\.[0-9]+\.[0-9]+)'
if [[ -z "$constraint" || ! "$installed" =~ $version_regex ]]; then
  printf 'Could not determine Dart SDK floor or installed version\n' >&2
  exit 1
fi
actual=${BASH_REMATCH[1]}
IFS=. read -r -a min_parts <<< "$constraint"
IFS=. read -r -a actual_parts <<< "$actual"
for index in 0 1 2; do
  if (( actual_parts[index] < min_parts[index] )); then
    printf 'pubspec environment is inconsistent: Flutter %s ships Dart %s, below sdk %s\n' "$1" "$actual" "$constraint" >&2
    exit 1
  elif (( actual_parts[index] > min_parts[index] )); then
    exit 0
  fi
done
