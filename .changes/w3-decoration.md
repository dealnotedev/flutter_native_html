### Backgrounds, borders, shadows and outlines

- **New:** gradients paint like Chrome. `linear-gradient()` takes angles in
  `deg`, `grad`, `rad` and `turn` (and `calc()`), `to <side>` and
  `to <corner>` (the corner angle depends on the box, as in CSS), colour
  stops with one or two positions in px, percentages or `em`, and
  interpolation hints (`red, 25%, blue`). `radial-gradient()` (circle or
  ellipse, `closest-side` ... `farthest-corner` or explicit radii,
  `at <position>`), `conic-gradient()` (`from <angle> at <position>`), the
  `repeating-` forms, the legacy `-webkit-linear-gradient()` and
  `-webkit-radial-gradient()` syntax and `-webkit-gradient(linear, ...)` are
  drawn too. Colours interpolate premultiplied, so `transparent` stops fade
  instead of darkening. A gradient Chrome rejects (`-moz-linear-gradient`,
  a colour stop that starts with its position) is dropped, so an earlier
  `background` still applies.
- **New:** multiple background layers (`background: linear-gradient(...),
  url(hero.jpg) center / cover no-repeat, #fff`) are painted in order, the
  first on top, over the background colour. Each layer has its own
  `background-size` (`cover`, `contain`, `auto`, one or two lengths or
  percentages, so `100% 100%` stretches and `auto 100%` fits the height),
  `background-position` (keywords with offsets, such as `right 10px top
  20%`, `calc(50% + 10px)`, and the `background-position-x` and `-y`
  longhands), `background-repeat` (including `space` and `round`),
  `background-origin` and `background-clip` (`border-box`, `padding-box`,
  `content-box`; `text` paints nothing, so the text keeps its colour).
- **Changed:** background images are painted by the box's decoration
  instead of `Image` widgets. Repeated tiles draw in one call with smooth
  (medium quality) sampling, so tiled email backgrounds no longer look
  pixelated on high-density screens; a small gradient pattern (a 6px
  checker) is drawn as one repeated tile, so it covers a box of any size
  and paints in constant time, also for a vanishing `background-size`.
  Animated GIF backgrounds animate, as in Chrome.
- **Fixed:** a `background` shorthand with an opaque gradient no longer
  paints its first colour over the whole box when later `background-size`
  and `background-repeat` longhands shrink the gradient (the progress-bar
  pattern).
- **Fixed:** `background-size: cover` without a `background-position` is
  aligned to the top left, as in browsers (it was centred).
- **Fixed:** `inset`, `outset`, `groove` and `ridge` borders are shaded with
  Chrome's darker and lighter colours per side; `double` borders draw two
  lines with a gap from 3px; dashed and dotted sides use Chrome's dash
  lengths and spacing (round dots from 3px), and a single dashed or dotted
  side now stays inside the border box; on a rounded box per-side dashes
  and dots follow the rounded corners instead of running straight past
  them. Uniform dashed and dotted borders are drawn side by side with a
  dash or dot at each corner, as Chrome draws them (a `1px dotted` border
  is crisp dots, not a grey line); groove and ridge split every side from
  its top or left edge like Chrome. Sides of different colours meet on the
  diagonal without a light seam, also around rounded and elliptical
  corners. Legacy `-webkit-linear-gradient` corner starts and
  `-webkit-gradient(linear, ...)` points (keywords, percentages and
  numbers) draw along their own lines.
- **New:** `box-shadow` (and `-webkit-box-shadow`): several shadows,
  offsets, blur, spread, `inset`, colours with alpha. Shadows follow the
  border radius, are painted outside the border box (inside for `inset`)
  and take no space.
- **New:** `outline`, `outline-style`, `outline-width`, `outline-color` and
  `outline-offset`, painted outside the border box (following its radius)
  without affecting layout. `overflow: hidden` clips the box's content but
  not its own shadow or outline; it clips at the padding box, inside the
  border and its inner radii (a child's shadow no longer shows in the
  box's margin, and content no longer covers a rounded border's corners).
  An outline is painted after the boxes around it, so it shows over the
  next block or table cell as in Chrome. Images (block and inline) draw their
  `box-shadow` and `outline`, and inline elements (links, spans) draw their
  outline around each line fragment.
- **Fixed:** a block with a translucent background (`rgba(...)`) no longer
  paints it a second time behind its text lines, so the colour and the
  contrast computed for dark mode are right.
- **New (API):** `HtmlStyle.backgroundLayers` (`CssBackgroundLayers`: the
  per-layer image, position, size, repeat, origin and clip lists),
  `HtmlStyle.boxShadows` (`CssBoxShadow`) and `HtmlStyle.outline`
  (`CssOutline`), with the value types `CssImage`, `CssUrlImage`,
  `CssGradient` (`CssLinearGradient`, `CssRadialGradient`,
  `CssConicGradient`, `CssGradientStop`), `CssBackgroundLayer`,
  `CssBackgroundPosition`, `CssBackgroundSize`, `CssBackgroundRepeatStyle`,
  `CssRepeat` and `CssBackgroundBox`. `CssImage.mapColors` and
  `CssBackgroundLayers.mapColors` transform every gradient colour stop
  through one function. The single-layer fields (`backgroundImage`,
  `backgroundSize`, `backgroundPosition`, ...) still describe the first
  layer.
