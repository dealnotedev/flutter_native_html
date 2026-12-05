// Named parameters cannot initialize the private fields of render objects.
// ignore_for_file: prefer_initializing_formals

import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../accessibility/image_animation.dart';
import '../config/html_accessibility_config.dart';
import '../config/html_image_info.dart';
import '../config/html_image_providers.dart';
import '../config/html_remote_image_policy.dart';
import '../config/html_svg.dart';
import '../config/remote_image_provider.dart';
import '../images/attachment_image.dart';
import '../images/encoded_bytes.dart';
import '../images/image_report_recorder.dart';
import '../images/image_size_memory.dart';
import '../images/image_sniff.dart';
import '../images/image_view_scope.dart';
import '../images/svg_payload.dart';
import '../images/svg_sanitizer.dart';

/// What an image slot needs beyond its bitmap: the view it belongs to (for
/// the report, retries and deferred decoding) and the host's loading, error
/// and SVG hooks.
@immutable
class HtmlImageSlotOptions {
  /// Describes an image slot.
  const HtmlImageSlotOptions({
    this.info,
    this.scope,
    this.reservesBox = false,
    this.intrinsicHint,
    this.loadingBuilder,
    this.onError,
    this.svgBuilder,
    this.decodeScale = 1,
    this.runtime,
  });

  /// The image, for the host's callbacks and builders.
  final HtmlImageInfo? info;

  /// The view's images.
  final HtmlImageViewScope? scope;

  /// Whether the image's box is known before it decodes (a declared or
  /// provisional box), so a loading widget can fill it.
  final bool reservesBox;

  /// The image's intrinsic size in logical px, when known before it decodes
  /// (a host hint or a remembered size).
  final Size? intrinsicHint;

  /// Builds the loading widget.
  final HtmlImageLoadingBuilder? loadingBuilder;

  /// Called once per failure.
  final HtmlImageErrorCallback? onError;

  /// Shows SVG images.
  final HtmlSvgBuilder? svgBuilder;

  /// Device pixels per laid-out logical pixel (pixel ratio times the zoom
  /// limit): a wider layout than the decode width upgrades the decode.
  final double decodeScale;

  /// Receives what the slot learns at run time (the natural size).
  final HtmlImageRuntime? runtime;

  @override
  bool operator ==(Object other) =>
      other is HtmlImageSlotOptions &&
      other.info == info &&
      identical(other.scope, scope) &&
      other.reservesBox == reservesBox &&
      other.intrinsicHint == intrinsicHint &&
      other.loadingBuilder == loadingBuilder &&
      other.onError == onError &&
      other.svgBuilder == svgBuilder &&
      other.decodeScale == decodeScale &&
      identical(other.runtime, runtime);

  @override
  int get hashCode => Object.hash(
    info,
    scope,
    reservesBox,
    intrinsicHint,
    loadingBuilder,
    onError,
    svgBuilder,
    decodeScale,
    runtime,
  );
}

/// What an image learned after its build (read by its gesture callbacks).
class HtmlImageRuntime {
  /// The decoded image's intrinsic size in logical px, once known.
  Size? naturalSize;
}

/// Builds an email `<img>`.
///
/// The image keeps showing its previous frame while a replacement provider
/// decodes (no blank flash on rebuilds), and an image that failed to load is
/// requested again when it is rebuilt at least [htmlImageRetryDelay] after the
/// failure, or when its view retries its failed images: the failed entry has
/// been evicted from the image cache, so the new request reloads it. The
/// widget built by [errorBuilder] is wrapped in an [HtmlImageFailure] marker
/// so enclosing layout can tell a failed image from a pending one.
///
/// Before the first frame the image takes the box its intrinsic size gives
/// it when that is known (from its header or a remembered size), and shows
/// the host's loading widget there. The package's own images decode only
/// near the viewport (see `HtmlImageLoading`), and a decode narrower than
/// the laid-out image is upgraded after layout. SVG documents go to the
/// host's SVG builder.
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
  String? semanticTooltip,
  HtmlImageAnimation animation = HtmlImageAnimation.followPlatform,
  bool? prefersReducedMotion,
  bool excludeFromSemantics = false,
  bool animate = true,
  ImageErrorWidgetBuilder? errorBuilder,
  Color? backplateColor,
  double backplateRadius = 0,
  double dimming = 0,
  HtmlImageSlotOptions options = const HtmlImageSlotOptions(),
}) {
  final shade = dimming <= 0
      ? null
      : Color.from(
          alpha: 1,
          red: 1 - dimming.clamp(0.0, 1.0),
          green: 1 - dimming.clamp(0.0, 1.0),
          blue: 1 - dimming.clamp(0.0, 1.0),
        );
  return _HtmlImageSlot(
    image: image,
    width: width,
    height: height,
    options: options,
    errorBuilder: errorBuilder,
    backplateColor: backplateColor,
    backplateRadius: backplateRadius,
    build: (provider, frameBuilder, slotErrorBuilder) {
      final standardImage = Image(
        image: provider,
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
        frameBuilder: frameBuilder,
        errorBuilder: slotErrorBuilder,
      );
      return _HtmlImagePresentation(
        image: standardImage,
        tooltip: semanticTooltip,
        pauseOffscreen: pauseOffscreenAnimations,
        animation: animate ? animation : HtmlImageAnimation.never,
        prefersReducedMotion: prefersReducedMotion,
      );
    },
  );
}

typedef _ImageWidgetBuilder =
    Widget Function(
      ImageProvider provider,
      ImageFrameBuilder frameBuilder,
      ImageErrorWidgetBuilder errorBuilder,
    );

class _HtmlImageSlot extends StatefulWidget {
  const _HtmlImageSlot({
    required this.image,
    required this.width,
    required this.height,
    required this.options,
    required this.errorBuilder,
    required this.backplateColor,
    required this.backplateRadius,
    required this.build,
  });

  final ImageProvider image;
  final double? width;
  final double? height;
  final HtmlImageSlotOptions options;
  final ImageErrorWidgetBuilder? errorBuilder;
  final Color? backplateColor;
  final double backplateRadius;
  final _ImageWidgetBuilder build;

  @override
  State<_HtmlImageSlot> createState() => _HtmlImageSlotState();
}

class _HtmlImageSlotState extends State<_HtmlImageSlot>
    implements HtmlImageSlotHandle {
  int _generation = 0;

  /// Frame time stamp of the failure, for the retry on rebuild.
  Duration? _failedAt;

  /// The decode width chosen after layout, when wider than the build's.
  int? _upgradedWidth;

  ImageStream? _stream;
  ImageStreamListener? _listener;
  ImageChunkEvent? _progress;
  bool _hasFrame = false;
  Object? _error;
  bool _errorReported = false;
  int _decodedBytes = 0;

  /// The intrinsic size in logical px, once known (hint, header or frame).
  Size? _intrinsic;

  /// Whether the image may decode (always, unless its decode waits for the
  /// viewport). Requests made while it is closed wait for it.
  bool _gateOpen = true;
  final _gateWaiters = <VoidCallback>[];

  /// Whether a decoded image gave its bitmap back (far from the viewport):
  /// its box stays, drawn by a pending box of the same size.
  bool _dropped = false;

  /// Whether the decode of this image waits for the viewport.
  bool _defers = false;

  /// Whether the encoded bytes arrived (a deferred image counts as loaded).
  bool _bytesReady = false;
  int _headerRead = 0;

  /// Whether the failure came from reading the bytes, before any decode.
  bool _headerFailed = false;

  HtmlImageViewScope? get _scope => widget.options.scope;

  // Frame time stamps are monotonic and follow the test clock, unlike a
  // Stopwatch.
  static Duration get _now =>
      SchedulerBinding.instance.currentSystemFrameTimeStamp;

  /// The provider decoded, with the decode width chosen after layout.
  ImageProvider get _decodeProvider {
    final image = widget.image;
    final upgraded = _upgradedWidth;
    if (upgraded != null &&
        image is HtmlBoundedImage &&
        image.layoutSized &&
        image.targetWidth != null &&
        upgraded > image.targetWidth!) {
      return image.withTargetWidth(upgraded);
    }
    return image;
  }

  /// The provider resolved: [_decodeProvider], behind the decode gate when
  /// the decode waits for the viewport.
  ImageProvider get _provider => _defers && !_gateOpen
      ? _GatedImage(_decodeProvider, this)
      : _decodeProvider;

  @override
  bool get defersDecode => _defers;

  @override
  int get decodedBytes => _decodedBytes;

  @override
  void initState() {
    super.initState();
    _start();
  }

  void _start() {
    final scope = _scope;
    scope?.attach(this);
    _intrinsic = widget.options.intrinsicHint ?? _rememberedSize(widget.image);
    _defers =
        scope != null &&
        !kIsWeb &&
        scope.loading.deferDecoding &&
        htmlReadsEncodedBytes(widget.image);
    // Without a scroll view every image is visible; with one, the view's
    // visibility opens the gate after the first layout.
    _gateOpen = !_defers || !scope!.visibility.hasViewport;
    _dropped = false;
    _report();
    if (_defers) _readHeader();
  }

  /// The remembered intrinsic size of [image] in logical px.
  static Size? _rememberedSize(ImageProvider image) {
    final size = HtmlImageSizeMemory.instance.sizeOf(image);
    if (size == null) return null;
    final density = image is HtmlBoundedImage ? image.scale : 1.0;
    return size / density;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_dropped) _listen();
  }

  @override
  void didUpdateWidget(covariant _HtmlImageSlot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.options.scope, widget.options.scope)) {
      oldWidget.options.scope?.detach(this);
      oldWidget.options.scope?.recorder.removeImage(this);
    }
    if (widget.image != oldWidget.image ||
        !identical(oldWidget.options.scope, widget.options.scope)) {
      _stopListening();
      _upgradedWidth = null;
      _gateWaiters.clear();
      _reset();
      _start();
      _listen();
      return;
    }
    final failedAt = _failedAt;
    if (failedAt != null && _now - failedAt >= htmlImageRetryDelay) {
      _retry();
    }
  }

  void _reset() {
    _error = null;
    _errorReported = false;
    _headerFailed = false;
    _failedAt = null;
    _hasFrame = false;
    _progress = null;
    _decodedBytes = 0;
    _bytesReady = false;
    _stream = null;
  }

  @override
  void dispose() {
    _stopListening();
    _gateWaiters.clear();
    _scope?.detach(this);
    _scope?.recorder.removeImage(this);
    super.dispose();
  }

  // --- Loading ---

  void _listen() {
    final stream = _provider.resolve(createLocalImageConfiguration(context));
    if (_stream != null && _stream!.key == stream.key && _listener != null) {
      return;
    }
    _stopListening();
    _stream = stream;
    final listener = _listener = ImageStreamListener(
      _onImage,
      onChunk: _onChunk,
      onError: _onError,
    );
    stream.addListener(listener);
  }

  void _stopListening() {
    final listener = _listener;
    if (listener == null) return;
    _listener = null;
    _stream?.removeListener(listener);
  }

  /// Runs [resolve] once the image may decode.
  void _whenGateOpens(VoidCallback resolve) {
    if (_gateOpen) {
      resolve();
    } else {
      _gateWaiters.add(resolve);
    }
  }

  void _onImage(ImageInfo info, bool synchronousCall) {
    final image = info.image;
    final natural = Size(image.width / info.scale, image.height / info.scale);
    final decodedBytes = image.width * image.height * 4;
    info.dispose();
    final changed = !_hasFrame || _intrinsic != natural;
    _hasFrame = true;
    _bytesReady = true;
    _intrinsic = natural;
    _decodedBytes = decodedBytes;
    // A decoded-bytes budget is checked again once the bitmap is in.
    final scope = _scope;
    if (scope != null && scope.loading.maxDecodedBytes != null) {
      scope.visibility.schedule();
    }
    widget.options.runtime?.naturalSize = natural;
    // Stop listening: the image widget listens itself, and an animated
    // image must be free to pause while it is offscreen.
    scheduleMicrotask(_stopListening);
    _report();
    if (changed && !synchronousCall && mounted) setState(() {});
  }

  void _onChunk(ImageChunkEvent event) {
    _progress = event;
    if (widget.options.loadingBuilder != null && !_hasFrame && mounted) {
      setState(() {});
    }
  }

  void _onError(Object error, StackTrace? stack) {
    scheduleMicrotask(_stopListening);
    _fail(error, rebuild: _dropped);
  }

  /// Records a failure: reported once, and retried on a later rebuild.
  void _fail(Object error, {required bool rebuild}) {
    if (htmlIsCancellation(error)) return;
    _error = error;
    final svg = error is HtmlSvgPayload && widget.options.svgBuilder != null;
    // An SVG shown by the host's builder is not retried.
    if (!svg) _failedAt ??= _now;
    _report();

    if (!svg && !_errorReported) {
      _errorReported = true;
      final callback = widget.options.onError;
      final info = widget.options.info;
      if (callback != null && info != null) {
        try {
          callback(info, htmlPublicImageError(error));
        } catch (callbackError, stack) {
          FlutterError.reportError(
            FlutterErrorDetails(
              exception: callbackError,
              stack: stack,
              library: 'flutter_native_html',
              context: ErrorDescription('in HtmlRenderConfig.onImageError'),
            ),
          );
        }
      }
    }
    if (rebuild && mounted) setState(() {});
  }

  /// Reads the image's bytes and, from its header, its intrinsic size, so a
  /// deferred image takes its final box before it decodes.
  Future<void> _readHeader() async {
    final generation = ++_headerRead;
    final image = widget.image;
    final scope = _scope;
    try {
      final encoded = await htmlLoadEncodedBytes(
        image,
        scope: scope,
        onProgress: (received, total) {
          if (!mounted || generation != _headerRead) return;
          _onChunk(
            ImageChunkEvent(
              cumulativeBytesLoaded: received,
              expectedTotalBytes: total,
            ),
          );
        },
      );
      if (!mounted || generation != _headerRead) return;
      if (htmlLooksLikeSvg(encoded.bytes, contentType: encoded.contentType)) {
        // Not a bitmap: there is nothing to decode.
        _bytesReady = true;
        _headerFailed = true;
        _fail(HtmlSvgPayload(encoded.bytes), rebuild: true);
        return;
      }
      final buffer = await ui.ImmutableBuffer.fromUint8List(encoded.bytes);
      final ui.ImageDescriptor descriptor;
      try {
        descriptor = await ui.ImageDescriptor.encoded(buffer);
      } finally {
        buffer.dispose();
      }
      final pixels = Size(
        descriptor.width.toDouble(),
        descriptor.height.toDouble(),
      );
      descriptor.dispose();
      HtmlImageSizeMemory.instance.remember(image, pixels);
      if (!mounted || generation != _headerRead) return;
      final density = image is HtmlBoundedImage ? image.scale : 1.0;
      _bytesReady = true;
      final natural = pixels / density;
      final changed = _intrinsic != natural;
      _intrinsic = natural;
      _report();
      if (changed) setState(() {});
    } catch (error) {
      if (!mounted || generation != _headerRead) return;
      if (error is HtmlMissingAttachment) {
        _scope?.recorder.missingAttachment(error.contentId);
      }
      // While the decode waits, nothing else would report the failure;
      // once decoding, the image stream reports it itself.
      if (!_gateOpen || _dropped) {
        _headerFailed = true;
        _fail(error, rebuild: true);
      }
    }
  }

  void _report() {
    final recorder = _scope?.recorder;
    if (recorder == null) return;
    final error = _error;
    final svgShown =
        error is HtmlSvgPayload && widget.options.svgBuilder != null;
    recorder.setImage(
      this,
      error != null && !svgShown
          ? HtmlImageLoadState.failed
          : _bytesReady || _hasFrame || svgShown
          ? HtmlImageLoadState.loaded
          : HtmlImageLoadState.pending,
      decodedBytes: _decodedBytes,
    );
  }

  // --- The view's requests ---

  @override
  bool retryIfFailed() {
    if (_error == null || _showsSvg) return false;
    _retry();
    return true;
  }

  /// Whether the image is an SVG document shown by the host's builder (not
  /// a failure).
  bool get _showsSvg =>
      _error is HtmlSvgPayload && widget.options.svgBuilder != null;

  void _retry() {
    final cache = PaintingBinding.instance.imageCache;
    _decodeProvider
        .obtainKey(ImageConfiguration.empty)
        .then<void>((key) => cache.evict(key), onError: (Object _) {});
    _stopListening();
    _reset();
    _generation++;
    final scope = _scope;
    if (scope != null) scope.prefetch(widget.image);
    _report();
    if (_defers) _readHeader();
    if (mounted) {
      setState(() {});
      if (!_dropped) _listen();
    }
  }

  @override
  void setReleased(bool release) {
    if (!_defers || !mounted) return;
    if (release) {
      _gateOpen = false;
      if (!_hasFrame || _dropped) return;
      // The bitmap goes back to the image cache as an ordinary, evictable
      // entry; the box stays (its intrinsic size is known).
      _dropped = true;
      _stopListening();
      _stream = null;
      _hasFrame = false;
      _decodedBytes = 0;
      _report();
      setState(() {});
      return;
    }
    if (_gateOpen && !_dropped) return;
    _gateOpen = true;
    if (!_bytesReady) htmlPrioritizeRemote(htmlInnerProvider(widget.image));
    final waiters = List.of(_gateWaiters);
    _gateWaiters.clear();
    for (final resolve in waiters) {
      resolve();
    }
    // Decoded again from the bytes in memory (or found in the cache) after
    // a release, never downloaded again while the view lives. The image
    // takes the bare provider, whose stream the gate just completed.
    _dropped = false;
    setState(() {});
    if (_error == null) _listen();
  }

  /// The layout decided the image is laid out [logicalWidth] wide: a wider
  /// decode is chosen after the frame. The decode never shrinks.
  void _laidOut(double logicalWidth) {
    final image = widget.image;
    if (image is! HtmlBoundedImage || !image.layoutSized) return;
    final current = _upgradedWidth ?? image.targetWidth;
    if (current == null) return;
    final needed = logicalWidth * widget.options.decodeScale;
    if (needed <= current) return;
    final bucket = htmlDecodeWidthBucket(needed);
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!mounted || (_upgradedWidth ?? 0) >= bucket) return;
      setState(() => _upgradedWidth = bucket);
      if (!_dropped) _listen();
    });
  }

  // --- Build ---

  Widget _frame(BuildContext context, Widget child, int? frame, bool sync) {
    if (frame != null) {
      final plate = widget.backplateColor;
      return plate == null
          ? child
          : HtmlImageBackplate(
              color: plate,
              radius: widget.backplateRadius,
              child: child,
            );
    }
    return _pending(context, child);
  }

  /// The image before its first frame: the box its intrinsic size gives it
  /// (when known), filled by the host's loading widget.
  Widget _pending(BuildContext context, Widget? child) {
    final options = widget.options;
    final loading = options.loadingBuilder;
    final intrinsic = _intrinsic;
    final info = options.info;
    final showsLoading =
        loading != null &&
        info != null &&
        (options.reservesBox || intrinsic != null);
    if (!showsLoading && intrinsic == null && child != null) {
      final plate = widget.backplateColor;
      return plate == null
          ? child
          : HtmlImageBackplate(
              color: plate,
              radius: widget.backplateRadius,
              child: child,
            );
    }
    final plate = widget.backplateColor;
    Widget? content = child == null || plate == null
        ? child
        : HtmlImageBackplate(
            color: plate,
            radius: widget.backplateRadius,
            child: child,
          );
    if (showsLoading) {
      final indicator = Builder(
        builder: (context) => loading(context, info, _progress),
      );
      content = content == null
          ? indicator
          : Stack(fit: StackFit.expand, children: [content, indicator]);
    }
    // The empty image stays inside the box, which sizes itself as the
    // bitmap will be sized.
    return HtmlPendingImage(
      intrinsicSize: intrinsic,
      width: widget.width,
      height: widget.height,
      child: content,
    );
  }

  Widget _failure(BuildContext context, Object error, StackTrace? stack) {
    if (error is HtmlSvgPayload) {
      final builder = widget.options.svgBuilder;
      final info = widget.options.info;
      if (builder != null && info != null) {
        return HtmlSvgView(
          bytes: error.bytes,
          info: info,
          builder: builder,
          fallback: (context) => HtmlImageFailure(
            child:
                widget.errorBuilder?.call(
                  context,
                  htmlPublicImageError(error),
                  stack,
                ) ??
                const SizedBox.shrink(),
          ),
        );
      }
    }
    return HtmlImageFailure(
      child:
          widget.errorBuilder?.call(
            context,
            htmlPublicImageError(error),
            stack,
          ) ??
          const SizedBox.shrink(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final error = _error;
    Widget child;
    if (error != null && (_dropped || _headerFailed)) {
      child = _failure(context, error, null);
    } else if (_dropped) {
      // An empty image keeps its place in the tree (and its box).
      child = _pending(
        context,
        RawImage(width: widget.width, height: widget.height),
      );
    } else {
      child = KeyedSubtree(
        key: ValueKey(_generation),
        child: widget.build(_provider, _frame, _failure),
      );
    }
    final scope = _scope;
    return _ImageSlotBox(
      slot: this,
      tracker: _defers ? scope : null,
      onLaidOut: _laidOut,
      child: child,
    );
  }
}

/// [provider] behind a slot's decode gate: resolving it waits until the
/// image may decode, unless the image cache already holds it.
@immutable
class _GatedImage<T extends Object> extends ImageProvider<T> {
  const _GatedImage(this.provider, this.slot);

  final ImageProvider<T> provider;
  final _HtmlImageSlotState slot;

  @override
  Future<T> obtainKey(ImageConfiguration configuration) =>
      provider.obtainKey(configuration);

  @override
  void resolveStreamForKey(
    ImageConfiguration configuration,
    ImageStream stream,
    T key,
    ImageErrorListener handleError,
  ) {
    if (stream.completer != null ||
        PaintingBinding.instance.imageCache.containsKey(key)) {
      provider.resolveStreamForKey(configuration, stream, key, handleError);
      return;
    }
    slot._whenGateOpens(
      () =>
          provider.resolveStreamForKey(configuration, stream, key, handleError),
    );
  }

  @override
  ImageStreamCompleter loadImage(T key, ImageDecoderCallback decode) =>
      provider.loadImage(key, decode);

  @override
  bool operator ==(Object other) =>
      other is _GatedImage &&
      other.provider == provider &&
      identical(other.slot, slot);

  @override
  int get hashCode => Object.hash(provider, slot);

  @override
  String toString() => '_GatedImage($provider)';
}

/// The error a host sees for [error]: an SVG document without an SVG
/// builder is undecodable.
Object htmlPublicImageError(Object error) => error is HtmlSvgPayload
    ? const HtmlImageLoadException(
        HtmlImageLoadFailure.undecodable,
        message: 'SVG image without HtmlRenderConfig.svgBuilder',
      )
    : error;

/// The slot's box: registers the image with its view's visibility tracker
/// and reports its laid-out width (for decode upgrades).
class _ImageSlotBox extends SingleChildRenderObjectWidget {
  const _ImageSlotBox({
    required this.slot,
    required this.tracker,
    required this.onLaidOut,
    required super.child,
  });

  final _HtmlImageSlotState slot;
  final HtmlImageViewScope? tracker;
  final ValueChanged<double> onLaidOut;

  @override
  _RenderImageSlot createRenderObject(BuildContext context) =>
      _RenderImageSlot(slot, tracker, onLaidOut);

  @override
  void updateRenderObject(BuildContext context, _RenderImageSlot renderObject) {
    renderObject
      ..slot = slot
      ..tracker = tracker
      ..onLaidOut = onLaidOut;
  }
}

class _RenderImageSlot extends RenderProxyBox {
  _RenderImageSlot(this._slot, this._tracker, this.onLaidOut);

  _HtmlImageSlotState _slot;
  set slot(_HtmlImageSlotState value) {
    if (identical(value, _slot)) return;
    _unregister();
    _slot = value;
    _register();
  }

  HtmlImageViewScope? _tracker;
  set tracker(HtmlImageViewScope? value) {
    if (identical(value, _tracker)) return;
    _unregister();
    _tracker = value;
    _register();
  }

  ValueChanged<double> onLaidOut;

  void _register() {
    if (attached) {
      _tracker?.visibility.register(_slot, this, decoding: _slot._gateOpen);
    }
  }

  void _unregister() => _tracker?.visibility.forget(_slot);

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _register();
  }

  @override
  void detach() {
    _unregister();
    super.detach();
  }

  @override
  void performLayout() {
    super.performLayout();
    if (size.width > 0) onLaidOut(size.width);
    // The image moved or changed size: its cached offset is stale (an
    // enclosing relayout boundary may keep the message root from laying out
    // again).
    _tracker?.visibility.markLayout();
  }

  // A bitmap has no baseline; the error widget's is the child's.
  @override
  double? computeDryBaseline(
    covariant BoxConstraints constraints,
    TextBaseline baseline,
  ) => child?.getDryBaseline(constraints, baseline);
}

/// An image without a frame yet: sized exactly as [RenderImage] would size a
/// bitmap of [intrinsicSize] (or as an empty one), filled with [child] (the
/// host's loading widget). Has no baseline, like a bitmap.
class HtmlPendingImage extends SingleChildRenderObjectWidget {
  /// Reserves the box of an image of [intrinsicSize] (logical px).
  const HtmlPendingImage({
    super.key,
    this.intrinsicSize,
    this.width,
    this.height,
    super.child,
  });

  /// The image's intrinsic size, when known.
  final Size? intrinsicSize;

  /// The image widget's width, as for [Image.width].
  final double? width;

  /// The image widget's height, as for [Image.height].
  final double? height;

  @override
  RenderHtmlPendingImage createRenderObject(BuildContext context) =>
      RenderHtmlPendingImage(
        intrinsicSize: intrinsicSize,
        width: width,
        height: height,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    RenderHtmlPendingImage renderObject,
  ) {
    renderObject
      ..intrinsicSize = intrinsicSize
      ..width = width
      ..height = height;
  }
}

/// Render object of [HtmlPendingImage].
class RenderHtmlPendingImage extends RenderProxyBox {
  /// Creates the render object.
  RenderHtmlPendingImage({Size? intrinsicSize, double? width, double? height})
    : _intrinsicSize = intrinsicSize,
      _width = width,
      _height = height;

  Size? _intrinsicSize;

  /// The image's intrinsic size, when known.
  set intrinsicSize(Size? value) {
    if (value == _intrinsicSize) return;
    _intrinsicSize = value;
    markNeedsLayout();
  }

  double? _width;

  /// The fixed width, as for [RenderImage.width].
  set width(double? value) {
    if (value == _width) return;
    _width = value;
    markNeedsLayout();
  }

  double? _height;

  /// The fixed height, as for [RenderImage.height].
  set height(double? value) {
    if (value == _height) return;
    _height = value;
    markNeedsLayout();
  }

  // RenderImage's sizing, for a bitmap of the intrinsic size.
  Size _sizeFor(BoxConstraints constraints) {
    constraints = BoxConstraints.tightFor(
      width: _width,
      height: _height,
    ).enforce(constraints);
    final intrinsic = _intrinsicSize;
    if (intrinsic == null) return constraints.smallest;
    return constraints.constrainSizeAndAttemptToPreserveAspectRatio(intrinsic);
  }

  @override
  double computeMinIntrinsicWidth(double height) {
    if (_width == null && _height == null) return 0;
    return _sizeFor(BoxConstraints.tightForFinite(height: height)).width;
  }

  @override
  double computeMaxIntrinsicWidth(double height) =>
      _sizeFor(BoxConstraints.tightForFinite(height: height)).width;

  @override
  double computeMinIntrinsicHeight(double width) {
    if (_width == null && _height == null) return 0;
    return _sizeFor(BoxConstraints.tightForFinite(width: width)).height;
  }

  @override
  double computeMaxIntrinsicHeight(double width) =>
      _sizeFor(BoxConstraints.tightForFinite(width: width)).height;

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) =>
      _sizeFor(constraints);

  @override
  double? computeDryBaseline(
    covariant BoxConstraints constraints,
    TextBaseline baseline,
  ) => null;

  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) => null;

  @override
  bool hitTestSelf(Offset position) => true;

  @override
  void performLayout() {
    size = _sizeFor(constraints);
    child?.layout(BoxConstraints.tight(size));
  }
}

/// Shows an SVG image through the host's [builder], sized by the SVG rules
/// of browsers: the declared size wins; then the root `<svg>`'s absolute
/// width and height; then its `viewBox` ratio inside Chrome's default
/// 300x150 object size; then 300x150.
class HtmlSvgView extends StatefulWidget {
  /// Shows the SVG document [bytes] for [info].
  const HtmlSvgView({
    super.key,
    required this.bytes,
    required this.info,
    required this.builder,
    required this.fallback,
  });

  /// The SVG document, as loaded.
  final Uint8List bytes;

  /// The image.
  final HtmlImageInfo info;

  /// The host's SVG builder.
  final HtmlSvgBuilder builder;

  /// Shown when the builder returns null or the markup is not SVG.
  final WidgetBuilder fallback;

  @override
  State<HtmlSvgView> createState() => _HtmlSvgViewState();
}

class _HtmlSvgViewState extends State<HtmlSvgView> {
  HtmlSanitizedSvg? _svg;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _prepare();
  }

  @override
  void didUpdateWidget(covariant HtmlSvgView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.bytes, widget.bytes)) {
      _svg = null;
      _failed = false;
      _prepare();
    }
  }

  Future<void> _prepare() async {
    final bytes = widget.bytes;
    try {
      final svg = bytes.length > htmlSvgBackgroundThreshold
          ? await compute(_sanitizeInBackground, bytes)
          : _sanitizeInBackground(bytes);
      if (!mounted || !identical(bytes, widget.bytes)) return;
      setState(() {
        _svg = svg;
        _failed = svg == null;
      });
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  static HtmlSanitizedSvg? _sanitizeInBackground(Uint8List bytes) =>
      htmlSanitizeSvg(utf8.decode(bytes, allowMalformed: true));

  @override
  Widget build(BuildContext context) {
    if (_failed) return widget.fallback(context);
    final svg = _svg;
    if (svg == null) return const SizedBox.shrink();
    final info = widget.info;
    final declared = info.width != null && info.height != null
        ? Size(info.width!, info.height!)
        : null;
    final size = htmlSvgObjectSize(
      width: info.width,
      height: info.height,
      svgSize: svg.size,
      ratio: svg.aspectRatio,
    );
    Widget? built;
    try {
      built = widget.builder(
        context,
        HtmlSvgImage(
          markup: svg.markup,
          info: info,
          intrinsicSize: declared ?? svg.size,
          aspectRatio: svg.aspectRatio,
        ),
      );
    } catch (error, stack) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stack,
          library: 'flutter_native_html',
          context: ErrorDescription('in HtmlRenderConfig.svgBuilder'),
        ),
      );
    }
    if (built == null) return widget.fallback(context);
    return HtmlPendingImage(intrinsicSize: size, child: built);
  }
}

/// Markup longer than this is sanitized on a background isolate.
const int htmlSvgBackgroundThreshold = 64 * 1024;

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

/// Ordinary images keep Flutter's Image until a pause needs a first-frame
/// gate. After promotion the same state can hold and resume that frame.
class _HtmlImagePresentation extends StatefulWidget {
  const _HtmlImagePresentation({
    required this.image,
    required this.pauseOffscreen,
    required this.animation,
    this.prefersReducedMotion,
    this.tooltip,
  });

  final Image image;
  final bool pauseOffscreen;
  final HtmlImageAnimation animation;
  final bool? prefersReducedMotion;
  final String? tooltip;

  @override
  State<_HtmlImagePresentation> createState() => _HtmlImagePresentationState();
}

class _HtmlImagePresentationState extends State<_HtmlImagePresentation> {
  bool _managed = false;

  @override
  Widget build(BuildContext context) {
    _managed =
        _managed ||
        (widget.pauseOffscreen && !kIsWeb) ||
        htmlImageAnimationsPaused(
          context,
          widget.animation,
          widget.prefersReducedMotion,
        );
    if (_managed) {
      return _HtmlImage(
        image: widget.image,
        pauseOffscreen: widget.pauseOffscreen && !kIsWeb,
        animation: widget.animation,
        prefersReducedMotion: widget.prefersReducedMotion,
        tooltip: widget.tooltip,
      );
    }
    final tooltip = widget.tooltip;
    return tooltip == null || widget.image.excludeFromSemantics
        ? widget.image
        : Semantics(tooltip: tooltip, child: widget.image);
  }
}

/// Keeps animated images from repainting the rest of the document or running
/// while clipped out of the viewport.
class _HtmlImage extends StatefulWidget {
  const _HtmlImage({
    required this.image,
    required this.pauseOffscreen,
    required this.animation,
    this.prefersReducedMotion,
    this.tooltip,
  });

  final Image image;
  final bool pauseOffscreen;
  final HtmlImageAnimation animation;
  final bool? prefersReducedMotion;
  final String? tooltip;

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
    _readAnimationPolicy();
    _resolveImage();
    _updateSubscription();
  }

  @override
  void didUpdateWidget(covariant _HtmlImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.image.image != oldWidget.image.image) _resolveImage();
    _readAnimationPolicy();
    _updateSubscription();
  }

  void _readAnimationPolicy() {
    _animationsEnabled = !htmlImageAnimationsPaused(
      context,
      widget.animation,
      widget.prefersReducedMotion,
    );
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
        (_frame == null ||
            _staleFrame ||
            (_animationsEnabled && (!widget.pauseOffscreen || _visible)));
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
        tooltip: widget.tooltip,
        child: image,
      );
    }
    // The backplate (buildHtmlImage), as Image applies it.
    final frameBuilder = spec.frameBuilder;
    if (frameBuilder != null) {
      image = frameBuilder(context, image, _frame == null ? null : 0, false);
    }
    return _animated && widget.pauseOffscreen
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
