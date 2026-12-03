import 'package:flutter/foundation.dart';

import '../config/html_image_report.dart';
import '../config/html_image_request.dart';
import '../config/html_image_resolver.dart';
import 'network_address.dart';

/// The loading state of one `<img>` with a provider.
enum HtmlImageLoadState { pending, loaded, failed }

/// Collects one view's [HtmlImageReport]: the requests of the current build
/// (recorded by the paint paths) and the live state of its images.
class HtmlImageReportRecorder {
  HtmlImageReportRecorder({this.onChanged});

  /// Called when the report may have changed.
  VoidCallback? onChanged;

  final _seen = <(Object, HtmlImageKind, String)>{};
  int _blockedImages = 0;
  int _blockedBackgrounds = 0;
  int _blockedTrackers = 0;
  final _hosts = <String>{};
  final _requests = <HtmlImageRequest>[];
  final _missing = <String>{};
  final _loadMissing = <String>{};
  final _images = <Object, (HtmlImageLoadState, int)>{};
  HtmlImageReport? _cached;

  /// Starts the requests of a new build.
  void beginBuild() {
    _seen.clear();
    _blockedImages = 0;
    _blockedBackgrounds = 0;
    _blockedTrackers = 0;
    _hosts.clear();
    _requests.clear();
    _missing.clear();
    _changed();
  }

  /// Records [request], made for [owner] (its element), and how it was
  /// resolved. An element's request is recorded once per build.
  void record(
    Object owner,
    HtmlImageRequest request,
    HtmlImageResolution resolution,
  ) {
    if (!_seen.add((owner, request.kind, request.src))) return;
    if (resolution.blockedRemote) {
      if (request.looksLikeTracker ||
          resolution.blockReason == HtmlImageBlockReason.tracker) {
        _blockedTrackers++;
      } else {
        if (request.kind == HtmlImageKind.image) {
          _blockedImages++;
        } else {
          _blockedBackgrounds++;
        }
        final host = Uri.tryParse(request.src)?.host;
        if (host != null && host.isNotEmpty) {
          _hosts.add(htmlNormalizeHost(host));
        }

        if (_requests.length < HtmlImageReport.maxBlockedRequests) {
          _requests.add(request);
        }
      }
      _changed();
    } else if (!resolution.hasImage && request.scheme == 'cid') {
      final id = htmlContentIdOf(request.src);
      if (id != null && id.isNotEmpty) {
        _missing.add(id);
        _changed();
      }
    }
  }

  /// Records an attachment the loader did not find.
  void missingAttachment(String contentId) {
    if (_loadMissing.add(contentId)) _changed();
  }

  /// Sets the live state of the image [token].
  void setImage(
    Object token,
    HtmlImageLoadState state, {
    int decodedBytes = 0,
  }) {
    final value = (state, decodedBytes);
    if (_images[token] == value) return;
    _images[token] = value;
    _changed();
  }

  /// Forgets the image [token] (it was disposed).
  void removeImage(Object token) {
    if (_images.remove(token) != null) _changed();
  }

  void _changed() {
    _cached = null;
    onChanged?.call();
  }

  /// The current report.
  HtmlImageReport get report => _cached ??= _compute();

  HtmlImageReport _compute() {
    var loaded = 0, pending = 0, failed = 0, decoded = 0;
    for (final (state, bytes) in _images.values) {
      switch (state) {
        case HtmlImageLoadState.pending:
          pending++;
        case HtmlImageLoadState.loaded:
          loaded++;
        case HtmlImageLoadState.failed:
          failed++;
      }
      decoded += bytes;
    }
    final missing = {..._missing, ..._loadMissing};
    if (_blockedImages == 0 &&
        _blockedBackgrounds == 0 &&
        _blockedTrackers == 0 &&
        missing.isEmpty &&
        _images.isEmpty) {
      return HtmlImageReport.empty;
    }
    return HtmlImageReport(
      blockedImages: _blockedImages,
      blockedBackgrounds: _blockedBackgrounds,
      blockedTrackers: _blockedTrackers,
      blockedHosts: Set.unmodifiable(_hosts),
      blockedRequests: List.unmodifiable(_requests),
      missingAttachments: Set.unmodifiable(missing),
      loadedImages: loaded,
      pendingImages: pending,
      failedImages: failed,
      decodedBytes: decoded,
    );
  }
}

/// The Content-ID of a `cid:` source, or null when it is malformed.
String? htmlContentIdOf(String src) {
  if (src.length < 4 || src.substring(0, 4).toLowerCase() != 'cid:') {
    return null;
  }
  try {
    return Uri.decodeComponent(
      src.substring(4),
    ).replaceAll(RegExp(r'^<|>$'), '');
  } on ArgumentError {
    return null;
  }
}
