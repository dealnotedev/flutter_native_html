import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:flutter/painting.dart';

import '../config/html_image_loading.dart';
import 'encoded_bytes.dart';
import 'encoded_image_cache.dart';
import 'image_fetcher.dart';
import 'image_report_recorder.dart';
import 'image_visibility.dart';

/// An image of a view, as the view's [HtmlImageViewScope] sees it.
abstract interface class HtmlImageSlotHandle {
  /// Requests the image again when it failed. Returns whether it had failed.
  bool retryIfFailed();

  /// Releases the decoded bitmap (keeping the box) when [release], or lets
  /// the image decode again.
  void setReleased(bool release);

  /// The decoded bytes the image holds (width x height x 4), or 0.
  int get decodedBytes;

  /// Whether the image's decode waits for the viewport (the package's own
  /// images with deferred decoding).
  bool get defersDecode;
}

/// The images of one `HtmlEmailView`: the remote fetches it retains (its
/// disposal cancels the ones no other view wants), its image report, its
/// failed images (for a retry), and the visibility that decides when images
/// decode and release.
class HtmlImageViewScope {
  /// Creates the scope of a view. [onReportChanged] is called when the
  /// view's image report may have changed.
  HtmlImageViewScope({VoidCallback? onReportChanged})
    : recorder = HtmlImageReportRecorder(onChanged: onReportChanged);

  /// The view's image report.
  final HtmlImageReportRecorder recorder;

  /// When images decode and release.
  HtmlImageLoading loading = const HtmlImageLoading();

  final _animationPause = ValueNotifier(false);

  /// Whether animated images keep their current frame.
  bool get animationsPaused => _animationPause.value;
  set animationsPaused(bool value) => _animationPause.value = value;

  /// Lets image painters react even when a view reuses its render tree.
  void addAnimationListener(VoidCallback listener) =>
      _animationPause.addListener(listener);

  /// Removes a registered image painter's listener.
  void removeAnimationListener(VoidCallback listener) =>
      _animationPause.removeListener(listener);

  /// Where the view's images are relative to the viewport.
  late final HtmlImageVisibility visibility = HtmlImageVisibility(this);

  final _slots = <HtmlImageSlotHandle>{};
  final _pins = <Object>[];
  bool _disposed = false;

  /// Whether the view is gone.
  bool get disposed => _disposed;

  /// The images of the view.
  Iterable<HtmlImageSlotHandle> get slots => _slots;

  /// Registers an image of the view.
  void attach(HtmlImageSlotHandle slot) => _slots.add(slot);

  /// Forgets an image of the view.
  void detach(HtmlImageSlotHandle slot) {
    _slots.remove(slot);
    visibility.forget(slot);
  }

  /// Starts loading the bytes of the resolved [provider] now, for this
  /// view: remote images download when the message opens, wherever they
  /// are. Their encoded bytes stay pinned in memory while the view lives.
  void prefetch(ImageProvider provider) {
    if (_disposed) return;
    final key = htmlEncodedKeyOf(provider);
    if (key != null) {
      HtmlEncodedImageCache.instance.pin(key);
      _pins.add(key);
    }
    htmlPrefetchImage(
      provider,
      scope: this,
      onMissingAttachment: recorder.missingAttachment,
    );
  }

  /// Unpins the bytes pinned by earlier builds (a new build pins its own)
  /// and starts the image report of a build of [document].
  void beginBuild([Object? document]) {
    final cache = HtmlEncodedImageCache.instance;
    final previous = List.of(_pins);
    _pins.clear();
    // Released after the new build pinned its images, so bytes both builds
    // use are never unpinned in between.
    Future<void>.microtask(() {
      for (final key in previous) {
        cache.unpin(key);
      }
    });
    recorder.beginBuild(document);
  }

  /// Requests every failed image of the view again, at once. Returns how
  /// many images were retried.
  int retryFailedImages() {
    var count = 0;
    for (final slot in List.of(_slots)) {
      if (slot.retryIfFailed()) count++;
    }
    return count;
  }

  /// Releases every decoded image outside the viewport and the unpinned
  /// encoded bytes of every view (memory pressure).
  void didHaveMemoryPressure() {
    visibility.releaseOffscreen();
    HtmlEncodedImageCache.instance.dropUnpinned();
  }

  /// The view is disposed: fetches no other view wants are cancelled and
  /// the pinned bytes are released.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    htmlReleaseImageScope(this);
    final cache = HtmlEncodedImageCache.instance;
    for (final key in _pins) {
      cache.unpin(key);
    }
    _pins.clear();
    visibility.dispose();
    _animationPause.dispose();
    _slots.clear();
  }
}
