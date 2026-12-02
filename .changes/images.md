### Images

- Blocked remote images no longer change the layout. The default placeholder
  now takes exactly the image's declared width and height (scaled down to the
  available width like the image), without the old 48x32 minimum, and its
  minimum intrinsic width is 0, so a long alt text can no longer widen a table.
  Alt text wraps and is ellipsized inside the box; images without a declared
  size get a small chip at most 240 px wide.
- Tracking pixels and spacers (no declared side larger than 2 px), hidden
  images and decorative (`alt=""`) images without a size no longer show a
  placeholder. A spacer that is larger along its other side keeps its
  transparent box. Custom placeholder builders are not called for them.
- The default placeholder takes its colours from the text colour around the
  image, so it fits light, dark and coloured backgrounds, and draws its icon
  as vector paths: it no longer needs the Material Icons font.
- New `HtmlRenderConfig.blockedImagePlaceholder`
  (`HtmlBlockedImagePlaceholder.declaredBox`, the default, `.compact` or
  `.hidden`) chooses how blocked images are shown.
- Gmail emoji images (`<img data-emoji>`, `goomoji`, or emoji images served
  from `fonts.gstatic.com`) are shown as their emoji while remote images are
  blocked.
- New `HtmlImageInfo` (source, alt, attributes, CSS width and height, link and
  on-screen bounds) for the new `HtmlRenderConfig.blockedImageInfoBuilder`,
  `onImageInfoTap` and `imageErrorBuilder`. `blockedImageBuilder` and
  `onImageTap` keep working and are deprecated in favour of the new options.
- Inline `data:` images are keyed by their URI text and decoded lazily, so a
  rebuild, a new configuration or re-opening the same message reuses the
  decoded image instead of decoding it again: no blank flash and no duplicate
  image cache entries. Base64 payloads without `=` padding now decode, as in
  browsers.
- Images decode at most at their layout width times the device pixel ratio
  (and the zoom limit) instead of their full size. The decode cap is now an
  area (`DefaultHtmlImageResolver.maxDecodedImagePixels`, 16 MP) plus a
  per-side limit raised to 8192 px, so tall email slices keep their full
  horizontal resolution. Opt out with
  `DefaultHtmlImageResolver(decodeAtLayoutSize: false)`. Custom resolvers can
  wrap their providers in the new `HtmlBoundedImage` for the same behaviour.
- `DefaultHtmlImageResolver` compares by value (attachments by content), so
  configurations built on every frame can be compared.
- Image box fixes for browser parity: CSS `height:auto`/`width:auto` beat the
  `width`/`height` attributes (whose ratio only reserves space until the image
  decodes); CSS `aspect-ratio` is honoured; `border`, `background-color`,
  `opacity`, `min-width` and `min-height` apply to images (the `border`
  attribute uses the text or link colour); the default `object-fit` is
  `fill`; a `display:block` image with auto margins is positioned by them even
  without a width, and CSS `text-align` no longer moves it (legacy `align` and
  `<center>` still do).
- A failed image without alt text no longer reserves a blank square, and a
  failed image is loaded again when the message is rebuilt at least two
  seconds later.
- Protocol-relative image URLs (`//cdn.example.com/x.png`) are treated as
  https: blocked until remote images are allowed, then loaded. Relative URLs
  remain unavailable.
