### Sliver message controls

#### New

- `SliverHtmlEmail` and `HtmlEmailScrollView` accept message, quote and
  zoom controllers. Their `.plainText` constructors render text/plain
  messages with the same paragraph and quote interpretation as `HtmlEmailView`.
- Find searches the entire message. Matches in unbuilt chunks come from
  the document model, then use the laid-out text as chunks appear.
- Fragment navigation reveals the target itself, including targets in
  folded quotes. Hidden elements are skipped.
- `HtmlEmailScrollView` supports controller select-all with its own
  selection area. The controller returns the message portion of
  selected text.
- A sliver reports layout and rendering details as it goes. Exact
  content size is available once all chunks have been measured.
- Sliver messages support zoom gestures and keyboard controls. Capture
  renders tiles at scale 1 in a separate viewport.

#### Changed

- `HtmlRenderConfig.quotedText` and `zoom` apply to sliver messages.
- Chunks no longer contribute semantic list indexes. Document controls
  retain their roles and labels.
- `HtmlEmailScrollView` is a `StatefulWidget`.

#### Images

- Finding text in an unreached message plans it without prefetching its
  remote images. Initially collapsed quotes do not request their images.
- Consent applies to a single message. Custom image providers can be
  requested as capture or scrolling builds their chunks.
