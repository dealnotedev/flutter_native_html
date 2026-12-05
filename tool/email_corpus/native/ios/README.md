# iOS corpus capture

On a Mac with Node.js, Flutter and the iOS Simulator SDK in Xcode, boot an
iOS 16 or newer simulator and run the comparison from the repository root.
Pass its UDID when more than one simulator is booted. Omit the result path to
create a temporary directory and print its location.

```sh
bash tool/email_corpus/native/ios/parity.sh "$HOME/fnh-ios-parity" booted
```

The run saves `ios.json`, `flutter-ios.json`, `ios-report.json` and `ios-run.log`
with the generated inputs. The default run passes when all fixtures at 390 and
1280 CSS pixels meet the structural checks. Check the iOS and Xcode versions in
the dumps and log when recording the results.

- Verify visible text, ordered links and decoded CID images against the MIME
  manifest. Inline forwards must remain visible and attached forwards must
  remain separate, with their attachment names preserved.
- Review the largest geometry differences in `ios-report.json`, including text
  positions, image rectangles, overflow and the bottom of visible content.
  Record the fixture, width and measured difference before changing layout.

## Individual captures

After generating the inputs, run either collector directly.

```sh
bash tool/email_corpus/native/ios/run.sh /path/to/jobs.json /path/to/ios.json booted
```

The shared native corpus tool produces `jobs.json` with the trusted layout
measurement expression and the self-contained HTML at each requested width.
The adapter compiles a temporary simulator app, installs it under a unique
bundle identifier, and uninstalls it after the capture.

WKWebView loads the fixture HTML with page scripts disabled and network
requests blocked. The measurement runs in an isolated JavaScript world
after fonts and images settle. It reports the actual viewport width and
rejects captures at another width or page scale. The output is a JSON
array of the shared layout dumps, each with the fixture ID, comparison
key, platform version and WebKit user agent.

With Flutter available, run the same jobs on the same simulator using
`flutter-defines.json` from the shared native corpus tool. The runner builds
the example app's capture target and records Flutter's own layout dumps.

```sh
bash tool/email_corpus/native/ios/flutter.sh /path/to/flutter-defines.json /path/to/flutter-ios.json booted
```
