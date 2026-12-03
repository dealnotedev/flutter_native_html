### Floats, clearing and positioning

- **Fixed: text wraps around floats line by line.** The line boxes next to
  a float are shortened and the lines below it take the full width again,
  as in browsers, instead of the whole paragraph staying narrow beside the
  float (or moving under it). This works for `<img align="left|right">`
  (with its `hspace`/`vspace`), CSS `float:left|right` images and boxes,
  floated and `align="left|right"` tables, in table cells and in nested
  blocks: a floated image in the first paragraph also shortens the lines
  of the paragraphs after it while it reaches beside them. A line whose
  first word does not fit beside a float moves below it; a float met in
  a paragraph's text is placed at the top of the line where it is met
  (or of the next line when it does not fit beside that line's text
  before it), so `text<br><img align=right>text` wraps the lines after
  the break. Justified text beside a float is justified on every line
  but the paragraph's last (the last line beside a float used to be left
  ragged). Links,
  styles, selection and the reading order of the text are kept.
- **Fixed: floats are placed like Chrome places them.** Floats of a fixed
  or percentage width sit side by side (two `width:50%` floats, a
  `float:left` and a `float:right` half, three 200px floats in a narrow
  view), a float that does not fit beside the others moves down to the
  first place it fits, and the content after them starts beside them. A
  float without a width shrinks to its content up to the line. Negative
  float margins are honoured: a negative bottom margin shortens the area
  the float takes, a negative left margin moves it out over the edge.
- **Fixed: a block's text beside a float starts at the float or at the
  block's own inset, whichever is further** (`padding-left`,
  `margin-left`, a blockquote, a border), and the block's box still spans
  the line under the float, as in Chrome.
- **Fixed: floats overhang their block.** A float inside a block without
  its own formatting context (a `<p>`, a plain `<div>`) reaches into the
  blocks after it, which wrap around it; the block itself ends at its last
  line. Formatting roots hold their floats: the message itself, table
  cells, inline-blocks, floats, `overflow` other than `visible`,
  `display:flow-root` and the other boxes with their own formatting
  context; such a box beside a float sits beside it when it fits and
  below it otherwise. A float is drawn over the blocks of its flow and is
  hit first.
- **Fixed: `clear:left` and `clear:right`** (and `inline-start`/
  `inline-end`) on blocks start below the floats of that side only; a
  block that clears the other side stays beside the floats.
- **New: `position:relative`.** The box is drawn, hit and reported to
  assistive technologies moved by its `top`, `left`, `right` and
  `bottom` (or `inset`) offsets, without moving the content around it;
  positioned boxes paint over the other boxes of their flow, in
  `z-index` order, and are hit there, also inside a plain wrapper block
  or a table cell (a box moved below its cell is hit over the next row).
  An absolutely positioned box reaching outside its positioned ancestor
  is hit where it is drawn. `position:sticky` is placed the same way (a message
  does not scroll inside itself). Offsets of inline text are not drawn.
- **New: `position:absolute` and `fixed` (a subset).** The box leaves the
  flow and is placed in its containing block, the padding box of the
  nearest positioned ancestor (or the message; always the message for
  `fixed`): `left` and `right` or its own width size it, otherwise it
  shrinks to its content. It is kept within the containing block's width,
  so a message never scrolls sideways, and a box placed entirely outside
  it (the `left:-9999px` hiding idiom) is not drawn. A box without any
  offset (at its static position) stays in the flow.
- **Fixed: negative and percentage vertical margins of block images**
  (`display:block` with `margin-top:-30px` or `margin-top:10%`) collapse
  with the margins around them like a block's; negative margins beside a
  float and in the first line of a paragraph pulled up over a float wrap
  the text beside the float.
- **Fixed: a row's, row group's or cell's `align` inherits through block
  wrappers** the way Chrome's `text-align:-webkit-center` does: a 300px
  table in a plain `<div>` of an `align="center"` row or cell is centred;
  a wrapper with its own `align` or `text-align` stops it.
- **Fixed: floated links and percentage-width floated images.** A link
  with `float:left|right` (a floated button) floats like any element,
  its whole box tappable; an image with `float` and a percentage width
  takes that share of the line and the text wraps beside it (it was
  shrink-to-fit). A clearing block that is the first in its parent has
  its top margin absorbed by the clearance, as in Chrome.
- **Fixed: float tables without a width are shrink-to-fit.** A
  `<table align=left|right>` or `float:left|right` table without a width
  takes its content's width (it took half the line), so a logo table and a
  navigation table share a header row and the text after a small float
  table starts beside it.
- **Fixed: intrinsic heights of flows with floats** follow the laid-out
  lines beside the floats (an `IntrinsicHeight` host or a table row no
  longer reserves the height of the whole paragraph narrowed beside a
  float) once the flow has been laid out.
