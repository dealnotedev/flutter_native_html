### Flexbox and display types

- **New: complete CSS flexbox layout.** Every flex container is laid out by
  one flexbox algorithm, for rows and columns alike: `flex-direction`
  (`row`, `row-reverse`, `column`, `column-reverse`), `flex-wrap`
  (`nowrap`, `wrap`, `wrap-reverse`), `gap`/`row-gap`/`column-gap`
  (percentages included), `order`, `flex-grow`/`flex-shrink`/`flex-basis`
  and the `flex` shorthand (`auto`, `none`, `initial`, unitless numbers),
  every `justify-content` value (`flex-start`/`flex-end`,
  `start`/`end`, `left`/`right`, `center`, `space-between`,
  `space-around`, `space-evenly`, with `safe`), `align-items` and
  `align-self` (`stretch`, `flex-start`/`flex-end`, `start`/`end`,
  `self-start`/`self-end`, `center`, `baseline`, `first baseline`;
  `last baseline` aligns the baselines of the items' last lines in a row,
  as near the cross end as they all fit), `align-content` for
  wrapped lines, auto margins (`margin:auto` centres an item in both axes,
  `margin-left:auto` pushes it to the end), the min-content floor of
  `min-width:auto` (an item no longer shrinks below its longest word),
  `max-width`/`min-height` clamps and `box-sizing`. Right-to-left
  containers are mirrored. Before, only rows with explicit widths or flex
  factors were sized like a browser; columns, `wrap`, `gap`, `order`,
  `align-self`, auto margins and the reverse directions were ignored.
- **Fixed: margins of flex items, percentages included, are applied by
  the container.** A vertical percentage margin or padding refers to the
  container's width, and the container reserves exactly the space its
  item is drawn in: no gap below the row and no overlap with the next
  block. A negative margin in a column moves the items after it up.
- **New: `flex-flow`, `place-content` and the `-webkit-` aliases**
  (`-webkit-flex`, `-webkit-justify-content`, `-webkit-align-items`,
  `-webkit-order`, ...) are understood, and `@supports (display:
  inline-flex)` is now true.
- **New: `display: inline-flex`** (and `-webkit-inline-flex`) is an inline
  box sized to its items that sits on the line by its first item's
  baseline: an icon and a label side by side in a sentence or a button.
  A link with `display:flex` or `inline-flex` lays its children out as
  flex items and stays one link. An element handler that builds a flex
  container's children with `HtmlRenderContext.buildChildren` gets them
  back as one block laid out as flex items.
- **New: `display: contents`.** The element's own box (margins, padding,
  border, background) disappears and its children are laid out by its
  parent, inheriting from it: inside a flex container they become flex
  items, also for elements with a handler (a link's children stay its tap
  targets; list items, table parts); text and inline elements of such an
  element stay in the anonymous item of the text around them. A replaced
  element (`img`, form controls) with `display:contents` is not rendered,
  as in Chrome, in flex containers too.
- **Fixed: `<br>` in a flex container** breaks the line of the anonymous
  item it is in (address and contact rows), instead of splitting the text
  into items side by side.
- **New: the legacy `display: -webkit-box` and `-webkit-inline-box`** are
  flex containers controlled by `-webkit-box-orient`,
  `-webkit-box-direction`, `-webkit-box-pack`, `-webkit-box-align`,
  `-webkit-box-flex` and `-webkit-box-ordinal-group`, with Chrome's
  legacy defaults (items do not shrink unless `-webkit-box-flex` says so;
  text and inline elements stay together in one run of lines instead of
  becoming separate items). `-webkit-line-clamp` on a vertical box (the
  usual way to show only the first lines of a teaser) shows only its first
  lines; a clamped run of text ends in an ellipsis, also when the text is
  in a block child (`<p>`, `<div>`, `<a style="display:block">`).
- **Changed:** `display: table-caption` outside a table is a shrink-to-fit
  box, and `table-column`/`table-column-group` render nothing, as in
  Chrome. `display: flow-root` keeps its children's margins and floats
  inside it. `display: grid` without explicit column tracks is still laid
  out as block flow (its items stack) and `@supports (display: grid)`
  stays false.
- **Performance:** nested flex containers lay out in linear time (an item
  measured once is not laid out again when only its stretch changes), and
  `HtmlRenderConfig.maxLayoutNesting` still turns too deeply nested flex
  containers into block flow.
- **New API:** `HtmlStyle.flexbox` (a `CssFlexbox` with the full
  `flex-direction`, `flex-wrap`, alignment, `order`, gap and legacy box
  values), `HtmlStyle.isFlexContainer`, and the types `CssFlexDirection`,
  `CssFlexWrap`, `CssFlexContainer`, `CssBoxAlign` and
  `CssBoxAlignKeyword`. The older `HtmlStyle.flexDirection`, `flexWrap`,
  `justifyContent` and `alignItems` fields are still set (a lossy view:
  `row-reverse` is `Axis.horizontal`).

#### Breaking changes

- `CssDisplay` has a new value, `contents`: an exhaustive `switch` over it
  needs a case for it.
- `display: inline-flex` and `-webkit-inline-box` compute to
  `CssDisplay.inlineBlock` with `HtmlStyle.flexbox.container` set to a
  flex kind; `-webkit-box` computes to `CssDisplay.flex`. Check
  `HtmlStyle.isFlexContainer` to know whether children are flex items.
- `display: -webkit-box` is no longer dropped as invalid, so it now wins
  over an earlier `display` in the same rule, as in Chrome.
- Flex items are blockified, and their margins and sizes are applied by
  the flex container: the built-in handlers build a flex item's widget
  from its style without its margins, sizes and float. Host element
  overrides (`HtmlRenderConfig.handlers`) still get the full style and
  draw the whole element themselves.
- `HtmlRenderContext.buildChildren(element)` called for a flex container
  returns a single `BlockResult` holding the children laid out as flex
  items, instead of the children themselves.
- **Fixed:** overflowing `space-around` and `space-evenly` (justify and align content) fall back to the start like Chrome instead of centring, and `flex-basis: content` sizes an item from its content. A `-webkit-line-clamp:1` paragraph counts its words, not its whole line, in min-content, so a table around it does not grow to its unclamped width.
- **Fixed: percentages in inline-flex boxes.** The percentage padding of
  the items of an `inline-flex` box resolves against the box's own width
  (measured with those percentages as zero), not against the line around
  it, which made the box far too large.
