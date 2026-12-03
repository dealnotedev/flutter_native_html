import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// Builds an email `<img>`.
///
/// The image keeps showing its previous frame while a replacement provider
/// decodes (no blank flash on rebuilds), and an image that failed to load is
/// requested again when it is rebuilt at least [htmlImageRetryDelay] after the
/// failure: the failed entry has been evicted from the image cache, so the
/// new request reloads it. The widget built by [errorBuilder] is wrapped in an
/// [HtmlImageFailure] marker so enclosing layout can tell a failed image from
/// a pending one.
///
/// In a message adapted to a dark canvas, [backplateColor] paints a plate
/// (rounded by [backplateRadius]) behind the image, which transparent pixels
/// show, and [dimming] darkens the pixels by that share (0 to 1) without
/// changing their alpha.
Widget buildHtmlImage({
  required bool pauseOffscreenAnimations,
  required ImageProvider image,
  double? width,
  double? height,
  BoxFit? fit,
  AlignmentGeometry alignment = Alignment.center,
  String? semanticLabel,
  bool excludeFromSemantics = false,
  bool animate = true,
  ImageErrorWidgetBuilder? errorBuilder,
  Color? backplateColor,
  double backplateRadius = 0,
  double dimming = 0,
}) {
  final shade = dimming <= 0
      ? null
      : Color.from(
          alpha: 1,
          red: 1 - dimming.clamp(0.0, 1.0),
          green: 1 - dimming.clamp(0.0, 1.0),
          blue: 1 - dimming.clamp(0.0, 1.0),
        );
  final built = _RetryingImage(
    image: image,
    build: (onError) {
      final standardImage = Image(
        image: image,
        width: width,
        height: height,
        fit: fit,
        alignment: alignment,
        semanticLabel: semanticLabel,
        excludeFromSemantics: excludeFromSemantics,
        // Multiplying by a grey darkens the pixels and keeps their alpha.
        color: shade,
        colorBlendMode: shade == null ? null : BlendMode.modulate,
        gaplessPlayback: true,
        // The plate is behind the image only: an image that fails shows its
        // error widget (its alt text, in the adapted text colour) on the
        // dark canvas, not on a light plate.
        frameBuilder: backplateColor == null
            ? null
            : (context, child, frame, synchronous) => HtmlImageBackplate(
                color: backplateColor,
                radius: backplateRadius,
                child: child,
              ),
        errorBuilder: (context, error, stackTrace) {
          onError();
          return HtmlImageFailure(
            child:
                errorBuilder?.call(context, error, stackTrace) ??
                const SizedBox.shrink(),
          );
        },
      );
      if (!pauseOffscreenAnimations || kIsWeb) return standardImage;
      if (!animate) return TickerMode(enabled: false, child: standardImage);
      return _HtmlImage(image: standardImage);
    },
  );
  return built;
}

/// The light plate behind an image in a message adapted to a dark canvas
/// (see `HtmlDarkImageTreatment`). It paints exactly the image's box.
class HtmlImageBackplate extends StatelessWidget {
  /// Paints [color] behind [child], with corners rounded by [radius].
  const HtmlImageBackplate({
    super.key,
    required this.color,
    this.radius = 0,
    required this.child,
  });

  /// The plate's colour.
  final Color color;

  /// The plate's corner radius in logical px.
  final double radius;

  /// The image.
  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: color,
      borderRadius: radius > 0 ? BorderRadius.circular(radius) : null,
    ),
    child: child,
  );
}

/// The minimum time between a failed load and its retry when the document is
/// rebuilt. Bounds reload traffic while the document rebuilds every frame (for
/// example during a theme animation).
const Duration htmlImageRetryDelay = Duration(seconds: 2);

/// Marks the widget shown for an image that failed to load.
class HtmlImageFailure extends SingleChildRenderObjectWidget {
  /// Wraps the error widget [child].
  const HtmlImageFailure({super.key, super.child});

  @override
  RenderHtmlImageFailure createRenderObject(BuildContext context) =>
      RenderHtmlImageFailure();
}

/// Render object of [HtmlImageFailure].
class RenderHtmlImageFailure extends RenderProxyBox {
  /// Creates the marker render object.
  RenderHtmlImageFailure();

  // The error widget's baseline, or none. RenderProxyBox would report a
  // missing dry baseline as unsupported (an assertion in debug builds) where
  // the actual baseline is simply null.
  @override
  double? computeDryBaseline(
    covariant BoxConstraints constraints,
    TextBaseline baseline,
  ) => child?.getDryBaseline(constraints, baseline);

  /// Whether the single-child chain starting at [node] shows a failed image
  /// (as opposed to a pending or decoded one).
  static bool showsFailure(RenderObject? node) {
    while (node != null) {
      if (node is RenderHtmlImageFailure) return true;
      if (node is RenderImage) return false;
      if (node is! RenderObjectWithChildMixin) return false;
      node = node.child;
    }
    return false;
  }
}

class _RetryingImage extends StatefulWidget {
  const _RetryingImage({required this.image, required this.build});

  final ImageProvider image;
  final Widget Function(VoidCallback onError) build;

  @override
  State<_RetryingImage> createState() => _RetryingImageState();
}

class _RetryingImageState extends State<_RetryingImage> {
  int _generation = 0;

  /// Frame time stamp of the first build that showed the failure.
  Duration? _failedAt;

  // Frame time stamps are monotonic and follow the test clock, unlike a
  // Stopwatch.
  static Duration get _now =>
      SchedulerBinding.instance.currentSystemFrameTimeStamp;

  void _onError() => _failedAt ??= _now;

  @override
  void didUpdateWidget(covariant _RetryingImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final failedAt = _failedAt;
    if (widget.image != oldWidget.image) {
      _failedAt = null;
    } else if (failedAt != null && _now - failedAt >= htmlImageRetryDelay) {
      // An equal provider would reuse the failed stream. A new subtree
      // resolves it again; the failed cache entry has been evicted.
      _failedAt = null;
      _generation++;
    }
  }

  @override
  Widget build(BuildContext context) =>
      KeyedSubtree(key: ValueKey(_generation), child: widget.build(_onError));
}

/// Keeps animated images from repainting the rest of the document or running
/// while clipped out of the viewport.
class _HtmlImage extends StatefulWidget {
  const _HtmlImage({required this.image});

  final Image image;

  @override
  State<_HtmlImage> createState() => _HtmlImageState();
}

class _HtmlImageState extends State<_HtmlImage> with WidgetsBindingObserver {
  final _rawImageKey = GlobalKey();
  late final _imageContext = DisposableBuildContext(this);
  late final _listener = ImageStreamListener(
    _onFrame,
    onError: _onError,
    reportErrors: false,
  );
  ImageStream? _stream;
  ImageStreamCompleterHandle? _keepAlive;
  ImageInfo? _frame;

  /// Whether [_frame] belongs to the previous provider. It stays on screen
  /// until the new provider delivers its first frame (gapless playback).
  bool _staleFrame = false;
  Object? _error;
  StackTrace? _stackTrace;
  bool _animated = false;
  bool _visible = true;
  bool _listening = false;
  bool _animationsEnabled = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAccessibilityFeatures() => setState(() {});

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _animationsEnabled =
        TickerMode.valuesOf(context).enabled &&
        !(MediaQuery.maybeDisableAnimationsOf(context) ?? false);
    _resolveImage();
    _updateSubscription();
  }

  @override
  void didUpdateWidget(covariant _HtmlImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.image.image != oldWidget.image.image) _resolveImage();
    _updateSubscription();
  }

  void _resolveImage() {
    final stream = ScrollAwareImageProvider(
      context: _imageContext,
      imageProvider: widget.image.image,
    ).resolve(createLocalImageConfiguration(context));
    if (_stream != null && _stream!.key == stream.key) return;
    _stopListening();
    _keepAlive?.dispose();
    _keepAlive = null;
    _staleFrame = _frame != null;
    _error = null;
    _stackTrace = null;
    _animated = false;
    _visible = true;
    _stream = stream;
  }

  void _updateSubscription() {
    final shouldListen =
        _error == null &&
        (_frame == null || _staleFrame || (_animationsEnabled && _visible));
    if (shouldListen && !_listening) {
      final keepAlive = _keepAlive;
      _keepAlive = null;
      _listening = true;
      _stream!.addListener(_listener);
      keepAlive?.dispose();
    } else if (!shouldListen && _listening) {
      _keepAlive = _stream!.completer?.keepAlive();
      _stopListening();
    }
  }

  void _stopListening() {
    if (!_listening) return;
    _listening = false;
    _stream!.removeListener(_listener);
  }

  void _onFrame(ImageInfo frame, bool synchronousCall) {
    final previous = _frame;
    final replacesStale = _staleFrame;
    _staleFrame = false;
    _frame = frame;
    final image =
        (_rawImageKey.currentContext as RenderObjectElement?)?.renderObject;
    if (_animated && image is RenderImage && previous?.scale == frame.scale) {
      // Rebuilding Image below LayoutBuilder schedules a layout pass. Update
      // the render object directly once the animation has its own layer.
      image.image = frame.image.clone();
    } else {
      setState(() {
        _animated =
            _animated ||
            (previous != null && !replacesStale && !frame.isCloneOf(previous));
      });
    }
    previous?.dispose();
    _updateSubscription();
  }

  void _onError(Object error, StackTrace? stackTrace) {
    if (widget.image.errorBuilder == null) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'HTML image',
        ),
      );
    }
    setState(() {
      _error = error;
      _stackTrace = stackTrace;
    });
    _updateSubscription();
  }

  void _updateVisibility(bool visible) {
    _visible = visible;
    _updateSubscription();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stopListening();
    _keepAlive?.dispose();
    _frame?.dispose();
    _imageContext.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final spec = widget.image;
    final error = _error;
    final errorBuilder = spec.errorBuilder;
    if (error != null && errorBuilder != null) {
      return errorBuilder(context, error, _stackTrace);
    }
    Widget image = RawImage(
      key: _rawImageKey,
      image: _frame?.image,
      debugImageLabel: _frame?.debugLabel,
      scale: _frame?.scale ?? 1,
      width: spec.width,
      height: spec.height,
      fit: spec.fit,
      alignment: spec.alignment,
      filterQuality: spec.filterQuality,
      color: spec.color,
      colorBlendMode: spec.colorBlendMode,
      invertColors:
          (MediaQuery.maybeInvertColorsOf(context) ?? false) ||
          SemanticsBinding.instance.accessibilityFeatures.invertColors,
    );
    if (!spec.excludeFromSemantics) {
      image = Semantics(
        container: spec.semanticLabel != null,
        image: true,
        label: spec.semanticLabel ?? '',
        child: image,
      );
    }
    // The backplate (buildHtmlImage), as Image applies it.
    final frameBuilder = spec.frameBuilder;
    if (frameBuilder != null) {
      image = frameBuilder(context, image, _frame == null ? null : 0, false);
    }
    return _animated
        ? _AnimatedImageBoundary(
            onVisibilityChanged: _updateVisibility,
            child: image,
          )
        : image;
  }
}

class _AnimatedImageBoundary extends SingleChildRenderObjectWidget {
  const _AnimatedImageBoundary({
    required this.onVisibilityChanged,
    required super.child,
  });

  final ValueChanged<bool> onVisibilityChanged;

  @override
  _RenderAnimatedImageBoundary createRenderObject(BuildContext context) =>
      _RenderAnimatedImageBoundary(onVisibilityChanged);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderAnimatedImageBoundary renderObject,
  ) {
    renderObject.onVisibilityChanged = onVisibilityChanged;
  }
}

class _RenderAnimatedImageBoundary extends RenderRepaintBoundary {
  _RenderAnimatedImageBoundary(this.onVisibilityChanged);

  ValueChanged<bool> onVisibilityChanged;
  VoidCallback? _removeCompositionCallback;
  bool _reportedVisible = true;
  bool _visible = true;
  bool _reportScheduled = false;

  @override
  void performLayout() {
    super.performLayout();
    // Initially offstage render objects lay out without a paint pass.
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (attached) _reportVisibility(_intersectsViewport());
    });
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    // Runs even when the scroll viewport reuses this image's display list.
    _removeCompositionCallback ??= context.addCompositionCallback(_onCompose);
    super.paint(context, offset);
  }

  void _onCompose(Layer layer) {
    _queueVisibility(layer.attached && _intersectsViewport());
  }

  void _queueVisibility(bool visible) {
    _visible = visible;
    if (_reportScheduled || _visible == _reportedVisible) return;
    _reportScheduled = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _reportScheduled = false;
      if (attached) _reportVisibility(_visible);
    });
  }

  void _reportVisibility(bool visible) {
    if (visible == _reportedVisible) return;
    _reportedVisible = visible;
    onVisibilityChanged(visible);
  }

  bool _intersectsViewport() {
    var bounds = MatrixUtils.transformRect(getTransformTo(null), paintBounds);
    // Render transforms include fit-to-width and zoom. Ancestor clips include
    // the scroll viewport and the horizontal crop applied during zoom.
    RenderObject node = this;
    for (var parent = node.parent; parent != null; parent = node.parent) {
      if (!parent.paintsChild(node)) return false;
      final clip = parent.describeApproximatePaintClip(node);
      if (clip != null) {
        bounds = bounds.intersect(
          MatrixUtils.transformRect(parent.getTransformTo(null), clip),
        );
      }
      if (bounds.isEmpty || !bounds.isFinite) return false;
      node = parent;
    }
    final viewBounds = node is RenderView ? node.paintBounds : null;
    return !bounds.isEmpty &&
        (viewBounds == null || bounds.overlaps(viewBounds));
  }

  @override
  void dispose() {
    _removeCompositionCallback?.call();
    super.dispose();
  }
}
