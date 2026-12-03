### Wave 3 integration (inline text, decoration, floats and positioning)

- **Fixed:** an image in a table cell that comes after a float, such as a
  footer logo below a floated picture, no longer ends up in a zero-width
  column. When the content of a paragraph that wraps around floats
  changes after its first layout (an image finishes loading), it is now
  rebuilt before layout, so a table that measures the cell first sees the
  loaded image.
- **Fixed:** a paragraph with a padded, bordered or highlighted inline
  element wraps around floats line by line, like plain text. Before, the
  whole paragraph stayed narrow beside the float. Each run of lines draws
  the inline boxes it holds, and a box cut where the run ends is drawn
  without its border and rounded corners on that side
  (`box-decoration-break: slice`).
- **Fixed:** a table row without cells is still a row of the grid, as in
  Chrome: a spacer row such as `<tr style="height:28px"></tr>` takes its
  height and the border spacing around it (it was dropped, so the content
  below it moved up), and a table of such rows only is as tall as they
  are.
- **Fixed:** in a flow with floats, text after a block no longer takes
  the block's first-line `text-indent`.
- **Fixed:** copying a paragraph that wraps around a float gives one
  paragraph. Its soft line breaks copy as nothing, as in Chrome, and a
  `<br>` where the lines beside the float end still copies as a line feed.
- **Fixed:** inline elements draw dashed, dotted, double, groove, ridge,
  inset and outset borders the way blocks do. Before, they were drawn
  solid. A `box-shadow` on an inline element, which was ignored, is now
  drawn around each line fragment, `inset` shadows included.
- **Changed:** `text-shadow` follows the `box-shadow` grammar, without
  the spread and `inset`. Its lengths must be adjacent, so
  `1px red 2px` is invalid, as in Chrome, and viewport units are
  accepted. The property is now validated by the cascade, so an invalid
  declaration no longer hides an earlier valid one in the same style, and
  `@supports (text-shadow: ...)` is answered.
- Still placed whole beside floats, narrowed, instead of wrapping line by
  line: paragraphs with tab stops and paragraphs with a negative or
  hanging `text-indent`.

### Wave 3 integration (lists, flexbox and dark mode)

- **Fixed:** a list or list item with `display:flex` lays its children out
  as flex items. Lists are now laid out by their computed `display`, so
  `<ul style="display:flex">` puts its items side by side, and the items
  of a flex list keep their markers.
- **Fixed:** `display:contents` on a list, a list item or a table part
  (a `tr` or `tbody` that is not in a table grid) no longer overflows the
  stack. The element's children take its place, and a list item with
  `display:contents` has no marker.
- **Fixed:** a floated flex container lays its children out as flex items.
  A float of auto width is as wide as its items side by side.
- **Fixed:** a link with `display:flex` keeps its own vertical margins.
- **Fixed:** a block-level flex container with `clear` starts below the
  floats before it, like a block.
- **Changed:** in auto colour mode, `inline-flex` and the legacy
  `-webkit-box` and `-webkit-inline-box` count as a designed layout, like
  `display:flex`, so such messages keep their light presentation.
