import 'package:flutter/foundation.dart';

import 'html_image_request.dart';

/// Called with the images a message asked for and what became of them (see
/// [HtmlImageReport]).
typedef HtmlImageReportCallback = void Function(HtmlImageReport report);

/// What a rendered message did with its images: what the remote image
/// policy refused, which attachments were missing, and the current loading
/// state of the images shown.
///
/// A mail client builds its "Load remote images" banner from
/// [hasBlockedRemoteContent] and a separate "N trackers blocked" line from
/// [blockedTrackers]. Reported through `HtmlRenderConfig.onImageReport`.
///
/// Images inside `display: none` subtrees are neither counted nor fetched
/// (a WebView would fetch them).
@immutable
class HtmlImageReport {
  /// Creates a report.
  const HtmlImageReport({
    this.blockedImages = 0,
    this.blockedBackgrounds = 0,
    this.blockedTrackers = 0,
    this.blockedHosts = const {},
    this.blockedRequests = const [],
    this.missingAttachments = const {},
    this.loadedImages = 0,
    this.pendingImages = 0,
    this.failedImages = 0,
    this.decodedBytes = 0,
  });

  /// A report of a message without images (or one that failed to render).
  static const empty = HtmlImageReport();

  /// The most [blockedRequests] kept; the counts stay exact.
  static const int maxBlockedRequests = 1000;

  /// `<img>` requests (after the `srcset` choice) the policy refused,
  /// trackers excluded.
  final int blockedImages;

  /// Background and list-marker requests the policy refused.
  final int blockedBackgrounds;

  /// Refused requests that look like tracking pixels
  /// ([HtmlImageRequest.looksLikeTracker]). A 1x1 pixel under the blocking
  /// policy counts here, not in [blockedImages].
  final int blockedTrackers;

  /// The (punycode) hosts of the refused requests, trackers excluded.
  final Set<String> blockedHosts;

  /// The refused requests, trackers excluded, in document order. At most
  /// [maxBlockedRequests] are kept.
  final List<HtmlImageRequest> blockedRequests;

  /// `cid:` Content-IDs found neither in the attachment map nor through the
  /// attachment loader.
  final Set<String> missingAttachments;

  /// `<img>` elements whose bytes arrived (even when their pixels are not
  /// decoded yet, see `HtmlImageLoading`).
  final int loadedImages;

  /// `<img>` elements still loading.
  final int pendingImages;

  /// `<img>` elements that failed to load or decode.
  final int failedImages;

  /// The memory held by the decoded frames of the view's images, in bytes
  /// (width x height x 4 each).
  final int decodedBytes;

  /// Whether the policy refused any remote image or background other than
  /// a tracker: a "load remote images" affordance is worth showing.
  bool get hasBlockedRemoteContent => blockedImages + blockedBackgrounds > 0;

  /// A copy with the given fields replaced.
  HtmlImageReport copyWith({
    int? blockedImages,
    int? blockedBackgrounds,
    int? blockedTrackers,
    Set<String>? blockedHosts,
    List<HtmlImageRequest>? blockedRequests,
    Set<String>? missingAttachments,
    int? loadedImages,
    int? pendingImages,
    int? failedImages,
    int? decodedBytes,
  }) => HtmlImageReport(
    blockedImages: blockedImages ?? this.blockedImages,
    blockedBackgrounds: blockedBackgrounds ?? this.blockedBackgrounds,
    blockedTrackers: blockedTrackers ?? this.blockedTrackers,
    blockedHosts: blockedHosts ?? this.blockedHosts,
    blockedRequests: blockedRequests ?? this.blockedRequests,
    missingAttachments: missingAttachments ?? this.missingAttachments,
    loadedImages: loadedImages ?? this.loadedImages,
    pendingImages: pendingImages ?? this.pendingImages,
    failedImages: failedImages ?? this.failedImages,
    decodedBytes: decodedBytes ?? this.decodedBytes,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is HtmlImageReport &&
          other.blockedImages == blockedImages &&
          other.blockedBackgrounds == blockedBackgrounds &&
          other.blockedTrackers == blockedTrackers &&
          other.loadedImages == loadedImages &&
          other.pendingImages == pendingImages &&
          other.failedImages == failedImages &&
          other.decodedBytes == decodedBytes &&
          setEquals(other.blockedHosts, blockedHosts) &&
          setEquals(other.missingAttachments, missingAttachments) &&
          listEquals(other.blockedRequests, blockedRequests);

  @override
  int get hashCode => Object.hash(
    blockedImages,
    blockedBackgrounds,
    blockedTrackers,
    Object.hashAllUnordered(blockedHosts),
    Object.hashAll(blockedRequests),
    Object.hashAllUnordered(missingAttachments),
    loadedImages,
    pendingImages,
    failedImages,
    decodedBytes,
  );

  @override
  String toString() =>
      'HtmlImageReport(blocked: $blockedImages images, '
      '$blockedBackgrounds backgrounds, $blockedTrackers trackers, '
      'hosts: $blockedHosts, missing: $missingAttachments, '
      'loaded: $loadedImages, pending: $pendingImages, '
      'failed: $failedImages, decoded: $decodedBytes B)';
}
