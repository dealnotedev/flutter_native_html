### Wave 2 integration (CSS values, cascade and tables)

- **Fixed:** the `text-decoration` shorthand sets all four of its
  longhands: `text-decoration-line`, `text-decoration-style`,
  `text-decoration-color` and `text-decoration-thickness`, each part it
  omits reset to its initial value. A shorthand such as
  `text-decoration: underline` therefore replaces the dotted user-agent
  underline of `<abbr title>`. `text-decoration-style` and
  `text-decoration-thickness` are validated like other supported
  properties (`@supports (text-decoration-style: wavy)` is true), and
  `initial` or `unset` on them declares the initial value. Their lengths
  resolve `rem` against the root element and the viewport units against
  the view.
- **Fixed:** a table whose width is a math function with a percentage,
  such as `width: calc(100% - 20px)`, is sized against its containing
  block instead of shrinking to its content. Cell widths of that form are
  still treated as `auto`.
- **Changed:** `text-align: start`, `end` and `match-parent` stay logical
  through value parsing and are resolved against the element's direction
  by the cascade (see the CSS cascade notes).
- A `hidden` border side counts as no border everywhere outside the
  collapsing table border model, which still gives it precedence.
- Table geometry follows the normal line height of the cascade notes: a
  line of text is as tall as its font's metrics instead of 1.35 times its
  font size.
