import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/widget/html_image_placeholder.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _pump(
  WidgetTester tester,
  String html,
  HtmlRenderConfig config,
) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 400,
            child: SingleChildScrollView(
              child: HtmlEmailView(html: html, config: config),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

/// Resolves every image to a provider whose load fails.
class _FailingImages extends HtmlImageResolver {
  const _FailingImages();

  @override
  HtmlImageResolution resolve(String src, Map<String, String> attributes) =>
      const HtmlImageResolution.image(_FailingProvider());
}

class _FailingProvider extends ImageProvider<_FailingProvider> {
  const _FailingProvider();

  @override
  Future<_FailingProvider> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
    _FailingProvider key,
    ImageDecoderCallback decode,
  ) => OneFrameImageStreamCompleter(
    Future<ImageInfo>.error(StateError('offline')),
  );
}

void main() {
  testWidgets('blocked image builders receive the resolved image info', (
    tester,
  ) async {
    final infos = <HtmlImageInfo>[];
    await _pump(
      tester,
      '<a href="https://shop.example.com/sale">'
      '<img src="//cdn.example.com/hero.png" alt="Sale" data-id="7" '
      'style="width:300px;height:150px;padding:5px;box-sizing:border-box">'
      '</a><img src="https://cdn.example.com/b.png" width="40" height="20">',
      HtmlRenderConfig(
        blockedImageInfoBuilder: (context, info) {
          infos.add(info);
          return SizedBox(width: info.width, height: info.height);
        },
        enableTextSelection: false,
      ),
    );
    expect(infos, hasLength(2));
    final linked = infos.first;
    // Protocol-relative sources are reported as the https URL they load from.
    expect(linked.src, 'https://cdn.example.com/hero.png');
    expect(linked.alt, 'Sale');
    expect(linked.attributes['data-id'], '7');
    expect(linked.attributes['src'], '//cdn.example.com/hero.png');
    // Content-box size: border-box minus the padding.
    expect(linked.width, 290);
    expect(linked.height, 140);
    expect(linked.linkHref, 'https://shop.example.com/sale');
    expect(linked.globalRect, isNull);
    expect(infos.last.width, 40);
    expect(infos.last.height, 20);
    expect(infos.last.alt, isNull);
    expect(infos.last.linkHref, isNull);
  });

  testWidgets('a linked image describes its link as the link callbacks do', (
    tester,
  ) async {
    final infos = <HtmlImageInfo>[];
    final tapped = <HtmlLinkInfo>[];
    await _pump(
      tester,
      '<p><a href="https://evil.example.net/login"><span style="display:none">'
      'www.bank.example</span>Open <img src="https://cdn.example.com/a.png" '
      'width="40" height="20"></a></p>',
      HtmlRenderConfig(
        blockedImageInfoBuilder: (context, info) {
          infos.add(info);
          return SizedBox(width: info.width, height: info.height);
        },
        links: HtmlLinkCallbacks(onTap: tapped.add),
        enableTextSelection: false,
      ),
    );
    final paragraph = tester.renderObject<RenderParagraph>(
      find.textContaining('Open', findRichText: true),
    );
    final box = paragraph.getBoxesForSelection(
      const TextSelection(baseOffset: 0, extentOffset: 4),
    );
    await tester.tapAt(paragraph.localToGlobal(box.first.toRect().center));
    await tester.pump();
    final link = infos.single.link!;
    expect(link, tapped.single.withGlobalRect(null));
    expect(link.text, 'Open');
    expect(link.isDeceptive, isFalse);
  });

  testWidgets('the info carries the document base for relative sources', (
    tester,
  ) async {
    final infos = <HtmlImageInfo>[];
    await _pump(
      tester,
      '<html><head><base href="https://cdn.example.com/assets/"></head><body>'
      '<img src="logo.png" width="40" height="20"></body></html>',
      HtmlRenderConfig(
        blockedImageInfoBuilder: (context, info) {
          infos.add(info);
          return SizedBox(width: info.width, height: info.height);
        },
      ),
    );
    expect(infos.single.src, 'logo.png');
    expect(
      infos.single.documentBaseUri,
      Uri.parse('https://cdn.example.com/assets/'),
    );
  });

  testWidgets('the deprecated blocked image builder keeps working', (
    tester,
  ) async {
    String? builtFor;
    const key = ValueKey('legacy');
    await _pump(
      tester,
      '<img src="https://cdn.example.com/a.png" width="60" height="30">',
      HtmlRenderConfig(
        // ignore: deprecated_member_use_from_same_package
        blockedImageBuilder: (context, src, attributes) {
          builtFor = src;
          return const SizedBox(key: key, width: 60, height: 30);
        },
        enableTextSelection: false,
      ),
    );
    expect(builtFor, 'https://cdn.example.com/a.png');
    expect(tester.getSize(find.byKey(key)), const Size(60, 30));
  });

  testWidgets('the info builder wins over the deprecated builder', (
    tester,
  ) async {
    var legacyCalls = 0;
    await _pump(
      tester,
      '<img src="https://cdn.example.com/a.png" width="60" height="30">',
      HtmlRenderConfig(
        // ignore: deprecated_member_use_from_same_package
        blockedImageBuilder: (context, src, attributes) {
          legacyCalls++;
          return const SizedBox();
        },
        blockedImageInfoBuilder: (context, info) =>
            const SizedBox(key: ValueKey('info')),
        enableTextSelection: false,
      ),
    );
    expect(legacyCalls, 0);
    expect(find.byKey(const ValueKey('info')), findsOneWidget);
  });

  testWidgets('image taps report the on-screen bounds', (tester) async {
    HtmlImageInfo? tapped;
    var legacyTaps = 0;
    await _pump(
      tester,
      '<p style="margin:0;padding:12px 0 0 30px">'
      '<img src="https://cdn.example.com/logo.png" width="100" height="50" '
      'alt="Logo"></p>',
      HtmlRenderConfig(
        onImageInfoTap: (info) => tapped = info,
        // ignore: deprecated_member_use_from_same_package
        onImageTap: (src, attributes) => legacyTaps++,
        enableTextSelection: false,
      ),
    );
    final placeholder = find.byType(HtmlImagePlaceholder);
    await tester.tap(placeholder);
    expect(tapped, isNotNull);
    expect(tapped!.src, 'https://cdn.example.com/logo.png');
    expect(tapped!.alt, 'Logo');
    expect(tapped!.globalRect, tester.getRect(placeholder));
    // The info callback supersedes the deprecated one.
    expect(legacyTaps, 0);
  });

  testWidgets('the deprecated tap callback still fires on its own', (
    tester,
  ) async {
    String? tapped;
    await _pump(
      tester,
      '<img src="https://cdn.example.com/logo.png" width="100" height="50">',
      HtmlRenderConfig(
        // ignore: deprecated_member_use_from_same_package
        onImageTap: (src, attributes) => tapped = src,
        enableTextSelection: false,
      ),
    );
    await tester.tap(find.byType(HtmlImagePlaceholder));
    expect(tapped, 'https://cdn.example.com/logo.png');
  });

  testWidgets('a linked image follows its link instead of the image tap', (
    tester,
  ) async {
    String? link;
    HtmlImageInfo? tapped;
    await _pump(
      tester,
      '<a href="https://shop.example.com/">'
      '<img src="https://cdn.example.com/logo.png" width="100" height="50">'
      '</a>',
      HtmlRenderConfig(
        onLinkTap: (url, _) => link = url,
        onImageInfoTap: (info) => tapped = info,
        enableTextSelection: false,
      ),
    );
    await tester.tap(find.byType(HtmlImagePlaceholder));
    expect(link, 'https://shop.example.com/');
    expect(tapped, isNull);
  });

  testWidgets('the error builder receives the image info and the error', (
    tester,
  ) async {
    HtmlImageInfo? failed;
    Object? error;
    const key = ValueKey('error');
    await _pump(
      tester,
      '<img src="cid:logo" width="120" height="60" alt="Logo">',
      HtmlRenderConfig(
        imageResolver: const _FailingImages(),
        imageErrorBuilder: (context, info, e) {
          failed = info;
          error = e;
          return const ColoredBox(key: key, color: Color(0xFFEEEEEE));
        },
        enableTextSelection: false,
      ),
    );
    await tester.pump();
    expect(failed?.src, 'cid:logo');
    expect(failed?.width, 120);
    expect(error, isA<StateError>());
    // Shown in the image's declared box.
    expect(tester.getSize(find.byKey(key)), const Size(120, 60));
  });

  test('copyWith keeps, replaces and clears the image options', () {
    Widget builder(BuildContext context, HtmlImageInfo info) =>
        const SizedBox();
    void onTap(HtmlImageInfo info) {}
    Widget onError(BuildContext context, HtmlImageInfo info, Object error) =>
        const SizedBox();
    final config = HtmlRenderConfig(
      blockedImagePlaceholder: HtmlBlockedImagePlaceholder.compact,
      blockedImageInfoBuilder: builder,
      onImageInfoTap: onTap,
      imageErrorBuilder: onError,
    );
    final kept = config.copyWith(baseFontSize: 16);
    expect(kept.blockedImagePlaceholder, HtmlBlockedImagePlaceholder.compact);
    expect(kept.blockedImageInfoBuilder, same(builder));
    expect(kept.onImageInfoTap, same(onTap));
    expect(kept.imageErrorBuilder, same(onError));
    // copyWith(x: null) keeps a value; the clear flags reset it.
    final cleared = config.copyWith(
      blockedImagePlaceholder: HtmlBlockedImagePlaceholder.hidden,
      clearBlockedImageInfoBuilder: true,
      clearOnImageInfoTap: true,
      clearImageErrorBuilder: true,
    );
    expect(cleared.blockedImagePlaceholder, HtmlBlockedImagePlaceholder.hidden);
    expect(cleared.blockedImageInfoBuilder, isNull);
    expect(cleared.onImageInfoTap, isNull);
    expect(cleared.imageErrorBuilder, isNull);
  });

  test('image info compares by value', () {
    const a = HtmlImageInfo(
      src: 'https://cdn.example.com/a.png',
      alt: 'A',
      attributes: {'width': '10'},
      width: 10,
    );
    const b = HtmlImageInfo(
      src: 'https://cdn.example.com/a.png',
      alt: 'A',
      attributes: {'width': '10'},
      width: 10,
    );
    expect(a, b);
    expect(a.hashCode, b.hashCode);
    final placed = a.withGlobalRect(const Rect.fromLTWH(1, 2, 3, 4));
    expect(placed, isNot(a));
    expect(placed.globalRect, const Rect.fromLTWH(1, 2, 3, 4));
    expect(placed.withGlobalRect(null), a);
  });
}
