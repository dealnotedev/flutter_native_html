# Mobile WebView parity for MIME mail

Run from the repository root with Node.js and Flutter installed. Generate the
same jobs for both engines and Flutter from the repository's synthetic MIME
fixtures. The default sizes are 390 and 1280 CSS pixels. Set `WIDTHS` before
generating the jobs to test a different set of widths.

```sh
npm ci --prefix tool/email_corpus
node tool/email_corpus/native/jobs.mjs /path/to/results
```

The reference app opens each fixture's HTML with external resources blocked.
Flutter parses the original `.eml` for each job and loads CID images through
the companion package. The output contains visible text and its coordinates,
ordered links, decoded image sizes and positions, and viewport measurements.
The comparison rejects incomplete results and checks attachment names on the
Flutter side. Geometry scores show layout differences as diagnostics.

## Android WebView

On Windows, use PowerShell 7 and an Android x86_64 emulator. Set `JAVA_HOME` to
the JDK, put Git, Flutter and `adb` from the Android SDK on `PATH`, and pass the
emulator's serial. Run `flutter pub get` in `example` once to warm the Dart
package cache for the capture script's offline dependency resolution.

```powershell
$results = 'C:/path/to/results'
$serial = 'emulator-5554'
& tool/email_corpus/native/android/capture.ps1 -Jobs "$results/jobs.json" -Output "$results/android.json" -Serial $serial
& tool/email_corpus/native/flutter_android.ps1 -DefinesPath "$results/flutter-defines.json" -OutputPath "$results/flutter-android.json" -Serial $serial
node tool/email_corpus/native/compare.mjs "$results/jobs.json" "$results/android.json" "$results/flutter-android.json" "$results/android-report.json"
```

The Flutter capture uses the example app's package ID and replaces that app on
the selected emulator. It builds from a temporary copy of the checkout and
cleans it up after the run. Add `-BuildOnly` to keep the APK and print its path,
then pass that path with `-ApkPath` to capture without rebuilding. The WebView
results include the installed provider and its version. Both captures use
Android fonts at a text scale of 1.

## iOS WKWebView

On macOS, boot an iOS simulator with Xcode. Follow the [iOS runner
instructions](ios/README.md) to capture both `ios.json` and `flutter-ios.json`
from the same simulator.

```sh
node tool/email_corpus/native/compare.mjs /path/to/results/jobs.json /path/to/results/ios.json /path/to/results/flutter-ios.json /path/to/results/ios-report.json
```
