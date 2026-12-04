import 'package:html/dom.dart' as dom;
import 'package:flutter/foundation.dart' show internal;

import '../css/css_length.dart' show CssLength, CssLengthUnit;
import '../parsing/url_normalizer.dart';

/// Why an image looks like a tracking pixel (see
/// [HtmlTrackerHeuristics.classify]).
enum HtmlTrackerSignal {
  /// A tracking pixel's declared size ([HtmlTrackerHeuristics.isTrackerSize]):
  /// every declared side at most [HtmlTrackerHeuristics.maxTrackerSide] px,
  /// such as `width="1" height="1"` or a lone `width:0`. A `1x20` spacer and
  /// a `600x1` rule are not.
  tinyImage,

  /// The image is not visible: `visibility:hidden`, `opacity:0`, or inside
  /// a zero-sized box that clips its overflow.
  hiddenImage,

  /// The URL path looks like an open-tracking endpoint (see
  /// [HtmlTrackerHeuristics.isTrackingUrl]).
  trackingUrl,

  /// The host is one of the host's tracker hosts, or a subdomain of one
  /// (see [HtmlTrackerHeuristics.matchesHost]).
  trackerHost,
}

/// The one tracking-pixel heuristic of the package, shared by the document
/// analysis, the render report and the image policy.
///
/// It is a heuristic, not a blocklist: no host list ships with the package,
/// so nothing needs updates or phones home. A host that maintains a list
/// passes it as `trackerHosts`.
///
/// ```dart
/// final signals = HtmlTrackerHeuristics.classify(
///   Uri.parse('https://mail.example.com/wf/open?u=1'),
///   declaredWidth: 1,
///   declaredHeight: 1,
/// );
/// // {HtmlTrackerSignal.tinyImage, HtmlTrackerSignal.trackingUrl}
/// ```
abstract final class HtmlTrackerHeuristics {
  /// The largest declared side, in logical px, of a tracking pixel or
  /// spacer. The renderer shows no placeholder for a blocked image this
  /// small.
  static const double maxTrackerSide = 2;

  /// Whether a declared size is a tracking pixel's: at least one side is
  /// declared and every declared side is at most [maxTrackerSide] px. So
  /// `1x1`, `0x0`, a lone `width=1` and a lone `height=1` are, while a
  /// `1x20` spacer and a `600x1` rule are not.
  ///
  /// [relativeSize] says that a side is declared relative to the
  /// container (`width="100%"`, `width:50%`). Such an image takes its
  /// container's size, so a full-width `width="100%" height="1"` divider
  /// is a rule, not a tracking pixel; only a fixed side of 0 (an image
  /// that cannot show) still makes it one.
  ///
  /// The image policy skips such images (`HtmlImageRequest.looksLikeTracker`)
  /// and [classify] reports them as [HtmlTrackerSignal.tinyImage].
  static bool isTrackerSize({
    double? declaredWidth,
    double? declaredHeight,
    bool relativeSize = false,
  }) {
    if (relativeSize) return declaredWidth == 0 || declaredHeight == 0;
    if (declaredWidth == null && declaredHeight == null) return false;
    return (declaredWidth == null || declaredWidth <= maxTrackerSide) &&
        (declaredHeight == null || declaredHeight <= maxTrackerSide);
  }

  /// The tracker signals of an image at [uri]. Only `http:` and `https:`
  /// URIs get signals; a null or other URI gives an empty set.
  ///
  /// [declaredWidth] and [declaredHeight] are the image's declared size in
  /// logical px (CSS first, else the attribute), [relativeSize] whether a
  /// side is declared as a percentage (see [isTrackerSize]), [hidden]
  /// whether it is invisible, and [trackerHosts] the host's own list of
  /// tracker domains.
  static Set<HtmlTrackerSignal> classify(
    Uri? uri, {
    double? declaredWidth,
    double? declaredHeight,
    bool hidden = false,
    Set<String> trackerHosts = const {},
    bool relativeSize = false,
  }) {
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
      return const {};
    }
    final signals = <HtmlTrackerSignal>{
      if (isTrackerSize(
        declaredWidth: declaredWidth,
        declaredHeight: declaredHeight,
        relativeSize: relativeSize,
      ))
        HtmlTrackerSignal.tinyImage,
      if (hidden) HtmlTrackerSignal.hiddenImage,
      if (isTrackingUrl(uri)) HtmlTrackerSignal.trackingUrl,
      if (trackerHosts.isNotEmpty && matchesHost(uri.host, trackerHosts))
        HtmlTrackerSignal.trackerHost,
    };
    return signals.isEmpty ? const {} : Set.unmodifiable(signals);
  }

  /// Last path segments of open-tracking endpoints, lower case.
  static const Set<String> trackingFileNames = {
    'open',
    'open.gif',
    'open.png',
    'open.php',
    'open.aspx',
    'o.gif',
    'pixel',
    'pixel.gif',
    'pixel.png',
    'beacon',
    'beacon.gif',
    'track.gif',
  };

  /// Pairs of consecutive path segments of open-tracking endpoints, lower
  /// case.
  static const List<(String, String)> trackingPathPairs = [
    ('track', 'open'),
    ('wf', 'open'),
    ('trk', 'open'),
    ('e', 'o'),
  ];

  /// Whether [uri]'s path looks like an open-tracking endpoint, compared
  /// case-insensitively with plain string operations: its last segment is
  /// one of [trackingFileNames], or it has one of the consecutive segment
  /// pairs of [trackingPathPairs] (`/track/open`, `/wf/open`, `/trk/open`,
  /// `/e/o`). Image file names that merely contain such words
  /// (`/images/open-logo.png`, `/pixel-art.jpg`) do not match.
  static bool isTrackingUrl(Uri uri) {
    final path = uri.path;
    if (path.isEmpty) return false;
    final segments = path.toLowerCase().split('/');
    var last = segments.length - 1;
    while (last >= 0 && segments[last].isEmpty) {
      last--;
    }
    if (last < 0) return false;
    if (trackingFileNames.contains(segments[last])) return true;
    for (var i = 0; i < last; i++) {
      final segment = segments[i];
      if (segment.isEmpty || segment.length > 5) continue;
      for (final (first, second) in trackingPathPairs) {
        if (segment == first && segments[i + 1] == second) return true;
      }
    }
    return false;
  }

  /// Whether [host] is one of [hosts] or a subdomain of one. Both sides
  /// are compared in their ASCII (punycode) form, lower case, without a
  /// leading `www.` or a trailing dot.
  static bool matchesHost(String host, Set<String> hosts) {
    if (hosts.isEmpty || host.isEmpty) return false;
    final normalized = _normalizedHosts[hosts] ??= {
      for (final entry in hosts)
        if (_bare(entry) case final bare when bare.isNotEmpty) bare,
    };
    var candidate = _bare(host);
    while (candidate.isNotEmpty) {
      if (normalized.contains(candidate)) return true;
      final dot = candidate.indexOf('.');
      if (dot < 0) return false;
      candidate = candidate.substring(dot + 1);
    }
    return false;
  }

  static final Expando<Set<String>> _normalizedHosts = Expando('tracker hosts');

  static String _bare(String host) {
    var value = HtmlNormalizedUrl.hostToAscii(host.trim());
    if (value.endsWith('.')) value = value.substring(0, value.length - 1);
    if (value.startsWith('www.')) value = value.substring(4);
    return value;
  }
}

/// Whether [image] declares a side relative to its container: its CSS
/// [width] or [height] is a percentage, or (without a CSS side) its
/// `width` or `height` attribute is one. See
/// [HtmlTrackerHeuristics.isTrackerSize]. Internal to the package.
@internal
bool declaresRelativeImageSize(
  dom.Element image,
  CssLength? width,
  CssLength? height,
) {
  bool relative(CssLength? length, String attribute) {
    if (length != null && !length.isAuto) {
      return length.unit == CssLengthUnit.percent;
    }
    if (length != null) return false;
    return image.attributes[attribute]?.trim().endsWith('%') ?? false;
  }

  return relative(width, 'width') || relative(height, 'height');
}
