import 'dart:collection';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show internal;
import 'package:flutter/widgets.dart';
import 'package:html/dom.dart' as dom;

import 'css_background_parser.dart';
import 'css_background_values.dart';
import 'css_declaration_expander.dart';
import 'css_declaration_mapper.dart';
import 'css_length.dart';
import 'css_parser.dart';
import 'css_property_registry.dart';
import 'css_selector.dart';
import 'css_stylesheet.dart';
import 'css_tokenizer.dart' show CssIdentToken;
import 'css_user_styles.dart';
import 'css_values.dart';
import 'css_variables.dart';
import '../accessibility/contrast_floor.dart';
import '../analysis/media_breakpoints.dart';
import 'bidi_direction.dart';
import '../config/html_color_transform.dart';
import 'email_color_transform.dart';
import 'html_style.dart';
import 'legacy_html_values.dart';
import 'text_decoration_values.dart';
import 'user_agent_styles.dart';

enum _BitmapBackdrop { visible, behindOpacityGroup }

/// Runs the CSS cascade for a single element.
///
/// Order (lowest priority first): inherited parent text properties → user-agent
/// defaults for the tag (`user_agent_styles.dart`) → normal declarations of
/// the user style sheet ([userStyles]) → presentational HTML attributes
/// (`align`, `bgcolor`, `<font>` …, each only on the elements the HTML
/// Rendering section maps it for) → author stylesheet rules (by
/// specificity) → inline `style=""` → the host's custom styles (appended to
/// the style attribute) → `!important` declarations in the same order →
/// `!important` declarations of the user style sheet.
class StyleResolver {
  StyleResolver({
    required this.stylesheet,
    required this.rootStyle,
    this.availableWidth = double.infinity,
    this.brightness = Brightness.light,
    this.canvasColor = const Color(0xffffffff),
    this.colorTransform,
    this.contrastFloor,
    this.colorStrategy = const HtmlOklabColorTransform(),
    this.paintsBackgroundImage,
    this.paintsElementBackgroundImage,
    this.honorsLightOnlyElements = true,
    this.linkColor,
    this.degradeOnMatchLimit = true,
    this.documentColorScheme,
    CssUserStyles? userStyles,
    CssMatchContext? matchContext,
    CssMediaEnvironment? media,
  }) : rootFontSize = rootStyle.resolvedFontSize,
       userStyles = userStyles ?? CssUserStyles.none,
       _matches = matchContext ?? CssMatchContext(),
       mediaEnvironment =
           (media ?? CssMediaEnvironment.fallback(availableWidth)).copyWith(
             width: availableWidth,
             colorScheme: brightness,
           );

  /// The host's styles: the user style sheet (the cascade's user origin)
  /// and the custom styles builder (declarations appended to an element's
  /// `style` attribute).
  final CssUserStyles userStyles;

  /// The document's `<meta name="color-scheme">` content, if any: the
  /// colour schemes of the root element when its own `color-scheme` is not
  /// set (see [colorSchemeFor]).
  final String? documentColorScheme;

  /// Whether an exhausted selector budget degrades the cascade (the
  /// default, see [matchLimitReached]) rather than throwing the
  /// [CssMatchLimitException]. An analysis that must not decide on partial
  /// styles (the dark-mode colour policy) asks for the exception.
  final bool degradeOnMatchLimit;

  /// The size of the `medium` font-size keyword, in logical px: Chrome's
  /// default font size.
  static const double mediumFontSize = 16;

  /// The smallest positive computed font size, in logical px.
  static const double minFontSize = 1;

  /// The largest computed font size, in logical px.
  static const double maxFontSize = 2000;

  final CssStylesheet stylesheet;
  final HtmlStyle rootStyle;
  final double rootFontSize;
  final Brightness brightness;
  final Color canvasColor;
  final EmailColorTransform? colorTransform;
  final HtmlContrastFloor? contrastFloor;

  /// The host's colour transform, also used outside adapted builds to keep
  /// host colours ([linkColor], auto-link colours) readable on a dark
  /// scheme's backgrounds.
  final HtmlColorTransform colorStrategy;

  /// Whether a background image URL paints (the image policy allows it).
  /// A blocked image leaves only the colours: they adapt like any
  /// background instead of being preserved as a light bitmap backdrop. Null
  /// assumes every image paints.
  final bool Function(String url)? paintsBackgroundImage;

  /// Like [paintsBackgroundImage], given the painting element and its
  /// computed style, so the image policy sees the same request as the box
  /// that paints it. Wins over [paintsBackgroundImage].
  final bool Function(String url, dom.Element element, HtmlStyle style)?
  paintsElementBackgroundImage;

  /// Whether an element inside an adapted message that declares
  /// `color-scheme: only light` (below the root) keeps its original colours
  /// (`HtmlLightOnlyPolicy`).
  final bool honorsLightOnlyElements;

  /// Whether [_backgrounds] includes the lightest gradient stop: the
  /// backdrop text is adapted against (adapted builds and their source
  /// presentation).
  late bool _gradientBackdrops = colorTransform != null;
  final CssMatchContext _matches;

  /// The user-agent colour of links (`a[href]`, `area[href]`), the host's
  /// `HtmlRenderConfig.linkColor`. Null selects a blue that stays readable
  /// on the link's background ([defaultLinkColorFor]). A `<body link>`
  /// colour and any author `color` win over it, as in a browser.
  final Color? linkColor;

  /// The environment `@media` rules are evaluated in: [availableWidth],
  /// [brightness] and the host's other media features.
  final CssMediaEnvironment mediaEnvironment;

  /// Whether a dark-scheme-only rule sets a theme property on [element]
  /// (see [CssStylesheet.hasDarkStylesFor]). False once the match budget
  /// is spent ([matchLimitReached]).
  bool hasDarkStylesFor(dom.Element element) {
    if (_matchLimit != null) return false;
    try {
      return stylesheet.hasDarkStylesFor(
        element,
        availableWidth,
        matchContext: _matches,
        environment: mediaEnvironment,
      );
    } on CssMatchLimitException catch (error) {
      _matchLimit = error;
      if (!degradeOnMatchLimit) rethrow;
      return false;
    }
  }

  /// The exception of the selector match budget, once a match exhausted
  /// it; null while the budget lasts.
  ///
  /// The resolver degrades instead of throwing: the elements matched before
  /// keep their stylesheet declarations, every later element gets its
  /// inline styles only, and no further selector is matched. The view
  /// reports it to `HtmlRenderConfig.onError`.
  CssMatchLimitException? get matchLimitReached =>
      _matchLimit ?? _source?.matchLimitReached;
  CssMatchLimitException? _matchLimit;

  /// Counters of the work this resolver did and saved, for benchmarks and
  /// tests.
  final StyleResolverStats stats = StyleResolverStats();

  HtmlStyle documentParentStyle(dom.Element body) {
    final inherited = rootStyle.inheritedOnly();
    final html = body.parent;
    return html == null ? inherited : resolve(html, inherited);
  }

  /// The width (logical px) the email is being laid out at. Used to evaluate
  /// width media queries so responsive emails adapt. Appearance is evaluated
  /// independently using [brightness].
  final double availableWidth;

  /// Author-stylesheet declarations for [element] at the current
  /// [availableWidth] (media queries resolved).
  ///
  /// Matching selectors is the expensive part of the cascade, so it is
  /// avoided where the result is known:
  /// - the declarations of an element are shared by every resolver of the
  ///   same stylesheet whose media environment selects the same `@media`
  ///   rules (the same breakpoint interval and colour scheme), so a
  ///   rebuild at another width inside the interval matches nothing;
  /// - siblings with the same tag and attributes and no `id` share one
  ///   match when no selector depends on position or content
  ///   ([CssStylesheet.dependsOnPositionOrContent]).
  CssDecls sheetDeclarationsFor(dom.Element element) =>
      _sheetCache[element] ??= _matchSheet(element, shared: true);

  CssDecls _matchSheet(dom.Element element, {required bool shared}) {
    if (stylesheet.isEmpty) return CssDecls.empty;
    final snapshot = shared ? _snapshot : null;
    final known = snapshot?.declarations[element];
    if (known != null) {
      stats.reusedCascades++;
      return known;
    }
    final shareKey = _shareKeyOf(element);
    if (shareKey != null) {
      final sibling = _siblingDeclarations[shareKey];
      if (sibling != null) {
        stats.sharedDeclarations++;
        snapshot?.declarations[element] = sibling;
        return sibling;
      }
    }
    // Past the budget, an element keeps its inline styles only.
    if (_matchLimit != null) return CssDecls.empty;
    // An earlier build of this cascade ran out of budget: the elements it
    // styled keep their rules (above) and the rest stay unstyled, so every
    // rebuild of the same message looks the same instead of styling a few
    // more elements each time.
    final exhausted = snapshot?.matchLimit;
    if (exhausted != null) {
      _matchLimit = exhausted;
      if (!degradeOnMatchLimit) throw exhausted;
      return CssDecls.empty;
    }
    final CssDecls declarations;
    try {
      stats.selectorMatches++;
      declarations = stylesheet.declarationsIn(
        element,
        mediaEnvironment,
        matchContext: _matches,
        matchesContainer: stylesheet.hasContainerQueries
            ? (query) => _matchesContainer(element.parent, query)
            : null,
      );
    } on CssMatchLimitException catch (error) {
      _matchLimit = error;
      if (!degradeOnMatchLimit) rethrow;
      snapshot?.matchLimit ??= error;
      return CssDecls.empty;
    }
    if (shareKey != null) _siblingDeclarations[shareKey] = declarations;
    snapshot?.declarations[element] = declarations;
    return declarations;
  }

  /// The cascade shared with the other resolvers of [stylesheet] in the
  /// same media interval; null for an unbounded width.
  late final _CascadeSnapshot? _snapshot = userStyles.sheet.hasContainerQueries
      ? null
      : _CascadeSnapshot.of(
          stylesheet,
          mediaEnvironment,
          brightness,
          emulated: _matches.emulatedRootAttributes.isNotEmpty,
        );

  final _containerGeometry = <dom.Element, _ContainerGeometry>{};

  bool _matchesContainer(dom.Element? parent, CssContainerQuery query) {
    if (parent == null) return false;
    var container = _geometryOf(parent).nearest;
    while (container != null) {
      if (query.name == null || container.names.contains(query.name)) {
        final width = container.width;
        return width != null &&
            query.widthCondition.matches(
              mediaEnvironment.copyWith(width: width),
            );
      }
      container = container.parent;
    }
    return false;
  }

  /// Normal block widths are determined by CSS without measuring descendants.
  /// Unresolved allocations in shrink-to-fit, flex, grid and table layouts
  /// have no definite width here.
  _ContainerGeometry _geometryOf(dom.Element element) {
    final cached = _containerGeometry[element];
    if (cached != null) return cached;
    final parent = element.parent;
    final containing = parent == null
        ? _ContainerGeometry(
            availableWidth.isFinite ? availableWidth : null,
            null,
          )
        : _geometryOf(parent);
    final declarations = computedDeclarationsFor(element);
    final type = CssValues.keyword(declarations['container-type'] ?? '');
    final isContainer = type == 'inline-size' || type == 'size';
    final display = CssValues.keyword(declarations['display'] ?? '');
    if (display == 'contents' || display == 'inline') {
      return _containerGeometry[element] = containing;
    }
    final viewport = mediaEnvironment;
    double? length(String key) {
      final value = declarations[key];
      return value == null
          ? null
          : CssLength.tryParse(value)?.resolve(
              fontSize: rootFontSize,
              rootFontSize: rootFontSize,
              percentBase: containing.width,
              viewportWidth: viewport.width,
              viewportHeight: viewport.height,
            );
    }

    final normalBlock = switch (display) {
      'inline-block' ||
      'inline-flex' ||
      'inline-grid' ||
      'table-cell' ||
      'table' ||
      'inline-table' => false,
      _ => containing.childrenFillWidth,
    };
    final margin = (length('margin-left') ?? 0) + (length('margin-right') ?? 0);
    final padding =
        (length('padding-left') ?? 0) + (length('padding-right') ?? 0);
    final border =
        (length('border-left-width') ?? 0) +
        (length('border-right-width') ?? 0);
    final edges = padding + border;
    final borderBox =
        CssValues.keyword(declarations['box-sizing'] ?? '') == 'border-box';
    final declared = length('width');
    final auto = normalBlock && containing.width != null
        ? containing.width! - margin - (borderBox ? 0 : edges)
        : null;
    final raw = declared ?? auto;
    final min = length('min-width') ?? 0.0;
    final max = math.max(min, length('max-width') ?? double.infinity);
    final width = raw == null || !raw.isFinite
        ? null
        : math.max(0.0, raw.clamp(min, max) - (borderBox ? edges : 0));
    final selected = isContainer
        ? _MatchedContainer(width, {
            for (final token in CssValues.words(
              declarations['container-name'] ?? '',
            ))
              if (token case CssIdentToken(:final value) when value != 'none')
                value,
          }, containing.nearest)
        : containing.nearest;
    return _containerGeometry[element] = _ContainerGeometry(
      width,
      selected,
      childrenFillWidth: !const {
        'flex',
        'inline-flex',
        'grid',
        'inline-grid',
        'table',
      }.contains(display),
    );
  }

  /// The key under which [element] shares its declarations and style with
  /// its siblings, or null when it must be matched on its own: it has an
  /// `id`, its direction depends on its text, or a selector depends on
  /// position or content.
  _ShareKey? _shareKeyOf(dom.Element element) {
    if (_shareKeys.containsKey(element)) return _shareKeys[element];
    _ShareKey? key;
    final parent = element.parent;
    final tag = (element.localName ?? '').toLowerCase();
    final attributes = element.attributes;
    if (parent != null &&
        !stylesheet.dependsOnPositionOrContent &&
        !userStyles.sheet.dependsOnPositionOrContent &&
        // Custom styles are the host's per element: an element with any
        // is styled on its own.
        _customFor(element).isEmpty &&
        !attributes.containsKey('id') &&
        !BidiDirection.dependsOnContent(element, tag)) {
      final buffer = StringBuffer();
      attributes.forEach((name, value) {
        buffer
          ..write(name)
          ..write('\u0000')
          ..write(value)
          ..write('\u0001');
      });
      key = (parent: parent, tag: tag, attributes: buffer.toString());
    }
    return _shareKeys[element] = key;
  }

  final _shareKeys = <dom.Element, _ShareKey?>{};
  final _siblingDeclarations = <_ShareKey, CssDecls>{};
  final _siblingStyles = <(_ShareKey, Object), _Resolved>{};

  final _sheetCache = <dom.Element, CssDecls>{};
  final _inlineCache = <dom.Element, CssDecls>{};
  final _declarationCache = <dom.Element, CssDecls>{};
  final _variables = <dom.Element, CssVariables>{};
  final _backgrounds = <dom.Element, Color>{};
  final _imageBackgrounds = <dom.Element, _BitmapBackdrop>{};
  final _sourceStyles = <dom.Element, HtmlStyle>{};

  /// The original presentation of this message: the same cascade without
  /// colour adaptation, on a white canvas, with black default text.
  StyleResolver get _sourceResolver => _source ??=
      StyleResolver(
          stylesheet: stylesheet,
          rootStyle: rootStyle.merge(HtmlStyle(color: _defaultInk)),
          availableWidth: availableWidth,
          brightness: brightness,
          linkColor: linkColor,
          degradeOnMatchLimit: degradeOnMatchLimit,
          documentColorScheme: documentColorScheme,
          userStyles: userStyles,
          matchContext: _matches,
          media: mediaEnvironment,
        )
        .._gradientBackdrops = true
        .._customCache = _customCache;
  StyleResolver? _source;

  /// The default text colour of the original presentation: black, told
  /// apart from an author's black so that default text takes the host's
  /// default colour ([rootStyle]) when adapted.
  static final Color _defaultInk = Color.from(
    alpha: 1,
    red: 0,
    green: 0,
    blue: 1e-9,
  );

  HtmlStyle _sourceStyleFor(dom.Element element) =>
      _sourceStyles.putIfAbsent(element, () {
        final inherited = element.parent == null
            ? _sourceResolver.rootStyle
            : _sourceStyleFor(element.parent!);
        return _sourceResolver.resolve(element, inherited.inheritedOnly());
      });

  CssDecls _inlineFor(dom.Element element) => _inlineCache.putIfAbsent(
    element,
    () => CssParser.parseInlineDeclarations(element.attributes['style'] ?? ''),
  );

  /// The declarations the host's custom styles builder adds to [element]
  /// (memoized; shared with the source and light resolvers).
  CssDecls _customFor(dom.Element element) {
    if (userStyles.customStyles == null) return CssDecls.empty;
    return _customCache[element] ??= userStyles.customDeclarationsFor(element);
  }

  var _customCache = HashMap<dom.Element, CssDecls>.identity();

  /// The user style sheet's cascaded declarations for [element].
  CssDecls _userFor(dom.Element element) {
    final sheet = userStyles.sheet;
    if (sheet.isEmpty) return CssDecls.empty;
    return _userCache[element] ??= () {
      if (_matchLimit != null) return CssDecls.empty;
      try {
        return sheet.declarationsIn(
          element,
          mediaEnvironment,
          matchContext: _matches,
          matchesContainer: sheet.hasContainerQueries
              ? (query) => _matchesContainer(element.parent, query)
              : null,
        );
      } on CssMatchLimitException catch (error) {
        _matchLimit = error;
        if (!degradeOnMatchLimit) rethrow;
        return CssDecls.empty;
      }
    }();
  }

  final _userCache = HashMap<dom.Element, CssDecls>.identity();

  /// The properties of each element whose cascaded value is a normal user
  /// declaration: the element's presentational hints win over them.
  final _userOnly = HashMap<dom.Element, Set<String>>.identity();

  CssDecls _cascade(dom.Element element) =>
      _declarationCache.putIfAbsent(element, () {
        final cascaded = _cascadeOrigins(
          sheetDeclarationsFor(element),
          _inlineFor(element),
          _customFor(element),
          _userFor(element),
        );
        if (cascaded.userOnly.isNotEmpty) {
          _userOnly[element] = cascaded.userOnly;
        }
        return cascaded.declarations;
      });

  /// The cascade of the author's [sheet], [inline] style and [custom]
  /// styles (appended to the inline style) with the [user] origin: normal
  /// user declarations below every author one, important ones above all;
  /// an author `revert` rolls back to the user value. Also returns the
  /// properties whose value is a normal user declaration.
  static ({CssDecls declarations, Set<String> userOnly}) _cascadeOrigins(
    CssDecls sheet,
    CssDecls inline,
    CssDecls custom,
    CssDecls user,
  ) {
    final values = <String, String>{};
    final pending = <String, String>{};
    final userOnly = <String>{};
    void put(String property, String value, CssDecls source) {
      values.remove(property);
      values[property] = value;
      if (source.pendingShorthands[property] case final shorthand?) {
        pending[property] = shorthand;
      } else {
        pending.remove(property);
      }
    }

    user.values.forEach((property, value) {
      if (user.important.contains(property)) return;
      put(property, value, user);
      userOnly.add(property);
    });
    for (final important in [false, true]) {
      for (final source in [sheet, inline, custom]) {
        for (final entry in source.values.entries) {
          if (source.important.contains(entry.key) != important) continue;
          // The style attribute is the last layer: `revert-layer` in it
          // rolls back to the stylesheet's value (or, with none, acts as
          // `revert`: to the user's).
          if (!identical(source, sheet) &&
              values.containsKey(entry.key) &&
              CssValues.wideKeyword(entry.value) == 'revert-layer') {
            continue;
          }
          put(entry.key, entry.value, source);
          userOnly.remove(entry.key);
        }
      }
    }
    if (!user.isEmpty) {
      // An author `revert` rolls back to the user origin.
      for (final property in values.keys.toList()) {
        if (userOnly.contains(property)) continue;
        final keyword = CssValues.wideKeyword(values[property]!);
        if (keyword != 'revert' && keyword != 'revert-layer') continue;
        final value = user.values[property];
        if (value == null || user.important.contains(property)) continue;
        put(property, value, user);
        userOnly.add(property);
      }
      // Important user declarations win over every author declaration.
      for (final property in user.important) {
        final value = user.values[property];
        if (value == null) continue;
        put(property, value, user);
        userOnly.remove(property);
      }
    }
    return (
      declarations: CssDecls(values, const {}, pending),
      userOnly: userOnly,
    );
  }

  CssVariables _variablesFor(dom.Element element) => _variables.putIfAbsent(
    element,
    () => CssVariables(
      Map.fromEntries(
        _cascade(element).values.entries.where((e) => e.key.startsWith('--')),
      ),
      element.parent == null ? null : _variablesFor(element.parent!),
      _matches.substitutionBudget,
    ),
  );

  /// Substitution is done after the cascade, against computed inherited tokens.
  ///
  /// Memoized per element (the declarations do not depend on the inherited
  /// style); the map is read-only.
  Map<String, String> computedDeclarationsFor(dom.Element element) =>
      _computedCache[element] ??= Map.unmodifiable(
        _substitute(_cascade(element), _variablesFor(element)),
      );

  final _computedCache = <dom.Element, Map<String, String>>{};

  /// The author-stylesheet declarations of [element] after `var()`
  /// substitution, without its inline style, cascaded with the user style
  /// sheet's. Used for the synthetic `<a>` of an auto-detected link, which
  /// is kept out of the shared cascade because it is not part of the
  /// document.
  Map<String, String> resolvedSheetDeclarationsFor(dom.Element element) {
    if (!_sheetCache.containsKey(element)) {
      _sheetCache[element] = _matchSheet(element, shared: false);
    }
    final sheet = sheetDeclarationsFor(element);
    final user = _userFor(element);
    return _substitute(
      user.isEmpty
          ? sheet
          : _cascadeOrigins(
              sheet,
              CssDecls.empty,
              CssDecls.empty,
              user,
            ).declarations,
      _variablesFor(element),
    );
  }

  Map<String, String> _substitute(
    CssDecls declarations,
    CssVariables variables,
  ) {
    final values = <String, String>{};
    for (final MapEntry(key: property, value: raw)
        in declarations.values.entries) {
      if (property.startsWith('--')) continue;
      final value = variables.resolve(raw);
      // Invalid at computed-value time: the property behaves as `unset`.
      if (value == null) {
        values[property] = 'unset';
        continue;
      }
      final shorthand = declarations.pendingShorthands[property];
      if (shorthand == null && identical(value, raw)) {
        // Nothing was substituted (resolve returns a value without `var(`
        // itself), and the parser accepted the declaration already.
        values[property] = value;
        continue;
      }
      // Elements sharing a custom-property scope receive the same substituted
      // value, so a universal `var()` rule is expanded and validated once per
      // document instead of once per element.
      final computed = _substitutedValues.putIfAbsent(
        (property, shorthand, value),
        () {
          final longhand = shorthand == null
              ? value
              : _expandedShorthands.putIfAbsent(
                  (shorthand, value),
                  () => CssDeclarationExpander.expand(shorthand, value),
                )?[property];
          if (longhand == null) return null;
          // Properties the renderer does not model pass through unchecked.
          return CssPropertyRegistry.lookup(property) == null ||
                  CssPropertyRegistry.isValidValue(property, longhand)
              ? longhand
              : null;
        },
      );
      // A substituted value that does not parse is invalid at computed-value
      // time: `unset`, not the user-agent or presentational value.
      values[property] = computed ?? 'unset';
    }
    return values;
  }

  final _substitutedValues = <(String, String?, String), String?>{};
  final _expandedShorthands = <(String, String), Map<String, String>?>{};

  String? colorSchemeFor(dom.Element element) {
    final own = computedDeclarationsFor(element)['color-scheme'];
    if (own != null && own != 'inherit' && own != 'unset') return own;
    // The meta stands for the root element's `color-scheme` (HTML).
    return element.parent == null
        ? documentColorScheme
        : colorSchemeFor(element.parent!);
  }

  /// Whether [element] opts out of the adaptation of a message that does
  /// not: its `color-scheme` is `only light`, declared below the root.
  bool _optsOutOfAdaptation(dom.Element element) {
    if (!honorsLightOnlyElements) return false;
    return _optOuts[element] ??= () {
      final own = computedDeclarationsFor(element)['color-scheme'];
      final parent = element.parent;
      if (own == null || own == 'inherit' || own == 'unset') {
        return parent != null && _optsOutOfAdaptation(parent);
      }
      // The root and body speak for the whole message: the colour policy
      // decides on them.
      if (parent == null || element.localName == 'body') return false;
      final tokens = own.toLowerCase().split(RegExp(r'\s+'));
      return tokens.contains('only') &&
          tokens.contains('light') &&
          !tokens.contains('dark');
    }();
  }

  final _optOuts = <dom.Element, bool>{};

  /// The same cascade in the light scheme without emulated client
  /// attributes, when the author has dark styles to tell apart: rules for
  /// `prefers-color-scheme: dark` or for a client's dark-mode markers.
  late final StyleResolver? _lightResolver =
      colorTransform != null &&
          (stylesheet.hasDarkOnlyRules(mediaEnvironment) ||
              userStyles.sheet.hasDarkOnlyRules(mediaEnvironment) ||
              (_matches.emulatedRootAttributes.isNotEmpty &&
                  _testsEmulatedAttributes(
                    stylesheet,
                    _matches.emulatedRootAttributes,
                  )))
      ? (StyleResolver(
          stylesheet: stylesheet,
          rootStyle: rootStyle,
          availableWidth: availableWidth,
          linkColor: linkColor,
          documentColorScheme: documentColorScheme,
          userStyles: userStyles,
          media: mediaEnvironment,
        ).._customCache = _customCache)
      : null;

  static final _attributeTests = Expando<bool>('client dark selectors');

  static bool _testsEmulatedAttributes(
    CssStylesheet stylesheet,
    Set<String> names,
  ) => _attributeTests[stylesheet] ??= stylesheet.rules.any(
    (rule) => rule.selector.testsAttribute(names),
  );

  /// Which colours of [element] are the author's dark styles: values its
  /// dark cascade gives that its light cascade does not. They are kept in
  /// an adapted message instead of being transformed again (text only while
  /// it stays readable). A colour inherited from an element whose colour is
  /// the author's dark colour is the author's too.
  ({bool color, bool background, bool borders}) _authorDark(
    dom.Element element,
  ) {
    const none = (color: false, background: false, borders: false);
    final light = _lightResolver;
    if (light == null) return none;
    return _authorDarkStyles[element] ??= () {
      final dark = computedDeclarationsFor(element);
      final original = light.computedDeclarationsFor(element);
      bool differs(bool Function(String property) test) {
        for (final property in {...dark.keys, ...original.keys}) {
          if (test(property) && dark[property] != original[property]) {
            return true;
          }
        }
        return false;
      }

      final declaresColor =
          dark.containsKey('color') || original.containsKey('color');
      final parent = element.parent;
      return (
        color: declaresColor
            ? dark['color'] != original['color'] ||
                  dark['text-decoration-color'] !=
                      original['text-decoration-color']
            : parent != null && _authorDark(parent).color,
        background: differs(
          (p) => p == 'background-color' || p == 'background-image',
        ),
        borders: differs(
          (p) =>
              (p.startsWith('border-') && p.endsWith('-color')) ||
              p == 'outline-color',
        ),
      );
    }();
  }

  final _authorDarkStyles =
      <dom.Element, ({bool color, bool background, bool borders})>{};

  /// [color] (a colour chosen for the original light presentation, such as
  /// a host link colour) made readable on [element]'s adapted background.
  Color readableColor(
    Color color,
    dom.Element? element, {
    double? fontSize,
    FontWeight? fontWeight,
  }) {
    if (_imageBackgrounds.containsKey(element)) return color;
    final background = _backgrounds[element] ?? canvasColor;
    final transform = colorTransform;
    final sourceBackground = transform == null
        ? background
        : _sourceBackdropOf(element);
    final resolved = transform != null
        ? transform.foreground(
            color,
            background,
            sourceBackground: sourceBackground,
          )
        : brightness == Brightness.dark
        ? colorStrategy.text(
            color,
            HtmlColorContext(
              canvas: canvasColor,
              sourceBackdrop: background,
              backdrop: background,
            ),
          )
        : color;
    final floor = contrastFloor;
    if (floor == null) return resolved;
    final size = fontSize ?? rootFontSize;
    final bold = (fontWeight?.value ?? 400) >= 700;
    return floor.apply(
      resolved,
      background,
      sourceColor: color,
      sourceBackground: sourceBackground,
      large: size >= 24 || (bold && size >= 18.66),
    );
  }

  Color defaultLinkColorFor(
    dom.Element? element, {
    bool autoDetected = false,
  }) => _linkColorOn(
    _backgrounds[element] ?? canvasColor,
    autoDetected: autoDetected,
  );

  static Color _linkColorOn(Color background, {bool autoDetected = false}) =>
      background.computeLuminance() < 0.18
      ? const Color(0xff8ab4f8)
      : autoDetected
      ? const Color(0xff1155cc)
      : const Color(0xff1a0dab);

  /// Whether [declarations] give [property] a value of the author origin:
  /// one that is not rolled back to the user agent by `revert` (or by a
  /// `revert-layer` with no lower layer left, see
  /// [CssStylesheet.declarationsIn]).
  static bool _declaresValue(Map<String, String> declarations, String name) {
    final value = declarations[name];
    if (value == null) return false;
    final keyword = CssValues.wideKeyword(value);
    return keyword != 'revert' && keyword != 'revert-layer';
  }

  /// [declarations] without the normal user declarations ([userOnly]) of
  /// properties [element]'s presentational [hints] set (a `<body link>`
  /// colour included): the hints belong to the author origin.
  Map<String, String> _withoutHinted(
    dom.Element element,
    String tag,
    Map<String, String> declarations,
    Set<String> userOnly,
    HtmlStyle hints,
  ) {
    final hinted = _hintedProperties(hints);
    if (userOnly.contains('color') &&
        UserAgentStyles.isLink(element, tag) &&
        _bodyLinkColor(element) != null) {
      hinted.add('color');
    }
    if (!userOnly.any(hinted.contains)) return declarations;
    return {
      for (final MapEntry(:key, :value) in declarations.entries)
        if (!userOnly.contains(key) || !hinted.contains(key)) key: value,
    };
  }

  /// The properties presentational [hints] set (see [_withoutReverted]).
  static Set<String> _hintedProperties(HtmlStyle hints) {
    final hinted = <String>{};
    if (identical(hints, HtmlStyle.empty)) return hinted;
    if (hints.borderSpacingH != null || hints.borderSpacingV != null) {
      hinted.add('border-spacing');
    }
    if (hints.backgroundColor != null) hinted.add('background-color');
    if (hints.backgroundImage != null) hinted.add('background-image');
    if (hints.color != null) hinted.add('color');
    if (hints.fontFamilies != null) hinted.add('font-family');
    if (hints.fontSize != null) hinted.add('font-size');
    if (hints.textAlign != null || hints.cellTextAlign != null) {
      hinted.add('text-align');
    }
    if (hints.verticalAlign != null) hinted.add('vertical-align');
    if (hints.float != null) hinted.add('float');
    if (hints.listStyleType != null) hinted.add('list-style-type');
    if (hints.width != null) hinted.add('width');
    if (hints.height != null) hinted.add('height');
    final margin = hints.margin;
    if (margin != null) {
      if (margin.top != null) hinted.add('margin-top');
      if (margin.right != null) hinted.add('margin-right');
      if (margin.bottom != null) hinted.add('margin-bottom');
      if (margin.left != null) hinted.add('margin-left');
    }
    final borders = hints.borders;
    if (borders != null) {
      for (final (side, edge) in [
        ('top', borders.top),
        ('right', borders.right),
        ('bottom', borders.bottom),
        ('left', borders.left),
      ]) {
        if (edge == null) continue;
        hinted.addAll([
          'border-$side-width',
          'border-$side-style',
          'border-$side-color',
        ]);
      }
    }
    return hinted;
  }

  /// The properties [declarations] roll back to the user-agent origin.
  static Set<String> _revertedProperties(Map<String, String> declarations) {
    Set<String>? reverted;
    declarations.forEach((property, value) {
      final keyword = CssValues.wideKeyword(value);
      if (keyword == 'revert' || keyword == 'revert-layer') {
        (reverted ??= {}).add(property);
      }
    });
    return reverted ?? const {};
  }

  /// [hints] without the presentational hints of the [reverted]
  /// properties.
  static HtmlStyle _withoutReverted(HtmlStyle hints, Set<String> reverted) {
    if (reverted.isEmpty || identical(hints, HtmlStyle.empty)) return hints;
    bool has(String property) => reverted.contains(property);
    bool any(Iterable<String> properties) => properties.any(has);
    const sides = ['top', 'right', 'bottom', 'left'];
    final margin = hints.margin;
    final borders = hints.borders;
    return HtmlStyle(
      borderSpacingH: has('border-spacing') ? null : hints.borderSpacingH,
      borderSpacingV: has('border-spacing') ? null : hints.borderSpacingV,
      backgroundColor: has('background-color') ? null : hints.backgroundColor,
      backgroundImage: has('background-image') ? null : hints.backgroundImage,
      color: has('color') ? null : hints.color,
      fontFamilies: has('font-family') ? null : hints.fontFamilies,
      fontSize: has('font-size') ? null : hints.fontSize,
      textAlign: has('text-align') ? null : hints.textAlign,
      legacyTextAlign: has('text-align') ? null : hints.legacyTextAlign,
      cellTextAlign: has('text-align') ? null : hints.cellTextAlign,
      verticalAlign: has('vertical-align') ? null : hints.verticalAlign,
      float: has('float') ? null : hints.float,
      listStyleType: has('list-style-type') ? null : hints.listStyleType,
      width: has('width') ? null : hints.width,
      height: has('height') ? null : hints.height,
      margin: margin == null || !any(sides.map((side) => 'margin-$side'))
          ? margin
          : CssEdges(
              top: has('margin-top') ? null : margin.top,
              right: has('margin-right') ? null : margin.right,
              bottom: has('margin-bottom') ? null : margin.bottom,
              left: has('margin-left') ? null : margin.left,
            ),
      borders:
          borders == null ||
              !any([
                for (final side in sides) ...[
                  'border-$side-width',
                  'border-$side-style',
                  'border-$side-color',
                ],
              ])
          ? borders
          : CssBorders(
              top: _revertSide(borders.top, 'top', reverted),
              right: _revertSide(borders.right, 'right', reverted),
              bottom: _revertSide(borders.bottom, 'bottom', reverted),
              left: _revertSide(borders.left, 'left', reverted),
            ),
    );
  }

  static CssBorderSide? _revertSide(
    CssBorderSide? side,
    String name,
    Set<String> reverted,
  ) =>
      side == null ||
          reverted.contains('border-$name-width') ||
          reverted.contains('border-$name-style')
      ? null
      : side;

  /// The quotation marks the user agent generates around [element]'s
  /// content (`q::before` / `q::after`), or null for elements without
  /// generated content and for a `<q>` whose author `quotes` is `none`.
  /// [childInherited] is the style the element's children inherit.
  (String, String)? quotesFor(dom.Element element, HtmlStyle childInherited) {
    final tag = (element.localName ?? '').toLowerCase();
    if (tag != 'q') return null;
    if (computedDeclarationsFor(element)['quotes']?.trim().toLowerCase() ==
        'none') {
      return null;
    }
    return UserAgentStyles.quotesFor(element, tag, childInherited.locale);
  }

  /// Per-instance memo of resolved styles: a few entries per element, each
  /// for one inherited style. A [StyleResolver] is created fresh per build
  /// at a fixed [availableWidth], so an element always resolves to the same
  /// style given the same inherited values. The table handler resolves the
  /// same cells repeatedly (column-width detectors re-walk each cell's
  /// subtree) and handlers derive inherited styles of their own, so an
  /// entry matches an identical inherited style or, for styles made by
  /// [HtmlStyle.inheritedOnly], one with equal values.
  final _cache = <dom.Element, List<_Resolved>>{};

  /// The entries kept per element; the oldest is dropped beyond it.
  static const int _entriesPerElement = 4;

  /// The computed font size of [element]'s parent (the root font size for
  /// the root).
  double parentFontSizeOf(dom.Element element) =>
      (_resolveParentStyle(element) ?? rootStyle).resolvedFontSize;

  HtmlStyle? _resolveParentStyle(dom.Element element) {
    final parent = element.parent;
    if (parent == null) return null;
    return _cache[parent]?.last.result ??
        resolve(
          parent,
          (_resolveParentStyle(parent) ?? rootStyle).inheritedOnly(),
        );
  }

  /// Computes the full style for [element] given its parent's [inherited]
  /// (inherited-only) style.
  ///
  /// Memoized per element and inherited values; siblings with the same
  /// tag, attributes and inherited style share one computation, as in a
  /// browser's style sharing (see [sheetDeclarationsFor] for when).
  HtmlStyle resolve(dom.Element element, HtmlStyle inherited) {
    // The public rendering root is body, but :root/html still supplies inherited
    // typography and tokens. Never mutate or reparent the prepared document.
    if (element.localName == 'body' && element.parent?.localName == 'html') {
      inherited = documentParentStyle(element).inheritedOnly();
    }
    final entries = _cache[element];
    Object? key;
    if (entries != null) {
      for (final entry in entries) {
        if (identical(entry.inherited, inherited)) {
          stats.cacheHits++;
          return _restore(element, entry);
        }
      }
      key = inherited.inheritedValueKey;
      if (key != null) {
        for (final entry in entries) {
          if (entry.key == key) {
            stats.cacheHits++;
            return _restore(element, entry);
          }
        }
      }
    } else {
      key = inherited.inheritedValueKey;
    }
    final shareKey = _shareKeyOf(element);
    final siblingKey = shareKey == null ? null : (shareKey, key ?? inherited);
    final shared = siblingKey == null ? null : _siblingStyles[siblingKey];
    final _Resolved entry;
    if (shared != null) {
      stats.sharedStyles++;
      entry = _Resolved(
        inherited,
        key,
        shared.result,
        shared.background,
        shared.bitmap,
      );
      _restore(element, entry);
    } else {
      stats.computedStyles++;
      final result = _compute(element, inherited);
      entry = _Resolved(
        inherited,
        key,
        result,
        _backgrounds[element]!,
        _imageBackgrounds[element],
      );
      if (siblingKey != null) _siblingStyles[siblingKey] = entry;
    }
    final list = _cache[element] ??= [];
    if (list.length >= _entriesPerElement) list.removeAt(0);
    list.add(entry);
    return entry.result;
  }

  /// Makes [entry]'s side tables current for [element] and returns its
  /// style.
  HtmlStyle _restore(dom.Element element, _Resolved entry) {
    _backgrounds[element] = entry.background;
    if (entry.bitmap == null) {
      _imageBackgrounds.remove(element);
    } else {
      _imageBackgrounds[element] = entry.bitmap!;
    }
    return entry.result;
  }

  HtmlStyle _compute(dom.Element element, HtmlStyle inherited) {
    final tag = (element.localName ?? '').toLowerCase();
    final parentFontSize = inherited.fontSize ?? rootFontSize;

    final sheet = sheetDeclarationsFor(element);
    final inline = _inlineFor(element);
    final ua = UserAgentStyles.of(
      element,
      tag,
      parentFontSize: parentFontSize,
      inherited: inherited,
      direction: _ownDirection(element, tag, inherited),
    );
    final parentCellAlignment = _parentCellAlignment(element, tag);
    var declarations = computedDeclarationsFor(element);
    final hints = _presentationalStyle(
      element,
      tag,
      parentFontSize,
      useCellAlign:
          !sheet.values.containsKey('text-align') &&
          !inline.values.containsKey('text-align') &&
          !_customFor(element).values.containsKey('text-align'),
    );
    final userOnly = _userOnly[element];
    if (userOnly != null) {
      // Presentational hints sit above the user's normal declarations.
      declarations = _withoutHinted(
        element,
        tag,
        declarations,
        userOnly,
        hints,
      );
    }
    // `revert` (and a `revert-layer` with no layer below to roll back to)
    // rolls a property back to the user-agent origin: presentational hints
    // belong to the author origin, so they are reverted too.
    final reverted = _revertedProperties(declarations);
    final presentational = _withoutReverted(hints, reverted);

    // Cascade: normal layers in source priority, then `!important` layers on top
    // (author-important then inline-important) so a responsive `!important`
    // override beats an inline desktop value.
    //
    // A parent cell's `align` acts like an inherited text-align — below the
    // element's own UA default — so an element that sets its own alignment
    // (e.g. `<center>`, whose UA is text-align:center) keeps it inside a
    // `<td align="left">` instead of being overridden by the cell.
    //
    // The `dir` and `lang` attributes act at the user-agent level
    // (`[dir=rtl] { direction: rtl }`), so author CSS overrides them.
    var base = inherited
        .merge(parentCellAlignment)
        .merge(_languageAndDirection(element, tag))
        .merge(ua)
        .merge(presentational);
    // The user-agent `:link` colour: below every author colour (a
    // `color:inherit` included) and above the inherited colour. It is part
    // of the base the author declarations map over, so `currentColor` and
    // the implicit border colour of a link resolve against it. Text inside
    // the link inherits it like any colour, so a `<font color>` or an
    // author colour inside the link wins.
    final link =
        UserAgentStyles.isLink(element, tag) &&
        !_declaresValue(declarations, 'color');
    final fixedLinkColor = link ? _bodyLinkColor(element) ?? linkColor : null;
    if (link) {
      base = base.merge(
        HtmlStyle(
          color:
              fixedLinkColor ??
              // Provisional: the link's own background is known only once
              // its declarations are mapped (see below).
              _linkColorOn(_backgrounds[element.parent] ?? canvasColor),
        ),
      );
    }
    // Compute related values together: line-height and letter-spacing depend
    // on the final font-size even when they originate in different layers.
    final viewportWidth = mediaEnvironment.width;
    final remBase = _remBaseIfUsed(element, declarations);
    HtmlStyle mapOver(HtmlStyle base) => base.merge(
      CssDeclarationMapper.map(
        declarations,
        parentFontSize: parentFontSize,
        rootFontSize: remBase,
        // `medium` is Chrome's default font size whatever the message's
        // base size: like a page that sets its root font size, the base
        // size does not move the keywords (`<font size>` uses the same
        // table).
        mediumFontSize: mediumFontSize,
        viewportWidth: viewportWidth.isFinite ? viewportWidth : null,
        viewportHeight: mediaEnvironment.height,
        colorScheme: () => _systemColorScheme(element),
        resolveParentStyle: () => _resolveParentStyle(element),
        elementFontSize: base.resolvedFontSize,
        inheritedFontFamilies: inherited.fontFamilies,
        inheritedColor: inherited.color,
        inheritedFontWeight: inherited.fontWeight,
        elementColor: base.color,
        baseBorders: base.borders,
      ),
    );
    var result = mapOver(base);
    if (link &&
        fixedLinkColor != null &&
        colorTransform == null &&
        brightness == Brightness.dark &&
        _bodyLinkColor(element) == null) {
      // The host's link colour is chosen for its light theme: on a dark
      // scheme's background it is made readable like any host colour.
      final own = result.backgroundColor ?? const Color(0x00000000);
      final backdrop = Color.alphaBlend(
        own,
        _backgrounds[element.parent] ?? canvasColor,
      );
      final readable = colorStrategy.text(
        fixedLinkColor,
        HtmlColorContext(
          canvas: canvasColor,
          sourceBackdrop: backdrop,
          backdrop: backdrop,
        ),
      );
      if (readable != fixedLinkColor) {
        base = base.merge(HtmlStyle(color: readable));
        result = mapOver(base);
      }
    }
    if (link && fixedLinkColor == null) {
      // A link drawn on a dark background of its own (a button) takes the
      // light link colour; one whose background is its own colour
      // (`background-color: currentColor`) keeps the colour it has.
      final own = result.backgroundColor;
      final settled = own == null || own.a == 0 || own == base.color
          ? base.color!
          : _linkColorOn(
              Color.alphaBlend(
                colorTransform?.surface(
                      own,
                      sourceBackdrop: _sourceBackdropOf(element.parent),
                      backdrop: _backgrounds[element.parent] ?? canvasColor,
                    ) ??
                    own,
                _backgrounds[element.parent] ?? canvasColor,
              ),
            );
      if (settled != base.color) {
        base = base.merge(HtmlStyle(color: settled));
        result = mapOver(base);
      }
    }
    // Keep font sizes where text layout works: Flutter cannot lay out a
    // paragraph with a placeholder below ~0.4px (nested <sup>, compounding
    // percentages) and huge sizes only waste layout. Zero stays zero: it
    // collapses lines on purpose.
    final fontSize = result.fontSize;
    if (fontSize != null &&
        fontSize > 0 &&
        (fontSize < minFontSize || fontSize > maxFontSize)) {
      result = result.merge(
        HtmlStyle(fontSize: fontSize.clamp(minFontSize, maxFontSize)),
      );
    }
    result = _textAfterCascade(
      element,
      result,
      inherited,
      declarations,
      remBase: remBase,
    );
    // Table padding has no used value in the collapsing border model. A
    // table element styled as a block still has ordinary box padding.
    if (result.borderCollapse == true &&
        result.padding != null &&
        (result.display == CssDisplay.table ||
            CssValues.displayKeyword(declarations['display'] ?? '') ==
                'inline-table')) {
      result = result.merge(const HtmlStyle(resets: {'padding'}));
    }
    // An opaque background of its own covers the bitmap behind it: a white
    // content panel inside a patterned `<td background>` (Constant Contact)
    // adapts like any other surface instead of staying light in dark mode.
    final inheritedBitmap = _imageBackgrounds[element.parent];
    final translucent = (result.opacity ?? 1) < 1;
    final images = _backgroundImagesOf(result, element: element);
    // An element that opts out keeps its original colours like a bitmap's
    // surroundings, on its original backdrop.
    final optedOut = colorTransform != null && _optsOutOfAdaptation(element);
    final bitmap = switch ((inheritedBitmap, translucent)) {
      _ when optedOut => _BitmapBackdrop.visible,
      (_BitmapBackdrop.behindOpacityGroup, _) ||
      (_BitmapBackdrop.visible, true) => _BitmapBackdrop.behindOpacityGroup,
      _ when images.bitmap => _BitmapBackdrop.visible,
      (_BitmapBackdrop.visible, false) when result.backgroundColor?.a != 1 =>
        _BitmapBackdrop.visible,
      _ => null,
    };
    if (bitmap == null) {
      _imageBackgrounds.remove(element);
    } else {
      _imageBackgrounds[element] = bitmap;
    }
    final hasImage = bitmap != null;
    final transform = colorTransform;
    final parentBackdrop = _backgrounds[element.parent] ?? canvasColor;
    if (transform != null && hasImage) {
      // Bitmap contrast is unknown. Preserve source colors across its backdrop.
      final source = _sourceStyleFor(element);
      result = result.merge(
        HtmlStyle(
          color: _painted(source.color),
          backgroundColor:
              source.backgroundColor ??
              (result.backgroundImage == null &&
                      !(optedOut && inheritedBitmap == null)
                  ? null
                  : _sourceResolver._backgrounds[element]),
          backgroundLayers: source.backgroundLayers,
          textDecorationColor: _painted(source.textDecorationColor),
          borders: source.borders,
        ),
      );
    }
    final authorDark = transform == null || hasImage
        ? (color: false, background: false, borders: false)
        : _authorDark(element);
    if (transform != null && !hasImage && !authorDark.background) {
      if (images.gradients.isNotEmpty) {
        // Gradient stops are known colours: adapted stop by stop.
        final layers = _sourceStyleFor(element).backgroundLayers;
        result = result.merge(
          HtmlStyle(
            backgroundLayers: transform.backgroundLayers(
              layers ?? result.backgroundLayers,
              sourceBackdrop: _sourceBackdropOf(element.parent),
              backdrop: parentBackdrop,
            ),
          ),
        );
      }
      final surface = result.backgroundColor;
      if (surface != null) {
        // Adapted from the author's colour over the original backdrop, so
        // `currentColor` and translucent fills are judged as painted.
        final source = _sourceStyleFor(element).backgroundColor ?? surface;
        result = result.merge(
          HtmlStyle(
            backgroundColor: transform.surface(
              source,
              sourceBackdrop: _sourceBackdropOf(element.parent),
              backdrop: parentBackdrop,
            ),
          ),
        );
      }
    }
    var background = Color.alphaBlend(
      result.backgroundColor ?? const Color(0x00000000),
      parentBackdrop,
    );
    if (_gradientBackdrops && !hasImage) {
      // Text over a gradient is adapted against its lightest stop: the
      // hardest one for light text.
      final gradients = _backgroundImagesOf(result).gradients;
      Color? lightest;
      for (final gradient in gradients) {
        for (final stop in gradient.colors) {
          final painted = Color.alphaBlend(stop, background);
          if (lightest == null ||
              painted.computeLuminance() > lightest.computeLuminance()) {
            lightest = painted;
          }
        }
      }
      if (lightest != null) background = lightest;
    }
    _backgrounds[element] = background;
    if (tag == 'hr') result = _ruleBorderColors(element, result, declarations);
    if (transform != null && !hasImage) {
      result = _adaptForeground(
        element,
        result,
        background,
        transform,
        authorColor: authorDark.color,
        authorBorders: authorDark.borders,
      );
    }
    final floor = contrastFloor;
    final foreground = result.color;
    if (floor != null && foreground != null && !hasImage) {
      final fontSize = result.fontSize ?? rootFontSize;
      final isBold = (result.fontWeight?.value ?? 0) >= FontWeight.w700.value;
      final isLarge = fontSize >= 24 || (isBold && fontSize >= 18.66);
      final source = transform == null ? null : _sourceStyleFor(element);
      final raised = floor.apply(
        foreground,
        background,
        sourceColor: source?.color ?? foreground,
        sourceBackground: transform == null
            ? background
            : _sourceBackdropOf(element),
        large: isLarge,
      );
      if (raised != foreground) result = result.merge(HtmlStyle(color: raised));
    }
    return result;
  }

  /// The dark-mode presentation of the image [element] (already resolved)
  /// in an adapted build under [treatment]: the plate painted behind it
  /// when it sat on a light surface that was darkened, and the share its
  /// pixels are dimmed by when it is a [photo]. Null when the image is shown
  /// as it is: not an adapted build, an opted-out image, or one whose
  /// surroundings kept their original colours.
  ({Color? backplate, double dimming})? darkImageFor(
    dom.Element element,
    HtmlDarkImageTreatment treatment, {
    required bool photo,
  }) {
    if (colorTransform == null || treatment.isNone) return null;
    final optOut = element.attributes[HtmlDarkImageTreatment.optOutAttribute]
        ?.trim()
        .toLowerCase();
    if (optOut == 'original' || optOut == 'none') return null;
    if (_imageBackgrounds.containsKey(element)) return null;
    final backdrop = _backgrounds[element] ?? canvasColor;
    final source = _sourceBackdropOf(element);
    final darkened =
        source.computeLuminance() > 0.4 && backdrop.computeLuminance() < 0.18;
    final backplate = darkened ? treatment.backplateColor : null;
    final dimming = photo ? treatment.photoDimming : 0.0;
    if (backplate == null && dimming == 0) return null;
    return (backplate: backplate, dimming: dimming);
  }

  /// The opaque colour behind [element]'s content as painted ([canvasColor]
  /// when it is unknown).
  Color backdropOf(dom.Element element) => _backgrounds[element] ?? canvasColor;

  /// The background images [style] paints: whether a bitmap (a URL image
  /// the policy lets paint) is among them, and its gradients.
  ({bool bitmap, List<CssGradient> gradients}) _backgroundImagesOf(
    HtmlStyle style, {
    dom.Element? element,
  }) {
    var images = style.backgroundLayers?.images;
    if (images == null) {
      final legacy = style.backgroundImage?.trim();
      if (legacy == null || legacy.isEmpty) {
        return (bitmap: false, gradients: const []);
      }
      if (legacy.toLowerCase().contains('gradient(')) {
        final component = CssValues.single(legacy);
        final image = component == null
            ? null
            : CssBackgroundParser.image(legacy, component);
        images = [image];
      } else {
        images = [CssUrlImage(legacy)];
      }
    }
    var bitmap = false;
    final gradients = <CssGradient>[];
    for (final image in images) {
      switch (image) {
        case CssUrlImage(:final url):
          final probe = paintsElementBackgroundImage;
          bitmap =
              bitmap ||
              (probe != null && element != null
                  ? probe(url, element, style)
                  : paintsBackgroundImage?.call(url) ?? true);
        case CssGradient():
          gradients.add(image);
        case null:
          break;
      }
    }
    return (bitmap: bitmap, gradients: gradients);
  }

  /// [color] as painted: the original presentation's default text colour
  /// is black.
  static Color? _painted(Color? color) =>
      color == _defaultInk ? const Color(0xff000000) : color;

  /// The composited background of [element] in the original (light)
  /// presentation: the source canvas when it is null.
  Color _sourceBackdropOf(dom.Element? element) {
    if (element == null) return EmailColorTransform.sourceCanvas;
    _sourceStyleFor(element);
    return _sourceResolver._backgrounds[element] ??
        EmailColorTransform.sourceCanvas;
  }

  /// [result] with its text, decoration, border and outline colours adapted
  /// from the author's colours over [background] (the element's adapted
  /// composited background).
  HtmlStyle _adaptForeground(
    dom.Element element,
    HtmlStyle result,
    Color background,
    EmailColorTransform transform, {
    bool authorColor = false,
    bool authorBorders = false,
  }) {
    final source = _sourceStyleFor(element);
    final sourceBackdrop = _sourceBackdropOf(element);
    final borderBackground = authorBorders ? background : sourceBackdrop;
    final fontSize = result.fontSize ?? rootFontSize;
    final bold = (result.fontWeight?.value ?? 400) >= 700;
    // WCAG large-scale text: 18pt, or 14pt bold.
    final large = fontSize >= 24 || (bold && fontSize >= 18.66);
    Color? text(Color? color) {
      if (color == null) return null;
      if (authorColor &&
          transform.foreground(
                color,
                background,
                sourceBackground: background,
                largeText: large,
              ) ==
              color) {
        // The author's dark colour, readable on the adapted surface.
        return color;
      }
      return transform.foreground(
        color,
        background,
        sourceBackground: sourceBackdrop,
        largeText: large,
      );
    }

    CssBorderSide? edge(CssBorderSide? side, CssBorderSide? original) =>
        side == null
        ? null
        : CssBorderSide(
            width: side.width,
            color: transform.border(
              original?.color ?? side.color,
              background,
              sourceBackground: borderBackground,
            ),
            style: side.style,
            hairline: side.hairline,
          );
    final borders = result.borders;
    final sourceBorders = source.borders;
    final outline = result.outline;
    final sourceColor = source.color ?? result.color;
    final defaultColor = rootStyle.color;
    final Color? color;
    if (sourceColor == _defaultInk &&
        defaultColor != null &&
        HtmlOklabColorTransform.contrast(
              const Color(0xff000000),
              sourceBackdrop,
            ) >=
            1.2) {
      // Default text: the host's default colour where it is readable on
      // the adapted surface. On a surface that stays light (an author dark
      // theme's light badge, a highlighted span) it is not: the text is
      // then the original black ink adapted like any author colour, which
      // keeps it dark there (passing the light surface as the text's
      // original backdrop would make readable text count as invisible).
      final host = HtmlOklabColorTransform.contrast(defaultColor, background);
      color = host >= 4.5
          ? transform.foreground(
              defaultColor,
              background,
              sourceBackground: background,
              largeText: large,
            )
          : transform.foreground(
              const Color(0xff000000),
              background,
              sourceBackground: sourceBackdrop,
              largeText: large,
            );
    } else {
      color = text(sourceColor);
    }
    return result.merge(
      HtmlStyle(
        color: color,
        textDecorationColor: result.textDecorationColor == null
            ? null
            : text(source.textDecorationColor ?? result.textDecorationColor),
        borders: borders == null
            ? null
            : CssBorders(
                top: edge(borders.top, sourceBorders?.top),
                right: edge(borders.right, sourceBorders?.right),
                bottom: edge(borders.bottom, sourceBorders?.bottom),
                left: edge(borders.left, sourceBorders?.left),
              ),
        // The outline is drawn outside the box, over the parent's backdrop.
        outline: outline == null || !outline.isVisible
            ? null
            : CssOutline(
                style: outline.style,
                width: outline.width,
                color: transform.border(
                  source.outline?.color ?? outline.color,
                  _backgrounds[element.parent] ?? canvasColor,
                  sourceBackground: _sourceBackdropOf(element.parent),
                ),
                offset: outline.offset,
              ),
      ),
    );
  }

  /// The user-agent borders of an `<hr>` are `currentColor` (`color: gray;
  /// border: 1px inset`): an author `color` recolours the sides whose colour
  /// neither the author nor the `color`/`noshade` attributes set.
  static HtmlStyle _ruleBorderColors(
    dom.Element element,
    HtmlStyle style,
    Map<String, String> declarations,
  ) {
    final borders = style.borders;
    final color = style.color;
    if (borders == null ||
        color == null ||
        element.attributes.containsKey('color') ||
        element.attributes.containsKey('noshade')) {
      return style;
    }
    CssBorderSide? recolor(CssBorderSide? side, String name) =>
        side == null ||
            side.color == color ||
            _declaresValue(declarations, 'border-$name-color')
        ? side
        : CssBorderSide(
            width: side.width,
            color: color,
            style: side.style,
            hairline: side.hairline,
          );
    final recolored = CssBorders(
      top: recolor(borders.top, 'top'),
      right: recolor(borders.right, 'right'),
      bottom: recolor(borders.bottom, 'bottom'),
      left: recolor(borders.left, 'left'),
    );
    return style.merge(HtmlStyle(borders: recolored));
  }

  /// [_remBaseFor] when one of [declarations] may use `rem`, else
  /// [rootFontSize] (unused then). The check is a cheap superset (any `rem`
  /// in the text, or an escape that could spell it), so an element without
  /// `rem` never resolves the root element's style.
  double _remBaseIfUsed(dom.Element element, Map<String, String> declarations) {
    for (final value in declarations.values) {
      if (_remText.hasMatch(value)) return _remBaseFor(element);
    }
    return rootFontSize;
  }

  static final _remText = RegExp(r'rem|\\', caseSensitive: false);

  /// What `rem` is relative to on [element]: the computed font size of the
  /// root (`html`) element. On the root element itself `rem` refers to the
  /// initial font size, [rootFontSize].
  double _remBaseFor(dom.Element element) {
    final root = _rootOf(element);
    if (identical(root, element)) return rootFontSize;
    return _rootElementFontSizes[root] ??= resolve(
      root,
      rootStyle.inheritedOnly(),
    ).resolvedFontSize;
  }

  final _rootElementFontSizes = <dom.Element, double>{};

  /// The topmost ancestor of [element] (itself when it has no parent),
  /// memoized along the path so a deep tree is walked once.
  dom.Element _rootOf(dom.Element element) {
    final path = <dom.Element>[];
    dom.Element current = element;
    dom.Element root;
    while (true) {
      final known = _roots[current];
      if (known != null) {
        root = known;
        break;
      }
      path.add(current);
      final parent = current.parent;
      if (parent == null) {
        root = current;
        break;
      }
      current = parent;
    }
    for (final visited in path) {
      _roots[visited] = root;
    }
    return root;
  }

  final _roots = <dom.Element, dom.Element>{};

  /// [element]'s direction for the logical edges of its user-agent style:
  /// its author `direction`, else its `dir` attribute, else the inherited
  /// direction.
  TextDirection _ownDirection(
    dom.Element element,
    String tag,
    HtmlStyle inherited,
  ) {
    switch (computedDeclarationsFor(element)['direction']?.toLowerCase()) {
      case 'rtl':
        return TextDirection.rtl;
      case 'ltr':
        return TextDirection.ltr;
    }
    return BidiDirection.of(element, tag) ??
        inherited.textDirection ??
        TextDirection.ltr;
  }

  /// The scheme the system colours of [element] use: dark only when the
  /// view is dark and the element's `color-scheme` allows dark.
  Brightness _systemColorScheme(dom.Element element) {
    if (brightness != Brightness.dark) return Brightness.light;
    final scheme = colorSchemeFor(element)?.toLowerCase() ?? '';
    return scheme.contains('dark') ? Brightness.dark : Brightness.light;
  }

  /// The `dir` and `lang` attributes of [element]: its direction (`dir=auto`
  /// and `<bdi>` resolved from the first strong character of the text) and
  /// its language (`lang=""` declares it unknown).
  HtmlStyle _languageAndDirection(dom.Element element, String tag) {
    final lang = BidiDirection.langAttribute(element);
    final direction = BidiDirection.of(element, tag);
    if (lang == null && direction == null) return HtmlStyle.empty;
    final locale = lang == null ? null : BidiDirection.localeOf(lang);
    return HtmlStyle(
      textDirection: direction,
      locale: locale,
      resets: lang != null && locale == null ? const {'lang'} : const {},
    );
  }

  /// Applies the computed values the declaration mapper leaves to the
  /// cascade: the element's own text decoration (the shorthand and its
  /// longhands, in cascade order), `unicode-bidi`, the logical `text-align`
  /// values (`start`, `end`, `match-parent`) resolved against the element's
  /// direction, the `-webkit-` alignments, and the end of decoration
  /// propagation at inline-blocks, floats and absolutely positioned boxes.
  HtmlStyle _textAfterCascade(
    dom.Element element,
    HtmlStyle style,
    HtmlStyle inherited,
    Map<String, String> declarations, {
    required double remBase,
  }) {
    var result = style;
    final viewportWidth = mediaEnvironment.width;
    final decoration = DeclaredTextDecoration.from(
      declarations,
      fontSize: result.resolvedFontSize,
      rootFontSize: remBase,
      viewportWidth: viewportWidth.isFinite ? viewportWidth : null,
      viewportHeight: mediaEnvironment.height,
    );
    if (decoration != null) {
      // A declared `currentcolor` or `auto` replaces a user-agent value
      // (`abbr[title]` is dotted until `text-decoration: underline`).
      result = result.merge(
        HtmlStyle(
          resets: {
            if (decoration.colorDeclared && decoration.color == null)
              'text-decoration-color',
            if (decoration.thicknessDeclared && decoration.thickness == null)
              'text-decoration-thickness',
            if (decoration.offsetDeclared && decoration.underlineOffset == null)
              'text-underline-offset',
            if (decoration.styleDeclared && decoration.style == null)
              'text-decoration-style',
          },
          textDecoration: decoration.line,
          textDecorationStyle: decoration.style,
          textDecorationColor: decoration.color,
          textDecorationThickness: decoration.thickness,
          textUnderlineOffset: decoration.underlineOffset,
        ),
      );
    }
    final bidi = _unicodeBidi(declarations['unicode-bidi']);
    if (bidi != null) result = result.merge(HtmlStyle(unicodeBidi: bidi));

    final direction = result.textDirection ?? TextDirection.ltr;
    TextAlign physical(TextAlign logical) =>
        (logical == TextAlign.start) == (direction == TextDirection.ltr)
        ? TextAlign.left
        : TextAlign.right;
    final declaredAlign = declarations['text-align']?.trim().toLowerCase();
    switch (declaredAlign) {
      case 'match-parent':
        // The parent's alignment, with start/end resolved in the parent.
        result = result.merge(
          HtmlStyle(
            textAlign: inherited.textAlign ?? _startOf(inherited),
            logicalTextAlign: null,
          ),
        );
      case '-webkit-left' || '-webkit-right' || '-webkit-center':
        // Also aligns block children, like the HTML `align` attribute.
        result = result.merge(
          HtmlStyle(
            textAlign: switch (declaredAlign) {
              '-webkit-left' => TextAlign.left,
              '-webkit-right' => TextAlign.right,
              _ => TextAlign.center,
            },
            legacyTextAlign: true,
          ),
        );
      default:
        final align = result.textAlign;
        final logical = align == TextAlign.start || align == TextAlign.end
            ? align!
            : result.logicalTextAlign;
        if (logical != null) {
          result = result.merge(
            HtmlStyle(textAlign: physical(logical), logicalTextAlign: logical),
          );
        }
    }

    // Decorations of ancestors do not reach the content of an atomic inline
    // or an out-of-flow box (CSS Text Decoration 3 §2.1).
    final position = declarations['position']?.trim().toLowerCase();
    if (result.propagatedDecorations != null &&
        (result.display == CssDisplay.inlineBlock ||
            result.float != null ||
            position == 'absolute' ||
            position == 'fixed')) {
      result = result.merge(const HtmlStyle(resets: {'text-decoration'}));
    }
    return result;
  }

  /// The physical side `start` means in a box with [style]'s direction.
  static TextAlign _startOf(HtmlStyle style) =>
      style.textDirection == TextDirection.rtl
      ? TextAlign.right
      : TextAlign.left;

  static CssUnicodeBidi? _unicodeBidi(String? value) =>
      switch (value?.trim().toLowerCase()) {
        'normal' => CssUnicodeBidi.normal,
        'embed' => CssUnicodeBidi.embed,
        'isolate' => CssUnicodeBidi.isolate,
        'bidi-override' => CssUnicodeBidi.bidiOverride,
        'isolate-override' => CssUnicodeBidi.isolateOverride,
        'plaintext' => CssUnicodeBidi.plaintext,
        _ => null,
      };

  /// The `<body link>` colour: a presentational hint for the colour of
  /// `:link` elements (the author origin, below every author rule). The
  /// `vlink` and `alink` colours apply to visited and active links, which a
  /// message never has.
  Color? _bodyLinkColor(dom.Element element) {
    if (_bodyLink case final known?) return known.$1;
    dom.Element? body;
    for (dom.Element? e = element; e != null; e = e.parent) {
      if ((e.localName ?? '').toLowerCase() == 'body') {
        body = e;
        break;
      }
    }
    final color = LegacyHtmlValues.color(body?.attributes['link']);
    _bodyLink = (color,);
    return color;
  }

  (Color?,)? _bodyLink;

  /// A td/th `align` presentation hint applies to an immediate block child's
  /// box placement and text (e.g. `<td align=center><h3>...</h3>`). Keep box
  /// placement separate so the child's CSS text-align can override its text
  /// without moving its box. Keep tables out: TableHandler places them, and
  /// inheriting this value would incorrectly center a nested data table's cells.
  HtmlStyle _parentCellAlignment(dom.Element element, String tag) {
    if (tag == 'table') return HtmlStyle.empty;
    final parent = element.parent;
    final parentTag = (parent?.localName ?? '').toLowerCase();
    if (parentTag != 'td' && parentTag != 'th') return HtmlStyle.empty;
    // Author CSS on the cell already participates in normal inheritance.
    // Reapplying its lower-priority HTML hint to the child would override it.
    if (sheetDeclarationsFor(parent!).values.containsKey('text-align') ||
        _customFor(parent).values.containsKey('text-align') ||
        (_inlineCache[parent] ??
                CssParser.parseInlineDeclarations(
                  parent.attributes['style'] ?? '',
                ))
            .values
            .containsKey('text-align')) {
      return HtmlStyle.empty;
    }
    final align = (parent.attributes['align'] ?? '').toLowerCase();
    final value = switch (align) {
      'left' => TextAlign.left,
      'right' => TextAlign.right,
      'center' => TextAlign.center,
      'middle' => TextAlign.center,
      'justify' => TextAlign.justify,
      _ => null,
    };
    return value == null
        ? HtmlStyle.empty
        : HtmlStyle(textAlign: value, blockAlign: value, legacyTextAlign: true);
  }

  // --- Presentational HTML attributes ---

  /// Elements whose `bgcolor` maps to `background-color`.
  static const _bgcolorTags = {
    'body',
    'table',
    'thead',
    'tbody',
    'tfoot',
    'tr',
    'td',
    'th',
    'col',
    'colgroup',
    'marquee',
  };

  /// Table elements whose `width`/`height` the table layout reads.
  static const _tableSizedTags = {
    'table',
    'thead',
    'tbody',
    'tfoot',
    'tr',
    'td',
    'th',
    'col',
    'colgroup',
  };

  /// Replaced elements whose `width`/`height` map to the dimension
  /// properties.
  static const _replacedSizedTags = {
    'img',
    'video',
    'canvas',
    'iframe',
    'embed',
    'object',
    'marquee',
  };

  /// Elements whose `align` floats them or aligns them vertically instead
  /// of setting `text-align`.
  static const _replacedAlignTags = {
    'img',
    'object',
    'embed',
    'iframe',
    'input',
    'applet',
  };

  /// The presentational hints of [element]'s attributes (HTML Rendering
  /// §15.3), each on the elements that support it. Attributes of other
  /// elements are ignored, as in a browser (`<div bgcolor>`, `<p width>`).
  HtmlStyle _presentationalStyle(
    dom.Element element,
    String tag,
    double parentFontSize, {
    required bool useCellAlign,
  }) {
    final attrs = element.attributes;
    if (attrs.isEmpty) return HtmlStyle.empty;
    Color? backgroundColor;
    String? backgroundImage;
    Color? color;
    List<String>? fontFamilies;
    double? fontSize;
    TextAlign? textAlign;
    TextAlign? cellTextAlign;
    String? verticalAlign;
    String? float;
    CssLength? width;
    CssLength? height;
    CssEdges? margin;
    CssBorders? borders;

    // `align` on most elements maps to text-align; but on <table> it positions
    // the table box itself (handled separately) and must NOT become a text-align
    // that would inherit into and centre the cells' text. On replaced
    // elements it floats or aligns vertically; on <hr> it sets the margins.
    // On <caption> it only sets caption-side (read by the table layout).
    final align = tag == 'table' || tag == 'hr' || tag == 'caption'
        ? null
        : attrs['align'];
    if (align != null && _replacedAlignTags.contains(tag)) {
      // Chrome's mapping (HTMLElement::ApplyAlignmentAttributeToStyle).
      switch (align.trim().toLowerCase()) {
        case 'left':
          float = 'left';
          verticalAlign = 'top';
        case 'right':
          float = 'right';
          verticalAlign = 'top';
        case 'top':
          verticalAlign = 'top';
        case 'texttop':
          verticalAlign = 'text-top';
        // `middle` is `-webkit-baseline-middle` (the box's middle on the
        // baseline); the closest alignment rendered is `middle`.
        case 'middle' || 'center' || 'absmiddle' || 'abscenter':
          verticalAlign = 'middle';
        case 'absbottom':
          verticalAlign = 'bottom';
        case 'bottom' || 'baseline':
          verticalAlign = 'baseline';
      }
    } else if (align != null) {
      final value = switch (align.toLowerCase()) {
        'left' => TextAlign.left,
        'right' => TextAlign.right,
        'center' => TextAlign.center,
        'middle' => TextAlign.center,
        'justify' => TextAlign.justify,
        _ => null,
      };
      if ((tag == 'td' || tag == 'th') && useCellAlign) {
        cellTextAlign = value;
      } else {
        textAlign = value;
      }
    }

    final valign = attrs['valign'];
    if (valign != null &&
        const {
          'td',
          'th',
          'tr',
          'thead',
          'tbody',
          'tfoot',
          'col',
          'colgroup',
        }.contains(tag)) {
      verticalAlign = valign.toLowerCase();
    }

    if (_bgcolorTags.contains(tag)) {
      backgroundColor = LegacyHtmlValues.color(attrs['bgcolor']);
    }
    if (tag == 'body' || tag == 'table' || tag == 'td' || tag == 'th') {
      backgroundImage = attrs['background'];
    }
    if (tag == 'body') color = LegacyHtmlValues.color(attrs['text']);

    // `ul[type]`, `li[type]` (disc, circle, square, none; any case) and
    // `ol[type]`, `li[type]` (1, a, A, i, I; exact case).
    String? listStyleType;
    if (tag == 'ul' || tag == 'ol' || tag == 'li') {
      final type = attrs['type']?.trim();
      if (type != null) {
        listStyleType = switch (type) {
          '1' when tag != 'ul' => 'decimal',
          'a' when tag != 'ul' => 'lower-alpha',
          'A' when tag != 'ul' => 'upper-alpha',
          'i' when tag != 'ul' => 'lower-roman',
          'I' when tag != 'ul' => 'upper-roman',
          _ when tag != 'ol' => switch (type.toLowerCase()) {
            final keyword
                when keyword == 'disc' ||
                    keyword == 'circle' ||
                    keyword == 'square' ||
                    keyword == 'none' =>
              keyword,
            _ => null,
          },
          _ => null,
        };
      }
    }

    if (tag == 'font') {
      color = LegacyHtmlValues.color(attrs['color']);
      final face = attrs['face'];
      if (face != null) {
        final families = face
            .split(',')
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList();
        if (families.isNotEmpty) fontFamilies = families;
      }
      final keyword = LegacyHtmlValues.fontSizeKeyword(attrs['size']);
      if (keyword != null) {
        fontSize = LegacyHtmlValues.fontSizeKeywordPx(keyword);
      }
    }

    if (_tableSizedTags.contains(tag)) {
      final widthAttr = attrs['width'];
      if (widthAttr != null) width = _dimensionAttr(widthAttr);
      final heightAttr = attrs['height'];
      if (heightAttr != null) height = _dimensionAttr(heightAttr);
    } else if (_replacedSizedTags.contains(tag)) {
      width = LegacyHtmlValues.dimension(attrs['width']);
      height = LegacyHtmlValues.dimension(attrs['height']);
    }

    if (tag == 'img') {
      // `hspace`/`vspace` map to the horizontal and vertical margins.
      final h = LegacyHtmlValues.dimension(attrs['hspace']);
      final v = LegacyHtmlValues.dimension(attrs['vspace']);
      if (h != null || v != null) {
        margin = CssEdges(top: v, right: h, bottom: v, left: h);
      }
    }

    final borderAttr = attrs['border'];
    if (borderAttr != null && (tag == 'table' || tag == 'img')) {
      final w = double.tryParse(borderAttr);
      if (w != null && w > 0) {
        final side = CssBorderSide(width: w, color: const Color(0xFF808080));
        borders = CssBorders(top: side, right: side, bottom: side, left: side);
      }
    }

    if (tag == 'hr') {
      final hr = _ruleHints(attrs);
      margin = hr.margin;
      width = hr.width;
      height = hr.height;
      borders = hr.borders;
      backgroundColor = hr.background;
    }

    // `cellspacing` is a presentational hint for border-spacing, so any author
    // `border-spacing` (a stylesheet `table{border-spacing:0}` included)
    // overrides it. Negative hints clamp to 0 (Flutter insets assert on them).
    double? spacing;
    if (tag == 'table') {
      final raw = _leadingNumber.firstMatch(attrs['cellspacing'] ?? '');
      final value = raw == null ? null : double.tryParse(raw.group(1)!);
      if (value != null && value.isFinite) spacing = value < 0 ? 0 : value;
    }

    return HtmlStyle(
      borderSpacingH: spacing,
      borderSpacingV: spacing,
      backgroundColor: backgroundColor,
      backgroundImage: backgroundImage,
      color: color,
      fontFamilies: fontFamilies,
      fontSize: fontSize,
      textAlign: textAlign,
      legacyTextAlign: textAlign != null ? true : null,
      cellTextAlign: cellTextAlign,
      verticalAlign: verticalAlign,
      float: float,
      width: width,
      height: height,
      margin: margin,
      borders: borders,
      listStyleType: listStyleType,
    );
  }

  /// The `<hr>` hints (HTML Rendering §15.3.11): `align` sets the auto
  /// margins, `width` the width (`0` is 1px, as in Chrome); `color` and
  /// `noshade` make the rule solid (a colour or gray), and `size` then
  /// sets the border widths to half of it; without them `size` sets the
  /// height between the two 1px borders (`size=1` drops the bottom one).
  static ({
    CssEdges? margin,
    CssLength? width,
    CssLength? height,
    CssBorders? borders,
    Color? background,
  })
  _ruleHints(Map<Object, String> attrs) {
    CssEdges? margin;
    switch (attrs['align']?.trim().toLowerCase()) {
      case 'left':
        margin = const CssEdges(left: CssLength.zero, right: CssLength.auto);
      case 'right':
        margin = const CssEdges(left: CssLength.auto, right: CssLength.zero);
      case 'center':
        margin = const CssEdges(left: CssLength.auto, right: CssLength.auto);
    }
    final widthAttr = attrs['width'];
    final width = widthAttr?.trim() == '0'
        ? const CssLength(1, CssLengthUnit.px)
        : LegacyHtmlValues.dimension(widthAttr);
    final colorAttr = attrs['color'];
    final color = LegacyHtmlValues.color(colorAttr);
    final solid = colorAttr != null || attrs.containsKey('noshade');
    final size = LegacyHtmlValues.nonNegativeInteger(attrs['size']);
    CssBorders? borders;
    CssLength? height;
    Color? background;
    // Chrome (HTMLHRElement): `color` and `noshade` make the 1px borders
    // solid and paint the content area too (`noshade` alone in dark gray),
    // so a sized rule is one solid bar; `size` sets the height between the
    // borders (`size - 2`), and `size=1` (or 0) drops the bottom border.
    final paint = solid ? color ?? const Color(0xff808080) : null;
    if (paint != null) {
      final side = CssBorderSide(width: 1, color: paint);
      borders = CssBorders(
        top: side,
        right: side,
        bottom: size != null && size <= 1
            ? CssBorderSide(width: 0, color: paint)
            : side,
        left: side,
      );
      background = paint;
    } else if (size != null && size <= 1) {
      borders = const CssBorders(
        bottom: CssBorderSide(width: 0, color: Color(0xff808080)),
      );
    }
    if (size != null && size > 1) {
      height = CssLength(size - 2.0, CssLengthUnit.px);
    }
    return (
      margin: margin,
      width: width,
      height: height,
      borders: borders,
      background: background,
    );
  }

  static final RegExp _leadingNumber = RegExp(r'^\s*(-?\d+(?:\.\d+)?)');

  /// A table element's `width`/`height` attribute, parsed by the HTML
  /// rules for dimension values as browsers do: the leading number, as a
  /// percentage when a `%` follows it, else px. Whatever follows the number
  /// is ignored (`"300 px"` and `"24px"` are 300 and 24px, `"3cm"` is 3px,
  /// `"50vw"` 50px); a value without a leading number (`auto`) is no hint.
  static CssLength? _dimensionAttr(String raw) =>
      LegacyHtmlValues.dimension(raw);
}

/// Counters of a [StyleResolver]'s work, for benchmarks and tests.
class StyleResolverStats {
  /// Elements whose selectors were matched against the stylesheet.
  int selectorMatches = 0;

  /// Elements whose declarations came from another resolver of the same
  /// stylesheet in the same media interval.
  int reusedCascades = 0;

  /// Elements whose declarations were shared with a sibling.
  int sharedDeclarations = 0;

  /// Styles computed by the cascade.
  int computedStyles = 0;

  /// Styles shared with a sibling instead of computed.
  int sharedStyles = 0;

  /// [StyleResolver.resolve] calls answered from the memo.
  int cacheHits = 0;

  @override
  String toString() =>
      'StyleResolverStats(selectorMatches: $selectorMatches, '
      'reusedCascades: $reusedCascades, '
      'sharedDeclarations: $sharedDeclarations, '
      'computedStyles: $computedStyles, sharedStyles: $sharedStyles, '
      'cacheHits: $cacheHits)';
}

/// What siblings sharing a style have in common: the parent, the tag and
/// every attribute (`style` and `class` included).
typedef _ShareKey = ({dom.Element parent, String tag, String attributes});

/// One memoized [StyleResolver.resolve] result and its side tables.
final class _Resolved {
  _Resolved(
    this.inherited,
    this.key,
    this.result,
    this.background,
    this.bitmap,
  );

  final HtmlStyle inherited;

  /// [HtmlStyle.inheritedValueKey] of [inherited], if it has one.
  final Object? key;
  final HtmlStyle result;
  final Color background;
  final _BitmapBackdrop? bitmap;
}

/// The author declarations of the elements of one document in one media
/// interval, shared by every resolver of its stylesheet whose environment
/// selects the same `@media` rules ([HtmlMediaBreakpoints.signature]) in
/// the same colour scheme. A rebuild at another width inside a breakpoint
/// interval reuses the whole cascade instead of matching selectors again.
final class _CascadeSnapshot {
  _CascadeSnapshot({
    this.emulated = false,
    HashMap<dom.Element, CssDecls>? declarations,
  }) : declarations = declarations ?? HashMap<dom.Element, CssDecls>.identity();

  /// Whether the cascade sees emulated client attributes
  /// ([CssMatchContext.emulatedRootAttributes]).
  final bool emulated;

  final HashMap<dom.Element, CssDecls> declarations;

  /// The budget error of the build that ran out of selector matches, if one
  /// did: later resolvers match no further elements.
  CssMatchLimitException? matchLimit;

  static final _stores =
      Expando<List<(HtmlMediaSignature, Brightness, _CascadeSnapshot)>>(
        'cascade snapshots',
      );

  /// The intervals remembered per stylesheet; the oldest is dropped.
  static const int _intervalsPerStylesheet = 3;

  /// The snapshot of [stylesheet] in [environment], or null when the
  /// environment is unbounded.
  static _CascadeSnapshot? of(
    CssStylesheet stylesheet,
    CssMediaEnvironment environment,
    Brightness brightness, {
    bool emulated = false,
  }) {
    if (stylesheet.isEmpty ||
        stylesheet.hasContainerQueries ||
        !environment.width.isFinite) {
      return null;
    }
    final signature = HtmlMediaBreakpoints.of(
      stylesheet,
    ).signature(environment);
    final store = _stores[stylesheet] ??= [];
    for (final (known, scheme, snapshot) in store) {
      if (scheme == brightness &&
          known == signature &&
          snapshot.emulated == emulated) {
        return snapshot;
      }
    }
    final snapshot = _CascadeSnapshot(emulated: emulated);
    if (store.length >= _intervalsPerStylesheet) store.removeAt(0);
    store.add((signature, brightness, snapshot));
    return snapshot;
  }

  /// Adds the complete cascade [data] to the snapshots of [stylesheet],
  /// unless one for the same interval, scheme and emulation exists (it
  /// wins). The limit of [_intervalsPerStylesheet] applies.
  static bool adopt(CssStylesheet stylesheet, CascadeSnapshotData data) {
    if (stylesheet.isEmpty) return false;
    final store = _stores[stylesheet] ??= [];
    for (final (known, scheme, snapshot) in store) {
      if (scheme == data.brightness &&
          known == data.signature &&
          snapshot.emulated == data.emulated) {
        return false;
      }
    }
    if (store.length >= _intervalsPerStylesheet) store.removeAt(0);
    store.add((
      data.signature,
      data.brightness,
      _CascadeSnapshot(
        emulated: data.emulated,
        declarations: data._declarations,
      ),
    ));
    return true;
  }
}

class _ContainerGeometry {
  const _ContainerGeometry(
    this.width,
    this.nearest, {
    this.childrenFillWidth = true,
  });

  final double? width;
  final _MatchedContainer? nearest;
  final bool childrenFillWidth;
}

class _MatchedContainer {
  const _MatchedContainer(this.width, this.names, this.parent);

  final double? width;
  final Set<String> names;
  final _MatchedContainer? parent;
}

// --- Cascade snapshots computed ahead of a build ---

/// The complete author cascade of one document in one media interval,
/// colour scheme and client-marker emulation, computed ahead of a build
/// (`prepareHtmlEmail`) by a [CascadeSnapshotPass] and adopted into the
/// snapshots resolvers share ([adoptInto]). Plain data: it can be returned
/// from an isolate, its map keyed by the identity of the document's
/// elements. Internal to the package.
@internal
final class CascadeSnapshotData {
  CascadeSnapshotData._(
    this.signature,
    this.brightness,
    this.emulated,
    this._declarations,
  );

  /// The `@media` results of the interval
  /// ([HtmlMediaBreakpoints.signature]).
  final HtmlMediaSignature signature;

  /// The `prefers-color-scheme` the cascade was computed in.
  final Brightness brightness;

  /// Whether the client dark-mode markers were emulated on the root
  /// ([EmailColorTransform.clientDarkMarkers]).
  final bool emulated;

  final HashMap<dom.Element, CssDecls> _declarations;

  /// The number of elements with declarations in the snapshot.
  int get length => _declarations.length;

  /// The stylesheet declarations of [element] in this snapshot, if known.
  CssDecls? operator [](dom.Element element) => _declarations[element];

  /// The same declarations under another [emulated] flag: for a stylesheet
  /// whose selectors never test the emulated markers, the two cascades are
  /// one.
  CascadeSnapshotData withEmulated(bool emulated) => emulated == this.emulated
      ? this
      : CascadeSnapshotData._(signature, brightness, emulated, _declarations);

  /// Adds this snapshot to the cascades the resolvers of [stylesheet]
  /// share. A snapshot already there for the same key wins. Returns
  /// whether this one was added.
  bool adoptInto(CssStylesheet stylesheet) =>
      _CascadeSnapshot.adopt(stylesheet, this);
}

/// Computes a complete [CascadeSnapshotData] element by element, through
/// the resolver's own matching path (sibling sharing included), into a
/// private snapshot that no resolver sees until it is complete and
/// adopted. A pass that exhausts its selector budget gives nothing
/// ([finish] returns null), so no partial cascade is ever shared.
/// Internal to the package.
@internal
final class CascadeSnapshotPass {
  /// A pass over the elements of a document styled by [stylesheet] at the
  /// width of [media], in [brightness], with the client markers emulated
  /// when [emulated], within [maxVisits] selector-match steps.
  CascadeSnapshotPass({
    required this.stylesheet,
    required CssMediaEnvironment media,
    required this.brightness,
    required this.emulated,
    required int maxVisits,
    CssUserStyles? userStyles,
    String? documentColorScheme,
    required Set<String> emulatedAttributes,
  }) : _resolver = _SnapshotResolver(
         stylesheet: stylesheet,
         rootStyle: const HtmlStyle(fontSize: StyleResolver.mediumFontSize),
         availableWidth: media.width,
         brightness: brightness,
         matchContext: CssMatchContext(
           maxVisits: maxVisits,
           emulatedRootAttributes: emulated ? emulatedAttributes : const {},
         ),
         media: media,
         userStyles: userStyles,
         documentColorScheme: documentColorScheme,
         snapshot: _CascadeSnapshot(emulated: emulated),
       );

  /// The stylesheet whose cascade is computed.
  final CssStylesheet stylesheet;

  /// The colour scheme of the cascade.
  final Brightness brightness;

  /// Whether the client markers are emulated.
  final bool emulated;

  final _SnapshotResolver _resolver;

  /// Whether the selector budget ran out: the pass gives no snapshot.
  bool get exhausted => _resolver.matchLimitReached != null;

  /// The selector matches the pass made so far.
  int get selectorMatches => _resolver.stats.selectorMatches;

  /// Matches [element]'s selectors (once). Returns false once the budget
  /// is exhausted.
  bool add(dom.Element element) {
    if (exhausted) return false;
    _resolver.sheetDeclarationsFor(element);
    return !exhausted;
  }

  /// The complete snapshot, or null when the budget ran out or the width
  /// is unbounded.
  CascadeSnapshotData? finish() {
    final snapshot = _resolver._snapshot;
    if (exhausted || snapshot == null) return null;
    final environment = _resolver.mediaEnvironment;
    if (!environment.width.isFinite) return null;
    return CascadeSnapshotData._(
      HtmlMediaBreakpoints.of(stylesheet).signature(environment),
      brightness,
      emulated,
      snapshot.declarations,
    );
  }
}

/// A resolver whose shared cascade is a private snapshot of its own.
class _SnapshotResolver extends StyleResolver {
  _SnapshotResolver({
    required super.stylesheet,
    required super.rootStyle,
    required super.availableWidth,
    required super.brightness,
    required super.matchContext,
    required super.media,
    super.userStyles,
    super.documentColorScheme,
    required _CascadeSnapshot snapshot,
  }) : _privateSnapshot = snapshot;

  final _CascadeSnapshot _privateSnapshot;

  @override
  _CascadeSnapshot? get _snapshot => _privateSnapshot;
}
