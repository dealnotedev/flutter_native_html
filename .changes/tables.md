### Tables and layout rows

- **Fixed:** Nested tables no longer freeze the UI. Each nesting level of
  tables, `display:table` rows, rowspan tables and flex rows used to double
  the layout work, so 16 nested tables took tens of thousands of layouts and
  40 never finished. Layout cost now grows linearly with nesting depth.
- **New:** `HtmlRenderConfig.maxLayoutNesting` (default 32) limits how deeply
  tables, `display:table` boxes and `display:flex` rows nest. Deeper
  containers are rendered as plain block flow (rows, cells and items stack
  vertically), so their content still shows and hostile mail cannot make
  layout explode.
- **Fixed:** Table rows grow or shrink when an image inside a cell finishes
  decoding after the first frame. Previously a row kept the provisional height
  reserved for the pending image (a fixed-width image kept a square gap; an
  image without dimensions was clipped). This affected regular, rowspan,
  cellspacing and `display:table` rows.
- **Fixed:** Tables no longer throw "BoxConstraints forces an infinite width"
  when the message is laid out without a width bound, for example inside a
  horizontal scroll view. Percentage widths of an unbounded container now
  behave as `auto`.
- **Fixed:** `display:table` rows share their width like a CSS table: a
  percentage cell keeps its share (a `width:30%` cell beside long text used to
  shrink to about 23%), auto cells get the rest, and text is no longer clipped
  when the row is narrow.
- **Fixed:** Fixed-width items no longer overflow their line. A `display:flex`
  row with `px`-wide items, and a fixed-width `display:table-cell` beside an
  auto cell, now narrow toward their content's minimum width, as browsers do,
  instead of being cut off at the edge.
- **Fixed:** Text that ends up directly inside a `<table>`, row group or row
  (for example after the parser's nesting-depth limit moved it there) is
  shown before the table instead of being dropped.
- **Fixed:** Percentage-width boxes (`width:50%;max-width:…`) and percentage
  padding are measured at the width they are laid out at, so table rows and
  stretched flex rows are tall enough for them and no longer clip their text.
- **Changed:** Debug and release builds now lay out shrinkable fixed-width
  table cells the same way. A debug-only error raised while measuring cell
  content used to be caught, so debug builds kept those cells wider.
- **Changed:** `display:table` rows, rowspan tables and spacer columns report
  the baseline of their first cell, as CSS tables do, so they line up when
  placed inline next to text.
