### Wave 5 rendering and image fixes

- **Fixed:** DOM walks for fragment targets, the cascade, image prefetch and
  text capitalization use the underlying node list or its cached sibling
  indexes. A long run of siblings no longer repeatedly filters or searches
  the whole list.
- **Fixed:** a forced break carries its inline style's metrics on the line
  it ends. The trailing empty line is measured with the actual paragraph
  settings, including when a table or float flow needs a dry height.
- **Fixed:** plain-text fallbacks preserve surrogate pairs, replace unpaired
  surrogates and split long lines at safe break points. The main view,
  slivers and preparation failures use the same bounded HTML extraction.
- **Changed:** serialization keeps external URLs on anchor links, strips
  image functions with dynamic sources, and drops custom properties that
  contain external URL strings.
- **New:** image policies can provide PEM roots and a certificate callback for
  native connections. A private suffix or single-label host is rejected when
  private-network blocking is enabled.
- **Changed:** CSS background images participate in the image report and the
  decoded image budget. Released layers keep their geometry and reuse encoded
  bytes. Reduced motion keeps the current background frame on screen.
- **Fixed:** a fixed or minimum block height sizes the box independently of
  its children. Percentage heights resolve under definite heights, including
  fixed-height cells. Images honor percentage maximum widths.
- **New:** normal-flow containers with a resolvable content width support
  named and unnamed width queries. Queries depending on an unresolved
  shrink-to-fit, table, flex or grid allocation are skipped. Height, style
  and scroll-state queries are outside the supported subset.
- **Fixed:** user stylesheets participate in media breakpoint caching, the
  first fieldset legend interrupts the top border, and plain positioned
  inline text paints at its offset without changing line layout. The
  renderer budgets 32 distinct relative text offsets per build.
- **New:** enable inline, CID or remote `@font-face` sources independently.
  The defaults cap loading at 4 MiB per font, 16 faces per message, and 64 MiB of
  registered font data per process. Sources have a 10-second timeout.
  Native desktop hosts can choose TTF or OTF when WOFF is unavailable.
