/// A cheap, linear pre-scan of raw HTML that bounds element nesting before
/// the HTML5 parser sees the markup.
///
/// `package:html` walks its whole stack of open elements for scope checks on
/// many start tags, and re-opens every unclosed formatting element (`<font>`,
/// `<b>`, …) after each block. Both make parsing quadratic in nesting depth:
/// `'<div>' * 49000` took 35 s, and `<div><font color=N>x</div>` repeated
/// 8000 times took 80 s. The DOM depth limit applied after parsing cannot
/// help with that, so this pass approximates the parser's stack of open
/// elements (implied end tags, table structure, foreign content, active
/// formatting elements) and removes start tags (with their end tags) that
/// would nest past the limit. Their text, void elements such as `<img>` and
/// raw-text elements are kept, so the content still renders, flattened, as
/// Blink does at its own nesting limit.
///
/// The model is deliberately conservative where it is inexact: it may
/// over-estimate depth for unusual markup (flattening a little early), and
/// the exact DOM depth limit after parsing remains the safety net.
library;

/// How many nested `<noscript>` levels to parse as fallback HTML.
const htmlNoscriptLevels = 4;

/// The outcome of [limitHtmlNesting].
class HtmlNestingScan {
  const HtmlNestingScan._({
    required this.html,
    required this.flattenedTags,
    required this.dataUriCharacters,
    required this.operations,
  });

  /// The markup to parse: the input itself when nothing was flattened.
  final String html;

  /// Start tags removed because they would have nested past the limit.
  final int flattenedTags;

  /// Characters of `data:` URLs in `src`, `href`, `background` and `poster`
  /// attribute values.
  final int dataUriCharacters;

  /// Model operations performed: tags, text runs and stack pushes and pops.
  /// Linear in the input size; exposed so tests can assert the bound.
  final int operations;
}

/// Scans [html] and removes start tags that would open an element deeper
/// than [maxDepth] (counted from the document: `<html>` is 1, `<body>` 2),
/// or that would push the list of active formatting elements past
/// [maxActiveFormattingElements].
HtmlNestingScan limitHtmlNesting(
  String html, {
  required int maxDepth,
  int maxActiveFormattingElements = 16,
}) {
  final scanner = _NestingScanner(
    html,
    maxDepth: maxDepth,
    maxFormatting: maxActiveFormattingElements,
  )..run();
  return HtmlNestingScan._(
    html: scanner.output(),
    flattenedTags: scanner.flattened,
    dataUriCharacters: scanner.dataUriCharacters,
    operations: scanner.operations,
  );
}

const _voidTags = {
  'area', 'base', 'basefont', 'bgsound', 'br', 'col', 'embed', 'frame', //
  'hr', 'image', 'img', 'input', 'keygen', 'link', 'meta', 'param', 'source',
  'track', 'wbr',
};

/// Elements whose content the tokenizer reads as text up to the matching end
/// tag (`package:html` parses `<noscript>` like a scripting browser).
const _rawTextTags = {
  'script', 'style', 'xmp', 'iframe', 'noembed', 'noframes', 'noscript', //
  'textarea', 'title',
};

const _formattingTags = {
  'a', 'b', 'big', 'code', 'em', 'font', 'i', 'nobr', 's', 'small', //
  'strike', 'strong', 'tt', 'u',
};

const _specialTags = {
  'address', 'applet', 'area', 'article', 'aside', 'base', 'basefont', //
  'bgsound', 'blockquote', 'body', 'br', 'button', 'caption', 'center', 'col',
  'colgroup', 'dd', 'details', 'dir', 'div', 'dl', 'dt', 'embed', 'fieldset',
  'figcaption', 'figure', 'footer', 'form', 'frame', 'frameset', 'h1', 'h2',
  'h3', 'h4', 'h5', 'h6', 'head', 'header', 'hgroup', 'hr', 'html', 'iframe',
  'img', 'input', 'keygen', 'li', 'link', 'listing', 'main', 'marquee', 'menu',
  'meta', 'nav', 'noembed', 'noframes', 'noscript', 'object', 'ol', 'p',
  'param', 'plaintext', 'pre', 'script', 'search', 'section', 'select',
  'source', 'style', 'summary', 'table', 'tbody', 'td', 'template', 'textarea',
  'tfoot', 'th', 'thead', 'title', 'tr', 'track', 'ul', 'wbr', 'xmp',
};

/// Foreign (SVG/MathML) elements that are special and bound scopes.
const _foreignScopeTags = {
  'mi', 'mo', 'mn', 'ms', 'mtext', 'annotation-xml', 'foreignobject', //
  'desc', 'title',
};

const _scopeTags = {
  'applet', 'caption', 'html', 'table', 'td', 'th', 'marquee', 'object', //
  'template',
};

/// Start tags that close an open `<p>` in button scope.
const _closesP = {
  'address', 'article', 'aside', 'blockquote', 'center', 'details', //
  'dialog', 'dir', 'div', 'dl', 'fieldset', 'figcaption', 'figure', 'footer',
  'header', 'hgroup', 'main', 'menu', 'nav', 'ol', 'p', 'search', 'section',
  'summary', 'ul', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'pre', 'listing',
  'form', 'hr', 'xmp', 'li', 'dd', 'dt', 'plaintext',
};

const _headings = {'h1', 'h2', 'h3', 'h4', 'h5', 'h6'};

/// Block end tags that pop to their element when it is in scope.
const _blockEndTags = {
  'address', 'article', 'aside', 'blockquote', 'button', 'center', //
  'details', 'dialog', 'dir', 'div', 'dl', 'fieldset', 'figcaption', 'figure',
  'footer', 'header', 'hgroup', 'listing', 'main', 'menu', 'nav', 'ol', 'pre',
  'search', 'section', 'summary', 'ul', 'applet', 'marquee', 'object',
};

/// Elements that insert a marker into the active formatting elements.
const _markerTags = {
  'applet', 'object', 'marquee', 'template', 'td', 'th', 'caption', //
};

/// Start tags that break out of SVG/MathML content.
const _breakoutTags = {
  'b', 'big', 'blockquote', 'body', 'br', 'center', 'code', 'dd', 'div', //
  'dl', 'dt', 'em', 'embed', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'head', 'hr',
  'i', 'img', 'li', 'listing', 'menu', 'meta', 'nobr', 'ol', 'p', 'pre',
  'ruby', 's', 'small', 'span', 'strong', 'strike', 'sub', 'sup', 'table',
  'tt', 'u', 'ul', 'var',
};

/// Start tags the body parser ignores entirely.
const _ignoredStartTags = {'html', 'body', 'head', 'frameset', 'frame'};

const _dataUriAttributes = {'src', 'href', 'background', 'poster'};

const int _foreign = 1;
const int _integration = 2;

class _FormattingEntry {
  _FormattingEntry(this.name, this.key) : marker = false;
  _FormattingEntry.marker() : name = '', key = '', marker = true;

  final String name;
  final String key;
  final bool marker;

  /// Index on the open-element stack, or -1 once popped.
  int stackIndex = -1;
}

class _NestingScanner {
  _NestingScanner(
    this.src, {
    required int maxDepth,
    required this.maxFormatting,
  }) : maxDepth = maxDepth < 2 ? 2 : maxDepth {
    _push('html', 0);
    _push('body', 0);
  }

  final String src;
  final int maxDepth;
  final int maxFormatting;

  int flattened = 0;
  int dataUriCharacters = 0;
  int operations = 0;

  /// Source ranges `[start, end)` of removed tags, in order.
  final _cuts = <int>[];

  // The open-element stack the parser will build, as parallel lists. Each
  // `_near*` entry is the index of the nearest element at or below that
  // position which bounds the corresponding scope (0 is `<html>`).
  final _names = <String>[];
  final _seqs = <int>[];
  final _flags = <int>[];
  final _nearScope = <int>[];
  final _nearSpecial = <int>[];
  final _nearSpecialNoAdp = <int>[];
  final _nearTable = <int>[];
  final _nearButton = <int>[];
  final _nearList = <int>[];
  final _entries = <_FormattingEntry?>[];
  final _byName = <String, List<int>>{};

  // Tags removed from the source and not closed yet, oldest first.
  final _droppedNames = <String>[];
  final _droppedSeqs = <int>[];
  final _droppedByName = <String, List<int>>{};

  final _formatting = <_FormattingEntry>[];
  int _seq = 0;

  String output() {
    if (_cuts.isEmpty) return src;
    final out = StringBuffer();
    var from = 0;
    for (var i = 0; i < _cuts.length; i += 2) {
      out.write(src.substring(from, _cuts[i]));
      from = _cuts[i + 1];
    }
    out.write(src.substring(from));
    return out.toString();
  }

  int get _top => _names.length - 1;
  bool get _inForeign =>
      _flags[_top] & _foreign != 0 && _flags[_top] & _integration == 0;

  void _push(String name, int flags) {
    operations++;
    final i = _names.length;
    final below = i - 1;
    int near(bool bounds, List<int> list) =>
        bounds || below < 0 ? i : list[below];
    final isForeign = flags & _foreign != 0;
    final special = isForeign
        ? _foreignScopeTags.contains(name)
        : _specialTags.contains(name);
    final scope = isForeign
        ? _foreignScopeTags.contains(name)
        : _scopeTags.contains(name);
    _names.add(name);
    _seqs.add(_seq++);
    _flags.add(flags);
    _nearScope.add(near(scope, _nearScope));
    _nearSpecial.add(near(special, _nearSpecial));
    _nearSpecialNoAdp.add(
      near(
        special && name != 'address' && name != 'div' && name != 'p',
        _nearSpecialNoAdp,
      ),
    );
    _nearTable.add(
      near(
        !isForeign && (name == 'html' || name == 'table' || name == 'template'),
        _nearTable,
      ),
    );
    _nearButton.add(
      near(scope || (!isForeign && name == 'button'), _nearButton),
    );
    _nearList.add(
      near(scope || (!isForeign && (name == 'ol' || name == 'ul')), _nearList),
    );
    _entries.add(null);
    (_byName[name] ??= <int>[]).add(i);
    if (!isForeign && _markerTags.contains(name)) {
      _formatting.add(_FormattingEntry.marker());
    }
  }

  /// Pops every open element at [index] and above (never html/body).
  void _popTo(int index) {
    if (index < 2) index = 2;
    while (_names.length > index) {
      operations++;
      final name = _names.removeLast();
      final seq = _seqs.removeLast();
      final flags = _flags.removeLast();
      _nearScope.removeLast();
      _nearSpecial.removeLast();
      _nearSpecialNoAdp.removeLast();
      _nearTable.removeLast();
      _nearButton.removeLast();
      _nearList.removeLast();
      _entries.removeLast()?.stackIndex = -1;
      _byName[name]!.removeLast();
      if (flags & _foreign == 0 && _markerTags.contains(name)) {
        _clearFormattingToMarker();
      }
      // Removed tags opened inside this element are closed with it.
      while (_droppedSeqs.isNotEmpty && _droppedSeqs.last > seq) {
        _popDropped();
      }
    }
  }

  void _popDropped() {
    operations++;
    _droppedSeqs.removeLast();
    _droppedByName[_droppedNames.removeLast()]!.removeLast();
  }

  int _last(String name) {
    final list = _byName[name];
    return list == null || list.isEmpty ? -1 : list.last;
  }

  /// The innermost open [name] in the scope bounded by [boundary], or -1.
  int _inScope(String name, List<int> boundary) {
    final index = _last(name);
    return index >= 0 && index >= boundary[_top] ? index : -1;
  }

  void _closeP() {
    final p = _inScope('p', _nearButton);
    if (p >= 0) _popTo(p);
  }

  void _clearFormattingToMarker() {
    while (_formatting.isNotEmpty) {
      operations++;
      final entry = _formatting.removeLast();
      if (entry.marker) return;
      _unlink(entry);
    }
  }

  void _removeFormatting(_FormattingEntry entry) {
    for (var i = _formatting.length - 1; i >= 0; i--) {
      operations++;
      if (identical(_formatting[i], entry)) {
        _formatting.removeAt(i);
        return;
      }
    }
  }

  void _unlink(_FormattingEntry entry) {
    final index = entry.stackIndex;
    if (index >= 0 && identical(_entries[index], entry)) _entries[index] = null;
    entry.stackIndex = -1;
  }

  int get _formattingSinceMarker {
    var count = 0;
    for (var i = _formatting.length - 1; i >= 0; i--) {
      if (_formatting[i].marker) break;
      count++;
    }
    return count;
  }

  _FormattingEntry? _lastFormatting(String name) {
    for (var i = _formatting.length - 1; i >= 0; i--) {
      operations++;
      final entry = _formatting[i];
      if (entry.marker) return null;
      if (entry.name == name) return entry;
    }
    return null;
  }

  /// Re-opens the active formatting elements the parser would reconstruct
  /// before inline content.
  void _reconstruct() {
    if (_formatting.isEmpty) return;
    var i = _formatting.length - 1;
    if (_formatting[i].marker || _formatting[i].stackIndex >= 0) return;
    while (i > 0) {
      final previous = _formatting[i - 1];
      if (previous.marker || previous.stackIndex >= 0) break;
      i--;
    }
    for (; i < _formatting.length; i++) {
      final entry = _formatting[i];
      _push(entry.name, 0);
      entry.stackIndex = _top;
      _entries[_top] = entry;
    }
  }

  /// End tag of a formatting element (a simplified adoption agency).
  void _endFormatting(String name) {
    final entry = _lastFormatting(name);
    if (entry == null) {
      _endOther(name);
      return;
    }
    final index = entry.stackIndex;
    if (index < 0) {
      _removeFormatting(entry);
      return;
    }
    if (index < _nearScope[_top]) return; // Not in scope: ignored.
    if (_nearSpecial[_top] > index) {
      // A block inside the formatting element: the adoption agency moves
      // blocks and clones rather than popping them. Depth barely changes;
      // keep the estimate (an over-estimate at worst).
      return;
    }
    _removeFormatting(entry);
    _popTo(index);
  }

  /// Any other end tag: pops to the element unless a special element is in
  /// the way.
  void _endOther(String name) {
    final index = _last(name);
    if (index >= 2 && index >= _nearSpecial[_top]) _popTo(index);
  }

  void _endTag(String name) {
    // A removed start tag's end tag is removed with it.
    final dropped = _droppedByName[name];
    final kept = _last(name);
    if (dropped != null &&
        dropped.isNotEmpty &&
        (kept < 0 || dropped.last > _seqs[kept])) {
      final seq = dropped.last;
      while (_droppedSeqs.last > seq) {
        _popDropped();
      }
      _popDropped();
      _cutCurrent();
      return;
    }
    if (_inForeign) {
      // Foreign content: pop to a matching foreign element; otherwise the
      // HTML rules apply.
      var i = _top;
      while (i >= 2 && _flags[i] & _foreign != 0) {
        if (_names[i] == name) {
          _popTo(i);
          return;
        }
        i--;
      }
    }
    switch (name) {
      case 'p':
        _closeP();
      case 'li':
        final li = _inScope('li', _nearList);
        if (li >= 0) _popTo(li);
      case 'dd' || 'dt':
        final index = _inScope(name, _nearScope);
        if (index >= 0) _popTo(index);
      case 'h1' || 'h2' || 'h3' || 'h4' || 'h5' || 'h6':
        var best = -1;
        for (final heading in _headings) {
          final index = _inScope(heading, _nearScope);
          if (index > best) best = index;
        }
        if (best >= 0) _popTo(best);
      case 'td' || 'th' || 'tr' || 'tbody' || 'thead' || 'tfoot' || 'table':
      case 'caption':
        final index = _inScope(name, _nearTable);
        if (index >= 0) _popTo(index);
      case 'body' || 'html' || 'br' || 'form' || 'template':
        // body/html change modes only; br acts as <br>; </form> removes the
        // form from the middle of the stack (ignored: an over-estimate).
        break;
      default:
        if (_formattingTags.contains(name)) {
          _endFormatting(name);
        } else if (_blockEndTags.contains(name)) {
          final index = _inScope(
            name,
            name == 'button' ? _nearButton : _nearScope,
          );
          if (index >= 0) _popTo(index);
        } else {
          _endOther(name);
        }
    }
  }

  // The source range of the tag being processed.
  int _tagStart = 0;
  int _tagEnd = 0;

  void _cutCurrent() {
    _cuts
      ..add(_tagStart)
      ..add(_tagEnd);
  }

  void _drop(String name) {
    flattened++;
    _cutCurrent();
    operations++;
    _droppedNames.add(name);
    _droppedSeqs.add(_seq);
    (_droppedByName[name] ??= <int>[]).add(_seq++);
  }

  /// Whether pushing [extra] more elements stays within [maxDepth].
  bool _fits(int extra) => _names.length + extra <= maxDepth;

  /// Handles a start tag; returns whether the tokenizer should read the
  /// element's content as raw text.
  bool _startTag(String name, bool selfClosing, Map<String, String>? attrs) {
    if (_inForeign) {
      final breaks =
          _breakoutTags.contains(name) ||
          (name == 'font' &&
              attrs != null &&
              (attrs.containsKey('color') ||
                  attrs.containsKey('face') ||
                  attrs.containsKey('size')));
      if (!breaks) {
        if (selfClosing) return false;
        if (!_fits(1)) {
          _drop(name);
          return false;
        }
        _push(
          name,
          _foreign | (_isIntegrationPoint(name, attrs) ? _integration : 0),
        );
        return false;
      }
      var i = _top;
      while (i >= 2 &&
          _flags[i] & _foreign != 0 &&
          _flags[i] & _integration == 0) {
        i--;
      }
      _popTo(i + 1);
    }
    if (_voidTags.contains(name)) {
      if (name == 'hr') _closeP();
      if (name != 'hr' &&
          name != 'base' &&
          name != 'basefont' &&
          name != 'bgsound' &&
          name != 'link' &&
          name != 'meta' &&
          name != 'col' &&
          name != 'frame') {
        _reconstruct();
      }
      return false;
    }
    if (_ignoredStartTags.contains(name)) return false;
    if (_rawTextTags.contains(name)) {
      // A raw-text element is a leaf: it never deepens the tree, and is
      // never removed (its content would turn into visible text).
      if (name == 'xmp') {
        _closeP();
        _reconstruct();
      }
      return true;
    }
    switch (name) {
      case 'svg' || 'math':
        if (selfClosing) {
          _reconstruct();
          return false;
        }
        _openOrDrop(name, flags: _foreign, reconstruct: true);
        return false;
      case 'li':
        _withImpliedEnd(name, () {
          final li = _last('li');
          return li >= 2 && li >= _nearSpecialNoAdp[_top] ? li : -1;
        });
        return false;
      case 'dd' || 'dt':
        _withImpliedEnd(name, () {
          final dd = _last('dd');
          final dt = _last('dt');
          final index = dd > dt ? dd : dt;
          return index >= 2 && index >= _nearSpecialNoAdp[_top] ? index : -1;
        });
        return false;
      case 'option' || 'optgroup':
        _withImpliedEnd(
          name,
          () => _names[_top] == 'option' ? _top : -1,
          closesP: false,
          reconstruct: true,
        );
        return false;
      case 'button':
        _withImpliedEnd(
          name,
          () => _inScope('button', _nearScope),
          closesP: false,
          reconstruct: true,
        );
        return false;
      case 'form':
        if (_last('form') >= 0) return false; // Ignored while one is open.
        _withImpliedEnd(name, () => -1);
        return false;
      case 'td' || 'th' || 'tr' || 'tbody' || 'thead' || 'tfoot':
      case 'caption' || 'colgroup':
        _tableStart(name);
        return false;
      case 'table':
        _tableStart(name);
        return false;
      case 'plaintext':
        _closeP();
        _openOrDrop(name);
        return true;
    }
    if (_headings.contains(name)) {
      _withImpliedEnd(
        name,
        () => -1,
        after: () {
          if (_headings.contains(_names[_top])) _popTo(_top);
        },
      );
      return false;
    }
    if (_closesP.contains(name)) {
      _withImpliedEnd(name, () => -1);
      return false;
    }
    if (_formattingTags.contains(name)) {
      _formattingStart(name, attrs);
      return false;
    }
    // Phrasing and unknown elements.
    _reconstruct();
    _openOrDrop(name);
    return false;
  }

  bool _isIntegrationPoint(String name, Map<String, String>? attrs) {
    switch (name) {
      case 'foreignobject' || 'desc' || 'title':
      case 'mi' || 'mo' || 'mn' || 'ms' || 'mtext':
        return true;
      case 'annotation-xml':
        final encoding = attrs?['encoding']?.toLowerCase();
        return encoding == 'text/html' || encoding == 'application/xhtml+xml';
    }
    return false;
  }

  void _openOrDrop(String name, {int flags = 0, bool reconstruct = false}) {
    if (reconstruct) _reconstruct();
    if (!_fits(1)) {
      _drop(name);
      return;
    }
    _push(name, flags);
  }

  /// A block start tag: optional implied end of [findOpen]'s element, then
  /// closing an open `<p>`. Applied only when the element itself is kept.
  void _withImpliedEnd(
    String name,
    int Function() findOpen, {
    bool closesP = true,
    bool reconstruct = false,
    void Function()? after,
  }) {
    // Decide on the depth after the implied pops, which the parser applies
    // only when it sees the tag. A reconstruction after them may overshoot
    // the limit by the bounded number of active formatting elements.
    var depth = _names.length;
    final open = findOpen();
    if (open >= 2) depth = open;
    if (closesP) {
      final p = _inScope('p', _nearButton);
      if (p >= 2 && p < depth) depth = p;
    }
    if (depth + 1 > maxDepth) {
      _drop(name);
      return;
    }
    if (open >= 2) _popTo(open);
    if (closesP) _closeP();
    after?.call();
    if (reconstruct) _reconstruct();
    _push(name, 0);
  }

  void _tableStart(String name) {
    final table = _nearTable[_top];
    final inTable = _names[table] == 'table';
    if (name == 'table') {
      // A table directly inside a table (not in a cell or caption) closes
      // the outer one; anywhere else it nests (it closes a <p> only in
      // no-quirks mode, which is not modelled: an over-estimate).
      if (inTable) {
        final cell = [
          _last('td'),
          _last('th'),
          _last('caption'),
        ].fold(-1, (a, b) => a > b ? a : b);
        if (cell < table) {
          if (table + 1 <= maxDepth) {
            _popTo(table);
            _push(name, 0);
          } else {
            _drop(name);
          }
          return;
        }
      }
      _openOrDrop(name);
      return;
    }
    if (!inTable) return; // The body parser ignores stray table parts.
    final cellIndex = [
      _inScope('td', _nearTable),
      _inScope('th', _nearTable),
    ].fold(-1, (a, b) => a > b ? a : b);
    final row = _inScope('tr', _nearTable);
    final section = [
      _inScope('tbody', _nearTable),
      _inScope('thead', _nearTable),
      _inScope('tfoot', _nearTable),
    ].fold(-1, (a, b) => a > b ? a : b);
    // Where the stack ends after the implied pops, and what is implied.
    int keep;
    final implied = <String>[];
    switch (name) {
      case 'td' || 'th':
        if (row >= 0) {
          keep = row + 1;
        } else if (section >= 0) {
          keep = section + 1;
          implied.add('tr');
        } else {
          keep = table + 1;
          implied.addAll(['tbody', 'tr']);
        }
      case 'tr':
        if (section >= 0) {
          keep = section + 1;
        } else {
          keep = table + 1;
          implied.add('tbody');
        }
      default: // tbody, thead, tfoot, caption, colgroup
        keep = table + 1;
    }
    if (cellIndex >= 0 && cellIndex < keep) keep = cellIndex;
    final pushes = name == 'colgroup' ? implied.length : implied.length + 1;
    if (keep + pushes > maxDepth) {
      _drop(name);
      return;
    }
    _popTo(keep);
    for (final tag in implied) {
      _push(tag, 0);
    }
    if (name != 'colgroup') _push(name, 0);
  }

  void _formattingStart(String name, Map<String, String>? attrs) {
    if (name == 'a') {
      final open = _lastFormatting('a');
      if (open != null) {
        // A new link closes an unclosed one (adoption agency).
        _endFormatting('a');
        _removeFormatting(open);
        _unlink(open);
      }
    }
    _reconstruct();
    final key = attrs == null || attrs.isEmpty
        ? name
        : '$name ${(attrs.entries.map((e) => '${e.key}=${e.value}').toList()..sort()).join(' ')}';
    // Noah's Ark: a fourth identical entry replaces the earliest of three.
    _FormattingEntry? earliest;
    var identical = 0;
    for (var i = _formatting.length - 1; i >= 0; i--) {
      final entry = _formatting[i];
      if (entry.marker) break;
      if (entry.key == key) {
        identical++;
        earliest = entry;
      }
    }
    final replaces = identical >= 3;
    if (!_fits(1) || (!replaces && _formattingSinceMarker >= maxFormatting)) {
      _drop(name);
      return;
    }
    if (replaces) {
      final replaced = earliest!;
      _removeFormatting(replaced);
      _unlink(replaced);
    }
    _push(name, 0);
    final entry = _FormattingEntry(name, key)..stackIndex = _top;
    _entries[_top] = entry;
    _formatting.add(entry);
  }

  // --- Tokenizer ---

  static bool _isSpace(int c) =>
      c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0C || c == 0x0D;

  static bool _isAlpha(int c) =>
      (c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A);

  void run() {
    final length = src.length;
    var pos = 0;
    while (pos < length) {
      final lt = src.indexOf('<', pos);
      if (lt < 0) {
        _text();
        return;
      }
      if (lt > pos) _text();
      operations++;
      pos = lt;
      if (lt + 1 >= length) return;
      final next = src.codeUnitAt(lt + 1);
      if (next == 0x21) {
        // `<!`: comment, doctype or CDATA.
        if (src.startsWith('<!--', lt)) {
          pos = _commentEnd(lt + 4);
        } else {
          final end = src.indexOf('>', lt + 2);
          pos = end < 0 ? length : end + 1;
        }
        continue;
      }
      if (next == 0x3F) {
        final end = src.indexOf('>', lt + 2);
        pos = end < 0 ? length : end + 1;
        continue;
      }
      if (next == 0x2F) {
        if (lt + 2 >= length) return;
        final c = src.codeUnitAt(lt + 2);
        if (_isAlpha(c)) {
          final tag = _readTag(lt + 2, end: true);
          if (tag == null) return;
          _tagStart = lt;
          _tagEnd = tag.end;
          _endTag(tag.name);
          pos = tag.end;
        } else if (c == 0x3E) {
          pos = lt + 3;
        } else {
          final end = src.indexOf('>', lt + 2);
          pos = end < 0 ? length : end + 1;
        }
        continue;
      }
      if (_isAlpha(next)) {
        final tag = _readTag(lt + 1, end: false);
        if (tag == null) return;
        _tagStart = lt;
        _tagEnd = tag.end;
        pos = tag.end;
        final rawText = _startTag(tag.name, tag.selfClosing, tag.attributes);
        if (rawText) {
          if (tag.name == 'plaintext') return;
          pos = _rawTextEnd(tag.name, pos);
        }
        continue;
      }
      // A literal `<`.
      _text();
      pos = lt + 1;
    }
  }

  void _text() {
    operations++;
    if (!_inForeign) _reconstruct();
  }

  int _commentEnd(int from) {
    if (src.startsWith('>', from)) return from + 1;
    if (src.startsWith('->', from)) return from + 2;
    var i = from;
    while (true) {
      final dash = src.indexOf('--', i);
      if (dash < 0) return src.length;
      if (src.startsWith('-->', dash)) return dash + 3;
      if (src.startsWith('--!>', dash)) return dash + 4;
      i = dash + 1;
    }
  }

  /// The position after the end tag closing raw-text element [name].
  int _rawTextEnd(String name, int from) {
    var i = from;
    while (true) {
      final lt = src.indexOf('</', i);
      if (lt < 0) return src.length;
      operations++;
      final start = lt + 2;
      final end = start + name.length;
      if (end <= src.length &&
          src.substring(start, end).toLowerCase() == name &&
          (end == src.length ||
              _isSpace(src.codeUnitAt(end)) ||
              src.codeUnitAt(end) == 0x2F ||
              src.codeUnitAt(end) == 0x3E)) {
        final close = src.indexOf('>', end);
        return close < 0 ? src.length : close + 1;
      }
      i = start;
    }
  }

  /// Reads a tag whose name starts at [from]; null at end of input.
  ({String name, int end, bool selfClosing, Map<String, String>? attributes})?
  _readTag(int from, {required bool end}) {
    final length = src.length;
    var i = from;
    while (i < length) {
      final c = src.codeUnitAt(i);
      if (_isSpace(c) || c == 0x2F || c == 0x3E) break;
      i++;
    }
    final name = src.substring(from, i).toLowerCase();
    Map<String, String>? attributes;
    var selfClosing = false;
    while (true) {
      while (i < length && _isSpace(src.codeUnitAt(i))) {
        i++;
      }
      if (i >= length) return null;
      var c = src.codeUnitAt(i);
      if (c == 0x3E) {
        return (
          name: name,
          end: i + 1,
          selfClosing: selfClosing,
          attributes: attributes,
        );
      }
      if (c == 0x2F) {
        i++;
        selfClosing = i < length && src.codeUnitAt(i) == 0x3E;
        continue;
      }
      selfClosing = false;
      // Attribute name (a leading `=` belongs to it).
      final nameStart = i;
      i++;
      while (i < length) {
        c = src.codeUnitAt(i);
        if (_isSpace(c) || c == 0x2F || c == 0x3E || c == 0x3D) break;
        i++;
      }
      final attrName = src.substring(nameStart, i).toLowerCase();
      while (i < length && _isSpace(src.codeUnitAt(i))) {
        i++;
      }
      var value = '';
      if (i < length && src.codeUnitAt(i) == 0x3D) {
        i++;
        while (i < length && _isSpace(src.codeUnitAt(i))) {
          i++;
        }
        if (i >= length) return null;
        c = src.codeUnitAt(i);
        if (c == 0x22 || c == 0x27) {
          final close = src.indexOf(String.fromCharCode(c), i + 1);
          if (close < 0) return null;
          value = src.substring(i + 1, close);
          i = close + 1;
        } else {
          final valueStart = i;
          while (i < length) {
            c = src.codeUnitAt(i);
            if (_isSpace(c) || c == 0x3E) break;
            i++;
          }
          value = src.substring(valueStart, i);
        }
      }
      if (!end) {
        if (_dataUriAttributes.contains(attrName) && _isDataUri(value)) {
          dataUriCharacters += value.length;
        }
        (attributes ??= <String, String>{}).putIfAbsent(attrName, () => value);
      }
    }
  }

  static bool _isDataUri(String value) {
    var i = 0;
    while (i < value.length && _isSpace(value.codeUnitAt(i))) {
      i++;
    }
    return value.length - i >= 5 &&
        value.substring(i, i + 5).toLowerCase() == 'data:';
  }
}
