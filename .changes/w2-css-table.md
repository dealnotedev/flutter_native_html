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
  turns into blocks stack and inline-blocks wrap, as in browsers.
- **Fixed: column widths follow the browser algorithm.** Auto columns
  share spare width in proportion to their content's max-content width
  (a `Qty | Description | Price` table no longer splits into equal
  thirds that wrap the description); `colspan` cells distribute only the
  width they need beyond their columns; percentage, fixed and auto columns
  mix as in Chrome; a table without a width shrinks to its content; a
  table is never narrower than its content's min-content width.
  `table-layout:fixed` takes its widths from `<col>` and the first row.
  Column widths no longer jump when `cellspacing` is set or a single
  `colspan` row is present.
- **Fixed: rows.** A row is as tall as its tallest cell and its specified
  height; a table's `height` (or a percentage height inside a stretched
  cell) is shared by its rows, first by percentage rows such as an empty
  `<td height="100%">` spacer; `rowspan` cells grow the rows they span.
- **Fixed: vertical alignment.** `vertical-align` top, middle, bottom and
  baseline (baseline cells of a row share one baseline); `valign` on a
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
  right-to-left table, and a narrower table sits at the start of a
  right-to-left line. `<thead>` renders first and `<tfoot>` last whatever
  their source order; `caption-side:bottom` puts a caption below the table.
- **Fixed: `nowrap`.** `<td nowrap>` keeps its text on one line (unless the
  cell has a fixed width), and `white-space:nowrap` cells ask for their
  whole line.
- **Fixed: placement of nested tables.** A table is centred by its own
  `align="center"`/auto margins or by an `align` on its parent cell or
  block (browsers' `-webkit-center`); CSS `text-align` on an ancestor no
  longer moves a table, only its inline content.
- **Fixed: accessibility.** Each table cell is one node in reading order,
  so a cell's paragraphs stay separate nodes (a heading no longer turns a
  whole cell into a heading) and layout tables read column by column.
  Data tables (a caption or `summary`, or header cells beside data cells;
  at least two columns; no nested table; not `role="presentation"`)
  expose table, row, cell and column-header roles; layout tables expose
  none.
- **Fixed: `hasNoHtmlPageLayout`** decides whether a table is a data table
  from its own rows and cells only: a layout wrapper around a receipt's
  item table, or Foundation's `th.columns` grids, now count as page
  layout. A data table's own width, background or cellpadding count as
  page design.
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
