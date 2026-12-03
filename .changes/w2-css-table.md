### Tables: one CSS table engine

- **Changed: every table is laid out by one CSS 2.1 table engine.**
  `<table>` elements, `display:table` boxes (with `display:table-row`,
  `table-row-group`, `table-header-group`, `table-footer-group` and
  `table-cell` children) and runs of `display:table-cell` boxes share one
  table model and one render object, instead of about a dozen strategies
  chosen by heuristics (Flutter's `Table`, row fallbacks, a spanning grid,
  scaled rows, a media-overlay stack, ...). Row groups, rows and cells are
  recognised by their computed `display`; anything else in a table is
  wrapped in anonymous rows and cells, so cells a responsive stylesheet
  turns into blocks stack and inline-blocks wrap, as in browsers. An
  auto-width table whose cells a stylesheet made `display:block` or
  `display:table` shrinks to them like any table (a mobile button cell in
  a shrink-to-fit link keeps its width instead of stretching to the line).
- **Fixed: column widths follow the browser algorithm.** Auto columns
  share spare width in proportion to their content's max-content width
  (a `Qty | Description | Price` table no longer splits into equal
  thirds that wrap the description); `colspan` cells distribute only the
  width they need beyond their columns; percentage, fixed and auto columns
  mix as in Chrome; a table without a width shrinks to its content; a
  table is never narrower than its content's min-content width. An
  auto-width `colspan` cell (a long heading) never widens fixed-width
  columns by its max-content width: it wraps. Percentages that add up to
  more than 100% are cut back in column order (two `<td width="100%">`
  cells: the first takes the table, the second its min-content width). A
  cell's px `min-width` is its least width.
  `table-layout:fixed` takes its widths from `<col>` and the first row.
  Column widths no longer jump when `cellspacing` is set or a single
  `colspan` row is present.
- **Fixed: rows.** A row is as tall as its tallest cell and its specified
  height; a table's `height` (or a percentage height inside a stretched
  cell) is shared by its rows, first by percentage rows such as an empty
  `<td height="100%">` spacer; `rowspan` cells grow the rows they span.
  Extra height goes to the rows without a specified height (`<tr height>`,
  `<td height>` or a CSS px height) while there are any, so those rows
  keep their height, as in Chrome.
- **Fixed: vertical alignment.** `vertical-align` top, middle, bottom and
  baseline (baseline cells of a row share one baseline; a cell without a
  line of text has its baseline at the bottom of its content box, above
  its bottom padding); `valign` on a
  `<tr>`, `<tbody>`, `<thead>` or `<tfoot>` is inherited by its cells, as
  browsers' `td { vertical-align: inherit }`. `display:table-cell` boxes
  default to baseline alignment, `<td>` to middle.
- **Fixed: borders.** `border-collapse:collapse` shares one border
  between neighbouring cells, resolved by the CSS rules (hidden wins, then
  the wider border, then double > solid > dashed > dotted > ridge > outset
  > groove > inset, then cell > row > row group > column > table); row,
  row group and column borders take part. `<table border>` outlines
  every cell, including `rowspan`/`colspan` cells. The `rules` and
  `frame` attributes are supported.
- **Fixed: direction and order.** Columns run right to left in a
  right-to-left table, and a narrower table sits at the start of its
  container's line (a `<table dir="rtl">` in a left-to-right message
  starts at the left). `<thead>` renders first and `<tfoot>` last whatever
  their source order; `caption-side:bottom` (inherited from the table or
  set on the caption) and `<caption align="bottom">` put a caption below
  the table. A caption wider than an auto-width table wraps at the table's
  width, or at its own min-content width when that is wider. Caption text
  is centred (`caption { text-align: -webkit-center }`); a caption's
  `align` only sets its side, as in Chrome.
- **Fixed:** `align` on a `<tr>` (or `<tbody>`, `<thead>`, `<tfoot>`)
  centres or right-aligns the tables in its cells, as `align` on the cell
  does (Chrome's `-webkit-center`), unless author CSS sets the cell's or
  row's `text-align`. A table with a `max-width` inside a centred row is
  centred again. A table, a block image and a box with its own formatting
  context do not overlap a float: one wider than the space beside the
  float starts below it.
- **Fixed: `nowrap`.** `<td nowrap>` keeps its text on one line, also in a
  cell with a fixed width (as Chrome does), unless author CSS sets
  `white-space`; `white-space:nowrap` cells ask for their whole line.
- **Fixed: placement of nested tables.** A table is centred by its own
  `align="center"`/auto margins or by an `align` on its parent cell or
  block (browsers' `-webkit-center`); a lone `margin-left:auto` pushes it
  to the right and a lone `margin-right:auto` to the left; CSS
  `text-align` on an ancestor no longer moves a table, only its inline
  content. A px `max-width` caps the table itself, so
  `width:90%;max-width:700px;margin:auto` stays a centred 90%.
- **Fixed: accessibility.** Each table cell is one node in reading order,
  so a cell's paragraphs stay separate nodes (a heading no longer turns a
  whole cell into a heading) and layout tables read column by column.
  Data tables (a caption or `summary`, or header cells beside data cells;
  at least two columns; no nested table; not `role="presentation"`)
  expose table, row, cell and column-header roles; layout tables expose
  none. The table, row and cell nodes keep their geometry and reading
  order when the table is laid out again (a rotation, a rebuild).
- **Fixed: `hasNoHtmlPageLayout`** decides whether a table is a data table
  from its own rows and cells only: a layout wrapper around a receipt's
  item table, or Foundation's `th.columns` grids, now count as page
  layout. A data table's own width, background or cellpadding count as
  page design.
- **Fixed: rebuilt tables.** A table rebuilt with a different
  `min-width` percentage (a `@media` rule that stops applying after a
  rotation) takes the new value.
- **Fixed: baselines.** Asking a table (or a flex row or float) for its
  dry baseline no longer aborts layout in debug builds when a cell holds
  no text, only a linked image or an empty bordered box; neither does an
  inline-block table of such cells (a row of social icons) inside a
  paragraph, nor a `<sup>`/`<sub>` around blocks. An inline table without
  a line of text sits on its bottom edge.
- **Fixed: bulletproof buttons.** A line holding an inline-block link
  around a button table is as tall as the button.
- **Fixed: `max-width` boxes.** An auto-width box with `max-width` (an
  inline-block card, for example) keeps its content's min-content width
  in a table column instead of reporting none.
- **Performance:** building nested tables resolves each element's style a
  small, constant number of times (a cell no longer inspects the tables
  nested in it), and laying them out stays linear in the nesting depth.
  Table and cell boxes count toward `HtmlRenderConfig.maxBoxNesting` as
  well as `maxLayoutNesting`: past either budget a table renders as plain
  block flow.

Mail-view choices that differ from a desktop browser on purpose:

- A table's own `width` never makes it wider than its container (as if it
  had `max-width:100%`); a fixed-width desktop table on a phone narrows its
  columns, breaking words if it must. Use `fitToWidth` to scale such a
  message instead: fixed-width columns then report their width so the
  whole message is scaled to its designed width.
- When a table's content cannot fit, border spacing shrinks first, then
  fixed-size images wider than 64px; icons and long words keep their
  width (the table overflows, as in browsers).
