# MIME comparison fixtures

Every row in `manifest.jsonl` pairs a synthetic `.eml` message with independently authored HTML for Chromium. The reference uses absolute link targets and embedded PNGs. Each referenced PNG matches the bytes embedded in the corresponding MIME part, with a distinct intrinsic size so a missing or substituted image fails comparison. All names, text and addresses are invented.

| Fixture | What it exercises |
| --- | --- |
| `01_cid_related` | HTML preferred over a plain alternative, plus a CID image and a `multipart/related` root identified by `start`. |
| `02_inline_forward` | An inline Gmail-style forward with visible attribution, quoted text and a CID image. |
| `03_attached_forward` | An attached `message/rfc822` with a filename, with only the outer message body visible in the reader. |
| `04_mixed_bases` | Two HTML parts in separate related groups. Both use the same relative link and image paths. One has an authored `<base>` and the other has a relative MIME `Content-Location` inherited from its enclosing group. |
| `05_outlook_forward` | An Outlook-style inline forward with a visible header, message body and link. |
| `06_responsive_cid_forward` | A CID image in a padded forwarded quote with a percentage width, a pixel cap and automatic height. |

The manifest specifies visible and excluded text, ordered link targets, intrinsic image dimensions, and attachment filenames. Expected link targets and image dimensions are written independently of the MIME parser.

## Run the comparison

On the Windows reference host, run `flutter pub get` in `example/` and
`npm ci --ignore-scripts` in `tool/email_corpus/`. Then run the following
from `tool/email_corpus/`. Use a writable scratch directory for the captures.

```sh
export EMAIL_CORPUS_STORE="$PWD/../../build/mime-parity"
export WIDTHS=390,1280
manifest=mime_fixtures/manifest.jsonl
node fonts.mjs
node chrome_capture.mjs "$manifest" --run mime --concurrency 1
node run_flutter.mjs "$manifest" --run mime --shards 2
node compare.mjs --run mime --corpus "$manifest" --require-structure "$manifest"
```

The Flutter runner reads the original MIME bytes and resolves local images
with the companion package. Chromium captures the fixture HTML with request
interception, so the references work offline. The comparison writes
`runs/mime/report/index.html` within the store. The structural checks gate
the run, and geometry metrics are reported for review.
