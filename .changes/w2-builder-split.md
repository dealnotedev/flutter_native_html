### Layout engine and builder

- **Fixed: vertical margins collapse like in a browser (CSS 2.1 §8.3.1).**
  Margins are now collapsed in one pass while the blocks are placed, instead
  of by look-ahead walks before each block:
  - `<hr>`, tables, lists, block images, block links, `<details>`, flex
    containers and `display:table` boxes take part: `<p>…</p><hr><p>…</p>`
    is one paragraph margin on each side of the rule, not 1.5 times that.
  - Positive and negative margins combine as the largest positive plus the
    most negative (`margin-bottom:20px` above `margin-top:-5px` is 15px).
  - The margins of blocks inside an inline element (`<span><p>…</p></span>`,
    a link around paragraphs, `<font>` around blocks) collapse with the
    margins around it; vertical margins on such an inline element no longer
    apply, as in browsers.
  - A margin escapes any number of wrappers without padding or border and
    joins the parent's margin; it stays inside table cells, inline-blocks,
    floats, flex items, `overflow:hidden` boxes and the other boxes that
    start a formatting context (`display:flow-root`, `display:grid`, a
    multi-column box, `contain:layout` or `paint`). `overflow:clip`
    clips without starting one, and the two-value `display` syntax is
    understood (`block flow-root`, `flow-root list-item`, `inline flex`).
  - List items are blocks of the flow: their margins collapse with each
    other, with the list's and with their own first and last children's,
    so a loose markdown list (`<li><p>…</p></li>`) has one paragraph margin
    between items.
  - The body's margins collapse with its first and last children's (the
    root element, not the body, keeps margins inside); the body's
    background still covers the collapsed margins.
  - A float between two blocks does not separate their margins: a float
    of a fixed width (`float:right;width:50px`) starts after the margin
    before it, and the block after it starts below the collapsed margin,
    beside the float while it is there. Several floats in a row (two left
    floats, a left and a right one, a float followed by an empty inline
    element) do the same, and floats of fixed widths are placed like a
    browser places them: each beside the ones before it on its side, below
    them when the line has no room or with `clear`; the blocks after them
    start beside the floats next to their top edge (block by block: a
    block that starts beside a float stays narrow to its end).
  - A float of a fixed width keeps its CSS width in a container narrower
    than the view (it used to be kept to half the line).
  - A table, a block image, a flex container and a box with its own
    formatting context do not overlap floats: when it is wider than the
    space beside them (a `width="100%"` table, an `overflow:hidden` box
    of a fixed width) it starts below them, as does a full-width wrapper
    that starts with one.
  - `clear:left`/`right` (and `<br clear=left|right>`) start below the
    floats of that side only and stay beside the others.
  - An empty list item has the line of its marker: it is one line tall
    and its margins do not collapse through it.
  - The trailing margin of the last child no longer counts inside a box of
    fixed `height`, and a box's `min-height`/`max-height` no longer include
    its own vertical margins.
  - `<hr>`'s default `0.5em` margins, and `em` margins of a centred block
    image, use the element's font size.
  - A message's body still paints its background behind the margins of
    its first and last blocks, as a browser does.
  - Net negative space between two blocks overlaps them, as in a browser
    (`margin-top:-10px` after a block without a bottom margin pulls the
    block 10px up over it), and the content after it, and its container's
    height, continue from the bottom of that block, not from the lowest
    edge above it.
- **Fixed: white space follows CSS Text 3.** Only space, tab, line feed and
  carriage return collapse; non-breaking, full-width (`U+3000`), en/em
  (`U+2000`–`U+200A`), narrow no-break and zero-width no-break spaces are
  kept as written. Under `white-space:pre-line` a text node that is only a
  line break between inline elements is a line break, not a space. A
  leading space after an empty inline element (`<b></b> text`) is trimmed.
  Tabs in preserved white space advance to the next tab stop, measured
  during layout from the start of the line after everything before the
  tab: text in any font, inline elements such as `<b>` or `<span
  style="color:…">` (an inline element that only inherits
  `white-space:pre` stays text instead of an atomic box), and padded,
  bordered or inline-block boxes and images. CSS `tab-size` (a number of
  spaces or a length; 8 spaces by default) sets the stops. The text keeps
  its tabs: a selection copies `\t`, not spaces. Preserved spaces inside links are no longer
  lost. A line of no-break or ideographic spaces beside a `<br>` is a line
  of text, not an empty line. Under `pre-line` a line break at the start
  of a block starts it with an empty line.
- **Performance:** facts about each element's subtree (text, images, tables,
  floats, links...) are computed once per document instead of by repeated
  subtree walks, and the ancestor lookups of auto-linking are memoized.
  Building a deeply nested message resolves each element's style once (a
  150-level nest went from about 34,000 resolutions to about 155).
- **Fixed: memory.** Link callbacks no longer keep the whole tree builder,
  its style caches and image resolver alive while the message is on
  screen, and gesture recognizers are only created for links drawn as text.

#### Custom element handlers

`HtmlRenderContext` is now the documented extension surface of an
`HtmlElementHandler` (see its class documentation and the example on
`HtmlElementHandler`):

- **New: `HtmlRenderContext.decorateBlock(content, {box})`** applies a CSS
  box like `decorate` and returns a `BlockResult` whose vertical margins
  collapse with the blocks around it.
- **New: `HtmlRenderContext.flowBlock(results)`** flows built children into
  the element's box as a collapsible block, letting the first and last
  children's margins collapse with the element's own.
- **New: `BlockResult.collapsible(box, margins: ...)`**, with
  `BlockResult.box`, `BlockResult.margins`, `HtmlBlockMargins` and
  `HtmlCollapsedMargin`, for handlers that report their own margins.
  `HtmlCollapsedMargin.dependsOnWidth` and `resolve(width)` give a
  margin with a percentage, whose `size` counts the percentage as zero.
- **New: `BlockResult.clearSide`** (`left` or `right`; null with
  `clears` clears both), and **`ColumnResult.exactFloat`** and
  **`ColumnResult.clear`** for float columns of a fixed CSS width. A
  `BlockResult(widget)` built as before keeps drawing its margins itself,
  and `BlockResult.widget` is still the whole block, margins included.
- **New: `HtmlRenderContext.linkRecognizer(HtmlLinkInfo)`** returns a
  recognizer for a link `TextSpan` that reports to `HtmlRenderConfig.links`
  (null without link callbacks), and **`HtmlRenderContext.linkBox(link,
  child)`** makes any widget a link with a click cursor and one link
  semantics node. The view disposes the recognizers; neither keeps the
  builder alive.
- **New: `HtmlRenderContext.availableWidth`**, **`styleFor(descendant)`**
  (a descendant's computed style) and **`authoredValue(property, {of})`**
  (a cascaded author declaration HtmlStyle does not model).
- `HtmlTreeBuilder.flow` and `HtmlRenderContext.flow` collapse the margins
  between the blocks they lay out; the margins of the first and last block
  stay inside the returned widget, as before.

#### Public API housekeeping

- **Internal (`@internal`, analyzer warning outside the package):** the
  `HtmlTreeBuilder` constructor (it needs the non-exported style resolver;
  `HtmlEmailView` creates builders), `HtmlTreeBuilder.session`,
  `.recognizers`, `.maxDeclaredFixedWidth`, `.readsAvailableWidth`,
  `.lineHeightQuirk`, `.buildRoot` and `.linkRecognizer`, the
  `HtmlRenderContext` constructor, `HtmlRenderContext.subtreeFacts` and
  `HtmlRenderContext.formattingRoot`.
  They keep working; handlers should use the `HtmlRenderContext` members
  above.
- **Deprecated:** the `HtmlTreeBuilder.maxDeclaredFixedWidth` setter. Use
  `noteFixedWidth`, which only raises the fit-to-width hint.
