## 0.1.0 (unreleased)

- Parse bounded MIME messages from bytes, streams or Flutter's `compute`.
- Select HTML and flowed plain text, and resolve local CID and Content-Location images.
- Expose decoded headers, safe attachment names, section paths and structured warnings.
- Build box and sliver views from a parsed message.
- Resolve local images from the chosen MIME alternative, including CID backgrounds.
- Preserve HTML body text and per-part flowing in mixed messages' plain-text view.
- Apply the MIME base URI and local image resolver by default in both view helpers.
- Resolve each HTML body in a mixed message against its own Content-Location
  and HTML base, with scoped aliases for references to related images.
- Optionally retain encoded file attachments for bounded, on-demand decoding.
