// Where the wave 3 lanes meet: inline boxes and text-indent in the lines
// that wrap around floats, copying a paragraph split around a float,
// inline boxes drawn with the block border and shadow painters, and one
// shadow grammar for box-shadow and text-shadow.
//
// The test font draws every glyph as wide as the font size; every line is
// 20px tall.

import 'dart:convert';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/rendering/layout/float_text_wrap.dart';
import 'package:flutter_native_html/src/rendering/layout/inline_box_fragments.dart';
import 'package:flutter_test/flutter_test.dart';

const _text = 'font-size:16px;line-height:20px';

Future<void> _pump(
  WidgetTester tester,
  String html, {
  double width = 400,
  bool selectable = false,
}) async {
  tester.view.physicalSize = Size(width, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: Material(
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: width,
            child: HtmlEmailView(
              html: '<div style="$_text">$html</div>',
              config: HtmlRenderConfig(enableTextSelection: selectable),
            ),
          ),
        ),
      ),
    ),
  );
}

/// The top-left corner of [word]'s line box, relative to the view.
Offset _word(WidgetTester tester, String word) {
  final view = tester.getTopLeft(find.byType(HtmlEmailView));
  for (final paragraph in tester.renderObjectList<RenderParagraph>(
    find.byType(RichText),
  )) {
    final text = paragraph.text.toPlainText(includeSemanticsLabels: false);
    final index = text.indexOf(word);
    if (index < 0) continue;
    final box = paragraph
        .getBoxesForSelection(
          TextSelection(baseOffset: index, extentOffset: index + word.length),
        )
        .first;
    final leading = (20 - (box.bottom - box.top)) / 2;
    return paragraph.localToGlobal(Offset(box.left, box.top - leading)) - view;
  }
  throw StateError('no paragraph with "$word"');
}

Future<String?> _copyAll(WidgetTester tester, String html) async {
  String? clipboard;
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'Clipboard.setData') {
      clipboard = (call.arguments as Map)['text'] as String;
    }
    return null;
  });
  addTearDown(
    () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
  );
  await _pump(tester, html, selectable: true);
  await tester.pumpAndSettle();
  tester
      .state<SelectableRegionState>(find.byType(SelectableRegion))
      .selectAll(SelectionChangedCause.keyboard);
  Actions.invoke(
    tester.element(find.byType(RichText).first),
    CopySelectionTextIntent.copy,
  );
  await tester.pump();
  return clipboard;
}

Future<String> _pngDataUri(int width, int height) async {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawRect(
    Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    Paint()..color = const Color(0xFF336699),
  );
  final picture = recorder.endRecording();
  final image = await picture.toImage(width, height);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  picture.dispose();
  return 'data:image/png;base64,${base64Encode(bytes!.buffer.asUint8List())}';
}

void main() {
  group('lines beside a float', () {
    testWidgets('a paragraph with a padded highlight wraps around the float', (
      tester,
    ) async {
      await _pump(
        tester,
        '<img align=left width=100 height=40>Alpha '
        '<span style="background:#ffff00;padding:0 2px">Bravo</span> '
        'Charlie Delta Echo Foxtrot Golf Hotel',
      );
      // The lines beside the float start at its edge, the line below it at
      // the paragraph's; each run of lines draws its inline boxes.
      expect(_word(tester, 'Alpha'), const Offset(100, 0));
      expect(_word(tester, 'Charlie').dx, 100);
      expect(_word(tester, 'Hotel').dy, 40);
      expect(find.byType(FloatWrapText), findsOneWidget);
      expect(find.byType(InlineBoxDecorations), findsNWidgets(2));
      expect(
        tester.renderObject(find.byType(InlineBoxDecorations).first),
        paints..rrect(color: const Color(0xffffff00)),
      );
      expect(tester.takeException(), isNull);
    });

    test('a piece of an inline box keeps only the edges it has', () {
      const box = InlineBoxStyle(
        left: BorderSide(width: 2),
        right: BorderSide(width: 3),
        radius: BorderRadius.all(Radius.circular(4)),
      );
      const span = TextSpan(
        text: 'a',
        children: [InlineBoxSpan(box: box, text: 'bcde')],
      );
      InlineBoxStyle sliced(int start, int end) {
        final slice = sliceInlineSpan(span, start, end) as TextSpan;
        return (slice.children!.single as InlineBoxSpan).box;
      }

      final head = sliced(0, 3);
      expect(head.left.width, 2);
      expect(head.right, BorderSide.none);
      expect(head.radius.topLeft, const Radius.circular(4));
      expect(head.radius.topRight, Radius.zero);
      final tail = sliced(3, 5);
      expect(tail.left, BorderSide.none);
      expect(tail.right.width, 3);
      expect(tail.radius.bottomLeft, Radius.zero);
      expect(tail.radius.bottomRight, const Radius.circular(4));
      final middle = sliced(2, 4);
      expect(middle.left, BorderSide.none);
      expect(middle.right, BorderSide.none);
      expect(identical(sliceInlineSpan(span, 0, 5), span), isTrue);
    });

    testWidgets('text after a block does not take the first-line indent', (
      tester,
    ) async {
      // Chrome: the inner block's first line is indented (it inherits
      // text-indent); the anonymous line after it is not the first line.
      await _pump(
        tester,
        '<img align=right width=100 height=40>'
        '<div style="text-indent:40px"><div>Block</div>After</div>',
      );
      expect(_word(tester, 'Block'), const Offset(40, 0));
      expect(_word(tester, 'After'), const Offset(0, 20));
    });

    testWidgets('an image that loads after the first layout sizes its column', (
      tester,
    ) async {
      final uri = (await tester.runAsync(() => _pngDataUri(148, 48)))!;
      // The float makes the later flows float flows: the table measures
      // the cell's paragraph before the image has loaded, and again after.
      await _pump(
        tester,
        '<img align=right width=40 height=40><br clear=all>'
        '<table width="100%" cellpadding=0 cellspacing=0><tr>'
        '<td><img src="$uri" style="height:24px"></td>'
        '<td style="text-align:right">Footer</td></tr></table>',
      );
      for (var i = 0; i < 20; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      final image = tester
          .renderObjectList<RenderImage>(find.byType(RawImage))
          .singleWhere((image) => image.image?.width == 148);
      expect(image.size, const Size(74, 24));
    });
  });

  group('copying a paragraph split around a float', () {
    testWidgets('copies its lines as one paragraph', (tester) async {
      // Chrome: the soft line breaks copy as nothing.
      expect(
        await _copyAll(
          tester,
          '<img align=left width=100 height=40>'
          'Alpha Bravo Charlie Delta Echo Foxtrot Golf Hotel<p>Next</p>',
        ),
        'Alpha Bravo Charlie Delta Echo Foxtrot Golf Hotel\n\nNext',
      );
    });

    testWidgets('keeps a forced break between its runs', (tester) async {
      // The run beside the float ends at the <br> before "Charlie".
      expect(
        await _copyAll(
          tester,
          '<img align=left width=100 height=40>Alpha<br>Bravo<br>Charlie',
        ),
        'Alpha\nBravo\nCharlie',
      );
    });
  });

  group('inline boxes drawn like blocks', () {
    testWidgets('a dashed border is dashed', (tester) async {
      await _pump(
        tester,
        '<p>Due <span style="border-bottom:2px dashed #ff0000">Friday</span>'
        ' noon</p>',
      );
      final decorations = tester.renderObject(
        find.byType(InlineBoxDecorations),
      );
      expect(
        decorations,
        paints..line(color: const Color(0xffff0000), strokeWidth: 2),
      );
      expect(decorations, isNot(paints..rect(color: const Color(0xffff0000))));
    });

    testWidgets('a box shadow is drawn around the fragment', (tester) async {
      await _pump(
        tester,
        '<p>a <span style="box-shadow:0 0 0 2px #00ff00">b</span> c</p>',
      );
      expect(
        tester.renderObject(find.byType(InlineBoxDecorations)),
        paints..rrect(color: const Color(0xff00ff00)),
      );
    });
  });

  group('text-shadow', () {
    List<Shadow>? shadowsOf(WidgetTester tester, String text) {
      List<Shadow>? shadows;
      tester
          .renderObject<RenderParagraph>(find.byType(RichText))
          .text
          .visitChildren((span) {
            if (span is TextSpan && span.text == text) {
              shadows = span.style?.shadows;
              return false;
            }
            return true;
          });
      return shadows;
    }

    testWidgets('drops a shadow whose lengths are apart', (tester) async {
      // `<length>{2,3}` is one group: Chrome drops "1px #0f0 1px" and
      // keeps the earlier declaration.
      await _pump(
        tester,
        '<p><span style="text-shadow:1px 1px #ff0000;'
        'text-shadow:1px #00ff00 1px">x</span></p>',
      );
      final shadows = shadowsOf(tester, 'x')!;
      expect(shadows.single.color, const Color(0xffff0000));
      expect(shadows.single.offset, const Offset(1, 1));
    });

    testWidgets('takes viewport units', (tester) async {
      await _pump(
        tester,
        '<p><span style="text-shadow:0 1vw #0000ff">x</span></p>',
      );
      expect(shadowsOf(tester, 'x')!.single.offset.dy, greaterThan(0));
    });
  });
}
