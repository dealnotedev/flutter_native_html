### CSS engine hardening

- **Fixed:** malformed or hostile CSS can no longer freeze the UI isolate.
  The `url()`, `!important`, `font` shorthand (`size / line-height`), length,
  gradient colour stop, `@media` feature and selector parsers now run in
  linear time. Before this change, inputs such as `url(` followed by 2,000
  spaces, 40,000 spaces before `!important`, a long run of `[` in a
  selector, or a long digit run in a width took from several seconds to
  tens of seconds.
- **Changed:** selectors longer than 1,024 characters, with more than 32
  compound selectors, with more than 32 simple selectors in one compound, or
  with `:not()` nested more than 4 levels deep are ignored, like other
  unsupported selectors. Malformed selectors are dropped and never throw.
- **Changed:** custom properties (`--name`) whose computed value is longer
  than 4,096 characters are invalid at computed-value time, so a `var()`
  that references one uses its fallback. Each render can substitute at most
  about 8 million characters in total; after that, declarations that still
  need substitution are dropped.
- **Improved:** `var()` substitution is computed once and shared by every
  element that inherits the same custom properties, including elements that
  repeat their parent's declarations through a universal `*{--token: …}`
  rule. Declarations without `var()` are no longer copied or validated again
  for each element.
- **Fixed:** every `:not()` in a compound selector now applies
  (`td:not(.a):not(.b)`). Before this change, only the last one did.
- **Fixed:** class and id selectors with non-ASCII names (`.café`) now match.
  A selector with two different ids (`#a#b`) never matches, and
  `:first-child(…)` and `:last-child(…)` with an argument are rejected as
  invalid. Carriage return and form feed now act as descendant combinators,
  as they do in browsers.
- **Fixed:** a quoted `url()` can contain `)`, as in
  `url("https://example.com/a).png")`. A `url()` whose quoted string is
  never closed no longer yields an image.
