### MIME and example inbox

- **New:** `html_email_renderer_mime` parses message bytes, selects HTML and
  flowed plain-text bodies, and resolves local CID and Content-Location images.
  It exposes attachments, quoted filenames and structured parser warnings.
- **Changed:** the example opens synthetic messages and `.eml` files in an
  inbox, reader and thread view. It demonstrates image consent, find, zoom,
  accessibility settings, capture and image and link interaction callbacks.
