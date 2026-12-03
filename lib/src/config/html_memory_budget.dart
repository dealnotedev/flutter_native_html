import 'package:flutter/foundation.dart';

/// How much of a long message a `SliverHtmlEmail` keeps built (see
/// `HtmlRenderConfig.memoryBudget`).
///
/// A sliver builds its message in chunks, as they come near the viewport.
/// It remembers up to [maxCachedChunks] built chunks (their widgets, not
/// their render objects) so that a chunk scrolled back into view is not
/// built again, and with `HtmlSliverKeepAlive.visited` keeps up to
/// [maxAliveChunks] chunks laid out while they are off screen. On memory
/// pressure ([releaseOnMemoryPressure]) the chunks that are not on screen
/// are dropped, and the sliver's style caches with them (they are rebuilt
/// cheaply from the message's cascade).
///
/// This budget covers the message's own structures. Image memory has its
/// own budget: `HtmlRenderConfig.imageLoading` (`HtmlImageLoading
/// .maxDecodedBytes`, decode and release distances).
///
/// `HtmlEmailView` builds a message as one piece; its usage reports one
/// chunk.
@immutable
class HtmlMemoryBudget {
  /// A budget of [maxCachedChunks] remembered and [maxAliveChunks] kept
  /// alive chunks.
  const HtmlMemoryBudget({
    this.maxCachedChunks = 128,
    this.maxAliveChunks = 32,
    this.releaseOnMemoryPressure = true,
    this.onUsage,
  }) : assert(maxCachedChunks > 0),
       assert(maxAliveChunks >= 0);

  /// The most built chunks remembered (least recently used first out).
  /// A chunk on screen is never dropped.
  final int maxCachedChunks;

  /// With `HtmlSliverKeepAlive.visited`, the most chunks kept alive off
  /// screen; the ones farthest from the viewport go first.
  final int maxAliveChunks;

  /// Whether the system's memory pressure signal drops the chunks that are
  /// not on screen and the style caches.
  final bool releaseOnMemoryPressure;

  /// Called with the message's [HtmlMemoryUsage] after a frame in which it
  /// changed (at most once per frame). Read when it is called and compared
  /// by presence; an exception it throws goes to
  /// `HtmlRenderConfig.onError`.
  final ValueChanged<HtmlMemoryUsage>? onUsage;

  @override
  bool operator ==(Object other) =>
      other is HtmlMemoryBudget &&
      other.maxCachedChunks == maxCachedChunks &&
      other.maxAliveChunks == maxAliveChunks &&
      other.releaseOnMemoryPressure == releaseOnMemoryPressure &&
      (other.onUsage == null) == (onUsage == null);

  @override
  int get hashCode => Object.hash(
    maxCachedChunks,
    maxAliveChunks,
    releaseOnMemoryPressure,
    onUsage == null,
  );

  @override
  String toString() =>
      'HtmlMemoryBudget(cached: $maxCachedChunks, alive: $maxAliveChunks'
      '${releaseOnMemoryPressure ? '' : ', keeps on memory pressure'})';
}

/// What a message keeps in memory (see [HtmlMemoryBudget.onUsage]).
@immutable
class HtmlMemoryUsage {
  /// Creates a usage report.
  const HtmlMemoryUsage({
    required this.chunks,
    required this.builtChunks,
    required this.cachedChunks,
    required this.aliveChunks,
  });

  /// The chunks the message is split into (1 for `HtmlEmailView`, for a
  /// message that is not split, and before it is planned).
  final int chunks;

  /// Chunks built since the message was planned (counting rebuilds).
  final int builtChunks;

  /// Built chunks remembered now.
  final int cachedChunks;

  /// Chunks laid out now (on screen, in the cache extent, or kept alive).
  final int aliveChunks;

  @override
  bool operator ==(Object other) =>
      other is HtmlMemoryUsage &&
      other.chunks == chunks &&
      other.builtChunks == builtChunks &&
      other.cachedChunks == cachedChunks &&
      other.aliveChunks == aliveChunks;

  @override
  int get hashCode =>
      Object.hash(chunks, builtChunks, cachedChunks, aliveChunks);

  @override
  String toString() =>
      'HtmlMemoryUsage(chunks: $chunks, built: $builtChunks, '
      'cached: $cachedChunks, alive: $aliveChunks)';
}
