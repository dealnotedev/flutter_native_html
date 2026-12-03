### CSS syntax, selectors, media queries and at-rules

- **Fixed:** stylesheets are now read with a CSS Syntax Level 3 tokenizer
  and the browser's error recovery. An unterminated quote
  (`font-family:'Open Sans;`), a string ending in an escaped backslash, or a
  `{` inside a quoted attribute selector no longer discards every rule that
  follows it. A bad string or bad `url()` invalidates only its own
  declaration. Invalid declarations, IE hacks such as `*zoom:1`, nested
  rules and unknown at-rules are skipped one by one. `!important` is
  recognised with spaces or comments between `!` and `important`. Each
  `<style>` element is parsed on its own, so a block left open in one does
  not affect the next. Parsing stays linear in the size of the CSS, also
  for long runs of junk without semicolons (`a{} a{} ...`) in a block or a
  `style` attribute. An empty custom property (`--on: ;`, the "space
  toggle") is valid and substitutes nothing.
- **Changed:** as in browsers, one invalid selector drops its whole rule:
  `.a, .1b { … }` and `> .a { … }` no longer apply to `.a`. The lists inside
  `:is()` and `:where()` stay forgiving.
- **Changed:** `:hover`, `:focus`, `:active`, `:visited`, `:target`,
  `:focus-within` and pseudo-elements (`::before`, `::after`,
  `::first-line`, `::marker`, `::-webkit-…`) are now valid selectors that
  never match. A rule such as `a:hover, a.button { … }` therefore still
  styles `a.button`. An unknown pseudo-class or pseudo-element makes its
  whole rule invalid, and so do the pseudo-classes Chrome does not
  implement (`:blank`, `:local-link`, `:target-within`, `:current`) and the
  unprefixed `:matches()`, which Chrome never shipped (use `:is()`).
- **New selectors:**
  - Attribute selectors support all operators (`=`, `~=`, `|=`, `^=`, `$=`,
    `*=`) and the `i` and `s` flags, and compare the values of attributes
    such as `type`, `lang` and `align` case-insensitively, as HTML requires.
  - `:is()`, `:where()`, `:not()` with selector lists, and `:has()` with
    relative selectors (`:has(> img)`, `:has(+ .x)`). The cost of `:has()` is
    bounded: one pass over the document for descendant arguments, and the
    element's subtree or following siblings otherwise.
  - The structural pseudo-classes `:first-child`, `:last-child`,
    `:only-child`, `:nth-child(An+B [of S])`, `:nth-last-child()`,
    `:first-of-type`, `:last-of-type`, `:only-of-type`, `:nth-of-type()`,
    `:nth-last-of-type()`, `:empty` and `:root`.
  - `:link` and `:any-link` (`a[href]`, `area[href]`), `:lang()` (inherited
    from ancestors) and `:dir()`.
  - The form pseudo-classes on a static message: `:checked`, `:disabled`,
    `:enabled`, `:required`, `:optional`, `:read-only`, `:read-write`,
    `:placeholder-shown`, `:default` (checked boxes, selected options, a
    form's first submit button), `:indeterminate` (a radio group without a
    checked button, a `<progress>` without a value), `:valid` and `:invalid`
    (from the attributes: `required` without a value, a malformed `email` or
    `url`, a `pattern` mismatch, a number out of range; a form or fieldset
    is invalid when a control in it is) and `:in-range`/`:out-of-range`.
  - Escaped identifiers (`.sm\:hidden`, `#\31 23`), and classes separated by
    tabs or newlines.
- **Changed:** specificity follows Selectors Level 4. `:is()`, `:not()` and
  `:has()` count their most specific argument, and `:where()` counts zero.
- **New:** Media Queries Level 4 support:
  - `not` and `only`, `and`/`or`/`not` in any nesting, and the range syntax
    (`(width >= 600px)`, `(400px < width <= 800px)`).
  - The features `height`, `device-width`, `device-height`,
    `aspect-ratio`, `device-aspect-ratio`, `orientation`, `resolution` (in
    `dpi`, `dppx` or `x`), `-webkit-device-pixel-ratio` with its `min-` and
    `max-` forms, `prefers-reduced-motion`, `prefers-contrast`, `hover`,
    `any-hover`, `pointer`, `any-pointer`, `color`, `color-index`,
    `monochrome`, `grid`, `update` and `scripting`.
  - `not print` now matches, and `print` never does.
  - An unknown feature or a syntax error makes only its own query of a
    comma-separated list false.
- **New:** `@media` queries see the host environment. `height` comes from
  the `MediaQuery` size (read whenever a query or a viewport-height unit
  such as `vh` needs it), `resolution` from `devicePixelRatio`,
  `prefers-reduced-motion` from `disableAnimations` and `prefers-contrast`
  from `highContrast`. `pointer` and `hover` follow the platform: coarse
  without hover on Android and iOS, fine with hover on desktop.
- **New:** `HtmlRenderConfig.mediaFeatures` (`HtmlMediaFeatures`) overrides
  any of these: viewport height, device size, pixel ratio, reduced motion,
  high contrast, pointer (`HtmlPointerAccuracy`) and hover. It has value
  equality and a typed `copyWith`. `HtmlRenderConfig.copyWith` accepts
  `mediaFeatures` and `clearMediaFeatures`. `estimateHtmlDocumentInsets`
  and `hasNoHtmlPageLayout` honour it too.
- **Improved:** the view rebuilds the message when a media query result
  changes, and only then. A resize keeps the built message when no query
  changes its result, including range-syntax, `aspect-ratio` and
  `orientation` queries, unless the message uses viewport-height units
  and the height changed. A change to `mediaFeatures` or to a `MediaQuery`
  value that no query reads causes no rebuild.
- **New:** at-rules:
  - `@supports` with declaration tests, `not`/`and`/`or` and `selector()`.
  - `@layer` cascade layers: named, anonymous, nested, dotted and
    statement forms. Unlayered rules beat layered ones, and the order is
    reversed for `!important` declarations. Layers are ordered by their
    first declaration whose `@media` condition applies, so a layer first
    named inside a `@media` block (or a `<style media>` sheet) that does
    not apply takes its place where it is next declared, and a
    width-dependent `@media` can reorder the layers at another width.
    `revert-layer` rolls a property back to the layers below its own; in a
    `style` attribute it rolls back to the stylesheet's value. An
    `!important` `revert-layer` rolls back to the important declarations
    of the layers below it (for important declarations, the later layers)
    and then to the normal cascade.
  - `@media` nested inside `@supports`, `@layer` or another `@media`.
  - `@container` rules never apply.
  - `@import`, `@namespace`, `@charset`, `@page`, `@keyframes`,
    `@font-face`, `@property` and other at-rules no longer disturb the rules
    around them. `@font-face` rules are collected for a future font loader.
- **New:** `CssStylesheet.layerOrder` (a `CssLayerOrder`) holds the
  media-dependent layer order, and `CssRule.layerId` a rule's layer in it.
  `ParsedEmail.usesViewportHeightUnits` reports whether the message's CSS
  may use `vh`-like units.
- **Improved:** style matching is faster on large messages:
  - Rules are indexed by the id, class or tag of their rightmost selector.
  - An ancestor filter rejects most descendant and child selectors without
    walking up the tree.
  - Class lists, sibling positions and per-type counts are computed once per
    element or parent.
  - Dark-mode analysis costs nothing when no rule targets the dark scheme
    alone.
  - 5,000 rules against 5,000 elements now resolve in well under a second
    in a debug build.
