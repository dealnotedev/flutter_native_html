import 'dart:collection';
import 'dart:ui' show Brightness;

import 'package:html/dom.dart' as dom;

import '../config/html_media_features.dart';

import 'css_media_query.dart';
import 'css_selector.dart';

export 'css_media_query.dart'
    show
        CssMediaConjunction,
        CssMediaDependency,
        CssMediaEnvironment,
        CssMediaQuery,
        CssMediaQueryList;

/// A parsed declaration block: property -> value, plus the set of properties
/// that were marked `!important`.
class CssDecls {
  const CssDecls(
    this.values,
    this.important, [
    this.pendingShorthands = const {},
  ]);

  /// property -> value; custom-property names retain their case.
  final Map<String, String> values;

  /// Properties (subset of [values] keys) declared `!important`.
  final Set<String> important;

  /// Longhand -> shorthand whose value awaits custom-property substitution.
  final Map<String, String> pendingShorthands;

  static const CssDecls empty = CssDecls({}, {});

  bool get isEmpty => values.isEmpty;
}

/// An `@font-face` rule, collected for a font loader: its descriptors
/// (`font-family`, `src`, `font-weight`, …) as written, keyed by lower-case
/// name.
final class CssFontFaceRule {
  /// Creates a rule with [descriptors], inside the `@media` condition
  /// [media] (null when unconditional).
  const CssFontFaceRule(this.descriptors, {this.media});

  /// Descriptor name -> value text.
  final Map<String, String> descriptors;

  /// The `@media` condition around the rule, or null. A font loader should
  /// use the face only where it matches. (`@supports` conditions are
  /// evaluated while parsing: a face behind a false one is not collected.)
  final CssMediaQuery? media;

  /// The `font-family` descriptor, if any.
  String? get family => descriptors['font-family'];

  /// The `src` descriptor, if any.
  String? get source => descriptors['src'];
}

/// A single style rule: one selector and its declaration block. A source rule
/// like `h1, h2 { ... }` is flattened into one [CssRule] per selector so each
/// carries its own specificity.
class CssRule {
  CssRule({
    required this.selector,
    required this.declarations,
    required this.order,
    this.media,
    this.layer = unlayered,
  });

  /// The [layer] of rules outside every `@layer`; it is above every layer.
  static const int unlayered = 1 << 30;

  final CssSelector selector;

  /// property -> value (+ importance), already lower-cased property names.
  final CssDecls declarations;

  /// Source order, used as the final cascade tie-breaker.
  final int order;

  /// The `@media` condition guarding this rule, or null for an unconditional
  /// rule.
  final CssMediaQuery? media;

  /// The rank of the rule's cascade layer: normal declarations of a higher
  /// rank win, `!important` ones of a lower rank win (CSS Cascade 5).
  final int layer;
}

/// The rules active in one media environment, indexed by the rightmost
/// compound selector: its id, else one of its classes, else its type, else
/// universal. Each rule sits in exactly one bucket, in source order.
final class _RuleIndex {
  final byId = <String, List<CssRule>>{};
  final byClass = <String, List<CssRule>>{};
  final byTag = <String, List<CssRule>>{};
  final universal = <CssRule>[];
  var length = 0;

  bool get isEmpty => length == 0;

  void add(CssRule rule) {
    length++;
    final selector = rule.selector;
    final id = selector.targetId;
    if (id != null) {
      (byId[id] ??= []).add(rule);
      return;
    }
    final className = selector.targetClass;
    if (className != null) {
      (byClass[className] ??= []).add(rule);
      return;
    }
    final tag = selector.targetTag;
    if (tag != null) {
      (byTag[tag] ??= []).add(rule);
    } else {
      universal.add(rule);
    }
  }

  /// Adds every rule of the buckets [element] can match that it does match
  /// to [out]. Each candidate costs one match step.
  void collect(
    CssElementData element,
    CssMatchContext context,
    List<CssRule> out,
  ) {
    void consider(List<CssRule>? bucket) {
      if (bucket == null) return;
      for (var k = 0; k < bucket.length; k++) {
        final rule = bucket[k];
        context.visit();
        if (rule.selector.matchesElement(element, context)) out.add(rule);
      }
    }

    if (element.id.isNotEmpty) consider(byId[element.id]);
    for (final name in element.classes) {
      consider(byClass[name]);
    }
    consider(byTag[element.tag]);
    consider(universal);
  }
}

/// An author stylesheet (collected from all `<style>` blocks). Resolves the
/// winning declarations for an element by cascade (layer, specificity, then
/// order), honouring media conditions and `!important` declarations.
class CssStylesheet {
  CssStylesheet(this.rules, {this.fontFaces = const []})
    : hasLayers = rules.any((rule) => rule.layer != CssRule.unlayered);

  final List<CssRule> rules;

  /// The `@font-face` rules, in source order.
  final List<CssFontFaceRule> fontFaces;

  /// Whether any rule is inside an `@layer`.
  final bool hasLayers;

  /// Whether a selector depends on an element's position among its
  /// siblings or on its content (`CssSelector.dependsOnPositionOrContent`).
  /// Without one, siblings with the same tag and attributes match the same
  /// rules, so they can share their declarations.
  late final bool dependsOnPositionOrContent = rules.any(
    (rule) => rule.selector.dependsOnPositionOrContent,
  );

  static final CssStylesheet empty = CssStylesheet(const []);

  bool get isEmpty => rules.isEmpty;

  /// The distinct media conditions of [rules].
  late final List<CssMediaQuery> mediaQueries = () {
    final seen = HashSet<CssMediaQuery>.identity();
    return [
      for (final rule in rules)
        if (rule.media case final media? when seen.add(media)) media,
    ];
  }();

  /// The [CssMediaDependency] bits every media condition together reads.
  late final int mediaDependencies = mediaQueries.fold(
    0,
    (bits, query) => bits | query.dependencies,
  );

  late final _RuleIndex _allRules = () {
    final index = _RuleIndex();
    rules.forEach(index.add);
    return index;
  }();

  final _indexes = <(CssMediaEnvironment, _RuleIndex)>[];
  final _darkIndexes = <(CssMediaEnvironment, _RuleIndex)>[];

  /// Returns the cascaded declarations matching [element] at render [width].
  /// Rules behind a `@media` query are included only when it matches.
  /// `!important` declarations override normal ones regardless of source.
  CssDecls declarationsFor(
    dom.Element element,
    double width, {
    Brightness brightness = Brightness.light,
    CssMatchContext? matchContext,
  }) => declarationsIn(
    element,
    CssMediaEnvironment.fallback(width, colorScheme: brightness),
    matchContext: matchContext,
  );

  /// The cascaded declarations matching [element] in [environment].
  CssDecls declarationsIn(
    dom.Element element,
    CssMediaEnvironment environment, {
    CssMatchContext? matchContext,
  }) {
    final index = _activeRules(environment);
    if (index.isEmpty) return CssDecls.empty;
    final context = matchContext ?? CssMatchContext();
    final matched = <CssRule>[];
    index.collect(context.dataOf(element), context, matched);
    if (matched.isEmpty) return CssDecls.empty;
    return _cascade(matched);
  }

  CssDecls _cascade(List<CssRule> matched) {
    matched.sort(_compareNormal);
    final normal = <String, String>{};
    final important = <String, String>{};
    final normalPending = <String, String>{};
    final importantPending = <String, String>{};
    var anyImportant = false;
    for (final rule in matched) {
      final declarations = rule.declarations;
      final flagged = declarations.important;
      if (flagged.isNotEmpty) anyImportant = true;
      declarations.values.forEach((property, value) {
        if (flagged.contains(property)) return;
        normal.remove(property);
        normal[property] = value;
        _replacePending(normalPending, property, declarations);
      });
    }
    if (anyImportant) {
      // Important declarations of earlier layers win (CSS Cascade 5).
      final order = hasLayers
          ? (List.of(matched)..sort(_compareImportant))
          : matched;
      for (final rule in order) {
        final declarations = rule.declarations;
        final flagged = declarations.important;
        if (flagged.isEmpty) continue;
        declarations.values.forEach((property, value) {
          if (!flagged.contains(property)) return;
          important.remove(property);
          important[property] = value;
          _replacePending(importantPending, property, declarations);
        });
      }
      normal.removeWhere((property, _) => important.containsKey(property));
      normalPending.removeWhere(
        (property, _) => important.containsKey(property),
      );
    }
    return CssDecls(
      {...normal, ...important},
      important.keys.toSet(),
      {...normalPending, ...importantPending},
    );
  }

  static void _replacePending(
    Map<String, String> pending,
    String property,
    CssDecls source,
  ) {
    if (source.pendingShorthands[property] case final shorthand?) {
      pending[property] = shorthand;
    } else {
      pending.remove(property);
    }
  }

  /// Whether a rule that applies only in a dark color scheme (in
  /// [environment], or at [width] when it is null) matches [element] and
  /// sets a theme property. An unused selector or an empty marker is not a
  /// dark theme. Constant time when the stylesheet has no such rule.
  bool hasDarkStylesFor(
    dom.Element element,
    double width, {
    CssMatchContext? matchContext,
    CssMediaEnvironment? environment,
  }) {
    if (mediaDependencies & CssMediaDependency.colorScheme == 0) return false;
    final index = _darkOnlyRules(
      (environment ?? CssMediaEnvironment.fallback(width)).copyWith(
        width: width,
      ),
    );
    if (index.isEmpty) return false;
    final context = matchContext ?? CssMatchContext();
    final matched = <CssRule>[];
    index.collect(context.dataOf(element), context, matched);
    return matched.any(
      (rule) => rule.declarations.values.keys.any(_isThemeProperty),
    );
  }

  /// Whether any rule applies only in a dark color scheme in [environment].
  bool hasDarkOnlyRules(CssMediaEnvironment environment) =>
      mediaDependencies & CssMediaDependency.colorScheme != 0 &&
      !_darkOnlyRules(environment).isEmpty;

  static bool _isThemeProperty(String p) =>
      p.startsWith('--') ||
      p == 'color' ||
      p.startsWith('background') ||
      p == 'display' ||
      p == 'visibility' ||
      p.startsWith('border');

  /// The environment [_activeRules] was last asked for, and its answer: a
  /// resolver passes the same instance for every element.
  CssMediaEnvironment? _lastEnvironment;
  _RuleIndex? _lastIndex;

  /// The same for [_darkOnlyRules].
  CssMediaEnvironment? _lastDarkEnvironment;
  _RuleIndex? _lastDarkIndex;

  /// The rules whose media matches [environment].
  _RuleIndex _activeRules(CssMediaEnvironment environment) {
    if (mediaQueries.isEmpty) return _allRules;
    if (identical(environment, _lastEnvironment)) return _lastIndex!;
    final key = _normalize(environment);
    _lastEnvironment = environment;
    return _lastIndex = _cached(_indexes, key, () {
      final results = HashMap<CssMediaQuery, bool>.identity();
      final index = _RuleIndex();
      for (final rule in rules) {
        final media = rule.media;
        if (media == null || (results[media] ??= media.matches(key))) {
          index.add(rule);
        }
      }
      return index;
    });
  }

  /// The rules whose media matches [environment] in a dark color scheme
  /// but not in a light one.
  _RuleIndex _darkOnlyRules(CssMediaEnvironment environment) {
    if (identical(environment, _lastDarkEnvironment)) return _lastDarkIndex!;
    final key = _normalize(environment.copyWith(colorScheme: Brightness.dark));
    _lastDarkEnvironment = environment;
    return _lastDarkIndex = _cached(_darkIndexes, key, () {
      final light = key.copyWith(colorScheme: Brightness.light);
      final results = HashMap<CssMediaQuery, bool>.identity();
      final index = _RuleIndex();
      for (final rule in rules) {
        final media = rule.media;
        if (media == null) continue;
        final darkOnly = results[media] ??=
            media.matches(key) && !media.matches(light);
        if (darkOnly) index.add(rule);
      }
      return index;
    });
  }

  static _RuleIndex _cached(
    List<(CssMediaEnvironment, _RuleIndex)> cache,
    CssMediaEnvironment key,
    _RuleIndex Function() build,
  ) {
    for (var k = 0; k < cache.length; k++) {
      final (environment, index) = cache[k];
      if (environment == key) {
        if (k > 0) {
          cache
            ..removeAt(k)
            ..insert(0, (environment, index));
        }
        return index;
      }
    }
    final index = build();
    cache.insert(0, (key, index));
    if (cache.length > 4) cache.removeLast();
    return index;
  }

  /// [environment] with the values no media condition reads reset, so
  /// environments that select the same rules share one index.
  CssMediaEnvironment _normalize(CssMediaEnvironment environment) {
    final bits = mediaDependencies;
    bool reads(int bit) => bits & bit != 0;
    return CssMediaEnvironment(
      width: reads(CssMediaDependency.width) ? environment.width : 0,
      height: reads(CssMediaDependency.height) ? environment.height : null,
      deviceWidth: reads(CssMediaDependency.deviceWidth)
          ? environment.deviceWidth
          : null,
      deviceHeight: reads(CssMediaDependency.deviceHeight)
          ? environment.deviceHeight
          : null,
      devicePixelRatio: reads(CssMediaDependency.resolution)
          ? environment.devicePixelRatio
          : 1,
      colorScheme: reads(CssMediaDependency.colorScheme)
          ? environment.colorScheme
          : Brightness.light,
      reducedMotion:
          reads(CssMediaDependency.reducedMotion) && environment.reducedMotion,
      highContrast:
          reads(CssMediaDependency.contrast) && environment.highContrast,
      pointer: reads(CssMediaDependency.pointer)
          ? environment.pointer
          : HtmlPointerAccuracy.coarse,
      hover: reads(CssMediaDependency.hover) && environment.hover,
    );
  }

  static int _compareNormal(CssRule a, CssRule b) {
    if (a.layer != b.layer) return a.layer.compareTo(b.layer);
    final bySpecificity = a.selector.specificityKey.compareTo(
      b.selector.specificityKey,
    );
    if (bySpecificity != 0) return bySpecificity;
    return a.order.compareTo(b.order);
  }

  static int _compareImportant(CssRule a, CssRule b) {
    if (a.layer != b.layer) return b.layer.compareTo(a.layer);
    final bySpecificity = a.selector.specificityKey.compareTo(
      b.selector.specificityKey,
    );
    if (bySpecificity != 0) return bySpecificity;
    return a.order.compareTo(b.order);
  }
}
