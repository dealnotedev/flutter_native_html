import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../../config/html_image_request.dart';
import '../../config/html_image_resolver.dart';

/// The reader's consent to load the remote images of the message a view
/// shows (`HtmlEmailController.loadRemoteImages`). Internal: one per view,
/// reset for every new message and never persisted.
///
/// While it is not granted, the builder puts a [HtmlImageConsentSlot]
/// next to each blocked remote image (and a consent layer in each blocked
/// background) holding what a build with the consenting resolver would
/// show, built from plain values; nothing is resolved or loaded. Granting
/// switches them in place.
class HtmlImageConsent extends ChangeNotifier implements ValueListenable<bool> {
  bool _granted = false;
  bool _includeTrackers = false;
  HtmlImageResolver? _resolver;

  /// Whether the reader agreed to load this message's remote images.
  @override
  bool get value => _granted;

  /// Whether [value]; see there.
  bool get granted => _granted;

  /// Whether tracking pixels are fetched too (never displayed).
  bool get includeTrackers => _includeTrackers;

  /// The consenting resolver in effect after [grant].
  HtmlImageResolver? get resolver => _resolver;

  // --- Build bookkeeping (reset by [beginBuild]) ---

  /// The resolver the current build blocks images with, and its consenting
  /// variant (null when it has none).
  HtmlImageResolver? _baseResolver;
  HtmlImageResolver? _offered;
  bool _offeredResolved = false;

  /// Providers the consent slots of this build would show.
  final List<ImageProvider> deferred = [];

  /// The tracking pixels of this build (for [includeTrackers]).
  final List<HtmlImageRequest> trackers = [];

  /// Whether a blocked image of this build could not get a slot (a hidden
  /// placeholder has no box to switch): granting rebuilds the message.
  bool needsRebuild = false;

  /// Background layers of this build waiting for consent.
  int deferredBackgrounds = 0;

  /// Whether this build adapted the message's colours (dark mode): its
  /// surfaces depend on which backgrounds paint, so granting with
  /// [deferredBackgrounds] rebuilds it.
  bool adapted = false;

  final _fetched = <String>{};

  /// A build of the message with [resolver] starts.
  void beginBuild(HtmlImageResolver resolver) {
    deferred.clear();
    trackers.clear();
    needsRebuild = false;
    deferredBackgrounds = 0;
    adapted = false;
    if (!identical(resolver, _baseResolver)) {
      _baseResolver = resolver;
      _offered = null;
      _offeredResolved = false;
    }
  }

  /// The consenting variant of the build's resolver; null when it has none
  /// or the consent is granted (the build already uses it).
  HtmlImageResolver? get offered {
    if (_granted) return null;
    if (!_offeredResolved) {
      _offeredResolved = true;
      _offered = _baseResolver?.allowingRemoteImages();
    }
    return _offered;
  }

  /// The resolution [request] (blocked for its remote source) gets once the
  /// reader agrees, or null when it would stay blocked. Resolving decides
  /// policy only: nothing is loaded.
  HtmlImageResolution? consentingResolution(HtmlImageRequest request) {
    final resolver = offered;
    if (resolver == null) return null;
    final resolution = resolver.resolveRequest(request);
    return resolution.hasImage ? resolution : null;
  }

  /// Notes a tracking pixel of the build; with the trackers consent it is
  /// fetched at once.
  void noteTracker(HtmlImageRequest request) {
    trackers.add(request);
    if (_granted && _includeTrackers) _fetchTracker(request);
  }

  /// Grants the consent with the consenting [resolver]. Tracking pixels are
  /// fetched (never shown) with [includeTrackers]. Notifies the slots.
  void grant(HtmlImageResolver resolver, {required bool includeTrackers}) {
    _granted = true;
    _includeTrackers = includeTrackers;
    _resolver = resolver;
    if (includeTrackers) {
      for (final request in trackers) {
        _fetchTracker(request);
      }
    }
    notifyListeners();
  }

  /// Fetches the tracking pixel [request] (resolved as a visible image of no
  /// declared size, so the policy's tracker rule lets it through) and
  /// drops it once it arrives.
  void _fetchTracker(HtmlImageRequest request) {
    final resolver = _resolver;
    if (resolver == null || !_fetched.add(request.src)) return;
    final resolution = resolver.resolveRequest(
      HtmlImageRequest(
        src: request.src,
        kind: request.kind,
        tag: request.tag,
        attributes: request.attributes,
        // Neither its size nor its visibility: either would make the
        // policy skip it as a tracker again.
        isHidden: false,
        documentBaseUri: request.documentBaseUri,
      ),
    );
    final provider = resolution.provider;
    if (provider == null) return;
    final stream = provider.resolve(ImageConfiguration.empty);
    late final ImageStreamListener listener;
    listener = ImageStreamListener(
      (_, _) => stream.removeListener(listener),
      onError: (_, _) => stream.removeListener(listener),
    );
    stream.addListener(listener);
  }

  /// Withdraws the consent (another message), without notifying: the new
  /// message is built anyway.
  void withdraw() {
    _granted = false;
    _includeTrackers = false;
    _resolver = null;
    _fetched.clear();
  }
}

/// Gives the message's consent slots the view's [HtmlImageConsent].
/// Internal.
class HtmlImageConsentScope extends InheritedNotifier<HtmlImageConsent> {
  /// Provides [consent] to [child].
  const HtmlImageConsentScope({
    super.key,
    required HtmlImageConsent consent,
    required super.child,
  }) : super(notifier: consent);

  /// The consent of the view around [context], without depending on it
  /// (the builder reads it while building).
  static HtmlImageConsent? peek(BuildContext context) =>
      context.getInheritedWidgetOfExactType<HtmlImageConsentScope>()?.notifier;

  /// The consent of the view around [context], rebuilding [context] when
  /// it is granted.
  static HtmlImageConsent? of(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<HtmlImageConsentScope>()
      ?.notifier;
}

/// Shows [blocked] until the reader agrees to load the message's remote
/// images, then [loaded]: what a build with the consenting resolver shows
/// in the same place (built beforehand from plain values; its image is not
/// resolved before it is shown). Internal.
///
/// It adds no render object: while blocked, the layout is exactly the one
/// without it.
class HtmlImageConsentSlot extends StatelessWidget {
  /// Switches from [blocked] to [loaded].
  const HtmlImageConsentSlot({
    super.key,
    required this.blocked,
    required this.loaded,
  });

  /// What shows while the remote image is blocked.
  final Widget blocked;

  /// What shows once it may load.
  final Widget loaded;

  @override
  Widget build(BuildContext context) =>
      HtmlImageConsentScope.of(context)?.granted ?? false ? loaded : blocked;
}
