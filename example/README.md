# Email renderer example

From this directory, run `flutter pub get` and `flutter run -d <device>`.
Use a desktop target for wheel, trackpad and keyboard controls, an Android
or iOS device for pinch interaction, or Chrome for the web build.

The inbox opens a reader on narrow screens and keeps both panes available
on wider screens. The reader demonstrates find, quoted text, HTML and
plain-text alternatives, remote image consent, link and attachment details,
analysis and render reports, zoom, clipboard copying and tiled capture.
Settings cover message colours, overflow, text size, high contrast and
right-to-left app direction. The workshop thread and long digest use lazy
slivers with their own search and image consent controls.

All bundled mail and pictures are synthetic. Bundled images use local
bytes, and remote images in opened files require the reader's consent by
default. The reader uses the MIME companion to decode EML and expose local
CID and Content-Location attachments to the renderer. You can also pick
an HTML or plain-text file, drop one on desktop or open a content-provider
file shared on Android.
