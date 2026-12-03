import 'package:flutter/widgets.dart';

import '../css/css_background_parser.dart';
import '../css/css_background_values.dart';
import '../css/css_values.dart';
import '../css/html_style.dart';
import 'paint/css_box_decoration.dart';

/// The background layers [style] paints, top layer first, ready for a
/// [CssBoxDecoration].
///
/// The layers come from [HtmlStyle.backgroundLayers]; a style that has only
/// the legacy single image ([HtmlStyle.backgroundImage], for example from
/// an HTML `background` attribute) paints that image with the legacy size,
/// position and repeat fields filling the lists CSS did not set. A URL
/// image is resolved through [resolveUrl], which applies the image policy
/// and returns null for a blocked image; its layer is then left out.
List<CssPaintLayer> cssPaintLayers(
  HtmlStyle style, {
  required ImageProvider? Function(String url) resolveUrl,
}) {
  var lists = style.backgroundLayers ?? const CssBackgroundLayers();
  var images = lists.images;
  if (images == null) {
    final legacy = style.backgroundImage;
    if (legacy == null || legacy.isEmpty) return const [];
    final image = legacyCssImage(legacy);
    if (image == null) return const [];
    images = [image];
    lists = CssBackgroundLayers(
      images: images,
      positions:
          lists.positions ??
          [
            CssBackgroundPosition(
              style.backgroundPosition ?? Alignment.topLeft,
              Offset(
                style.backgroundPositionX ?? 0,
                style.backgroundPositionY ?? 0,
              ),
            ),
          ],
      sizes: lists.sizes ?? [_legacySize(style.backgroundSize)],
      repeats: lists.repeats ?? [_legacyRepeat(style.backgroundRepeat)],
      origins: lists.origins,
      clips: lists.clips,
    );
  }
  final result = <CssPaintLayer>[];
  for (final layer in lists.layers(images)) {
    switch (layer.image) {
      case CssUrlImage(:final url):
        final provider = resolveUrl(url);
        if (provider != null) result.add(CssPaintLayer(layer, image: provider));
      case CssGradient():
        result.add(CssPaintLayer(layer));
      case null:
        break;
    }
  }
  return result;
}

/// The box the background colour of [style] is clipped to: the bottom
/// layer's `background-clip`.
CssBackgroundBox cssColorClip(HtmlStyle style) {
  final lists = style.backgroundLayers;
  if (lists == null) return CssBackgroundBox.borderBox;
  final count = lists.images?.length ?? 1;
  return lists.colorClip(count);
}

/// The image of a legacy [HtmlStyle.backgroundImage]: a gradient's CSS text
/// or a URL.
CssImage? legacyCssImage(String value) {
  final trimmed = value.trim();
  if (trimmed.isEmpty) return null;
  final lower = trimmed.toLowerCase();
  if (lower.contains('gradient(')) {
    final component = CssValues.single(trimmed);
    return component == null
        ? null
        : CssBackgroundParser.image(trimmed, component);
  }
  return CssUrlImage(trimmed);
}

CssBackgroundSize _legacySize(String? size) {
  switch (size) {
    case null:
      return CssBackgroundSize.auto;
    case 'cover':
      return CssBackgroundSize.cover;
    case 'contain':
      return CssBackgroundSize.contain;
  }
  final parsed = CssBackgroundParser.size(CssValues.words(size));
  return parsed ?? CssBackgroundSize.auto;
}

CssBackgroundRepeatStyle _legacyRepeat(CssBackgroundRepeat? repeat) =>
    switch (repeat) {
      CssBackgroundRepeat.repeat || null => CssBackgroundRepeatStyle.repeat,
      CssBackgroundRepeat.repeatX => const CssBackgroundRepeatStyle(
        CssRepeat.repeat,
        CssRepeat.noRepeat,
      ),
      CssBackgroundRepeat.repeatY => const CssBackgroundRepeatStyle(
        CssRepeat.noRepeat,
        CssRepeat.repeat,
      ),
      CssBackgroundRepeat.noRepeat => CssBackgroundRepeatStyle.noRepeat,
    };
