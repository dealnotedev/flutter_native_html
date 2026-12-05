import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

// Media a mail view cannot play (video, audio, canvas) shows its fallback
// content, as a browser without the media or with scripting disabled does,
// and <button> gets Chrome's user-agent style. No media URL is ever
// requested.

/// A 1×1 PNG.
const _pixel =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0l'
    'EQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=';

/// Records every request and resolves it to the 1×1 PNG.
class _Recording extends HtmlImageResolver {
  _Recording(this.requested);

  final List<String> requested;

  @override
  HtmlImageResolution resolve(String src, Map<String, String> attributes) {
    requested.add(src);
    return HtmlImageResolution.image(MemoryImage(base64Decode(_pixel)));
  }
}

Future<void> _pump(
  WidgetTester tester,
  String html, {
  HtmlRenderConfig config = const HtmlRenderConfig(),
}) => tester.pumpWidget(
  MaterialApp(
    home: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 400,
        child: HtmlEmailView(
          html: html,
          config: config.copyWith(
            enableTextSelection: false,
            pauseOffscreenImageAnimations: false,
          ),
        ),
      ),
    ),
  ),
);

/// The global box of the first glyphs of [text].
Rect _glyphs(WidgetTester tester, String text) {
  for (final paragraph in tester.renderObjectList<RenderParagraph>(
    find.byType(RichText),
  )) {
    final plain = paragraph.text.toPlainText(includeSemanticsLabels: false);
    final index = plain.indexOf(text);
    if (index < 0) continue;
    final boxes = paragraph.getBoxesForSelection(
      TextSelection(baseOffset: index, extentOffset: index + text.length),
    );
    if (boxes.isEmpty) continue;
    return MatrixUtils.transformRect(
      paragraph.getTransformTo(null),
      boxes.first.toRect(),
    );
  }
  throw StateError('no $text');
}

void main() {
  testWidgets('a video with a linked fallback image renders it, tappable', (
    tester,
  ) async {
    final requested = <String>[];
    final taps = <HtmlLinkInfo>[];
    await _pump(
      tester,
      '<video poster="https://example.com/poster.jpg" width="300" '
      'src="https://example.com/clip.mp4" autoplay>'
      '<source src="https://example.com/clip.mp4" type="video/mp4">'
      '<a href="https://example.com/watch"><img alt="Play video" width="200" '
      'height="100" src="https://example.com/play.png"></a></video>',
      config: HtmlRenderConfig(
        imageResolver: _Recording(requested),
        links: HtmlLinkCallbacks(onTap: taps.add),
      ),
    );
    await tester.pump();
    // The fallback image only: no poster, no media URL.
    expect(requested, ['https://example.com/play.png']);
    final image = tester.getRect(find.byType(RawImage));
    expect(image.size, const Size(200, 100));
    await tester.tapAt(image.center);
    await tester.pump(const Duration(milliseconds: 500));
    expect(taps.single.url, 'https://example.com/watch');
  });

  testWidgets('a video with text-only fallback keeps its poster', (
    tester,
  ) async {
    final requested = <String>[];
    await _pump(
      tester,
      '<video poster="https://example.com/poster.jpg" width="160" height="90">'
      '<source src="https://example.com/clip.mp4">'
      'Your client does not support video.</video>',
      config: HtmlRenderConfig(imageResolver: _Recording(requested)),
    );
    await tester.pump();
    expect(requested, ['https://example.com/poster.jpg']);
    expect(
      find.textContaining('does not support', findRichText: true),
      findsNothing,
    );
  });

  testWidgets('an audio fallback link renders and is tappable', (tester) async {
    final requested = <String>[];
    final taps = <HtmlLinkInfo>[];
    await _pump(
      tester,
      '<p>Episode 12: <audio src="https://example.com/ep12.mp3" controls>'
      '<source src="https://example.com/ep12.ogg">'
      '<a href="https://example.com/ep12">Listen online</a></audio></p>',
      config: HtmlRenderConfig(
        imageResolver: _Recording(requested),
        links: HtmlLinkCallbacks(onTap: taps.add),
      ),
    );
    await tester.tapAt(_glyphs(tester, 'Listen').center);
    await tester.pump(const Duration(milliseconds: 500));
    expect(taps.single.url, 'https://example.com/ep12');
    expect(requested, isEmpty);
  });

  testWidgets('a canvas shows its fallback paragraph', (tester) async {
    await _pump(
      tester,
      '<p>Before</p><canvas width="300" height="150">'
      '<p>Chart: sales doubled</p></canvas><p>After</p>',
    );
    // Chrome without scripting: the fallback paragraph in the flow, one
    // 14px margin and line after 'Before'.
    expect(_glyphs(tester, 'Chart').top - _glyphs(tester, 'Before').top, 28);
    expect(_glyphs(tester, 'After').top - _glyphs(tester, 'Chart').top, 28);
  });

  testWidgets('forbidding audio or canvas removes them', (tester) async {
    await _pump(
      tester,
      '<audio>Listen</audio><canvas><p>Chart</p></canvas><p>Kept</p>',
      config: HtmlRenderConfig(
        sanitizer: HtmlSanitizer(
          forbiddenTags: {
            ...HtmlSanitizer.defaultForbiddenTags,
            'audio',
            'canvas',
          },
        ),
      ),
    );
    expect(find.textContaining('Listen', findRichText: true), findsNothing);
    expect(find.textContaining('Chart', findRichText: true), findsNothing);
    expect(find.textContaining('Kept', findRichText: true), findsOneWidget);
  });

  testWidgets('a button has the user-agent box and font of Chrome', (
    tester,
  ) async {
    await _pump(tester, '<p style="margin:0"><button>Confirm</button></p>');
    final glyphs = _glyphs(tester, 'Confirm');
    // Chrome: 13.333px text inside 2px borders and 1px 6px padding.
    expect(glyphs.height, closeTo(13.333, 0.01));
    expect(glyphs.left, closeTo(8, 0.01));
    final decorated = find.byWidgetPredicate(
      (widget) =>
          widget is Container &&
          widget.decoration is BoxDecoration &&
          (widget.decoration! as BoxDecoration).color ==
              const Color(0xffefefef),
    );
    expect(decorated, findsOneWidget);
    final box = tester.getRect(decorated);
    expect(box.left, 0);
    // 7 * 13.333 text + 2 * (6 + 2).
    expect(box.width, closeTo(7 * 13.333 + 16, 0.05));

    await _pump(
      tester,
      '<p style="margin:0"><button style="font-size:20px;padding:10px;'
      'border:0;background:#0a5">Confirm</button></p>',
    );
    final styled = _glyphs(tester, 'Confirm');
    expect(styled.height, 20);
    expect(styled.left, 10);
  });
}
