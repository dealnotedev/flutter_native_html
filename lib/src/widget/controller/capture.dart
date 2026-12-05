import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';

/// Cancels every image capture started with this token.
///
/// A capture stops between tiles or while waiting for layout or images.
/// Rasterization and a tile callback already in progress finish first.
class HtmlCaptureCancellationToken {
  /// Creates a token for one or more captures.
  HtmlCaptureCancellationToken();

  final _listeners = <void Function()>{};
  bool _isCancelled = false;

  /// Whether [cancel] has been called.
  bool get isCancelled => _isCancelled;

  /// Cancels active captures and prevents new captures with this token.
  void cancel() {
    if (_isCancelled) return;
    _isCancelled = true;
    for (final listener in _listeners) {
      listener();
    }
    _listeners.clear();
  }
}

/// A capture would exceed its total output pixel budget.
class HtmlCapturePixelLimitException implements Exception {
  /// Creates an error for the specified [maxPixels] budget.
  const HtmlCapturePixelLimitException(this.maxPixels);

  /// The configured limit on the sum of the tiles' physical pixel areas.
  final int maxPixels;

  @override
  String toString() =>
      'HtmlCapturePixelLimitException: capture exceeds $maxPixels pixels';
}

/// Delivers and disposes one tile at a time for a controller capture.
class HtmlCaptureSession {
  HtmlCaptureSession({
    required this.pixelRatio,
    required double maxTileHeight,
    required this.onTile,
    int? maxPixels,
    HtmlCaptureCancellationToken? cancellationToken,
  }) : _tileHeight = math.max(
         1.0,
         (maxTileHeight / pixelRatio).floorToDouble(),
       ),
       _pixelsRemaining = maxPixels,
       _maxPixels = maxPixels,
       _cancellationToken = cancellationToken {
    if (cancellationToken?.isCancelled ?? false) {
      cancel();
    } else {
      cancellationToken?._listeners.add(cancel);
    }
  }

  final double pixelRatio;
  final double _tileHeight;
  final FutureOr<void> Function(ui.Image image) onTile;
  final int? _maxPixels;
  final HtmlCaptureCancellationToken? _cancellationToken;
  final _cancelled = Completer<void>();
  int? _pixelsRemaining;

  bool get isActive => !_cancelled.isCompleted;

  void cancel() {
    if (isActive) _cancelled.complete();
  }

  void close() {
    _cancellationToken?._listeners.remove(cancel);
    cancel();
  }

  Future<void> waitFor(Future<void> ready) =>
      Future.any([ready, _cancelled.future]);

  double tileHeightFor(double logicalWidth) {
    final maxPixels = _maxPixels;
    if (maxPixels == null) return _tileHeight;
    final width = _physicalPixels(logicalWidth);
    if (width > maxPixels) throw HtmlCapturePixelLimitException(maxPixels);
    if (width <= 0) return 0;
    final physicalHeight = maxPixels ~/ width.toInt();
    // Also bound the offscreen sliver viewport: it lays out its children
    // before rasterizing the first tile.
    final logicalHeight = (physicalHeight / pixelRatio).floorToDouble();
    return math.min(_tileHeight, math.max(1.0, logicalHeight));
  }

  double _physicalPixels(double logical) =>
      (logical * pixelRatio).ceilToDouble();

  Future<bool> deliver(
    OffsetLayer layer,
    ui.Rect bounds, {
    required bool Function() stillCurrent,
  }) async {
    if (!isActive || !stillCurrent() || !bounds.isFinite || bounds.isEmpty) {
      return false;
    }
    if (_pixelsRemaining case final remaining?) {
      // OffsetLayer rounds both physical dimensions up. Check before asking
      // it to allocate the image, using division to avoid an integer overflow.
      final width = _physicalPixels(bounds.width);
      final height = _physicalPixels(bounds.height);
      if (width <= 0 || height <= 0) return false;
      if (width > remaining || height > remaining ~/ width.toInt()) {
        throw HtmlCapturePixelLimitException(_maxPixels!);
      }
      _pixelsRemaining = remaining - width.toInt() * height.toInt();
    }
    final image = await layer.toImage(bounds, pixelRatio: pixelRatio);
    try {
      if (!isActive || !stillCurrent()) return false;
      await onTile(image);
      return isActive && stillCurrent();
    } finally {
      image.dispose();
    }
  }
}
