import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_images.dart';

class _Animation extends ImageProvider<_Animation> {
  final stream = _Stream();

  @override
  Future<_Animation> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(_Animation key, ImageDecoderCallback decode) =>
      stream;
}

class _Stream extends ImageStreamCompleter {
  bool get listening => hasListeners;

  void frame() => setImage(ImageInfo(image: FakeImages.image.clone()));
}

class _Images extends HtmlImageResolver {
  const _Images(this.animation);

  final _Animation animation;

  @override
  HtmlImageResolution resolve(String src, Map<String, String> attributes) =>
      HtmlImageResolution.image(animation);
}

void main() {
  setUpAll(FakeImages.init);

  testWidgets(
    'reduced motion displays a still frame and resumes when allowed',
    (tester) async {
      final animation = _Animation();
      final config = HtmlRenderConfig(
        pauseOffscreenImageAnimations: false,
        imageResolver: _Images(animation),
      );
      Future<void> pump(bool reduceMotion) => tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MediaQuery(
              data: MediaQueryData(disableAnimations: reduceMotion),
              child: HtmlEmailView(
                html: '<img src="cid:animated" width="40" height="20">',
                config: config,
              ),
            ),
          ),
        ),
      );
      await pump(true);
      animation.stream.frame();
      await tester.pump();
      expect(find.byType(RawImage), findsOneWidget);
      expect(tester.widget<RawImage>(find.byType(RawImage)).image, isNotNull);
      expect(animation.stream.listening, isFalse);
      await pump(false);
      await tester.pump();
      expect(animation.stream.listening, isTrue);
    },
  );
}
