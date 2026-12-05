import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import '../css/css_stylesheet.dart';

/// The media conditions of a stylesheet that depend on its environment.
///
/// Two environments with equal [signature]s select exactly the same `@media`
/// rules, so the CSS cascade (and everything derived from it alone) is
/// identical in both. The signature covers every environment-dependent
/// condition, size-dependent ones included (range syntax, `aspect-ratio`,
/// `orientation`, `device-*`), under both color schemes. Internal to the
/// package.
class HtmlMediaBreakpoints {
  HtmlMediaBreakpoints._(this._queries, this.dependencies);

  /// The cached breakpoints of [stylesheet] and an optional [userSheet].
  factory HtmlMediaBreakpoints.of(
    CssStylesheet stylesheet, {
    CssStylesheet? userSheet,
    bool includeFontFaces = false,
  }) {
    final cache = includeFontFaces ? _fontCache : _cache;
    final pairs = includeFontFaces ? _fontPaired : _paired;
    final document = cache[stylesheet] ??= _ofSheet(
      stylesheet,
      includeFontFaces,
    );
    if (userSheet == null) return document;
    final user = cache[userSheet] ??= _ofSheet(userSheet, includeFontFaces);
    if (user.isEmpty) return document;
    if (document.isEmpty) return user;
    final merged = pairs[stylesheet] ??= Expando<HtmlMediaBreakpoints>();
    return merged[userSheet] ??= HtmlMediaBreakpoints._([
      ...document._queries,
      ...user._queries,
    ], document.dependencies | user.dependencies);
  }

  static HtmlMediaBreakpoints _ofSheet(CssStylesheet sheet, bool fonts) {
    final queries = [
      for (final query in sheet.mediaQueries)
        if (query.dependencies != 0) query,
      if (fonts)
        for (final face in sheet.fontFaces)
          if (face.media case final media? when media.dependencies != 0) media,
    ];
    return HtmlMediaBreakpoints._(
      queries,
      queries.fold(0, (bits, query) => bits | query.dependencies),
    );
  }

  static final _cache = Expando<HtmlMediaBreakpoints>('HtmlMediaBreakpoints');
  static final _paired = Expando<Expando<HtmlMediaBreakpoints>>();
  static final _fontCache = Expando<HtmlMediaBreakpoints>();
  static final _fontPaired = Expando<Expando<HtmlMediaBreakpoints>>();

  final List<CssMediaQuery> _queries;

  /// The [CssMediaDependency] bits the stylesheet's media conditions read.
  final int dependencies;

  /// Whether no `@media` rule depends on the environment.
  bool get isEmpty => _queries.isEmpty;

  /// Whether some media condition reads one of the [CssMediaDependency]
  /// [bits].
  bool dependsOn(int bits) => dependencies & bits != 0;

  /// A value-comparable key of the results of every environment-dependent
  /// media condition in [environment], under both color schemes.
  HtmlMediaSignature signature(CssMediaEnvironment environment) {
    if (isEmpty) return HtmlMediaSignature._unconditional;
    final bits = Uint32List((_queries.length * 2 + 31) >> 5);
    final readsScheme = dependsOn(CssMediaDependency.colorScheme);
    final light = readsScheme
        ? environment.copyWith(colorScheme: Brightness.light)
        : environment;
    final dark = readsScheme
        ? environment.copyWith(colorScheme: Brightness.dark)
        : environment;
    for (var k = 0; k < _queries.length; k++) {
      final query = _queries[k];
      final bit = 2 * k;
      final schemeDependent =
          query.dependencies & CssMediaDependency.colorScheme != 0;
      if (query.matches(schemeDependent ? light : environment)) {
        bits[bit >> 5] |= 1 << (bit & 31);
      }
      if (schemeDependent && query.matches(dark)) {
        bits[bit >> 5] |= 2 << (bit & 31);
      }
    }
    return HtmlMediaSignature._(bits);
  }
}

/// The media condition results of one environment (see
/// [HtmlMediaBreakpoints.signature]).
@immutable
class HtmlMediaSignature {
  const HtmlMediaSignature._(this._bits);

  /// The signature of a build whose environment is unknown (an unbounded
  /// width); it equals no computed signature.
  static final HtmlMediaSignature none = HtmlMediaSignature._(
    Uint32List.fromList(const [0xffffffff]),
  );

  static final _unconditional = HtmlMediaSignature._(Uint32List(0));

  final Uint32List _bits;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! HtmlMediaSignature || other._bits.length != _bits.length) {
      return false;
    }
    if (identical(other, none) || identical(this, none)) return false;
    for (var k = 0; k < _bits.length; k++) {
      if (other._bits[k] != _bits[k]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAll(_bits);
}
