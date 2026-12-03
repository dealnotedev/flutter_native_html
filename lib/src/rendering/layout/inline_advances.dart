import 'package:flutter/widgets.dart';

/// The advances of grapheme clusters, measured once per text style, text
/// scaler and cluster, and kept until the system fonts change.
///
/// Inline layout that needs the width of many short pieces of text (the
/// columns of tab stops, the unbreakable segments of `word-break:
/// break-all` text) sums these advances instead of laying the pieces out
/// one by one. Kerning between clusters is not modelled.
class ClusterAdvances {
  ClusterAdvances._(this.textScaler);

  /// The scaler the advances are measured at.
  final TextScaler textScaler;

  static final Map<TextScaler, ClusterAdvances> _shared = {};
  static bool _listening = false;

  /// The advances measured at [textScaler].
  static ClusterAdvances of(TextScaler textScaler) {
    if (!_listening) {
      _listening = true;
      // A font that loads later changes the advances.
      PaintingBinding.instance.systemFonts.addListener(_shared.clear);
    }
    if (_shared.length > 8) _shared.clear();
    return _shared[textScaler] ??= ClusterAdvances._(textScaler);
  }

  /// The number of text layouts made to measure a cluster (for tests that
  /// bound the work of inline layout).
  @visibleForTesting
  static int debugMeasureCount = 0;

  final Map<TextStyle, StyleAdvances> _styles = {};

  /// The advances of [style].
  StyleAdvances forStyle(TextStyle style) {
    final known = _styles[style];
    if (known != null) return known;
    if (_styles.length > 256) _styles.clear();
    return _styles[style] = StyleAdvances._(style, this);
  }

  double _measure(TextStyle style, String text) {
    debugMeasureCount++;
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      textScaler: textScaler,
    )..layout();
    // The selection boxes count trailing white space, which the painter's
    // width leaves out.
    var width = 0.0;
    for (final box in painter.getBoxesForSelection(
      TextSelection(baseOffset: 0, extentOffset: text.length),
    )) {
      width += box.right - box.left;
    }
    painter.dispose();
    return width;
  }
}

/// Calls [visit] with the code unit range of every grapheme cluster of
/// [text], in order. ASCII text is split without the cluster iterator.
void forEachCluster(String text, void Function(int start, int end) visit) {
  final length = text.length;
  var i = 0;
  while (i < length) {
    if (StyleAdvances._asciiCluster(text, i)) {
      visit(i, i + 1);
      i++;
      continue;
    }
    var j = i + 1;
    while (j < length && !StyleAdvances._asciiCluster(text, j)) {
      j++;
    }
    var start = i;
    for (final cluster in text.substring(i, j).characters) {
      final end = start + cluster.length;
      visit(start, end);
      start = end;
    }
    i = j;
  }
}

/// The cluster advances of one text style (see [ClusterAdvances]).
class StyleAdvances {
  StyleAdvances._(this.style, this._owner);

  /// The style.
  final TextStyle style;
  final ClusterAdvances _owner;

  /// ASCII advances by code unit.
  final List<double?> _ascii = List<double?>.filled(128, null);

  /// Other clusters.
  final Map<String, double> _clusters = {};

  /// The advance of one cluster.
  double of(String cluster) {
    if (cluster.length == 1) {
      final unit = cluster.codeUnitAt(0);
      if (unit < 128) {
        return _ascii[unit] ??= _owner._measure(style, cluster);
      }
    }
    return _clusters[cluster] ??= _owner._measure(style, cluster);
  }

  /// Whether the code unit at [i] of [text] is an ASCII character that is
  /// a cluster of its own.
  static bool _asciiCluster(String text, int i) =>
      text.codeUnitAt(i) < 0x80 &&
      (i + 1 >= text.length || text.codeUnitAt(i + 1) < 0x80);

  /// Calls [visit] with the code unit range and advance of every cluster
  /// of [text], in order. A line feed reports an advance of zero.
  void forEachCluster(
    String text,
    void Function(int start, int end, double advance) visit,
  ) {
    final length = text.length;
    var i = 0;
    while (i < length) {
      final unit = text.codeUnitAt(i);
      if (_asciiCluster(text, i)) {
        visit(
          i,
          i + 1,
          unit == 0x0a
              ? 0
              : _ascii[unit] ??= _owner._measure(
                  style,
                  String.fromCharCode(unit),
                ),
        );
        i++;
        continue;
      }
      // A run up to the next ASCII character that is a cluster of its own
      // (the boundary before it is a cluster boundary).
      var j = i + 1;
      while (j < length && !_asciiCluster(text, j)) {
        j++;
      }
      var start = i;
      for (final cluster in text.substring(i, j).characters) {
        final end = start + cluster.length;
        visit(start, end, cluster.contains('\n') ? 0 : of(cluster));
        start = end;
      }
      i = j;
    }
  }

  /// The position after [text] drawn from [x]; a line feed starts a new
  /// line at zero.
  double advance(String text, double x) {
    final length = text.length;
    var i = 0;
    while (i < length) {
      final unit = text.codeUnitAt(i);
      if (unit == 0x0a) {
        x = 0;
        i++;
        continue;
      }
      if (_asciiCluster(text, i)) {
        x += _ascii[unit] ??= _owner._measure(style, String.fromCharCode(unit));
        i++;
        continue;
      }
      var j = i + 1;
      while (j < length && !_asciiCluster(text, j)) {
        j++;
      }
      for (final cluster in text.substring(i, j).characters) {
        if (cluster.contains('\n')) {
          x = 0;
          continue;
        }
        x += of(cluster);
      }
      i = j;
    }
    return x;
  }
}
