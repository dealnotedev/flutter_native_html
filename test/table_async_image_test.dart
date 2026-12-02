// Table rows must follow images that decode after the first frame.
//
// A stretched table cell used to be laid out with a tight row height, which
// made it a relayout boundary: when an image inside it decoded, only the cell
// re-laid out, at the stale row height. The provisional square reserved for a
// pending image (or its zero height) then stayed in the row for good.

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

class _Images extends HtmlImageResolver {
  const _Images(this.provider);
  final ImageProvider provider;

  @override
  HtmlImageResolution resolve(String src, Map<String, String> attributes) =>
      HtmlImageResolution.image(provider);
}

Future<Uint8List> _png(int width, int height) async {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder);
  final picture = recorder.endRecording();
  final bitmap = picture.toImageSync(width, height);
  final bytes = await bitmap.toByteData(format: ui.ImageByteFormat.png);
  bitmap.dispose();
  picture.dispose();
  return bytes!.buffer.asUint8List();
}

Widget _host(String html, ImageProvider image) => MaterialApp(
  home: Scaffold(
    body: SingleChildScrollView(
      child: SizedBox(
        width: 400,
        child: HtmlEmailView(
          html: html,
          config: HtmlRenderConfig(
            imageResolver: _Images(image),
            enableTextSelection: false,
            // The tests locate the decoded bitmap through its Image widget.
            pauseOffscreenImageAnimations: false,
          ),
        ),
      ),
    ),
  ),
);

Future<void> _decode(WidgetTester tester, ImageProvider image) async {
  await tester.runAsync(
    () => precacheImage(image, tester.element(find.byType(HtmlEmailView))),
  );
  await tester.pumpAndSettle();
}

double _top(WidgetTester tester, String text) =>
    tester.getTopLeft(find.textContaining(text, findRichText: true).first).dy;

void main() {
  late Uint8List wide;
  late Uint8List tall;
  setUpAll(() async {
    wide = await _png(220, 110);
    tall = await _png(112, 160);
  });

  // Each case: the markup around the image, and the gap between the image
  // row and the footer row (cell spacing).
  for (final (name, table, gap) in [
    (
      'native table',
      (String img) =>
          '<table cellpadding="0" cellspacing="0"><tr>'
          '<td>$img</td><td style="background:#eee">Side</td></tr>'
          '<tr><td>Footer</td><td>End</td></tr></table>',
      0.0,
    ),
    (
      'rowspan table',
      (String img) =>
          '<table width="400" cellpadding="0" cellspacing="0"><tr>'
          '<td width="250">$img</td>'
          '<td width="150" rowspan="2" style="background:#eee">Side</td></tr>'
          '<tr><td>Footer</td></tr></table>',
      0.0,
    ),
    (
      'cellspacing table',
      (String img) =>
          '<table cellpadding="0" cellspacing="1">'
          '<tr><td width="250">$img</td>'
          '<td width="100" style="background:#eee">Side</td></tr>'
          '<tr><td width="250">Footer</td><td width="100">End</td></tr>'
          '</table>',
      1.0,
    ),
    (
      'display:table row',
      (String img) =>
          '<div style="display:table;width:100%">'
          '<div style="display:table-cell;width:60%">$img</div>'
          '<div style="display:table-cell;width:40%;background:#eee">Side'
          '</div></div><div>Footer</div>',
      0.0,
    ),
  ]) {
    testWidgets('$name shrinks to an image decoded after the first frame', (
      tester,
    ) async {
      final image = MemoryImage(Uint8List.fromList(wide));
      await tester.pumpWidget(
        _host(
          table(
            '<img src="https://example.com/wide.png" width="220" '
            'style="display:block">',
          ),
          image,
        ),
      );
      expect(tester.takeException(), isNull);
      // The pending fixed-width image reserves a 220px square.
      expect(_top(tester, 'Footer'), greaterThanOrEqualTo(220));

      await _decode(tester, image);
      final decoded = tester.getRect(find.byType(Image));
      expect(decoded.size, const Size(220, 110));
      expect(_top(tester, 'Footer'), closeTo(decoded.bottom + gap, 0.5));
      expect(tester.takeException(), isNull);
    });

    testWidgets('$name grows to an image decoded after the first frame', (
      tester,
    ) async {
      final image = MemoryImage(Uint8List.fromList(tall));
      await tester.pumpWidget(
        _host(
          table(
            '<img src="https://example.com/tall.png" style="display:block">',
          ),
          image,
        ),
      );
      expect(tester.takeException(), isNull);
      final pendingTop = _top(tester, 'Footer');

      await _decode(tester, image);
      final decoded = tester.getRect(find.byType(Image));
      expect(decoded.size, const Size(112, 160));
      expect(_top(tester, 'Footer'), greaterThan(pendingTop));
      expect(_top(tester, 'Footer'), closeTo(decoded.bottom + gap, 0.5));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a sibling cell background stretches to the decoded row height', (
    tester,
  ) async {
    final image = MemoryImage(Uint8List.fromList(tall));
    await tester.pumpWidget(
      _host(
        '<table cellpadding="0" cellspacing="0"><tr>'
        '<td><img src="https://example.com/tall.png" style="display:block">'
        '</td><td style="background:#00ff00;vertical-align:bottom">Side</td>'
        '</tr></table>',
        image,
      ),
    );
    await _decode(tester, image);
    final decoded = tester.getRect(find.byType(Image));
    final side = tester.getRect(
      find.textContaining('Side', findRichText: true).first,
    );
    // vertical-align:bottom puts the text at the bottom of the stretched
    // 160px row, so the cell box (and its background) spans the whole row.
    expect(side.bottom, closeTo(decoded.bottom, 1));
    final background = tester
        .renderObjectList<RenderDecoratedBox>(find.byType(DecoratedBox))
        .where((box) {
          final decoration = box.decoration;
          return decoration is BoxDecoration &&
              decoration.color == const Color(0xff00ff00);
        })
        .single;
    expect(background.size.height, closeTo(160, 0.01));
  });
}
