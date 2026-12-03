### Lists

- **Fixed: list markers sit on the first line of their item.** An outside
  marker now aligns with the baseline of the item's first line box, also
  when the item starts with a `<p>`, a heading, a padded or bordered block,
  a table (its first cell's line) or an image line. Markdown-style
  `<li><p>` items no longer put the bullet a paragraph margin above the
  text. An item without any line box (a block image, empty blocks) puts the
  marker on a line at its top.
- **Fixed: list item content takes the item's full width.**
  `text-align:center|right|justify` on an item (or inherited from its
  container) and block backgrounds inside an item behave as in any block.
- **Fixed: right-to-left lists** put the marker on the right and the
  indent on the right (`padding-inline-start`), in `dir="rtl"` lists and in
  lists inside right-to-left content.
- **Fixed: only `display:list-item` gets a marker.** `<li>` with
  `display:inline`, `inline-block`, `block`, `flex` or `none` is laid out
  like any element of that display: inline menu items share a line (with
  the spaces between them), and none of them gets a bullet. Any element of
  `display:list-item` (a `<div>`, for example) gets one. An `<li>` inside a
  wrapper (`<ol><div><li>`) is numbered with its list and follows the
  list's `list-style-type`.
- **Fixed: the marker comes from the computed `list-style-type`, not from
  the tag.** `<ol style="list-style-type:disc">` shows bullets and
  `<ul style="list-style-type:decimal">` numbers. `ul`, `menu` and `dir`
  default to `disc`, then `circle` and `square` when nested, and `ol` to
  `decimal`, so an inherited `list-style:none` no longer hides the markers
  of a nested list.
- **New: list features.**
  - `list-style-position: inside`, `list-style-image` (a `url()` image,
    subject to the image policy, falling back to the type when blocked or
    broken) and the full `list-style` shorthand.
  - `<ol start>`, `<li value>` and `<ol reversed>`; the `type` attribute on
    `ol` and `li` (`1 a A i I`) and on `ul` and `li` (`disc`, `circle`,
    `square`).
  - Counter styles: `decimal-leading-zero`, `lower-/upper-alpha`,
    `lower-/upper-latin`, `lower-/upper-roman`, `lower-greek`, `armenian`
    (`upper-`/`lower-armenian`), `georgian`, `hebrew`, `cjk-decimal`,
    `cjk-ideographic`, `trad-`/`simp-chinese-informal`/`-formal`,
    `japanese-informal`/`-formal`, `korean-hangul-formal`,
    `korean-hanja-informal`/`-formal`, `hiragana`, `katakana`,
    `hiragana-iroha`, `katakana-iroha`, `cjk-earthly-branch`,
    `cjk-heavenly-stem`, `arabic-indic`, `persian`, `devanagari`, `thai` and
    the other decimal scripts (`bengali`, `tamil`, ...), `disclosure-open`
    and `disclosure-closed`, and string markers
    (`list-style-type: '→ '`). Unknown names count in decimal and values out
    of a style's range use its fallback, as in Chrome.
  - Markers follow the item's colour, font and size. Bullets (`disc`,
    `circle`, `square`) are drawn as shapes sized from the font's ascent,
    as Chrome draws them, so they look the same in every font; numbers
    carry the counter style's suffix (`1. `, `一、`).
- **Fixed: empty list items** keep the line of their marker, also when they
  hold only empty blocks (`<li><div></div></li>`) or have `font-size:0`,
  and the margins of such empty content are placed above and below that
  line. An empty item that is not a list item (`display:block`, `inline`,
  floated) or has no marker takes no line, and its margins collapse through
  it.
- **New: list semantics.** Lists have the list role and their items the
  list-item role; a number is read with its item's text, bullets are not
  read.
- **Changed: markers are not copied.** Like Chrome, copied text contains
  the items on lines of their own without their bullets or numbers.
- **New API:** `HtmlStyle.listStylePosition` (`CssListStylePosition`) and
  `HtmlStyle.listStyleImage`.
- **Fixed: floated list items** are laid out as floats (side by side), each
  with its outside marker hanging before it as in Chrome, instead of being
  stacked as blocks. An inside marker of a floated item is not drawn.
- **Breaking changes:**
  - `HtmlStyle.listStyleType` keeps a string marker in its double quotes
    (`"→ "`), so that it is never read as a counter style name.
  - The computed style of `<ul>`, `<menu>` and `<dir>` now has a
    `listStyleType` (`disc`, `circle` or `square`) and that of `<ol>`
    `decimal`, from the user-agent style sheet.
