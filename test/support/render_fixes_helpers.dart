import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/rendering/paint/css_background_painter.dart';
import 'package:flutter_native_html/src/rendering/paint/css_box_decoration.dart';
import 'package:flutter_test/flutter_test.dart';

Widget renderFixHost(String html, {double? width, HtmlRenderConfig? config}) =>
    MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: width,
            child: SingleChildScrollView(
              child: HtmlEmailView(
                html: html,
                config:
                    config ??
                    const HtmlRenderConfig(
                      pauseOffscreenImageAnimations: false,
                    ),
              ),
            ),
          ),
        ),
      ),
    );

TextSpan? renderFixSpanWithText(WidgetTester tester, String text) {
  TextSpan? found;
  for (final rt in tester.widgetList<RichText>(find.byType(RichText))) {
    rt.text.visitChildren((span) {
      if (span is TextSpan && (span.text ?? '').contains(text)) found = span;
      return true;
    });
  }
  return found;
}

RichText? renderFixRichContaining(WidgetTester tester, String text) {
  for (final rt in tester.widgetList<RichText>(find.byType(RichText))) {
    if (rt.text.toPlainText().contains(text)) return rt;
  }
  return null;
}

Border renderFixDecoratedBorder(WidgetTester tester) => tester
    .widgetList<DecoratedBox>(find.byType(DecoratedBox))
    .map((box) => box.decoration)
    .whereType<BoxDecoration>()
    .map((decoration) => decoration.border)
    .whereType<Border>()
    .firstWhere(
      (border) =>
          border.top != BorderSide.none ||
          border.right != BorderSide.none ||
          border.bottom != BorderSide.none ||
          border.left != BorderSide.none,
    );

/// The background layers the CSS box decorations paint, with the global
/// rect of their (border) box. Background images are painted by the box's
/// decoration, not by image widgets.
List<({CssPaintLayer layer, Rect box})> renderFixBackgroundLayers(
  WidgetTester tester,
) {
  final result = <({CssPaintLayer layer, Rect box})>[];
  for (final element in find.byType(DecoratedBox).evaluate()) {
    final box = element.widget as DecoratedBox;
    final decoration = box.decoration;
    if (decoration is! CssBoxDecoration) continue;
    final rect = tester.getRect(find.byWidget(box));
    for (final layer in decoration.layers) {
      result.add((layer: layer, box: rect));
    }
  }
  return result;
}

/// Where the single layer of an unbordered box puts a [intrinsic] image.
CssLayerTiling renderFixTiling(
  ({CssPaintLayer layer, Rect box}) found, [
  Size intrinsic = const Size(1, 1),
]) => cssLayerTiling(found.layer.layer, found.box, intrinsic)!;

class RenderFixSingleImageResolver extends HtmlImageResolver {
  const RenderFixSingleImageResolver(this.src, this.provider);

  final String src;
  final ImageProvider provider;

  @override
  HtmlImageResolution resolve(String src, Map<String, String> attributes) {
    return src == this.src
        ? HtmlImageResolution.image(provider)
        : const HtmlImageResolution.unavailable();
  }
}

class RenderFixManualImageProvider
    extends ImageProvider<RenderFixManualImageProvider> {
  RenderFixManualImageProvider();

  final RenderFixManualImageStreamCompleter completer =
      RenderFixManualImageStreamCompleter();

  @override
  Future<RenderFixManualImageProvider> obtainKey(
    ImageConfiguration configuration,
  ) {
    return Future<RenderFixManualImageProvider>.value(this);
  }

  @override
  ImageStreamCompleter loadImage(
    RenderFixManualImageProvider key,
    ImageDecoderCallback decode,
  ) {
    return completer;
  }
}

class RenderFixManualImageStreamCompleter extends ImageStreamCompleter {
  var listenerCount = 0;
  var removeCount = 0;

  @override
  void addListener(ImageStreamListener listener) {
    listenerCount++;
    super.addListener(listener);
  }

  @override
  void removeListener(ImageStreamListener listener) {
    listenerCount--;
    removeCount++;
    super.removeListener(listener);
  }

  void emit(ui.Image image) {
    setImage(ImageInfo(image: image));
  }
}
