### Images

- New `HtmlRemoteImagePolicy` (`DefaultHtmlImageResolver.remoteImages`)
  decides which remote images load, in a fixed order and before any network
  or DNS activity: `mode` (`block`, the default, `allow` or `allowListed`
  with `allowedHosts` and `trustedSenders` for the message's `sender`),
  `blockedHosts`, `httpsOnly`, `blockPrivateNetworks` (loopback, private,
  link-local and other non-public hosts, and the names `localhost`,
  `*.local`, `*.home.arpa`, `*.internal`, like Chrome's Private Network
  Access), the Fetch standard's bad ports, and `skipTrackers` (tracking
  pixels are never requested and keep their box). `HtmlRemoteImagePolicy
  .block` and `.allowAll` are ready made; `allowRemoteImages` stays as a
  shorthand, and `DefaultHtmlImageResolver.allowingRemoteImages()` lifts the
  block while keeping every other rule. A subclass's variant answers
  through the subclass itself, so its overrides keep applying after the
  reader consents.
- New `HtmlImageUrlRewriter` and `HtmlImageProxy` route remote images
  through an image proxy (as Gmail and Apple Mail Privacy Protection do):
  the allow lists and the tracker rule see the original URL, the device only
  contacts the proxy. New `HtmlImageByteCache` lets a host keep image bytes
  on disk; the package itself never writes to disk.
- Remote images on native platforms are fetched by one shared `HttpClient`
  per transport setting, at most `maxConcurrentRequests` at a time, with
  duplicate requests merged. Requests send a generic `User-Agent`, an image
  `Accept` header and the policy's `headers` (dropped when a redirect leaves
  the first host), never `Referer`, cookies or `Accept-Language`. Redirects
  are followed by hand (at most `maxRedirects`, never `https` to `http`,
  every hop checked again), each host is resolved once and refused when any
  address is non-public, and the connection is pinned to the vetted
  addresses (tried in turn, a new attempt after 250 ms, so a broken IPv6
  route falls back to IPv4) so a DNS rebinding cannot reach the local
  network; the lookup counts against `connectionTimeout`, and pinned TLS
  verifies against `SecurityContext.defaultContext`. The URL rewriter's
  own endpoint is connected by name, so the app's `HttpOverrides`
  (`SecurityContext`, `badCertificateCallback`) apply to its proxy. The
  shared client keeps the proxy of the app's `HttpOverrides` (its
  `findProxy`, by default the `http_proxy` environment) instead of forcing
  a direct connection: image hosts are still checked (a host that resolves
  locally to a non-public address is refused; one that does not resolve
  locally is left to the proxy), a plain `http` connection to the proxy is
  not kept for the next host, and `https` is tunnelled through the proxy
  by the client itself with the overrides' `SecurityContext` and
  `badCertificateCallback`. A pinned direct connection cannot use those
  (dart:io exposes neither from an `HttpClient`, and a connection factory
  must secure direct connections itself), so the new
  `HtmlRemoteImagePolicy.pinConnections` (default true) lets an app whose
  `HttpOverrides` must decide TLS for every image host connect by name
  through its client after the same address check, leaving the DNS
  rebinding window open.
  `idleTimeout` replaces
  the 20 s total deadline, so large images on slow links finish. Every
  allowed image is downloaded when the message opens, wherever it is (lazy
  downloads would tell the sender how far the message was read); disposing
  the view cancels downloads no other view wants.
- New `HtmlImageRequest` and `HtmlImageKind`: the renderer describes every
  image it asks for (an `<img>`, a CSS or `background` attribute background,
  a list marker) with its element, attributes, declared size and visibility,
  and calls `HtmlImageResolver.resolveRequest`, whose default forwards to
  `resolve`, so existing resolvers keep working.
  `HtmlImageRequest.looksLikeTracker` is the shared tracker rule. An image
  with a side declared as a percentage (`HtmlImageRequest.relativeSize`,
  such as a full-width `width="100%" height="1"` divider) is no tracking
  pixel unless a fixed side is 0; `HtmlTrackerHeuristics.isTrackerSize` and
  `classify` take the same `relativeSize`.
  `HtmlImageResolution` gains `blockReason` (`HtmlImageBlockReason`),
  `intrinsicSize` (a size hint for the box before decoding) and value
  equality. `DefaultHtmlImageResolver` gains `baseUri` (relative sources
  resolve against the message's `<base href>`, then this) and
  `attachmentLoader` (for `cid:` parts fetched on demand). Subclasses of
  `DefaultHtmlImageResolver` now get the per-document resolution cache.
  `decodeHtmlDataUri` and `htmlDataUriFits` are exported.
- New `HtmlRenderConfig.onImageReport` delivers an `HtmlImageReport` after a
  message's first frame and whenever it changes: refused images and
  backgrounds, blocked trackers (counted apart, so a "trackers blocked" line
  and a "load images" banner can be shown independently), their hosts and
  requests, missing attachments, and the loading, loaded and failed images
  with their decoded memory.
- New `HtmlRenderConfig.onImageLongPress` and `onImageSecondaryTap` report
  an image (also a blocked one) with its bounds, provider, natural size and
  enclosing link (`HtmlImageInfo.link`), winning over the link's own
  handlers, so one menu can offer the image and the link. New
  `onImageError` is called once per failure; new `imageLoadingBuilder` fills
  a loading image's box, with download progress for remote images.
  `HtmlImageInfo` gains `provider`, `naturalSize`, `isBlocked`,
  `blockReason` and `link`.
- New `resolveHtmlImageBytes` returns an image's bytes (`HtmlImageBytes`,
  with a sniffed media type and a safe file name) for saving or sharing;
  a blocked image is never fetched for it. A relative source resolves
  against `HtmlImageInfo.documentBaseUri` (new: the message's document
  base), as the view loaded it.
- `srcset` and `<picture>` are supported: the first matching `<source>`
  (supported `type`, matching `media`, `prefers-color-scheme` following the
  message's colours) or the image's own `srcset` candidate is chosen like
  browsers do (`x` and `w` descriptors, `sizes`), only that URL is
  requested, and its density lays an unsized image out at its CSS size.
- SVG images reach the new `HtmlRenderConfig.svgBuilder` (`HtmlSvgBuilder`,
  `HtmlSvgImage`) with markup sanitized for drawing (no script,
  `foreignObject`, animation or external reference) and sized like browsers
  size SVG; the package adds no SVG dependency. Inline `<svg>` is shown this
  way too (relative sizes such as `1em` resolve like the SVG's own, and an
  SVG without a size is 100% wide with its viewBox's ratio), and `cid:` and
  remote SVG bytes are recognised. The markup handed over is well-formed
  XML (a no-break space is written `&#160;`). Without `svgBuilder` an
  inline `<svg>` keeps its declared box empty, with no error and no
  broken-image tile (the converted `<img>` carries
  `HtmlSanitizer.inlineSvgAttribute`); an authored `<img>` with an SVG
  source shows its alt text as before.
- Image maps (`<img usemap>` with `<map>` and `<area>`) work: areas with
  `href` are links (tap, long press, secondary click, hover, semantics
  labelled with their alt text), scaled with the image.
- New `HtmlRenderConfig.imageLoading` (`HtmlImageLoading`): the package's
  own images decode only within `decodeDistance` of the viewport and give
  their bitmaps back beyond `releaseDistance`, keeping their boxes (the box
  comes from the image header, so the layout never waits for a decode), an
  optional `maxDecodedBytes` budget bounds a view's bitmaps, and memory
  pressure releases offscreen images. `HtmlImageLoading.eager` restores
  decoding everything.
- Images no longer make the message depend on its exact width: a resize
  inside one `@media` interval reuses the built message, and an image laid
  out wider than its decode upgrades the decode after layout. A bitmap
  decoded smaller than its intrinsic size keeps its CSS size, and the
  intrinsic sizes of decoded images are remembered, so a reopened message
  keeps its layout before its images decode again.
- New `HtmlSanitizer.forSerialization()` (`serializeSafe`) produces markup
  that is safe to serialize again (for a quoted reply, a WebView fallback or
  storage): only known attributes, no `ping` or `xlink:href`, `url()`,
  `src()` and the URLs of `image-set()`, `-webkit-image-set()`, `image()`
  and `cross-fade()` only for `cid:` and `data:` images (a declaration that
  hides a reference behind CSS escapes is dropped), no `<template>`. Styles
  are read with the CSS tokenizer, so a `;` inside a quoted URL, a comment
  or a `url(` left unclosed at the end of the attribute hides no reference.
  New
  `HtmlSanitizer.maxInlineSvgCharacters`.
- Web: remote images use `WebHtmlElementStrategy.fallback`, so images from
  CDNs without CORS headers display. The policy's decisions apply on the web;
  its transport options (headers, user agent, redirect and DNS checks, byte
  cap, concurrency, timeouts, byte cache) are the browser's, and the browser
  sends the app's origin as `Referer` unless the page sets
  `<meta name="referrer" content="no-referrer">`.

#### Not in this wave

- Web fonts through a host font loader (css-g10): `@font-face`, `@import`
  and `<link>` fonts are still skipped (privacy), and there is no
  `fontLoader` or `HtmlFontRequest` yet, so brand fonts fall back to the
  platform's faces. It is planned for wave 5 (fonts and text metrics): a
  host callback that is asked for an author font family and its `src`
  URLs, under the remote image policy's decisions (consent, blocked and
  private hosts, the URL rewriter), and returns font bytes the view
  registers with a `FontLoader` scoped to the message.

#### Breaking changes

- Sanitizer defaults: inline `<svg>` becomes an `<img>` with a `data:` SVG
  source (removed without `allowDataUriImages`); `<map>`, `<area>` and the
  `<source>` children of `<picture>` are kept (a `<video>` or `<audio>`
  replaced by its fallback content or poster drops its sources);
  `srcset` is cleaned candidate by candidate. `svg`, `source`, `map` and
  `area` left `HtmlSanitizer.defaultForbiddenTags`.
- `allowRemoteImages: true` now skips tracking pixels and refuses
  private-network and bad-port hosts (`HtmlRemoteImagePolicy.allowAll`).
- A skipped tracking pixel lays out like the loaded image (its declared box,
  painting nothing) in every placeholder mode.
- Remote image failures are `HtmlImageLoadException`
  (`HtmlImageLoadFailure`) instead of `NetworkImageLoadException` or
  `FormatException`: connect and lookup timeouts are `timedOut`, DNS,
  refused, reset and TLS failures `connectionFailed`.
- An image that fails to load with a declared height shows a broken-image
  tile with its alt text in its box (an empty box for `alt=""`, nothing at
  2 px or less) unless `imageErrorBuilder` is set; images without a declared
  height still show their alt text inline.
- `area`, `source` and `track` are `display: none` in the user-agent styles.
