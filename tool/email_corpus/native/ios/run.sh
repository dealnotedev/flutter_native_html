#!/usr/bin/env bash
set -euo pipefail

if [[ $# -lt 2 || $# -gt 3 ]]; then
  echo "Usage: bash $0 jobs.json dumps.json [booted|SIMULATOR_UDID]" >&2
  exit 2
fi
if [[ "$(uname -s)" != Darwin ]]; then
  echo "WKWebView capture requires macOS, Xcode and a booted iOS simulator." >&2
  exit 1
fi

jobs=$1
output=$2
simulator=${3:-booted}
if [[ ! -f "$jobs" || "$jobs" -ef "$output" ]]; then
  echo "Provide an existing jobs file and a separate output path." >&2
  exit 2
fi
if ! sdk=$(xcrun --sdk iphonesimulator --show-sdk-path); then
  echo "Select Xcode with the iOS Simulator SDK." >&2
  exit 1
fi

source_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
scratch=$(mktemp -d "${TMPDIR:-/tmp}/fnh-wkwebview.XXXXXX")
app="$scratch/WKCorpusCapture.app"
nonce=$(uuidgen | tr '[:upper:]' '[:lower:]')
bundle="test.example.wkcorpus.capture-$nonce"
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

mkdir -p -- "$app"
cp -- "$jobs" "$app/jobs.json"
cat >"$app/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key>
  <string>$bundle</string>
  <key>CFBundleExecutable</key>
  <string>WKCorpusCapture</string>
  <key>CFBundleName</key>
  <string>WKCorpusCapture</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>1.0</string>
  <key>CFBundleVersion</key>
  <string>1</string>
  <key>CFBundleSupportedPlatforms</key>
  <array><string>iPhoneSimulator</string></array>
  <key>MinimumOSVersion</key>
  <string>16.0</string>
  <key>UIDeviceFamily</key>
  <array><integer>1</integer><integer>2</integer></array>
  <key>UILaunchScreen</key>
  <dict/>
  <key>UIApplicationSceneManifest</key>
  <dict>
    <key>UIApplicationSupportsMultipleScenes</key>
    <false/>
  </dict>
</dict>
</plist>
EOF

xcrun --sdk iphonesimulator swiftc \
  -sdk "$sdk" -target "$(uname -m)-apple-ios16.0-simulator" \
  -module-name WKCorpusCapture -parse-as-library -swift-version 5 \
  -framework UIKit -framework WebKit \
  "$source_dir/WKCorpusCapture.swift" -o "$app/WKCorpusCapture"
codesign --force --sign - --timestamp=none "$app"
xcrun simctl install "$simulator" "$app"
installed=true
data=$(xcrun simctl get_app_container "$simulator" "$bundle" data)
xcrun simctl launch "$simulator" "$bundle"

SECONDS=0
while (( SECONDS < 120 )); do
  if [[ -f "$data/Documents/error.txt" ]]; then
    cat -- "$data/Documents/error.txt" >&2
    echo >&2
    exit 1
  fi
  if [[ -f "$data/Documents/dumps.json" ]]; then
    mkdir -p -- "$(dirname -- "$output")"
    cp -- "$data/Documents/dumps.json" "$output"
    exit 0
  fi
  sleep 1
done
echo "WKWebView capture timed out on $simulator after 120 seconds." >&2
exit 1
