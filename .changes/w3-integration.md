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
