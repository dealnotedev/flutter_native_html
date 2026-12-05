import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/rendering.dart';

import 'find_text.dart';

/// A searchable part of a message. A mounted part supplies its render root;
/// an unreached part supplies materialized model text without building widgets.
class HtmlFindSegment {
  const HtmlFindSegment({
    required this.index,
    this.root,
    this.estimatedTop,
    this.readModel,
    this.cachedModel,
    this.onModelMismatch,
  });

  final int index;
  final RenderBox? root;
  final double? estimatedTop;
  final List<String> Function()? readModel;
  final List<String>? cachedModel;
  final VoidCallback? onModelMismatch;

  List<String> modelUnits() => readModel?.call() ?? const [];
}

/// Keeps a find index for each segment while it has the same render root
/// and invalidates only the segments that changed.
class HtmlFindDocumentIndex {
  final _segments = <int, (RenderBox?, FindTextIndex)>{};

  void clear() => _segments.clear();

  void invalidate(Iterable<int> indexes) {
    for (final index in indexes) {
      _segments.remove(index);
    }
  }

  FindTextIndex _indexFor(HtmlFindSegment segment) {
    final candidate = segment.root;
    final root = candidate?.attached == true ? candidate : null;
    final cached = _segments[segment.index];
    if (cached != null &&
        identical(root, cached.$1) &&
        cached.$2.units.every((unit) => unit.attached)) {
      return cached.$2;
    }
    final index = root == null
        ? FindTextIndex.model(segment.modelUnits())
        : FindTextIndex.of(root);
    final model = segment.cachedModel;
    if (root != null && model != null) {
      final folded = FindTextIndex.model(model);
      List<String> searchable(FindTextIndex source) => [
        for (final unit in source.units) unit.folded(caseSensitive: true).text,
      ];
      if (!listEquals(searchable(folded), searchable(index))) {
        segment.onModelMismatch?.call();
      }
    }
    _segments[segment.index] = (root, index);
    return index;
  }

  ({List<FindMatch> matches, bool truncated}) search(
    Iterable<HtmlFindSegment> segments,
    String query, {
    required bool caseSensitive,
    required bool wholeWord,
  }) {
    final needle = FoldedText.of(
      query,
      0,
      query.length,
      caseSensitive: caseSensitive,
      isQuery: true,
    ).text;
    final matches = <FindMatch>[];
    if (needle.isEmpty) return (matches: matches, truncated: false);
    for (final segment in segments) {
      final found = _indexFor(segment).searchFolded(
        needle,
        caseSensitive: caseSensitive,
        wholeWord: wholeWord,
        segment: segment.index,
        limit: 10000 - matches.length,
      );
      matches.addAll(found.matches);
      if (found.truncated) return (matches: matches, truncated: true);
    }
    return (matches: matches, truncated: false);
  }
}
