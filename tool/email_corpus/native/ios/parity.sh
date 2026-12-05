#!/usr/bin/env bash
set -euo pipefail

if [[ $# -gt 2 ]]; then
  echo "Usage: bash $0 [output-directory] [booted|SIMULATOR_UDID]" >&2
  exit 2
fi
if [[ "$(uname -s)" != Darwin ]]; then
  echo "iOS parity requires macOS, Node.js, Flutter, Xcode and a booted iOS simulator." >&2
  exit 1
fi

ios_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
native_dir=$(dirname -- "$ios_dir")
harness_dir=$(dirname -- "$native_dir")
output=${1:-}
simulator=${2:-booted}
if [[ -z "$output" ]]; then
  output=$(mktemp -d "${TMPDIR:-/tmp}/fnh-ios-parity.XXXXXX")
fi
mkdir -p -- "$output"
output=$(cd -- "$output" && pwd -P)
log="$output/ios-run.log"

printf 'iOS parity on %s\nResults in %s\n' "$simulator" "$output" | tee "$log"
sw_vers 2>&1 | tee -a "$log"
xcodebuild -version 2>&1 | tee -a "$log"

npm ci --prefix "$harness_dir" 2>&1 | tee -a "$log"
node "$native_dir/jobs.mjs" "$output" 2>&1 | tee -a "$log"
bash "$ios_dir/run.sh" "$output/jobs.json" "$output/ios.json" "$simulator" 2>&1 | tee -a "$log"
bash "$ios_dir/flutter.sh" "$output/flutter-defines.json" "$output/flutter-ios.json" "$simulator" 2>&1 | tee -a "$log"
node "$native_dir/compare.mjs" "$output/jobs.json" "$output/ios.json" \
  "$output/flutter-ios.json" "$output/ios-report.json" 2>&1 | tee -a "$log"
