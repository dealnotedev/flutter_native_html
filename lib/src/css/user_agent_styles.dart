/// The user-agent style sheet: the default style of each HTML element, after
/// the WHATWG HTML Rendering section (§15.3) and Chrome's `html.css`.
/// Internal to the package.
library;

import 'package:flutter/painting.dart';
import 'package:html/dom.dart' as dom;

import 'css_length.dart';
import 'html_style.dart';

/// The inputs of a user-agent rule.
typedef _Ua = ({
  dom.Element element,
  double parentFontSize,
  HtmlStyle inherited,
  TextDirection direction,
});

/// The user-agent style sheet, as one table of rules keyed by tag name plus
/// the rules that select by attribute (`[hidden]`, `[dir]`).
///
/// The values are Chrome's:
/// - sectioning and grouping elements (`address`, `article`, `aside`,
///   `footer`, `header`, `hgroup`, `main`, `nav`, `section`, `search`,
///   `figure`, `figcaption`, `details`, `summary`, `legend`, `fieldset`,
///   `dialog[open]`, `center`, …) are blocks;
/// - `p`, `pre`, `dl` and lists have `1em` vertical margins (none on a list
///   nested in another list), `blockquote` and `figure` `1em 40px`, `dd`
///   `40px` on the left, lists `40px` of left padding; `fieldset` has a
///   `2px` grooved border and `0.35em 0.75em 0.625em` padding;
/// - headings are bold, `2em`/`1.5em`/`1.17em`/`1em`/`0.83em`/`0.67em`
///   (h1–h6) with `0.67em`/`0.83em`/`1em`/`1.33em`/`1.67em`/`2.33em`
///   margins;
/// - `b` and `strong` are `bolder`; `i`, `em`, `cite`, `dfn`, `var` and
///   `address` italic; `small` and `big` `smaller` and `larger` (a factor
///   of 1.2); `sub` and `sup` `smaller` and shifted;
/// - `u` and `ins` underlined, `s`, `strike` and `del` struck through,
///   `abbr[title]` and `acronym[title]` dotted-underlined; `a[href]` and
///   `area[href]` underlined (their colour is the link colour, applied by
///   the resolver);
/// - `code`, `kbd`, `samp`, `tt`, `pre`, `listing`, `xmp` and `plaintext`
///   monospace; `pre` family preserve white space; `nobr` does not wrap;
/// - `mark` is black on yellow;
/// - `menu` and `dir` are lists like `ul`;
/// - `[hidden]`, `template`, `dialog` without `open`, and the metadata
///   elements are not rendered;
/// - `bdi` and elements with a `dir` attribute are bidi isolates, `bdo`
///   overrides the bidi algorithm.
abstract final class UserAgentStyles {
  /// The user-agent style of [element] (tag name [tag], lower case), whose
  /// parent has font size [parentFontSize] and passes down [inherited].
  ///
  /// [direction] is the element's own direction: the logical edges of the
  /// rules (`padding-inline-start` of a list, `margin-inline-start` of a
  /// `dd`) are on its right in a right-to-left element.
  static HtmlStyle of(
    dom.Element element,
    String tag, {
    required double parentFontSize,
    required HtmlStyle inherited,
    TextDirection? direction,
  }) {
    final rule = _rules[tag];
    final ua = (
      element: element,
      parentFontSize: parentFontSize,
      inherited: inherited,
      direction: direction ?? inherited.textDirection ?? TextDirection.ltr,
    );
    var style = rule == null ? HtmlStyle.empty : rule(ua);
    final attributes = element.attributes;
    // `[hidden] { display: none }` only adds `display`: an author `display`
    // that shows the element again keeps its tag's other defaults.
    if (attributes.containsKey('hidden')) style = style.merge(_none);
    if (tag != 'bdo' && attributes.containsKey('dir')) {
      final dir = attributes['dir']!.trim().toLowerCase();
      if (dir == 'ltr' || dir == 'rtl' || dir == 'auto') {
        style = style.merge(
          const HtmlStyle(unicodeBidi: CssUnicodeBidi.isolate),
        );
      }
    }
    return style;
  }

  /// Whether [tag] is a link when it has an `href` (`:link` / `:any-link`).
  static bool isLink(dom.Element element, String tag) =>
      (tag == 'a' || tag == 'area') && element.attributes.containsKey('href');

  /// The quotation marks `<q>` adds before and after its content (CSS
  /// `quotes: auto`): curly double quotes, and single ones for a `<q>`
  /// nested in another (the levels alternate), in the marks of [locale]'s
  /// language where known. Null for any other element.
  static (String, String)? quotesFor(
    dom.Element element,
    String tag,
    Locale? locale,
  ) {
    if (tag != 'q') return null;
    var depth = 0;
    for (var p = element.parent; p != null; p = p.parent) {
      if ((p.localName ?? '').toLowerCase() == 'q') depth++;
    }
    final marks = _quotes[locale?.languageCode] ?? _defaultQuotes;
    return depth.isEven ? (marks.$1, marks.$2) : (marks.$3, marks.$4);
  }

  static const _defaultQuotes = ('“', '”', '‘', '’');

  /// The marks of the HTML Rendering section's `:lang()` quote rules.
  static const _quotes = {
    'en': _defaultQuotes,
    'zh': _defaultQuotes,
    'de': ('„', '“', '‚', '‘'),
    'ru': ('«', '»', '„', '“'),
    'uk': ('«', '»', '„', '“'),
    'ja': ('「', '」', '『', '』'),
  };

  static const _none = HtmlStyle(display: CssDisplay.none);
  static const _block = HtmlStyle(display: CssDisplay.block);
  static const _inline = HtmlStyle(display: CssDisplay.inline);
  static const _italic = HtmlStyle(fontStyle: FontStyle.italic);
  static const _monospace = HtmlStyle(fontFamilies: ['monospace']);
  static const _underline = HtmlStyle(textDecoration: TextDecoration.underline);
  static const _lineThrough = HtmlStyle(
    textDecoration: TextDecoration.lineThrough,
  );

  static const _em1 = CssLength(1, CssLengthUnit.em);
  static const _px40 = CssLength(40, CssLengthUnit.px);

  /// `margin-block: 1em`.
  static const _blockMargins = CssEdges(top: _em1, bottom: _em1);

  /// `pre`, `listing`, `xmp`, `plaintext`.
  static const _pre = HtmlStyle(
    display: CssDisplay.block,
    fontFamilies: ['monospace'],
    whiteSpace: CssWhiteSpace.pre,
    margin: _blockMargins,
  );

  /// `blockquote`, `figure`: `margin: 1em 40px`.
  static const _indentedBlock = HtmlStyle(
    display: CssDisplay.block,
    margin: CssEdges(top: _em1, right: _px40, bottom: _em1, left: _px40),
  );

  static const _listTags = {'ul', 'ol', 'menu', 'dir', 'dl'};

  /// `ul`, `ol`, `menu`, `dir`: `margin-block: 1em; padding-inline-start:
  /// 40px`, without the vertical margins inside another list. `ol` is
  /// `decimal` and the others `disc`; an unordered list nested in one list
  /// is `circle`, in two or more `square`:
  /// `:is(dir,menu,ol,ul) :is(dir,menu,ul) { list-style-type: circle }`.
  /// The type is set on the list, so an inherited `none` (or any other
  /// type) of an enclosing list does not reach the items of a nested one.
  static HtmlStyle _list(_Ua ua) {
    final tag = (ua.element.localName ?? '').toLowerCase();
    final depth = tag == 'ol' ? 0 : _listDepth(ua.element);
    return HtmlStyle(
      display: CssDisplay.block,
      margin: _nestedList(ua.element) ? _zeroBlockMargins : _blockMargins,
      padding: _inlineStart(ua, _px40),
      listStyleType: tag == 'ol'
          ? 'decimal'
          : depth == 0
          ? 'disc'
          : depth == 1
          ? 'circle'
          : 'square',
    );
  }

  /// [length] on the inline-start side of [ua]'s element.
  static CssEdges _inlineStart(_Ua ua, CssLength length) =>
      ua.direction == TextDirection.rtl
      ? CssEdges(right: length)
      : CssEdges(left: length);

  static const _markerListTags = {'ul', 'ol', 'menu', 'dir'};

  /// How many `dir`, `menu`, `ol` or `ul` elements [element] is nested in,
  /// up to 2.
  static int _listDepth(dom.Element element) {
    var depth = 0;
    for (var p = element.parent; p != null && depth < 2; p = p.parent) {
      if (_markerListTags.contains((p.localName ?? '').toLowerCase())) {
        depth++;
      }
    }
    return depth;
  }

  static const _zeroBlockMargins = CssEdges(
    top: CssLength.zero,
    bottom: CssLength.zero,
  );

  /// `:is(dir, dl, menu, ol, ul) :is(dir, dl, menu, ol, ul)`.
  static bool _nestedList(dom.Element element) {
    for (var p = element.parent; p != null; p = p.parent) {
      if (_listTags.contains((p.localName ?? '').toLowerCase())) return true;
    }
    return false;
  }

  /// A heading: bold, [sizeEm] times the parent font size, [marginEm]
  /// vertical margins (of its own font size).
  static HtmlStyle Function(_Ua) _heading(double sizeEm, double marginEm) =>
      (ua) => HtmlStyle(
        display: CssDisplay.block,
        fontWeight: FontWeight.bold,
        fontSize: ua.parentFontSize * sizeEm,
        margin: CssEdges(
          top: CssLength(marginEm, CssLengthUnit.em),
          bottom: CssLength(marginEm, CssLengthUnit.em),
        ),
      );

  /// `font-weight: bolder` (CSS Fonts 4 §2.2): 100–349 → 400, 350–549 →
  /// 700, 550 and above → 900.
  static HtmlStyle _bolder(_Ua ua) {
    final parent = (ua.inherited.fontWeight ?? FontWeight.normal).value;
    return HtmlStyle(
      fontWeight: parent < 350
          ? FontWeight.w400
          : parent < 550
          ? FontWeight.w700
          : FontWeight.w900,
    );
  }

  /// `font-size: smaller` / `larger`: Chrome divides or multiplies the
  /// parent size by 1.2.
  static double _smaller(double size) => size / 1.2;

  static HtmlStyle Function(_Ua) _fixed(HtmlStyle style) =>
      (_) => style;

  static final Map<String, HtmlStyle Function(_Ua)> _rules = {
    // Not rendered.
    for (final tag in const [
      'head',
      'style',
      'script',
      'title',
      'meta',
      'link',
      'base',
      'basefont',
      'datalist',
      'noembed',
      'noframes',
      'param',
      'rp',
      'template',
      // Image map areas and the sources of pictures and media.
      'area',
      'source',
      'track',
    ])
      tag: _fixed(_none),
    // Blocks without margins.
    for (final tag in const [
      'div',
      'article',
      'aside',
      'footer',
      'header',
      'hgroup',
      'main',
      'nav',
      'section',
      'search',
      'figcaption',
      'details',
      'summary',
      'form',
    ])
      tag: _fixed(_block),
    'address': _fixed(
      const HtmlStyle(display: CssDisplay.block, fontStyle: FontStyle.italic),
    ),
    'center': _fixed(
      const HtmlStyle(
        display: CssDisplay.block,
        textAlign: TextAlign.center,
        legacyTextAlign: true,
      ),
    ),
    'p': _fixed(
      const HtmlStyle(display: CssDisplay.block, margin: _blockMargins),
    ),
    'blockquote': _fixed(_indentedBlock),
    'figure': _fixed(_indentedBlock),
    'pre': _fixed(_pre),
    'listing': _fixed(_pre),
    'xmp': _fixed(_pre),
    'plaintext': _fixed(_pre),
    'h1': _heading(2.0, 0.67),
    'h2': _heading(1.5, 0.83),
    'h3': _heading(1.17, 1.0),
    'h4': _heading(1.0, 1.33),
    'h5': _heading(0.83, 1.67),
    'h6': _heading(0.67, 2.33),
    'hr': _fixed(
      const HtmlStyle(
        display: CssDisplay.block,
        color: Color(0xff808080),
        margin: CssEdges(
          top: CssLength(0.5, CssLengthUnit.em),
          right: CssLength.auto,
          bottom: CssLength(0.5, CssLengthUnit.em),
          left: CssLength.auto,
        ),
        // `border-style: inset; border-width: 1px` in `color: gray`. The
        // inset shading is drawn flat.
        borders: CssBorders(
          top: CssBorderSide(width: 1, color: Color(0xff808080)),
          right: CssBorderSide(width: 1, color: Color(0xff808080)),
          bottom: CssBorderSide(width: 1, color: Color(0xff808080)),
          left: CssBorderSide(width: 1, color: Color(0xff808080)),
        ),
      ),
    ),
    // Lists.
    'ul': _list,
    'ol': _list,
    'menu': _list,
    'dir': _list,
    'dl': (ua) => HtmlStyle(
      display: CssDisplay.block,
      margin: _nestedList(ua.element) ? _zeroBlockMargins : _blockMargins,
    ),
    'dt': _fixed(_block),
    'dd': (ua) =>
        HtmlStyle(display: CssDisplay.block, margin: _inlineStart(ua, _px40)),
    'li': _fixed(const HtmlStyle(display: CssDisplay.listItem)),
    // Forms kept for their fallback content.
    'fieldset': _fixed(
      const HtmlStyle(
        display: CssDisplay.block,
        margin: CssEdges(
          left: CssLength(2, CssLengthUnit.px),
          right: CssLength(2, CssLengthUnit.px),
        ),
        padding: CssEdges(
          top: CssLength(0.35, CssLengthUnit.em),
          right: CssLength(0.75, CssLengthUnit.em),
          bottom: CssLength(0.625, CssLengthUnit.em),
          left: CssLength(0.75, CssLengthUnit.em),
        ),
        // `2px groove ThreeDFace`, drawn flat.
        borders: CssBorders(
          top: CssBorderSide(width: 2, color: Color(0xffc0c0c0)),
          right: CssBorderSide(width: 2, color: Color(0xffc0c0c0)),
          bottom: CssBorderSide(width: 2, color: Color(0xffc0c0c0)),
          left: CssBorderSide(width: 2, color: Color(0xffc0c0c0)),
        ),
      ),
    ),
    'legend': _fixed(
      const HtmlStyle(
        display: CssDisplay.block,
        padding: CssEdges(
          left: CssLength(2, CssLengthUnit.px),
          right: CssLength(2, CssLengthUnit.px),
        ),
      ),
    ),
    // Chrome's html.css `button` (its `-webkit-small-control` font is the
    // system UI family at 13.333px); the 2px outset border and fills are
    // the light-scheme ButtonBorder and ButtonFace.
    'button': _fixed(
      const HtmlStyle(
        display: CssDisplay.inlineBlock,
        textAlign: TextAlign.center,
        padding: CssEdges(
          top: CssLength(1, CssLengthUnit.px),
          right: CssLength(6, CssLengthUnit.px),
          bottom: CssLength(1, CssLengthUnit.px),
          left: CssLength(6, CssLengthUnit.px),
        ),
        borders: CssBorders(
          top: CssBorderSide(
            width: 2,
            color: Color(0xff767676),
            style: CssBorderStyle.outset,
          ),
          right: CssBorderSide(
            width: 2,
            color: Color(0xff767676),
            style: CssBorderStyle.outset,
          ),
          bottom: CssBorderSide(
            width: 2,
            color: Color(0xff767676),
            style: CssBorderStyle.outset,
          ),
          left: CssBorderSide(
            width: 2,
            color: Color(0xff767676),
            style: CssBorderStyle.outset,
          ),
        ),
        backgroundColor: Color(0xffefefef),
        color: Color(0xff000000),
        fontSize: 13.333,
        fontFamilies: ['system-ui'],
        resets: {'line-height', 'letter-spacing'},
        wordSpacing: 0,
        textIndent: CssTextIndent.zero,
        textTransform: CssTextTransform.none,
        boxSizing: CssBoxSizing.borderBox,
      ),
    ),
    // A modal dialog is shown in the flow where it is written: `position:
    // absolute` and the top layer have no meaning in a message.
    'dialog': (ua) => ua.element.attributes.containsKey('open')
        ? const HtmlStyle(
            display: CssDisplay.block,
            color: Color(0xff000000),
            backgroundColor: Color(0xffffffff),
            margin: CssEdges(left: CssLength.auto, right: CssLength.auto),
            padding: CssEdges(top: _em1, right: _em1, bottom: _em1, left: _em1),
            borders: CssBorders(
              top: CssBorderSide(width: 3, color: Color(0xff000000)),
              right: CssBorderSide(width: 3, color: Color(0xff000000)),
              bottom: CssBorderSide(width: 3, color: Color(0xff000000)),
              left: CssBorderSide(width: 3, color: Color(0xff000000)),
            ),
          )
        : _none,
    // Phrasing.
    'b': _bolder,
    'strong': _bolder,
    'i': _fixed(_italic),
    'em': _fixed(_italic),
    'cite': _fixed(_italic),
    'dfn': _fixed(_italic),
    'var': _fixed(_italic),
    'u': _fixed(_underline),
    'ins': _fixed(_underline),
    's': _fixed(_lineThrough),
    'strike': _fixed(_lineThrough),
    'del': _fixed(_lineThrough),
    'abbr': (ua) => ua.element.attributes.containsKey('title')
        ? const HtmlStyle(
            textDecoration: TextDecoration.underline,
            textDecorationStyle: TextDecorationStyle.dotted,
          )
        : HtmlStyle.empty,
    'acronym': (ua) => ua.element.attributes.containsKey('title')
        ? const HtmlStyle(
            textDecoration: TextDecoration.underline,
            textDecorationStyle: TextDecorationStyle.dotted,
          )
        : HtmlStyle.empty,
    'a': (ua) => ua.element.attributes.containsKey('href')
        ? _underline
        : HtmlStyle.empty,
    'area': (ua) => ua.element.attributes.containsKey('href')
        ? _underline
        : HtmlStyle.empty,
    'mark': _fixed(
      const HtmlStyle(
        backgroundColor: Color(0xffffff00),
        color: Color(0xff000000),
      ),
    ),
    'code': _fixed(_monospace),
    'kbd': _fixed(_monospace),
    'samp': _fixed(_monospace),
    'tt': _fixed(_monospace),
    'nobr': _fixed(const HtmlStyle(whiteSpace: CssWhiteSpace.nowrap)),
    'small': (ua) => HtmlStyle(fontSize: _smaller(ua.parentFontSize)),
    'big': (ua) => HtmlStyle(fontSize: ua.parentFontSize * 1.2),
    'sub': (ua) => HtmlStyle(
      display: CssDisplay.inline,
      fontSize: _smaller(ua.parentFontSize),
      verticalAlign: 'sub',
    ),
    'sup': (ua) => HtmlStyle(
      display: CssDisplay.inline,
      fontSize: _smaller(ua.parentFontSize),
      verticalAlign: 'super',
    ),
    'bdi': _fixed(const HtmlStyle(unicodeBidi: CssUnicodeBidi.isolate)),
    'bdo': _fixed(const HtmlStyle(unicodeBidi: CssUnicodeBidi.bidiOverride)),
    'img': _fixed(const HtmlStyle(display: CssDisplay.inlineBlock)),
    'br': _fixed(_inline),
    'span': _fixed(_inline),
    'label': _fixed(_inline),
    // Tables: the table layout reads these; the table handler owns their
    // attribute hints.
    'table': (ua) => HtmlStyle(
      display: CssDisplay.table,
      // `table { text-indent: initial }`: cells do not inherit the indent
      // of the text around the table.
      textIndent: CssTextIndent.zero,
      // Quirks: a table does not inherit a legacy `align`-based alignment.
      textAlign: ua.inherited.legacyTextAlign == true ? TextAlign.start : null,
    ),
    // `caption { text-align: -webkit-center }`: Chrome centres the caption
    // text (and blocks in it) over the table; its `align` attribute only
    // sets `caption-side`.
    'caption': _fixed(
      const HtmlStyle(textAlign: TextAlign.center, legacyTextAlign: true),
    ),
    'thead': _fixed(const HtmlStyle(display: CssDisplay.tableRowGroup)),
    'tbody': _fixed(const HtmlStyle(display: CssDisplay.tableRowGroup)),
    'tfoot': _fixed(const HtmlStyle(display: CssDisplay.tableRowGroup)),
    'tr': _fixed(const HtmlStyle(display: CssDisplay.tableRow)),
    // No UA text-align: a cell inherits text-align from its ancestors, so a
    // `text-align:center` container centres cell content. A cell's own
    // `align`/`text-align` still wins through the cascade.
    'td': _fixed(const HtmlStyle(display: CssDisplay.tableCell)),
    'th': (ua) => HtmlStyle(
      display: CssDisplay.tableCell,
      fontWeight: FontWeight.bold,
      // Browsers centre header cells (`text-align: -internal-center`), but
      // email templates often set `text-align` on the table itself and
      // expect the header cells to follow it. Keep the UA default only when
      // no ancestor sets an alignment.
      textAlign: ua.inherited.textAlign == null ? TextAlign.center : null,
    ),
  };
}
