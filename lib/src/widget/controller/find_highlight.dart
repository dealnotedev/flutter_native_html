import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../html_email_controller.dart' show HtmlFindHighlightStyle;
import '../../rendering/layout/shifted_text.dart' show originalTextColorOf;
import 'find_text.dart';

/// The matches a view highlights for its controller, the current one and
/// their colours. Internal: the controller updates it, the view's
/// [HtmlFindHighlightLayer] paints it.
class HtmlFindHighlights extends ChangeNotifier {
  HtmlFindHighlights(this._style);

  HtmlFindHighlightStyle _style;

  /// The colours.
  HtmlFindHighlightStyle get style => _style;
  set style(HtmlFindHighlightStyle value) {
    if (value == _style) return;
    _style = value;
    notifyListeners();
  }

  List<FindMatch> _matches = const [];
  int _current = -1;

  /// The matches, in document order.
  List<FindMatch> get matches => _matches;

  /// The index of the current match, or -1.
  int get current => _current;

  /// The current match, if any.
  FindMatch? get currentMatch =>
      _current >= 0 && _current < _matches.length ? _matches[_current] : null;

  /// Replaces the matches and the current one.
  void update(List<FindMatch> matches, int current) {
    if (identical(matches, _matches) && current == _current) return;
    if (matches.isEmpty && _matches.isEmpty) return;
    final changedMatches = !identical(matches, _matches);
    _matches = matches;
    _current = current;
    if (changedMatches) {
      _segmentIndexes.clear();
      for (var i = 0; i < matches.length; i++) {
        (_segmentIndexes[matches[i].segment] ??= []).add(i);
      }
      invalidateLayers();
    }
    notifyListeners();
  }

  final _layers = <RenderFindHighlightLayer>{};
  final _segmentIndexes = <int, List<int>>{};

  void invalidateLayers() {
    for (final layer in _layers) {
      layer.invalidate();
    }
  }

  /// The global rects of every match and of the current one, as painted.
  ({List<Rect> matches, List<Rect> current}) debugGlobalRects() {
    final ordered = _layers.where((layer) => layer.attached).toList()
      ..sort((a, b) => (a._segment ?? 0).compareTo(b._segment ?? 0));
    final matches = <Rect>[];
    final current = <Rect>[];
    for (final layer in ordered) {
      final rects = layer._globalRects();
      matches.addAll(rects.matches);
      current.addAll(rects.current);
    }
    return (matches: matches, current: current);
  }
}

/// Paints the find highlights of [highlights] over [child] (the message),
/// in the message's coordinates: they scroll, zoom and fit-scale with the
/// text. Without highlights it only passes [child] through. Internal.
///
/// It sits outside the message's repaint boundary, so a new current match
/// or style repaints the highlights alone. Matched paragraphs that move
/// (a relayout, a scroller inside the message) are followed: inner scroll
/// notifications repaint at once, other moves are found after the frame.
class HtmlFindHighlightLayer extends StatelessWidget {
  /// Paints [highlights] over [child].
  const HtmlFindHighlightLayer({
    super.key,
    required this.highlights,
    required this.canvasColor,
    this.onScrollNotification,
    this.segment,
    required this.child,
  });

  /// The highlights; null without a controller.
  final HtmlFindHighlights? highlights;

  /// The one chunk this layer paints. Null paints the entire box view.
  final int? segment;

  /// The colour the message is painted on (light or dark blending).
  final ValueListenable<Color?> canvasColor;

  /// Also told about the scroll notifications from inside the message.
  final void Function(Notification notification)? onScrollNotification;

  /// The message.
  final Widget child;

  @override
  Widget build(BuildContext context) => NotificationListener<Notification>(
    onNotification: (notification) {
      if (notification is ScrollNotification ||
          notification is ScrollMetricsNotification) {
        onScrollNotification?.call(notification);
        if (notification is ScrollUpdateNotification) {
          highlights?.invalidateLayers();
        }
      }
      return false;
    },
    child: _HighlightLayer(
      highlights: highlights,
      segment: segment,
      canvasColor: canvasColor,
      child: child,
    ),
  );
}

class _HighlightLayer extends SingleChildRenderObjectWidget {
  const _HighlightLayer({
    required this.highlights,
    required this.canvasColor,
    this.segment,
    required Widget super.child,
  });

  final HtmlFindHighlights? highlights;
  final ValueListenable<Color?> canvasColor;
  final int? segment;

  @override
  RenderFindHighlightLayer createRenderObject(BuildContext context) =>
      RenderFindHighlightLayer(highlights, canvasColor, segment: segment);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderFindHighlightLayer renderObject,
  ) {
    renderObject
      ..highlights = highlights
      ..segment = segment
      ..canvasColor = canvasColor;
  }
}

/// Where a matched paragraph is painted, relative to the layer.
class _Placement {
  _Placement(this.transform, this.clip, this.size, this.truncates);

  /// Maps the paragraph's coordinates to the layer's.
  final Matrix4 transform;

  /// The clips between the paragraph and the layer, in the layer's
  /// coordinates; null when nothing clips.
  final Rect? clip;

  final Size size;

  /// Whether lines past the paragraph's box are cut off (`maxLines`, an
  /// ellipsis), so highlights stay inside it.
  final bool truncates;
}

/// The render object of the find highlights. Internal.
class RenderFindHighlightLayer extends RenderProxyBox {
  RenderFindHighlightLayer(
    this._highlights,
    this._canvasColor, {
    this._segment,
  });

  int? _segment;
  set segment(int? value) {
    if (value == _segment) return;
    _segment = value;
    invalidate();
  }

  HtmlFindHighlights? _highlights;
  set highlights(HtmlFindHighlights? value) {
    if (identical(value, _highlights)) return;
    if (attached) _detachHighlights();
    _highlights = value;
    if (attached) _attachHighlights();
    invalidate();
  }

  ValueListenable<Color?> _canvasColor;
  set canvasColor(ValueListenable<Color?> value) {
    if (identical(value, _canvasColor)) return;
    if (attached) _canvasColor.removeListener(markNeedsPaint);
    _canvasColor = value;
    if (attached) _canvasColor.addListener(markNeedsPaint);
    markNeedsPaint();
  }

  void _attachHighlights() {
    final highlights = _highlights;
    if (highlights == null) return;
    highlights._layers.add(this);
    highlights.addListener(markNeedsPaint);
  }

  void _detachHighlights() {
    final highlights = _highlights;
    if (highlights == null) return;
    highlights.removeListener(markNeedsPaint);
    highlights._layers.remove(this);
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _attachHighlights();
    _canvasColor.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _detachHighlights();
    _canvasColor.removeListener(markNeedsPaint);
    super.detach();
  }

  /// The placement of each matched paragraph, computed when painting.
  final _placements = <RenderParagraph, _Placement?>{};

  /// The rects of each match, in the layer's coordinates.
  Map<int, List<Rect>>? _rects;

  /// The highlights must be measured again (the matches changed or a
  /// paragraph moved).
  void invalidate() {
    _placements.clear();
    _rects = null;
    markNeedsPaint();
  }

  @override
  void performLayout() {
    super.performLayout();
    // A relayout can move every paragraph.
    _placements.clear();
    _rects = null;
  }

  _Placement? _placementOf(RenderParagraph paragraph) {
    if (_placements.containsKey(paragraph)) return _placements[paragraph];
    return _placements[paragraph] = _measure(paragraph);
  }

  _Placement? _measure(RenderParagraph paragraph) {
    if (!paragraph.attached || !paragraph.hasSize) return null;
    final chain = <RenderObject>[];
    RenderObject? node = paragraph;
    while (node != null && !identical(node, this)) {
      chain.add(node);
      node = node.parent;
    }
    if (node == null) return null;
    final transform = Matrix4.identity();
    Rect? clip = hasSize ? Offset.zero & size : null;
    RenderObject parent = this;
    for (var i = chain.length - 1; i >= 0; i--) {
      final child = chain[i];
      if (!parent.paintsChild(child)) return null;
      final local = parent.describeApproximatePaintClip(child);
      if (local != null) {
        final inLayer = MatrixUtils.transformRect(transform, local);
        clip = clip == null ? inLayer : clip.intersect(inLayer);
      }
      parent.applyPaintTransform(child, transform);
      parent = child;
    }
    return _Placement(
      transform,
      clip,
      paragraph.size,
      paragraph.maxLines != null || paragraph.overflow == TextOverflow.ellipsis,
    );
  }

  List<Rect> _rectsOf(FindMatch match) => [
    for (final part in match.parts) ..._rectsOfPart(part),
  ];

  List<Rect> _rectsOfPart(FindPart part) {
    final paragraph = part.paragraph;
    final placement = _placementOf(paragraph);
    if (placement == null) return const [];
    final boxes = paragraph.getBoxesForSelection(
      TextSelection(baseOffset: part.start, extentOffset: part.end),
    );
    final rects = <Rect>[];
    final bounds = Offset.zero & placement.size;
    for (final box in boxes) {
      var rect = box.toRect();
      if (placement.truncates) {
        // Text cut off by an ellipsis or a line clamp is not drawn.
        if (rect.top >= bounds.bottom - 0.5 ||
            rect.left >= bounds.right - 0.5) {
          continue;
        }
        rect = rect.intersect(bounds);
      }
      if (rect.isEmpty) continue;
      rect = MatrixUtils.transformRect(placement.transform, rect);
      final clip = placement.clip;
      if (clip != null) {
        if (!clip.overlaps(rect)) continue;
        rect = rect.intersect(clip);
      }
      if (!rect.isEmpty) rects.add(rect);
    }
    return rects;
  }

  Map<int, List<Rect>> _allRects() {
    final cached = _rects;
    if (cached != null) return cached;
    final matches = _highlights?.matches ?? const <FindMatch>[];
    final segment = _segment;
    final indexes = segment == null
        ? Iterable<int>.generate(matches.length)
        : _highlights?._segmentIndexes[segment] ?? const <int>[];
    return _rects = {
      for (final index in indexes) index: _rectsOf(matches[index]),
    };
  }

  ({List<Rect> matches, List<Rect> current}) _globalRects() {
    final all = _allRects();
    final current = _highlights?.current ?? -1;
    final toGlobal = getTransformTo(null);
    Rect global(Rect rect) => MatrixUtils.transformRect(toGlobal, rect);
    return (
      matches: [
        for (final rects in all.values)
          for (final rect in rects) global(rect),
      ],
      current: [
        for (final rect in all[current] ?? const <Rect>[]) global(rect),
      ],
    );
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    super.paint(context, offset);
    final highlights = _highlights;
    if (highlights == null || highlights.matches.isEmpty) return;
    final all = _allRects();
    final style = highlights.style;
    final canvasColor = _canvasColor.value ?? const Color(0xFFFFFFFF);
    final lightCanvas = canvasColor.computeLuminance() >= 0.5;
    // On a light backdrop the colours multiply with the text, which stays
    // dark on the yellow or orange box (as Chrome shows it); on a dark one
    // (a dark canvas, or a dark section or theme of the message, told by
    // its light text) multiplying would hide the box, so it is
    // translucent and the light text stays readable.
    Paint paintFor(Color color, double darkAlpha, bool light) => Paint()
      ..color = light ? color : color.withValues(alpha: darkAlpha)
      ..blendMode = light ? BlendMode.multiply : BlendMode.srcOver;
    final paints = <bool, (Paint, Paint)>{};
    final matches = highlights.matches;
    final canvas = context.canvas;
    for (final MapEntry(key: i, value: rects) in all.entries) {
      if (rects.isEmpty) continue;
      final light = i < matches.length
          ? _onLightBackdrop(matches[i], lightCanvas)
          : lightCanvas;
      final (match, current) = paints[light] ??= (
        paintFor(style.matchColor, 0.4, light),
        paintFor(style.currentMatchColor, 0.55, light),
      );
      final paint = i == highlights.current ? current : match;
      for (final rect in rects) {
        canvas.drawRect(rect.shift(offset), paint);
      }
    }
    _scheduleCheck();
  }

  /// Whether [match] sits on a light backdrop: its text is dark. Light
  /// text means a dark backdrop (a dark section on a light canvas, an
  /// author's dark theme). Without a text colour, [lightCanvas] decides.
  static bool _onLightBackdrop(FindMatch match, bool lightCanvas) {
    final color = _colorAt(match.paragraph.text, match.start);
    if (color == null || color.a < 0.5) return lightCanvas;
    return color.computeLuminance() < 0.5;
  }

  /// The colour of the text at [offset] in [span] (inherited from the
  /// enclosing spans; for text a `vertical-align` shift draws in an
  /// overlay, the colour it is drawn with there), or null.
  static Color? _colorAt(InlineSpan span, int offset) {
    var position = 0;
    Color? found;
    var done = false;
    void visit(InlineSpan span, Color? inherited) {
      if (done) return;
      final color = originalTextColorOf(span.style) ?? inherited;
      if (span is TextSpan) {
        final text = span.text;
        if (text != null) {
          if (offset < position + text.length) {
            found = color;
            done = true;
            return;
          }
          position += text.length;
        }
        for (final child in span.children ?? const <InlineSpan>[]) {
          visit(child, color);
          if (done) return;
        }
      } else if (span is PlaceholderSpan) {
        if (offset == position) {
          found = color;
          done = true;
          return;
        }
        position += 1;
      }
    }

    visit(span, null);
    return found;
  }

  bool _checkScheduled = false;

  /// After each frame while matches are shown, checks whether a matched
  /// paragraph moved (an image above it loaded, a width change) and
  /// repaints then.
  void _scheduleCheck() {
    if (_checkScheduled) return;
    _checkScheduled = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _checkScheduled = false;
      if (!attached || (_highlights?.matches.isEmpty ?? true)) return;
      if (_moved()) {
        invalidate();
      } else {
        _scheduleCheck();
      }
    });
  }

  bool _moved() {
    for (final MapEntry(key: paragraph, value: placement)
        in _placements.entries) {
      final now = _measure(paragraph);
      if ((now == null) != (placement == null)) return true;
      if (now == null || placement == null) continue;
      if (now.size != placement.size ||
          now.clip != placement.clip ||
          now.transform != placement.transform) {
        return true;
      }
    }
    return false;
  }
}
