### Breaking changes

- `HtmlContentLimitException`'s constructor is now
  `HtmlContentLimitException(HtmlContentLimit limit, {required int observed,
  required int allowed})` instead of `HtmlContentLimitException(String
  message)`. Code that catches the exception and reads `message` or
  `toString()` is unaffected; code that constructs one (custom parsers,
  tests) must pass the limit and the two amounts.
- `HtmlRenderConfig.copyWith` is fully typed and `null` keeps the current
  value; use the `clear…` flags to reset a nullable field (see View core).

### Cross-cutting

- `HtmlRenderConfig` equality and the typed `copyWith` cover every new field:
  `links`, `linkDetector`, `onImageInfoTap`, `blockedImagePlaceholder`,
  `blockedImageInfoBuilder`, `imageErrorBuilder`, `maxLayoutNesting`,
  `maxDomDepth`, `maxBoxNesting` and `maxDataUriCharacters`. New `clear…`
  flags (`clearLinks`, `clearLinkDetector`, `clearOnImageInfoTap`,
  `clearBlockedImageInfoBuilder`, `clearImageErrorBuilder`) reset the
  nullable ones; passing `null` keeps the current value.
- Link and image callbacks follow the same rule as the other callbacks: they
  are compared by presence only (for `links`, which of its handlers are set)
  and read when the event happens, so a new closure takes effect without
  rebuilding the message. Builders (`blockedImageInfoBuilder`, the deprecated
  `blockedImageBuilder`, `imageErrorBuilder`) are compared by presence too,
  but a different builder rebuilds the placeholders or failed images it
  built, so their output follows the host's latest closure without
  rebuilding the message. `linkDetector`, `sanitizer` and `imageResolver` are
  compared with `==`.
- Image sources and the `linkHref` reported in `HtmlImageInfo` are normalized
  with the same browser-style URL normalizer as link targets
  (`HtmlNormalizedUrl`): besides `//host` resolving to `https:`, line breaks
  inside the URL, backslashes and Unicode host names are repaired. `data:`
  URLs are passed through as authored.
- A message over `maxHtmlCharacters` plus `maxDataUriCharacters` reaches
  `contentLimitBuilder` as an `HtmlContentLimitException` with
  `limit: HtmlContentLimit.htmlCharacters` and the observed and allowed
  sizes. An exhausted selector budget is reported to `onError` as an
  `HtmlContentLimitException` with `limit: HtmlContentLimit.selectorBudget`
  (a `CssMatchLimitException`) and still renders with inline styles only.
- `HtmlTreeBuilder.linkRecognizer` is marked `@internal`: the link target type
  it takes is not part of the public API.
