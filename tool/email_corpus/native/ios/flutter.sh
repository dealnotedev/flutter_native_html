#!/usr/bin/env bash
set -euo pipefail

if [[ $# -lt 2 || $# -gt 3 ]]; then
  echo "Usage: bash $0 flutter-defines.json dumps.json [booted|SIMULATOR_UDID]" >&2
  exit 2
fi
if [[ "$(uname -s)" != Darwin ]]; then
  echo "Flutter iOS capture requires macOS, Flutter, Xcode and a booted iOS simulator." >&2
  exit 1
fi

output=$2
simulator=${3:-booted}
if [[ ! -f "$1" || "$1" -ef "$output" ]]; then
  echo "Provide an existing defines file and a separate output path." >&2
  exit 2
fi
if ! command -v flutter >/dev/null || ! xcrun --sdk iphonesimulator --show-sdk-path >/dev/null; then
  echo "Put Flutter on PATH and select Xcode with the iOS Simulator SDK." >&2
  exit 1
fi

defines=$(cd -- "$(dirname -- "$1")" && pwd -P)/$(basename -- "$1")
project=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../../../.." && pwd -P)
(
  cd -- "$project/example"
  flutter --no-version-check build ios --debug --simulator \
    --target tool/email_corpus_device_capture.dart --dart-define-from-file="$defines"
)
built_app="$project/example/build/ios/iphonesimulator/Runner.app"
if [[ ! -f "$built_app/Info.plist" ]]; then
  echo "Flutter simulator build is missing at $built_app." >&2
  exit 1
fi

# Install a private copy so the example app and its data can stay installed.
scratch=$(mktemp -d "${TMPDIR:-/tmp}/fnh-flutter-ios.XXXXXX")
app="$scratch/Runner.app"
installed=false
cleanup() {
  if [[ "$installed" == true ]]; then
    xcrun simctl uninstall "$simulator" "$bundle" >/dev/null 2>&1 || true
  fi
  rm -rf -- "$scratch"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

nonce=$(uuidgen | tr '[:upper:]' '[:lower:]')
bundle="test.example.fluttercorpus.capture-$nonce"
ditto "$built_app" "$app"
plutil -replace CFBundleIdentifier -string "$bundle" "$app/Info.plist"
codesign --force --sign - --timestamp=none "$app"
xcrun simctl install "$simulator" "$app"
installed=true
data=$(xcrun simctl get_app_container "$simulator" "$bundle" data)
xcrun simctl launch "$simulator" "$bundle"

result="$data/tmp/fnh-device-corpus.json"
SECONDS=0
while (( SECONDS < 120 )); do
  if [[ -f "$result" ]]; then
    mkdir -p -- "$(dirname -- "$output")"
    cp -- "$result" "$output"
    exit 0
  fi
  sleep 1
done
echo "Flutter iOS capture timed out on $simulator after 120 seconds." >&2
exit 1
