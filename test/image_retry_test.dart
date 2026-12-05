import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_images.dart';

// HtmlEmailController.retryFailedImages requests the failed images again at
// once, without rebuilding the message and without the 2 s retry delay.

Widget _host(
  String html,
  HtmlEmailController controller, {
  HtmlRenderConfig config = const HtmlRenderConfig(
    imageResolver: FakeRemoteResolver(allowed: true),
  ),
}) => MaterialApp(
  home: Scaffold(
    body: SingleChildScrollView(
      child: HtmlEmailView(html: html, config: config, controller: controller),
    ),
  ),
);

bool _paintsImage(WidgetTester tester) {
  final pattern = paints
    ..something(
      (method, arguments) =>
          (method == #drawRect &&
              (arguments[1] as Paint).shader is ui.ImageShader) ||
          method == #drawImageRect ||
          method == #drawImage,
    );
  for (final box in tester.renderObjectList<RenderDecoratedBox>(
    find.descendant(
      of: find.byType(HtmlEmailView),
      matching: find.byType(DecoratedBox),
    ),
  )) {
    if ((pattern as Matcher).matches(box, <Object?, Object?>{})) return true;
  }
  return false;
}

void main() {
  late HtmlEmailController controller;

  setUpAll(FakeImages.init);
  setUp(() {
    controller = HtmlEmailController();
    CountingImageProvider.reset();
    FlakyImageProvider.reset();
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
  });
  tearDown(() => controller.dispose());

  testWidgets('a failed image is requested again at once', (tester) async {
    await tester.pumpWidget(
      _host(
        '<p><img src="https://example.com/flaky/one.png" alt="broken one" width="40" height="20">'
        '<img src="https://example.com/fine.png" width="40" height="20"></p>',
        controller,
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(FlakyImageProvider.attempts['https://example.com/flaky/one.png'], 1);
    expect(find.byType(RawImage), findsOneWidget);
    expect(CountingImageProvider.loads['https://example.com/fine.png'], 1);
    final builds = HtmlEmailView.debugDocumentBuildCount;

    expect(controller.retryFailedImages(), 1);
    await tester.pump();
    await tester.pump();
    expect(FlakyImageProvider.attempts['https://example.com/flaky/one.png'], 2);
    expect(find.byType(RawImage), findsNWidgets(2));
    expect(HtmlEmailView.debugDocumentBuildCount, builds);
    // The loaded image was not requested again.
    expect(CountingImageProvider.loads['https://example.com/fine.png'], 1);
    // Nothing failed any more.
    expect(controller.retryFailedImages(), 0);
  });

  testWidgets('no failures, no retries', (tester) async {
    await tester.pumpWidget(
      _host(
        '<p><img src="https://example.com/fine.png" width="40"></p>',
        controller,
      ),
    );
    await tester.pump();
    expect(controller.retryFailedImages(), 0);
    expect(CountingImageProvider.loads['https://example.com/fine.png'], 1);
  });

  testWidgets('the host error builder output is replaced', (tester) async {
    final errors = <Object>[];
    await tester.pumpWidget(
      _host(
        '<p><img src="https://example.com/flaky/two.png" width="40" height="20"></p>',
        controller,
        config: HtmlRenderConfig(
          imageResolver: const FakeRemoteResolver(allowed: true),
          imageErrorBuilder: (context, info, error) => const Text('broken'),
          onImageError: (info, error) => errors.add(error),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('broken'), findsOneWidget);
    expect(errors, hasLength(1));
    expect(controller.retryFailedImages(), 1);
    await tester.pump();
    await tester.pump();
    expect(find.text('broken'), findsNothing);
    expect(find.byType(RawImage), findsOneWidget);
  });

  testWidgets('a second failure shows the error again', (tester) async {
    final errors = <Object>[];
    await tester.pumpWidget(
      _host(
        '<p><img src="https://example.com/flaky/three.png" width="40" height="20"></p>',
        controller,
        config: HtmlRenderConfig(
          imageResolver: const _TwiceFlakyResolver(),
          imageErrorBuilder: (context, info, error) => const Text('broken'),
          onImageError: (info, error) => errors.add(error),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(controller.retryFailedImages(), 1);
    await tester.pump();
    await tester.pump();
    expect(find.text('broken'), findsOneWidget);
    expect(errors, hasLength(2));
  });

  testWidgets('a failed CSS background is retried', (tester) async {
    await tester.pumpWidget(
      _host(
        '<div style="background:#eeeeee url(flaky:bg);padding:20px">'
        'over a background</div>',
        controller,
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(FlakyImageProvider.attempts['flaky:bg'], 1);
    expect(_paintsImage(tester), isFalse);
    final builds = HtmlEmailView.debugDocumentBuildCount;
    expect(controller.retryFailedImages(), 1);
    await tester.pump();
    await tester.pump();
    expect(FlakyImageProvider.attempts['flaky:bg'], 2);
    expect(_paintsImage(tester), isTrue);
    expect(HtmlEmailView.debugDocumentBuildCount, builds);
  });

  testWidgets('images shown after consent can be retried', (tester) async {
    await tester.pumpWidget(
      _host(
        '<p><img src="https://example.com/later.png" width="40" '
        'height="20"></p>',
        controller,
        config: const HtmlRenderConfig(imageResolver: _FlakyAfterConsent()),
      ),
    );
    await tester.pump();
    expect(controller.loadRemoteImages(), isTrue);
    await tester.pump();
    await tester.pump();
    expect(find.byType(RawImage), findsNothing);
    expect(controller.retryFailedImages(), 1);
    await tester.pump();
    await tester.pump();
    expect(find.byType(RawImage), findsOneWidget);
  });
}

/// Serves `flaky:` sources as images that fail twice.
class _TwiceFlakyResolver extends HtmlImageResolver {
  const _TwiceFlakyResolver();

  @override
  HtmlImageResolution resolve(String src, Map<String, String> attributes) =>
      HtmlImageResolution.image(FlakyImageProvider(src, failures: 2));
}

/// Blocks `https://` images; after consent they fail once.
class _FlakyAfterConsent extends HtmlImageResolver {
  const _FlakyAfterConsent({this.allowed = false});

  final bool allowed;

  @override
  HtmlImageResolution resolve(String src, Map<String, String> attributes) =>
      allowed
      ? HtmlImageResolution.image(FlakyImageProvider(src))
      : const HtmlImageResolution.blocked();

  @override
  HtmlImageResolver? allowingRemoteImages() =>
      allowed ? null : const _FlakyAfterConsent(allowed: true);

  @override
  bool operator ==(Object other) =>
      other is _FlakyAfterConsent && other.allowed == allowed;

  @override
  int get hashCode => allowed.hashCode;
}
