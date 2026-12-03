### Dark mode

- **New:** the dark-mode colour transform is perceptual (OKLab). Light and
  mid fills (cards, chips, buttons, rules drawn as backgrounds) keep ordered
  lightness steps above the dark canvas instead of collapsing into it, with
  no cliff around mid grey; dark surfaces and brand colours made for white
  text are kept; tinted panels keep their hue with less chroma, and nested
  panels and same-hue buttons stay distinguishable. Grey text keeps its
  hierarchy (fine print stays less prominent than body text) and reaches
  WCAG 4.5:1 (3:1 for large text) with a margin; translucent text becomes
  more opaque when lightness alone cannot get there. Subtle borders stay
  subtle and strong rules stay strong. Translucent fills are judged by the
  colour they composite to. Text that was invisible on its surface (white
  on white) stays invisible. Text that already reaches the contrast floor
  in its own polarity keeps it: a white label on a mid-grey button stays
  white instead of flipping to black near the surface cap.
- **New:** `HtmlRenderConfig.colorTransform` takes an `HtmlColorTransform`,
  a strategy that adapts background, text and border colours given the
  original and the adapted backdrop (`HtmlColorContext`). The default,
  `HtmlOklabColorTransform`, has tunable contrast targets, surface chroma,
  surface step, highlight lightness and text lightness, and value
  equality.
- **New:** yellow highlights (`<mark>`, highlighter-yellow spans and
  buttons) stay light, dimmed, with their dark text, and links in them keep
  their blue. The host's `linkColor` and `autoLinkColor` are made readable
  on dark backgrounds, also in messages with their own dark theme.
- **New:** gradients are adapted stop by stop, and text over a gradient is
  made readable against its lightest stop. A blocked background image no
  longer leaves a light box behind: its colours adapt like any background.
- **New:** in forced dark mode, colours set by the author's own
  `prefers-color-scheme: dark` rules are kept instead of being transformed
  again (text only while it stays readable). Adapted messages emulate
  Outlook.com's dark-mode markers (`data-ogsc`, `data-ogsb`, `data-ogac`,
  `data-ogab` on the root and `body`), so `[data-ogsc] .x { ... }`
  corrections apply and are kept. Gmail's `u + .body` targeting is not
  emulated.
- **New:** `HtmlRenderConfig.lightOnlyPolicy` (`HtmlLightOnlyPolicy`) decides
  what a sender's `color-scheme: only light` means: by default auto mode
  keeps the message light and forced dark mode adapts it anyway. Inside an
  adapted message, an element with `color-scheme: only light` keeps its
  original colours on its original background.
- **New:** `HtmlRenderConfig.onColorDecision` reports the colour
  presentation the view chose (`HtmlEmailColorDecision`: the treatment —
  original, author dark, author dark rules on a light canvas, or adapted —
  the reason, whether the author supports dark, whether the sender asked
  for light only, and the canvas colour), after the frame and once per
  change, so a host can offer "View original colours" or match its chrome.
- **New:** `HtmlRenderConfig.darkImageTreatment` (`HtmlDarkImageTreatment`)
  can paint a light backplate behind images that sat on a light surface
  the transform darkened (transparent logos with dark ink) and dim JPEG
  photos; `HtmlDarkImageTreatment.recommended` does both. An image opts out
  with `data-html-dark-image="original"`.
- **New:** `HtmlImageInfo.backdropColor` and `HtmlImageInfo.textColor` tell
  blocked-image placeholder builders the colours around the image, so a
  custom placeholder can follow the scheme the message is shown in.
- **Changed:** auto mode adapts more personal mail: tracking pixels,
  spacers, hidden images, small sized images (signature logos, avatars, up
  to 320 px) and layout or quote tables without colourful backgrounds no
  longer keep a message light. Designed mail (colourful or image
  backgrounds, unsized or large images, fixed boxes wider than 320 px,
  flex layouts) still keeps its light presentation.
- **Changed:** registering a custom handler no longer turns off automatic
  dark adaptation or `fallbackHorizontalPadding`. A handler that paints
  fixed light colours overrides `HtmlElementHandler.supportsAutoDarkMode`
  (messages using it then stay light in auto mode); one that draws
  edge-to-edge content overrides `HtmlElementHandler.allowsFallbackPadding`.
- **Fixed:** an `!important` `revert-layer` rolls back past the normal
  declarations of its own layer and of the layers after it, unlayered rules
  included, and past the important declarations of the later layers and of
  unlayered rules too, as in Chrome.
- **Fixed:** in forced dark mode, default-coloured text on a light surface
  that an author dark rule (`prefers-color-scheme: dark`, an emulated
  Outlook `[data-ogsb]` rule) keeps is made readable instead of staying
  the host's light text colour (1.04:1).
- **Fixed:** with an image backplate, the alt text of an image that fails
  to load is drawn on the dark canvas, not on the light plate.

#### Breaking changes

- Adapted dark colours differ from earlier releases: light fills are no
  longer painted in the canvas colour, grey text and borders map to other
  shades, and tinted surfaces are no longer pinned to one lightness.
- Messages with layout tables, signature logos or tracking pixels, and
  messages rendered while a custom handler is registered, may now be
  adapted in auto mode where they stayed light before; and the fallback
  padding now applies while handlers are registered. Override
  `supportsAutoDarkMode` or `allowsFallbackPadding` on a handler to keep the
  old behaviour.
- `HtmlImageInfo` equality now includes `backdropColor` and `textColor`.
