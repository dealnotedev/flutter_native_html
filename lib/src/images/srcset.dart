import 'package:flutter/foundation.dart' show internal;
import 'package:html/dom.dart' as dom;

import '../css/css_length.dart';

/// One candidate of a `srcset` attribute.
class HtmlSrcsetCandidate {
  /// Describes a candidate.
  const HtmlSrcsetCandidate(this.url, {this.density, this.width});

  /// The candidate's URL, as authored.
  final String url;

  /// Its `x` descriptor (1 when it has no descriptor), or null with a `w`
  /// descriptor.
  final double? density;

  /// Its `w` descriptor, or null.
  final int? width;

  /// The candidate written back as `srcset` text.
  String get text => width != null
      ? '$url ${width}w'
      : density == null || density == 1
      ? url
      : '$url ${_number(density!)}x';

  static String _number(double value) => value == value.roundToDouble()
      ? value.toInt().toString()
      : value.toString();

  @override
  String toString() => 'HtmlSrcsetCandidate($text)';
}

bool _isSpace(int unit) =>
    unit == 0x20 ||
    unit == 0x09 ||
    unit == 0x0A ||
    unit == 0x0C ||
    unit == 0x0D;

final _validFloat = RegExp(r'^-?(\d+|\d*\.\d+)([eE][+-]?\d+)?$');
final _validInteger = RegExp(r'^\d+$');

/// Parses a `srcset` attribute with the HTML algorithm ("parse a srcset
/// attribute"): candidates are separated by commas, a URL may itself
/// contain commas, and each takes at most one `x` or `w` descriptor (an
/// `h` descriptor only with `w`). Invalid candidates are dropped.
List<HtmlSrcsetCandidate> htmlParseSrcset(String input) {
  final candidates = <HtmlSrcsetCandidate>[];
  var position = 0;
  final length = input.length;
  while (true) {
    // Skip whitespace and commas.
    while (position < length &&
        (_isSpace(input.codeUnitAt(position)) ||
            input.codeUnitAt(position) == 0x2C)) {
      position++;
    }
    if (position >= length) break;
    final urlStart = position;
    while (position < length && !_isSpace(input.codeUnitAt(position))) {
      position++;
    }
    var url = input.substring(urlStart, position);
    final descriptors = <String>[];
    if (url.endsWith(',')) {
      url = url.replaceFirst(RegExp(r',+$'), '');
    } else {
      // Tokenize the descriptors up to the next comma outside parentheses.
      while (position < length && _isSpace(input.codeUnitAt(position))) {
        position++;
      }
      final current = StringBuffer();
      var inParens = false;
      while (true) {
        if (position >= length) {
          if (current.isNotEmpty) descriptors.add(current.toString());
          break;
        }
        final char = input[position];
        if (inParens) {
          current.write(char);
          if (char == ')') inParens = false;
          position++;
          continue;
        }
        if (_isSpace(char.codeUnitAt(0))) {
          if (current.isNotEmpty) {
            descriptors.add(current.toString());
            current.clear();
          }
          position++;
          continue;
        }
        if (char == ',') {
          position++;
          if (current.isNotEmpty) descriptors.add(current.toString());
          break;
        }
        if (char == '(') inParens = true;
        current.write(char);
        position++;
      }
    }
    if (url.isEmpty) continue;
    double? density;
    int? width;
    int? height;
    var error = false;
    for (final descriptor in descriptors) {
      if (descriptor.length < 2) {
        error = true;
        break;
      }
      final value = descriptor.substring(0, descriptor.length - 1);
      switch (descriptor[descriptor.length - 1]) {
        case 'w':
          if (width != null ||
              density != null ||
              !_validInteger.hasMatch(value)) {
            error = true;
          } else {
            width = int.parse(value);
            if (width <= 0) error = true;
          }
        case 'x':
          if (width != null ||
              density != null ||
              height != null ||
              !_validFloat.hasMatch(value)) {
            error = true;
          } else {
            density = double.parse(value);
            if (density < 0) error = true;
          }
        case 'h':
          if (height != null ||
              density != null ||
              !_validInteger.hasMatch(value)) {
            error = true;
          } else {
            height = int.parse(value);
            if (height <= 0) error = true;
          }
        default:
          error = true;
      }
      if (error) break;
    }
    if (height != null && width == null) error = true;
    if (error) continue;
    candidates.add(
      HtmlSrcsetCandidate(
        url,
        density: width == null ? density ?? 1 : null,
        width: width,
      ),
    );
  }
  return candidates;
}

/// The source chosen for an image: its URL and density.
class HtmlChosenSource {
  /// Describes a choice.
  const HtmlChosenSource(
    this.url,
    this.density, {
    this.readsLayoutWidth = false,
  });

  /// The URL to load.
  final String url;

  /// Its density (image pixels per CSS pixel).
  final double density;

  /// Whether the choice depended on the layout width (a `w` descriptor, a
  /// `sizes` or `media` condition on the width).
  final bool readsLayoutWidth;

  @override
  String toString() => 'HtmlChosenSource($url, ${density}x)';
}

/// The image types the decoder supports, for `<source type>`.
const _decodableImageTypes = {
  'image/png',
  'image/jpeg',
  'image/jpg',
  'image/pjpeg',
  'image/gif',
  'image/webp',
  'image/bmp',
  'image/x-icon',
  'image/vnd.microsoft.icon',
};

/// Whether a `<source type>` of [type] is one the view loads: a type the
/// decoder supports, or SVG when the host renders it ([svg]: the config
/// has an `svgBuilder`). Internal to the package.
@internal
bool htmlSupportsSourceType(String type, {required bool svg}) {
  final mime = type.split(';').first.trim().toLowerCase();
  return _decodableImageTypes.contains(mime) ||
      (svg && mime == 'image/svg+xml');
}

/// What source selection needs from the environment.
class HtmlSourceEnvironment {
  /// Describes the environment.
  const HtmlSourceEnvironment({
    required this.devicePixelRatio,
    required this.viewportWidth,
    required this.fontSize,
    required this.rootFontSize,
    required this.mediaMatches,
    required this.supportsType,
  });

  /// Device pixels per CSS pixel.
  final double devicePixelRatio;

  /// The viewport width `vw` and default slot sizes resolve against.
  final double viewportWidth;

  /// The element's font size, for `em` slot sizes.
  final double fontSize;

  /// The root font size, for `rem` slot sizes.
  final double rootFontSize;

  /// Evaluates a media query list (`media`, a `sizes` condition); also
  /// reports whether it depends on the layout size.
  final ({bool matches, bool readsSize}) Function(String media) mediaMatches;

  /// Whether a `<source type>` is supported.
  final bool Function(String type) supportsType;
}

/// Chooses the source an `<img>` loads, as browsers do: the first
/// `<source>` of an enclosing `<picture>` whose `type` is supported and
/// whose `media` matches; otherwise the image's own `srcset` with its `src`
/// as an implicit 1x candidate. Among the candidates, `x` descriptors pick
/// the smallest density at least [HtmlSourceEnvironment.devicePixelRatio]
/// (else the largest); `w` descriptors are densities against the slot
/// width given by `sizes` (100vw by default). Ties go to the first. Null
/// when the image has no source.
HtmlChosenSource? htmlChooseImageSource(
  dom.Element image,
  HtmlSourceEnvironment environment,
) {
  var readsSize = false;
  final parent = image.parent;
  if ((parent?.localName ?? '').toLowerCase() == 'picture') {
    for (final sibling in parent!.children) {
      if (identical(sibling, image)) break;
      if ((sibling.localName ?? '').toLowerCase() != 'source') continue;
      final srcset = sibling.attributes['srcset']?.trim() ?? '';
      if (srcset.isEmpty) continue;
      final media = sibling.attributes['media']?.trim();
      if (media != null && media.isNotEmpty) {
        final result = environment.mediaMatches(media);
        readsSize = readsSize || result.readsSize;
        if (!result.matches) continue;
      }
      final type = sibling.attributes['type']?.trim();
      if (type != null && type.isNotEmpty && !environment.supportsType(type)) {
        continue;
      }
      final chosen = _choose(
        htmlParseSrcset(srcset),
        sibling.attributes['sizes'],
        environment,
      );
      if (chosen == null) continue;
      return HtmlChosenSource(
        chosen.url,
        chosen.density,
        readsLayoutWidth: readsSize || chosen.readsLayoutWidth,
      );
    }
  }
  final candidates = htmlParseSrcset(image.attributes['srcset'] ?? '');
  final src = image.attributes['src']?.trim() ?? '';
  if (src.isNotEmpty &&
      !candidates.any((c) => c.width != null || c.density == 1)) {
    candidates.add(HtmlSrcsetCandidate(src, density: 1));
  }
  final chosen = _choose(candidates, image.attributes['sizes'], environment);
  if (chosen == null) return null;
  return HtmlChosenSource(
    chosen.url,
    chosen.density,
    readsLayoutWidth: readsSize || chosen.readsLayoutWidth,
  );
}

HtmlChosenSource? _choose(
  List<HtmlSrcsetCandidate> candidates,
  String? sizes,
  HtmlSourceEnvironment environment,
) {
  if (candidates.isEmpty) return null;
  var readsSize = false;
  final usesWidths = candidates.any((c) => c.width != null);
  var slot = environment.viewportWidth;
  if (usesWidths) {
    readsSize = true;
    final size = _slotWidth(sizes, environment);
    if (size != null) {
      slot = size.width;
      readsSize = size.readsSize || size.relative;
    }
  }
  final densities = [
    for (final candidate in candidates)
      candidate.width != null
          ? (slot > 0 ? candidate.width! / slot : double.infinity)
          : candidate.density!,
  ];
  final ratio = environment.devicePixelRatio;
  var best = -1;
  for (var i = 0; i < candidates.length; i++) {
    final density = densities[i];
    if (density < ratio) continue;
    if (best < 0 || density < densities[best]) best = i;
  }
  if (best < 0) {
    for (var i = 0; i < candidates.length; i++) {
      if (best < 0 || densities[i] > densities[best]) best = i;
    }
  }
  final density = densities[best];
  return HtmlChosenSource(
    candidates[best].url,
    density.isFinite && density > 0 ? density : 1,
    readsLayoutWidth: readsSize,
  );
}

/// The slot width `sizes` gives: the length of its first entry whose
/// condition matches (an entry without a condition always does).
({double width, bool readsSize, bool relative})? _slotWidth(
  String? sizes,
  HtmlSourceEnvironment environment,
) {
  if (sizes == null || sizes.trim().isEmpty) return null;
  var readsSize = false;
  for (final raw in _splitTopLevel(sizes)) {
    final entry = raw.trim();
    if (entry.isEmpty) continue;
    String? condition;
    var lengthText = entry;
    if (entry.startsWith('(') || entry.toLowerCase().startsWith('not ')) {
      final end = _conditionEnd(entry);
      if (end <= 0 || end >= entry.length) continue;
      condition = entry.substring(0, end).trim();
      lengthText = entry.substring(end).trim();
    }
    final length = CssLength.tryParse(lengthText, allowUnitless: false);
    if (length == null ||
        length.unit == CssLengthUnit.percent ||
        length.unit == CssLengthUnit.auto) {
      continue;
    }
    if (condition != null) {
      final result = environment.mediaMatches(condition);
      readsSize = readsSize || result.readsSize;
      if (!result.matches) continue;
    }
    final width = length.resolve(
      fontSize: environment.fontSize,
      rootFontSize: environment.rootFontSize,
      viewportWidth: environment.viewportWidth,
    );
    if (width == null || !width.isFinite || width < 0) continue;
    final relative = switch (length.unit) {
      CssLengthUnit.vw ||
      CssLengthUnit.vh ||
      CssLengthUnit.vmin ||
      CssLengthUnit.vmax ||
      CssLengthUnit.calc => true,
      _ => false,
    };
    return (width: width, readsSize: readsSize, relative: relative);
  }
  return null;
}

/// The end of the media condition at the start of a `sizes` entry: after
/// its last top-level parenthesized group.
int _conditionEnd(String entry) {
  var depth = 0;
  var end = -1;
  for (var i = 0; i < entry.length; i++) {
    final char = entry[i];
    if (char == '(') depth++;
    if (char == ')') {
      depth--;
      if (depth == 0) end = i + 1;
    }
    if (depth == 0 && end > 0 && i >= end && !_isSpace(char.codeUnitAt(0))) {
      // A word after a group: `and`, `or` continue the condition.
      final rest = entry.substring(i).toLowerCase();
      if (rest.startsWith('and ') ||
          rest.startsWith('or ') ||
          rest.startsWith('and(') ||
          rest.startsWith('or(')) {
        i += rest.startsWith('and') ? 2 : 1;
        continue;
      }
      return end;
    }
  }
  return end;
}

List<String> _splitTopLevel(String text) {
  final parts = <String>[];
  var depth = 0;
  var start = 0;
  for (var i = 0; i < text.length; i++) {
    final char = text[i];
    if (char == '(') depth++;
    if (char == ')' && depth > 0) depth--;
    if (char == ',' && depth == 0) {
      parts.add(text.substring(start, i));
      start = i + 1;
    }
  }
  parts.add(text.substring(start));
  return parts;
}
