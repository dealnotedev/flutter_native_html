### CSS values

- **Fixed:** a declaration whose value is invalid or that the renderer
  cannot draw is now dropped when the style is parsed, so an earlier valid
  declaration of the same property applies, as in browsers. Classic email
  fallbacks work: `width:600px; width:-webkit-fill-available` keeps 600px,
  `display:block; display:-webkit-box` stays a block, and
  `background-image: radial-gradient(...)` leaves an earlier image in place.
  Every supported property has a value grammar, and `@supports` uses the
  same check (`@supports (display: grid)` is now false).
- **Fixed:** all CSS length units are understood: `pt`, `pc`, `in`, `cm`,
  `mm` and `Q`; `em`, `rem`, `ex` and `ch` (without font metrics, `1ex` and
  `1ch` are half an `em`); and the viewport units `vw`, `vh`, `vmin` and
  `vmax` with their `s`, `l` and `d` variants and `vi`/`vb`. Numbers may have
  exponents (`1e3px`). Outlook's `margin:0cm` and `padding:3.0pt 0in 0in 0in`
  and Gmail's `margin:0px 0px 0px 0.8ex` quote inset are no longer dropped,
  so Outlook paragraphs lose the 1em default margins and Gmail quotes get
  their real indentation instead of the default blockquote margins.
- **Changed:** CSS values follow standards mode: a length without a unit is
  only valid for zero or where the property takes numbers (`line-height`,
  `opacity`, `flex`, ...). HTML attributes (`width="600"`) keep accepting
  bare pixel numbers.
- **New:** `calc()`, `min()`, `max()` and `clamp()`, nested and with mixed
  units and percentages, in every length, number and colour channel. Widths,
  `min-width` and `max-width` with percentages resolve against the
  containing block during layout, so `calc(100% - 40px)` gutters and "Fab
  Four" `calc((480px - 100%) * 480)` columns size like browsers;
  `padding:calc(5% + 10px)` works too, and so do padding sides with
  `min()`, `max()` or `clamp()` around a percentage (the
  `padding:0 max(16px, calc((100% - 600px) / 2))` centring gutter).
  Margins with a percentage (`margin-left:10%`, `calc(50% - 100px)`,
  `max(16px, 5%)`) resolve against the containing block's width too,
  vertical ones included: they collapse with the margins around them during
  layout (`margin:10% 0 0` in a 400px column is 40px, `calc(10% + 20px)`
  60px, also inside a padded parent or under a wrapper with side padding,
  whose content width is the base). A negative percentage margin on the
  left or right moves the box out like a negative px margin
  (`margin-left:-5%`). The margins and padding of a flex item resolve
  against the flex container's width, not the item's own.
- **Fixed:** `rem` is relative to the `html` element's font size (for
  example `html{font-size:10px}`), not to `HtmlRenderConfig.baseFontSize`.
  Viewport units resolve against the view: `vw` against its width, `vh`
  against `HtmlMediaFeatures.viewportHeight` or the `MediaQuery` height
  (the view lays the message out again when that height changes), and
  against the width only when neither is available.
- **New:** `var()` works in every shorthand (`padding:var(--p)`,
  `margin:0 var(--g)`, `border:var(--b)`). A value that does not parse after
  substitution, or an undefined `var()` without fallback, makes the property
  behave as `unset`, as in browsers, instead of keeping the default style.
- **New:** `inherit`, `initial`, `unset`, `revert` and `revert-layer` work
  for every property (`h1{font-size:inherit}`, `p{margin:initial}`), as does
  the `all` shorthand. `revert` returns to the user-agent style: HTML
  presentational attributes belong to the author and are reverted too
  (`<td width="100" style="width:revert">` is auto), and a reverted link
  colour is the link colour. `revert-layer` returns to the value of the
  cascade layers below its own (see the CSS syntax notes), and acts as
  `revert` when there is none.
- **Fixed:** the `font` shorthand accepts its full grammar: style,
  `small-caps`, weights including `bolder`, `lighter` and 1 to 1000, stretch
  keywords, `size/line-height` and a family list, and the system font
  keywords (`caption`, `menu`, ...). `font: bolder 14px Arial` no longer
  reads `bolder` as a family name.
- **Changed:** the font-size keywords `xx-small` to `xxx-large` take
  Chrome's sizes for its default `medium` of 16px (9, 10, 13, 16, 18, 24,
  32 and 48px), like `<font size>`, whatever `HtmlRenderConfig.baseFontSize`
  is (as in Chrome on a page that sets its root font size); `smaller` and
  `larger` divide and multiply the parent size by 1.2.
  `bolder` and `lighter` follow the CSS Fonts table, and numeric weights keep
  their exact value (`font-weight:650`).
- **New:** `HtmlStyle.fontVariantCaps`, `HtmlStyle.fontVariantNumeric` and
  `HtmlStyle.fontStretch` hold the computed `font-variant-caps`,
  `font-variant-numeric` (also from `font-variant`) and `font-stretch`; they
  are inherited but not yet rendered.
- **Improved:** a font-family list is parsed once per distinct value, so
  thousands of elements that share a long family stack resolve quickly.
- **New:** colours in `rgb()`/`hsl()` space syntax with `/ alpha`, `none`
  and percentages, `hwb()`, `lab()`, `lch()`, `oklab()`, `oklch()` and
  `color()` (converted to sRGB and clipped), `color-mix()` in `srgb`,
  `srgb-linear`, `oklab` and `oklch` (and `lab`, `lch`, `hsl`, `xyz`),
  `currentColor` in every colour property (also inside `color-mix()`), and
  the CSS system colours (`Canvas`, `CanvasText`, `LinkText`, `GrayText`,
  `Highlight`, `Mark`, Outlook's `windowtext`, ...), which follow the
  element's `color-scheme` in a dark view (the `<meta name="color-scheme">`
  stands for the root element's). On a link, `currentColor` and the
  implicit border colour are the link colour.
- **Fixed:** the `groove`, `ridge`, `inset`, `outset` and `hidden` border
  styles are kept as their own values (new `CssBorderStyle` values); the 3D
  styles paint as solid lines of their width instead of disappearing. A
  border width with any unit (`border:2mm solid #999`) is a width; a token
  that is not a width, style or colour invalidates the shorthand instead of
  becoming the colour.
- **Fixed:** `border-radius` keeps per-corner values, percentages
  (`50% 0`), `rem`/`calc()` radii and elliptical radii (`10px / 20px`),
  resolved against the box and scaled down together when they overlap.
- **Fixed:** huge or non-finite values (`font-size:1e6px`,
  `calc(1px * infinity)`, `NaN`, a unitless `line-height:1e40`,
  `flex:0 1e308 300px`) are clamped and never reach layout.
- **New:** `CssLength` gains the `vw`, `vh`, `vmin`, `vmax` and `calc` units,
  `CssLength.calc()`, `expression`, `isCalc`, `hasPercentage`, `computed()`,
  value equality, and `viewportWidth`/`viewportHeight` arguments to
  `resolve()`. `CssLength.tryParse()` takes `allowUnitless` (true by
  default) and accepts the full CSS length grammar (every unit, exponents,
  no space before the unit). `CssMathExpression` and `CssMathType` are
  exported for handlers that read math lengths.
- **Fixed:** table `width`/`height` attributes use HTML's dimension
  parser, as Chrome: the leading number, then `%` or px (`"300 px"` is
  300px, `"3cm"` 3px, `"50vw"` 50px); `auto` is no hint.

#### Breaking changes

- `CssLengthUnit` and `CssBorderStyle` have new values; exhaustive `switch`
  statements over them need new cases. Use `CssBorderStyle.paintsSolid` and
  `CssBorderStyle.isNone` to group the border styles.
- A `HtmlStyle.width`, `minWidth` or `maxWidth` can now be a
  `CssLengthUnit.calc` length whose value depends on the containing block:
  resolve it with `CssLength.resolve(percentBase: ...)` rather than reading
  `CssLength.value`.
- `rem` lengths in computed styles are converted to px against the root
  element's font size; handlers no longer see `CssLengthUnit.rem` there.
- Declarations the renderer cannot draw are no longer visible in
  `HtmlRenderContext.authoredValue` for supported properties (they are
  dropped while parsing); properties the renderer does not model are still
  passed through. Shorthands are reported as their longhands
  (`list-style-type`, `text-decoration-line`, ...).
