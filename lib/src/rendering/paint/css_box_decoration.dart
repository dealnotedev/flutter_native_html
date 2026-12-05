/// The decoration of a CSS box, painted in Chrome's order: outer box
/// shadows, the background colour, the background layers (bottom layer
/// first), inner box shadows, then the borders. [CssOutlineDecoration]
/// paints the outline over the content.
library;

import 'dart:ui' show ClipOp;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../../config/html_image_providers.dart';
import '../../css/css_background_values.dart';
import '../../css/html_style.dart';
import '../../images/image_report_recorder.dart';
import '../../images/image_view_scope.dart';
import '../layout/fieldset_content.dart';
import 'box_geometry.dart';
import 'css_background_painter.dart';
import 'css_border_painter.dart';
import 'css_shadow_painter.dart';

/// One background layer ready to paint: its CSS properties and its image,
/// a [gradient] or a resolved [image] provider.
@immutable
class CssPaintLayer {
  /// A layer painting [layer]'s gradient or the [image] its URL resolved to.
  const CssPaintLayer(this.layer, {this.image});

  /// The layer's properties.
  final CssBackgroundLayer layer;

  /// The provider of a URL image (after the image policy), or null.
  final ImageProvider? image;

  /// The layer's gradient, or null.
  CssGradient? get gradient => switch (layer.image) {
    final CssGradient gradient => gradient,
    _ => null,
  };

  @override
  bool operator ==(Object other) =>
      other is CssPaintLayer && other.layer == layer && other.image == image;

  @override
  int get hashCode => Object.hash(layer, image);

  @override
  String toString() =>
      'CssPaintLayer($layer${image == null ? '' : ', $image'})';
}

/// A [BoxDecoration] that paints everything CSS gives a box: background
/// layers (gradients and images with size, position, repeat, origin and
/// clip), box shadows, and borders of every style with per-side colours
/// and diagonal joins, all following the border radius.
///
/// It keeps the [BoxDecoration] fields of a plain decoration ([color], the
/// solid [border], [borderRadius]) so code that inspects box decorations
/// keeps working, and paints with its own painter. Its [padding] is the
/// width of every border side, dashed, dotted and double ones included.
class CssBoxDecoration extends BoxDecoration {
  /// A decoration painting [layers] (top layer first) over [color], with
  /// [shadows] and the borders [cssBorders].
  const CssBoxDecoration({
    super.color,
    super.border,
    super.borderRadius,
    this.cssBorders,
    this.layers = const [],
    this.colorClip = CssBackgroundBox.borderBox,
    this.shadows = const [],
    this.contentInsets = EdgeInsets.zero,
    this.pauseHiddenAnimations = true,
    this.imageScope,
    this.backgroundBox,
    this.legendGap,
  });

  /// The images of the view the box is in: a background image that fails
  /// registers there, so `HtmlEmailController.retryFailedImages` requests
  /// it again. Null outside a view.
  final HtmlImageViewScope? imageScope;

  /// The render box whose position determines when backgrounds decode.
  final CssBackgroundBoxPosition? backgroundBox;

  /// The fieldset's legend interrupts its top border.
  final CssLegendGap? legendGap;

  /// The borders as CSS describes them; null for none.
  final CssBorders? cssBorders;

  /// The background layers, top layer first.
  final List<CssPaintLayer> layers;

  /// The box the background [color] is clipped to (the bottom layer's
  /// `background-clip`).
  final CssBackgroundBox colorClip;

  /// The box shadows, first shadow on top.
  final List<CssBoxShadow> shadows;

  /// The padding between the padding box and the content box, for
  /// `content-box` origins and clips.
  final EdgeInsets contentInsets;

  /// Whether an animated background image stops while the box is not
  /// painted (scrolled out of a lazily built list), and goes on when it is
  /// painted again (`HtmlRenderConfig.pauseOffscreenImageAnimations`).
  final bool pauseHiddenAnimations;

  /// The CSS border widths ([cssBorders]), or the [border]'s.
  EdgeInsets get borderInsets =>
      cssBorders != null ? cssBorderInsets(cssBorders) : padding.resolve(null);

  @override
  EdgeInsetsGeometry get padding =>
      cssBorders != null ? cssBorderInsets(cssBorders) : super.padding;

  @override
  bool get isComplex => shadows.isNotEmpty || layers.isNotEmpty;

  @override
  BoxDecoration? lerpFrom(Decoration? a, double t) => null;

  @override
  BoxDecoration? lerpTo(Decoration? b, double t) => null;

  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) =>
      _CssBoxPainter(this, onChanged);

  @override
  bool operator ==(Object other) =>
      other is CssBoxDecoration &&
      super == other &&
      _sameBorders(other.cssBorders, cssBorders) &&
      listEquals(other.layers, layers) &&
      other.colorClip == colorClip &&
      listEquals(other.shadows, shadows) &&
      other.contentInsets == contentInsets &&
      other.pauseHiddenAnimations == pauseHiddenAnimations &&
      identical(other.backgroundBox, backgroundBox) &&
      identical(other.legendGap, legendGap) &&
      identical(other.imageScope, imageScope);

  @override
  int get hashCode => Object.hash(
    super.hashCode,
    Object.hashAll(layers),
    colorClip,
    Object.hashAll(shadows),
    contentInsets,
    pauseHiddenAnimations,
    backgroundBox,
    legendGap,
  );

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties.add(IterableProperty<CssPaintLayer>('layers', layers));
    properties.add(IterableProperty<CssBoxShadow>('shadows', shadows));
  }
}

/// Connects a background painter with the render box that owns its bounds.
class CssBackgroundBoxPosition {
  RenderBox? _box;

  /// Tracks the position of the decoration around [child].
  Widget track(Widget child) =>
      _BackgroundPosition(position: this, child: child);
}

class _BackgroundPosition extends SingleChildRenderObjectWidget {
  const _BackgroundPosition({required this.position, required super.child});

  final CssBackgroundBoxPosition position;

  @override
  _RenderBackgroundPosition createRenderObject(BuildContext context) =>
      _RenderBackgroundPosition(position);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderBackgroundPosition renderObject,
  ) {
    renderObject.position = position;
  }
}

class _RenderBackgroundPosition extends RenderProxyBox {
  _RenderBackgroundPosition(this._position);
  CssBackgroundBoxPosition _position;

  set position(CssBackgroundBoxPosition value) {
    if (identical(value, _position)) return;
    _position._box = null;
    _position = value;
    if (attached) _locateBackground();
  }

  void _locateBackground() {
    RenderObject? box = parent;
    while (box != null && box is! RenderDecoratedBox) {
      box = box.parent;
    }
    _position._box = box is RenderDecoratedBox ? box : this;
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _locateBackground();
  }

  @override
  void detach() {
    _position._box = null;
    super.detach();
  }
}

bool _sameBorders(CssBorders? a, CssBorders? b) {
  if (identical(a, b)) return true;
  if (a == null || b == null) return false;
  bool same(CssBorderSide? x, CssBorderSide? y) =>
      identical(x, y) ||
      (x != null &&
          y != null &&
          x.width == y.width &&
          x.color == y.color &&
          x.style == y.style &&
          x.hairline == y.hairline);
  return same(a.top, b.top) &&
      same(a.right, b.right) &&
      same(a.bottom, b.bottom) &&
      same(a.left, b.left);
}

/// The decoded image of one background layer: its current frame. An
/// animated image (a GIF backdrop) repaints the box with each frame, as in
/// Chrome; while the box is not painted between two frames, it stops
/// listening (when its decoration pauses hidden animations) and goes on
/// when the box is painted again.
class _LayerImage {
  _LayerImage(this.provider);

  final ImageProvider provider;
  ImageStream? stream;
  ImageStreamListener? listener;
  ImageInfo? info;

  /// Whether the box was painted since the last frame arrived.
  bool painted = false;

  /// Whether the stream failed.
  bool failed = false;

  /// Whether a frame was produced before the bitmap was released.
  bool loaded = false;

  void stopListening() {
    final listener = this.listener;
    if (listener != null) stream?.removeListener(listener);
    this.listener = null;
  }

  void dispose() {
    stopListening();
    info?.dispose();
    info = null;
  }
}

class _CssBoxPainter extends BoxPainter implements HtmlImageSlotHandle {
  _CssBoxPainter(this.decoration, super.onChanged);

  final CssBoxDecoration decoration;
  final Map<ImageProvider, _LayerImage> _images = {};
  bool _disposed = false;
  bool _released = false;

  /// Whether this painter is tracked by its image view.
  bool _registered = false;

  // --- The view's requests (a failed background image) ---

  /// Requests the failed background images again at once: their cache
  /// entries are evicted and they are resolved anew when the box paints.
  @override
  bool retryIfFailed() {
    final failed = [
      for (final entry in _images.values)
        if (entry.failed) entry,
    ];
    if (failed.isEmpty || _disposed) return false;
    final cache = PaintingBinding.instance.imageCache;
    for (final entry in failed) {
      _images.remove(entry.provider);
      decoration.imageScope?.recorder.removeImage(entry);
      entry.provider
          .obtainKey(ImageConfiguration.empty)
          .then<void>((key) => cache.evict(key), onError: (Object _) {});
      entry.dispose();
    }
    onChanged?.call();
    return true;
  }

  @override
  void setReleased(bool release) {
    if (_disposed || _released == release) return;
    _released = release;
    if (release) {
      for (final entry in _images.values) {
        if (!_canDefer(entry.provider)) continue;
        entry.dispose();
        entry.stream = null;
        _report(entry);
      }
    }
    onChanged?.call();
  }

  @override
  int get decodedBytes =>
      _images.values.fold(0, (total, entry) => total + _bytesOf(entry.info));

  @override
  bool get defersDecode =>
      decoration.layers.any((layer) => _canDefer(layer.image));

  bool _canDefer(ImageProvider? provider) =>
      !kIsWeb &&
      provider is HtmlBoundedImage &&
      decoration.backgroundBox?._box != null &&
      decoration.imageScope?.loading.deferDecoding == true;

  static int _bytesOf(ImageInfo? frame) =>
      frame == null ? 0 : frame.image.width * frame.image.height * 4;

  void _register() {
    final scope = decoration.imageScope;
    if (_registered || scope == null || scope.disposed) return;
    _registered = true;
    scope
      ..attach(this)
      ..addAnimationListener(_animationChanged);
    if (decoration.backgroundBox?._box case final box?) {
      _released = defersDecode && !scope.visibility.isNear(this);
      scope.visibility.register(this, box, decoding: !_released);
    }
  }

  void _unregister() {
    if (!_registered) return;
    _registered = false;
    decoration.imageScope
      ?..removeAnimationListener(_animationChanged)
      ..detach(this);
  }

  bool get _paused => decoration.imageScope?.animationsPaused == true;

  void _animationChanged() {
    if (_paused) {
      for (final entry in _images.values) {
        if (entry.info != null) entry.stopListening();
      }
    } else {
      onChanged?.call();
    }
  }

  void _report(_LayerImage entry) {
    decoration.imageScope?.recorder.setImage(
      entry,
      entry.failed
          ? HtmlImageLoadState.failed
          : entry.loaded
          ? HtmlImageLoadState.loaded
          : HtmlImageLoadState.pending,
      decodedBytes: _bytesOf(entry.info),
    );
  }

  ImageInfo? _image(ImageProvider provider, ImageConfiguration configuration) {
    _register();
    final entry = _images.putIfAbsent(provider, () {
      final entry = _LayerImage(provider);
      _report(entry);
      return entry;
    });
    if (entry.failed || (_released && _canDefer(provider))) return null;
    entry.painted = true;
    final known = entry.stream;
    if (known != null) {
      // An animation paused while the box was not painted goes on.
      if (entry.listener == null && !_paused && !entry.failed) {
        _listen(entry, known);
      }
      return entry.info;
    }
    final stream = provider.resolve(configuration);
    entry.stream = stream;
    _painting = true;
    _listen(entry, stream);
    _painting = false;
    return entry.info;
  }

  /// Whether [_listen] runs inside [paint] (a synchronous frame needs no
  /// repaint).
  bool _painting = false;

  void _listen(_LayerImage entry, ImageStream stream) {
    final listener = ImageStreamListener(
      (info, synchronousCall) {
        if (_disposed) {
          info.dispose();
          return;
        }
        final first = entry.info == null;
        entry.info?.dispose();
        entry.info = info;
        entry.loaded = true;
        if (_paused ||
            (!first && decoration.pauseHiddenAnimations && !entry.painted)) {
          // Not painted since the last frame: pause until it is.
          entry.stopListening();
        }
        entry.painted = false;
        _report(entry);
        if (first && decoration.imageScope?.loading.maxDecodedBytes != null) {
          decoration.imageScope?.visibility.schedule();
        }
        if (!_painting) onChanged?.call();
      },
      onError: (error, stack) {
        entry.failed = true;
        entry.stopListening();
        if (!_disposed) _report(entry);
      },
    );
    entry.listener = listener;
    stream.addListener(listener);
  }

  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration configuration) {
    final size = configuration.size;
    if (size == null || size.isEmpty) return;
    final rect = offset & size;
    final direction = configuration.textDirection ?? TextDirection.ltr;
    final radius = decoration.borderRadius?.resolve(direction);
    final outer = cssOuterRRect(rect, radius);
    final borderInsets = decoration.borderInsets;
    final paddingBox = deflateRRect(outer, borderInsets);
    RRect box(CssBackgroundBox which) => switch (which) {
      CssBackgroundBox.borderBox || CssBackgroundBox.text => outer,
      CssBackgroundBox.paddingBox => paddingBox,
      CssBackgroundBox.contentBox => deflateRRect(
        paddingBox,
        decoration.contentInsets,
      ),
    };

    paintOuterShadows(canvas, outer, decoration.shadows);

    final color = decoration.color;
    if (color != null &&
        color.a > 0 &&
        decoration.colorClip != CssBackgroundBox.text) {
      final shape = box(decoration.colorClip);
      if (isRectangular(shape)) {
        canvas.drawRect(shape.outerRect, Paint()..color = color);
      } else {
        canvas.drawRRect(shape, Paint()..color = color);
      }
    }

    for (final paintLayer in decoration.layers.reversed) {
      final layer = paintLayer.layer;
      final provider = paintLayer.image;
      ImageInfo? info;
      if (provider != null) {
        info = _image(provider, configuration);
        if (info == null) continue;
      } else if (paintLayer.gradient == null) {
        continue;
      }
      paintCssBackgroundLayer(
        canvas,
        layer,
        paintingArea: box(layer.clip),
        positioningArea: box(layer.origin).outerRect,
        gradient: paintLayer.gradient,
        image: info?.image,
        imageScale: info?.scale ?? 1,
      );
    }

    paintInsetShadows(canvas, paddingBox, decoration.shadows);

    final borders = decoration.cssBorders;
    if (borders != null) {
      final ratio = configuration.devicePixelRatio ?? 1;
      final hairline = ratio > 0 ? 1 / ratio : 1.0;
      final gap = decoration.legendGap?.across(
        rect,
        borders.top?.hairline == true ? hairline : borderInsets.top,
      );
      if (gap != null && !gap.isEmpty) {
        canvas
          ..save()
          ..clipRect(gap, clipOp: ClipOp.difference, doAntiAlias: false);
      }
      paintCssBorders(canvas, outer, borders, hairline: hairline);
      if (gap != null && !gap.isEmpty) canvas.restore();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _unregister();
    for (final entry in _images.values) {
      decoration.imageScope?.recorder.removeImage(entry);
      entry.dispose();
    }
    _images.clear();
    super.dispose();
  }
}

/// The decoration of a box with a remote background image blocked for
/// privacy: [blocked] (what the box shows without it) until the reader
/// agrees to load the message's remote images ([consent]), then [loaded]
/// (the same box with the image), switched in place without rebuilding the
/// message. Internal.
///
/// Its layout is always [blocked]'s ([padding]); [loaded] is not painted,
/// and its images not resolved, before consent.
class HtmlConsentDecoration extends Decoration {
  /// Paints [blocked], or [loaded] once [consent] is true.
  const HtmlConsentDecoration({
    required this.blocked,
    required this.loaded,
    required this.consent,
  });

  /// The decoration without the blocked images.
  final Decoration blocked;

  /// The decoration with them.
  final Decoration loaded;

  /// Whether the reader agreed.
  final ValueListenable<bool> consent;

  @override
  EdgeInsetsGeometry get padding => blocked.padding;

  @override
  bool get isComplex => true;

  @override
  bool hitTest(Size size, Offset position, {TextDirection? textDirection}) =>
      blocked.hitTest(size, position, textDirection: textDirection);

  @override
  Path getClipPath(Rect rect, TextDirection textDirection) =>
      blocked.getClipPath(rect, textDirection);

  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) =>
      _ConsentBoxPainter(this, onChanged);
}

class _ConsentBoxPainter extends BoxPainter {
  _ConsentBoxPainter(this.decoration, super.onChanged) {
    decoration.consent.addListener(_consentChanged);
  }

  final HtmlConsentDecoration decoration;
  BoxPainter? _blocked;
  BoxPainter? _loaded;

  void _changed() => onChanged?.call();

  void _consentChanged() {
    if (decoration.consent.value) {
      _blocked?.dispose();
      _blocked = null;
    } else {
      _loaded?.dispose();
      _loaded = null;
    }
    _changed();
  }

  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration configuration) {
    final painter = decoration.consent.value
        ? (_loaded ??= decoration.loaded.createBoxPainter(_changed))
        : (_blocked ??= decoration.blocked.createBoxPainter(_changed));
    painter.paint(canvas, offset, configuration);
  }

  @override
  void dispose() {
    decoration.consent.removeListener(_consentChanged);
    _blocked?.dispose();
    _loaded?.dispose();
    super.dispose();
  }
}

/// Paints a CSS outline around the border box, [CssOutline.offset] px out,
/// following the border radius; it takes no space.
class CssOutlineDecoration extends Decoration {
  /// An outline of [outline] around a box with [borderRadius].
  const CssOutlineDecoration({required this.outline, this.borderRadius});

  /// The outline.
  final CssOutline outline;

  /// The border box's radius, which the outline follows.
  final BorderRadius? borderRadius;

  @override
  bool hitTest(Size size, Offset position, {TextDirection? textDirection}) =>
      false;

  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) =>
      _CssOutlinePainter(this);

  @override
  bool operator ==(Object other) =>
      other is CssOutlineDecoration &&
      other.outline == outline &&
      other.borderRadius == borderRadius;

  @override
  int get hashCode => Object.hash(outline, borderRadius);
}

class _CssOutlinePainter extends BoxPainter {
  _CssOutlinePainter(this.decoration);

  final CssOutlineDecoration decoration;

  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration configuration) {
    final size = configuration.size;
    if (size == null) return;
    paintCssOutline(
      canvas,
      offset & size,
      decoration.outline,
      borderRadius: decoration.borderRadius,
    );
  }
}

/// Paints [outline] around [borderBox], whose corners are rounded by
/// [borderRadius].
void paintCssOutline(
  Canvas canvas,
  Rect borderBox,
  CssOutline outline, {
  BorderRadius? borderRadius,
}) {
  if (!outline.isVisible) return;
  final grow = outline.offset + outline.width;
  final rect = borderBox.inflate(grow);
  if (rect.width <= 0 || rect.height <= 0) return;
  // Chrome rounds an outline like the border: each rounded corner of the
  // border box grows by the outline's offset and width.
  final radius = borderRadius;
  RRect shape;
  if (radius == null) {
    shape = RRect.fromRectAndRadius(rect, Radius.zero);
  } else {
    final inner = cssOuterRRect(borderBox, radius);
    Radius corner(Radius r) => r == Radius.zero
        ? Radius.zero
        : Radius.elliptical(
            (r.x + grow).clamp(0.0, double.infinity),
            (r.y + grow).clamp(0.0, double.infinity),
          );
    shape = RRect.fromRectAndCorners(
      rect,
      topLeft: corner(inner.tlRadius),
      topRight: corner(inner.trRadius),
      bottomRight: corner(inner.brRadius),
      bottomLeft: corner(inner.blRadius),
    ).scaleRadii();
  }
  final side = CssBorderSide(
    width: outline.width,
    color: outline.color,
    style: outline.style,
  );
  paintCssBorders(
    canvas,
    shape,
    CssBorders(top: side, right: side, bottom: side, left: side),
  );
}
