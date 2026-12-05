import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_native_html/flutter_native_html.dart';

/// The message and metadata returned by the companion package's MIME adapter.
typedef CorpusMimeCapture = ({
  Widget view,
  List<String> links,
  List<String> attachments,
});

/// Captures laid-out glyphs and images using coordinates relative to [root].
Map<String, dynamic> dumpFlutterLayout(
  RenderBox root, {
  Iterable<HtmlImageRequest> backgrounds = const [],
  Map<String, ui.Image> decoded = const {},
}) => _Dumper(root, backgrounds, decoded).dump();

/// Counts RenderImages that are still waiting for their first decoded frame.
int pendingFlutterImages(RenderObject root) {
  var pending = 0;
  void visit(RenderObject node) {
    if (node is RenderImage && node.image == null) pending++;
    node.visitChildren(visit);
  }

  visit(root);
  return pending;
}

class _Run {
  _Run(this.start, this.end, this.style);
  final int start;
  final int end;
  final TextStyle style;
}

class _Dumper {
  _Dumper(this.root, this.backgrounds, this.decoded);

  final RenderBox root;
  final Iterable<HtmlImageRequest> backgrounds;
  final Map<String, ui.Image> decoded;
  final words = <Map<String, dynamic>>[];
  final imageBoxes = <Map<String, dynamic>>[];
  double contentWidth = 0;
  double boxWidth = 0;
  int nextTextBlock = 0;

  Map<String, dynamic> dump() {
    _visit(root, null, 1);
    return {
      'words': words,
      'images': [
        ...imageBoxes,
        for (final request in backgrounds)
          {
            'src': request.src,
            'bg': true,
            'w': request.declaredWidth,
            'h': request.declaredHeight,
          },
      ],
      'contentWidth': contentWidth,
      'boxWidth': boxWidth,
      'docWidth': boxWidth,
      'docHeight': root.size.height,
    };
  }

  Rect _global(RenderBox box, Rect local) =>
      MatrixUtils.transformRect(box.getTransformTo(root), local);

  bool _clipsChildren(RenderObject node) {
    if (node is RenderClipRect ||
        node is RenderClipRRect ||
        node is RenderClipOval ||
        node is RenderClipPath) {
      return true;
    }
    if (node is RenderFlex) return node.clipBehavior != Clip.none;
    if (node is RenderStack) return node.clipBehavior != Clip.none;
    return false;
  }

  void _visit(RenderObject node, Rect? clip, double opacity) {
    if (node is RenderOffstage && node.offstage) return;
    if (node is RenderOpacity) opacity *= node.opacity;
    if (node is RenderAnimatedOpacity) opacity *= node.opacity.value;
    if (node is RenderBox && node.hasSize) {
      if (_clipsChildren(node)) {
        final bounds = _global(node, Offset.zero & node.size);
        clip = clip == null ? bounds : clip.intersect(bounds);
      }
      if (node is RenderDecoratedBox ||
          node is RenderPhysicalModel ||
          node is RenderCustomPaint) {
        final rect = _global(node, node.paintBounds);
        if (_visible(rect, clip, opacity) && rect.right > boxWidth) {
          boxWidth = rect.right;
        }
      }
    }
    if (node is RenderParagraph) {
      // After a layout error a subtree can stay dirty; skip it, the error is
      // already recorded.
      if (!node.debugNeedsLayout) _paragraph(node, clip, opacity);
      return;
    }
    if (node is RenderImage) _image(node, clip, opacity);
    node.visitChildren((child) => _visit(child, clip, opacity));
  }

  bool _visible(Rect rect, Rect? clip, double opacity) {
    if (rect.width <= 0 || rect.height <= 0 || opacity <= 0.1) return false;
    if (rect.right <= 0 || rect.bottom <= 0) return false;
    if (clip != null) {
      final visible = rect.intersect(clip);
      if (visible.width <= 0 ||
          visible.height <= 0 ||
          visible.width * visible.height / (rect.width * rect.height) < 0.5) {
        return false;
      }
    }
    return true;
  }

  List<_Run> _runs(InlineSpan span) {
    final runs = <_Run>[];
    var offset = 0;
    void walk(InlineSpan span, TextStyle inherited) {
      final own = span.style;
      final style = own == null
          ? inherited
          : (own.inherit ? inherited.merge(own) : own);
      if (span is TextSpan) {
        final text = span.text ?? '';
        if (text.isNotEmpty) {
          runs.add(_Run(offset, offset + text.length, style));
        }
        offset += text.length;
        for (final child in span.children ?? const <InlineSpan>[]) {
          walk(child, style);
        }
      } else if (span is PlaceholderSpan) {
        runs.add(_Run(offset, offset + 1, style));
        offset += 1;
      }
    }

    walk(span, const TextStyle(fontSize: 14));
    return runs;
  }

  TextStyle _styleAt(List<_Run> runs, int offset) {
    for (final run in runs) {
      if (offset >= run.start && offset < run.end) return run.style;
    }
    return runs.isEmpty ? const TextStyle() : runs.last.style;
  }

  String _color(Color? color) {
    if (color == null) return 'rgb(0, 0, 0)';
    int c(double v) => (v * 255).round();
    return color.a >= 1
        ? 'rgb(${c(color.r)}, ${c(color.g)}, ${c(color.b)})'
        : 'rgba(${c(color.r)}, ${c(color.g)}, ${c(color.b)}, ${color.a.toStringAsFixed(2)})';
  }

  Iterable<(int, int)> _wordRanges(String plain) sync* {
    final eastAsian = RegExp(
      r'[\u3040-\u30ff\u3400-\u9fff\uac00-\ud7af\uf900-\ufaff\u{20000}-\u{323af}]',
      unicode: true,
    );
    for (final word in RegExp(r'[^\s￼]+').allMatches(plain)) {
      final text = word[0]!;
      if (!eastAsian.hasMatch(text)) {
        yield (word.start, word.end);
        continue;
      }
      var start = word.start;
      for (final cluster in text.characters) {
        yield (start, start + cluster.length);
        start += cluster.length;
      }
    }
  }

  void _paragraph(RenderParagraph p, Rect? clip, double opacity) {
    final plain = p.text.toPlainText(
      includeSemanticsLabels: false,
      includePlaceholders: true,
    );
    final runs = _runs(p.text);
    final block = nextTextBlock++;
    final children = <RenderObject>[];
    p.visitChildren(children.add);
    // Visit inline widgets (inline-blocks, images) at their text position so
    // the word stream keeps document order, like the DOM walk in Chrome.
    final positions = <int>[
      for (var i = 0; i < plain.length; i++)
        if (plain.codeUnitAt(i) == 0xFFFC) i,
    ];
    var placeholder = 0;
    void flushPlaceholdersBefore(int offset) {
      while (placeholder < positions.length &&
          positions[placeholder] < offset &&
          placeholder < children.length) {
        _visit(children[placeholder], clip, opacity);
        placeholder++;
      }
    }

    for (final (start, end) in _wordRanges(plain)) {
      flushPlaceholdersBefore(start);
      final word = plain.substring(start, end).replaceAll('\u200b', '');
      if (word.isEmpty) continue;
      final boxes = p.getBoxesForSelection(
        TextSelection(baseOffset: start, extentOffset: end),
      );
      if (boxes.isEmpty) continue;
      var local = boxes.first.toRect();
      final tops = <int>{};
      for (final box in boxes) {
        local = local.expandToInclude(box.toRect());
        tops.add(box.top.round());
      }
      final rect = _global(p, local);
      final style = _styleAt(runs, start);
      final fontSize = style.fontSize ?? 14;
      final color = style.color ?? style.foreground?.color;
      if (fontSize < 2 || (color != null && color.a == 0)) continue;
      if (!_visible(rect, clip, opacity)) continue;
      if (rect.right > contentWidth) contentWidth = rect.right;
      words.add({
        't': word,
        'x': rect.left,
        'y': rect.top,
        'w': rect.width,
        'h': rect.height,
        'lines': tops.length,
        'fs': fontSize,
        'fw': (style.fontWeight ?? FontWeight.w400).value,
        'it': style.fontStyle == FontStyle.italic,
        'c': _color(color),
        'u': style.decoration?.contains(TextDecoration.underline) ?? false,
        'ff': [style.fontFamily, ...?style.fontFamilyFallback].join(','),
        'b': block,
      });
    }
    flushPlaceholdersBefore(plain.length + 1);
    while (placeholder < children.length) {
      _visit(children[placeholder++], clip, opacity);
    }
  }

  String? _urlOfImage(ui.Image? image) {
    if (image == null) return null;
    for (final MapEntry(key: url, value: decodedImage) in decoded.entries) {
      if (image.isCloneOf(decodedImage)) return url;
    }
    return null;
  }

  void _image(RenderImage node, Rect? clip, double opacity) {
    if (!node.hasSize) return;
    final rect = _global(node, Offset.zero & node.size);
    if (!_visible(rect, clip, opacity)) return;
    if (rect.right > contentWidth) contentWidth = rect.right;
    imageBoxes.add({
      'src': _urlOfImage(node.image),
      'x': rect.left,
      'y': rect.top,
      'w': rect.width,
      'h': rect.height,
      'nw': node.image?.width,
      'nh': node.image?.height,
    });
  }
}
