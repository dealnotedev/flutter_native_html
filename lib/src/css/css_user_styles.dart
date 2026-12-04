import 'package:flutter/foundation.dart';
import 'package:html/dom.dart' as dom;

import '../config/html_render_config.dart';
import '../parsing/html_content_limit.dart';
import 'css_parser.dart';
import 'css_stylesheet.dart';

/// The host's styles: the user style sheet (`HtmlRenderConfig
/// .userStyleSheet`, the CSS cascade's user origin) and the custom styles
/// builder (`HtmlRenderConfig.customStylesBuilder`, declarations appended
/// to an element's `style` attribute). Internal.
///
/// Every [StyleResolver] of a message gets the same user styles (the
/// view's, the colour policy's, the insets', the page layout's), so their
/// decisions match the rendering. Each distinct sheet text is parsed once.
@internal
@immutable
class CssUserStyles {
  const CssUserStyles._({
    required this.sheet,
    this.customStyles,
    this.sheetLimit,
    this.onError,
  });

  /// No user styles.
  static final CssUserStyles none = CssUserStyles._(sheet: CssStylesheet.empty);

  /// The user styles of [config]: its parsed [HtmlRenderConfig
  /// .userStyleSheet] (under its own [HtmlRenderConfig.maxCssCharacters]
  /// and [HtmlRenderConfig.maxCssRules] limits) and its
  /// [HtmlRenderConfig.customStylesBuilder].
  static CssUserStyles of(HtmlRenderConfig config) {
    final text = config.userStyleSheet;
    final builder = config.customStylesBuilder;
    if ((text == null || text.trim().isEmpty) && builder == null) return none;
    final (sheet, limit) = text == null
        ? (CssStylesheet.empty, null)
        : parseSheet(
            text,
            maxCharacters: config.maxCssCharacters,
            maxRules: config.maxCssRules,
          );
    return CssUserStyles._(
      sheet: sheet,
      customStyles: builder,
      sheetLimit: limit,
      onError: config.onError,
    );
  }

  /// The user style sheet; empty when there is none or it was over a limit.
  final CssStylesheet sheet;

  /// The custom styles builder, if any.
  final HtmlCustomStylesBuilder? customStyles;

  /// Why the user style sheet was ignored: it was over the
  /// `maxCssCharacters` or `maxCssRules` limit. Null when it was not.
  final HtmlContentLimitException? sheetLimit;

  /// Where an exception of [customStyles] is reported, besides
  /// `FlutterError.reportError`.
  final HtmlRenderErrorCallback? onError;

  /// Whether there is nothing to apply.
  bool get isEmpty => sheet.isEmpty && customStyles == null;

  /// Parsed sheets in least recently used order (a map literal keeps
  /// insertion order).
  static final _parsed =
      <(String, int, int), (CssStylesheet, HtmlContentLimitException?)>{};

  /// The distinct sheets remembered; the least recently used is dropped.
  static const int _cachedSheets = 8;

  /// Parses [text] as a user style sheet, or returns the
  /// [HtmlContentLimitException] that made it ignored (with an empty sheet).
  /// Each distinct text and limits are parsed once.
  static (CssStylesheet, HtmlContentLimitException?) parseSheet(
    String text, {
    required int maxCharacters,
    required int maxRules,
  }) {
    final key = (text, maxCharacters, maxRules);
    final known = _parsed.remove(key);
    if (known != null) {
      _parsed[key] = known;
      return known;
    }
    final parsed = _parse(text, maxCharacters, maxRules);
    if (_parsed.length >= _cachedSheets) _parsed.remove(_parsed.keys.first);
    _parsed[key] = parsed;
    return parsed;
  }

  static (CssStylesheet, HtmlContentLimitException?) _parse(
    String text,
    int maxCharacters,
    int maxRules,
  ) {
    if (text.length > maxCharacters) {
      return (
        CssStylesheet.empty,
        HtmlContentLimitException(
          HtmlContentLimit.cssCharacters,
          observed: text.length,
          allowed: maxCharacters,
        ),
      );
    }
    final sheet = CssParser.parseStyleBlocks([
      (text, null),
    ], maxRules: maxRules);
    if (sheet.rules.length > maxRules) {
      return (
        CssStylesheet.empty,
        HtmlContentLimitException(
          HtmlContentLimit.cssRules,
          observed: sheet.rules.length,
          allowed: maxRules,
        ),
      );
    }
    return (sheet, null);
  }

  /// The declarations [customStyles] adds to [element], parsed like a
  /// `style` attribute: keys lower-cased (custom properties keep their
  /// case), a trailing `!important` honoured, invalid declarations dropped.
  /// An exception is reported and counts as none.
  CssDecls customDeclarationsFor(dom.Element element) {
    final builder = customStyles;
    if (builder == null) return CssDecls.empty;
    Map<String, String>? declared;
    try {
      declared = builder(element);
    } catch (error, stack) {
      _reportOnce(element, builder, error, stack);
      return CssDecls.empty;
    }
    if (declared == null || declared.isEmpty) return CssDecls.empty;
    final values = <String, String>{};
    final important = <String>{};
    final pending = <String, String>{};
    declared.forEach((property, value) {
      var name = property.trim();
      if (!name.startsWith('--')) name = name.toLowerCase();
      if (name.isEmpty) return;
      // Each declaration is parsed on its own, so a value cannot add
      // others (`red; display: none`): a `;`, `{` or `}` outside strings,
      // parentheses and escapes ends it, and such a value is dropped. One
      // inside them (`url(data:image/png;base64,…)`, a quoted family name)
      // is part of the value, as in a style attribute.
      if (_endsDeclaration(value)) return;
      final parsed = CssParser.parseInlineDeclarations('$name: $value');
      parsed.values.forEach((key, parsedValue) {
        values.remove(key);
        values[key] = parsedValue;
        if (parsed.important.contains(key)) {
          important.add(key);
        } else {
          important.remove(key);
        }
        if (parsed.pendingShorthands[key] case final shorthand?) {
          pending[key] = shorthand;
        } else {
          pending.remove(key);
        }
      });
    });
    if (values.isEmpty) return CssDecls.empty;
    return CssDecls(values, important, pending);
  }

  /// Whether [value] holds a `;`, `{` or `}` that would end its
  /// declaration: one outside strings (a line break ends a string, as in
  /// CSS), parentheses, brackets and escapes.
  static bool _endsDeclaration(String value) {
    var depth = 0;
    int? quote;
    for (var i = 0; i < value.length; i++) {
      final c = value.codeUnitAt(i);
      if (c == 0x5c) {
        // An escape: the next character is part of a name or string
        // (an escaped line break inside a string continues it).
        i++;
        continue;
      }
      if (quote != null) {
        if (c == quote || c == 0x0a || c == 0x0d || c == 0x0c) quote = null;
        continue;
      }
      switch (c) {
        case 0x22 || 0x27:
          quote = c;
        case 0x28 || 0x5b:
          depth++;
        case 0x29 || 0x5d:
          if (depth > 0) depth--;
        case 0x3b || 0x7b || 0x7d:
          if (depth == 0) return true;
      }
    }
    return false;
  }

  /// The builder last reported for a document (keyed by its top node): one
  /// builder failing on a document is reported once, though it fails for
  /// several elements and several resolvers ask.
  static final Expando<Object> _reported = Expando('custom styles errors');

  void _reportOnce(
    dom.Element element,
    HtmlCustomStylesBuilder builder,
    Object error,
    StackTrace stack,
  ) {
    dom.Node top = element;
    for (
      var parent = top.parentNode;
      parent != null;
      parent = parent.parentNode
    ) {
      top = parent;
    }
    if (identical(_reported[top], builder)) return;
    _reported[top] = builder;
    FlutterError.reportError(
      FlutterErrorDetails(
        exception: error,
        stack: stack,
        library: 'flutter_native_html',
        context: ErrorDescription('in HtmlRenderConfig.customStylesBuilder'),
      ),
    );
    final onError = this.onError;
    if (onError == null) return;
    try {
      onError(error, stack);
    } catch (callbackError, callbackStack) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: callbackError,
          stack: callbackStack,
          library: 'flutter_native_html',
          context: ErrorDescription('in HtmlRenderConfig.onError'),
        ),
      );
    }
  }
}
