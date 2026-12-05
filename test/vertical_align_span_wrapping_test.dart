import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/rendering/layout/shifted_text.dart';
import 'package:flutter_test/flutter_test.dart';

// Spans that `vertical-align: text-top | middle | text-bottom` moves off
// their parent's baseline keep flowing with the line, as in Chrome: they
// start after the text before them, wrap, and the text after them goes on
// on their last line. The test font is Ahem-like (square glyphs, 1em wide).

Future<void> _pump(
  WidgetTester tester,
  String html, {
  double width = 200,
  double? defaultLineHeight,
  bool checkIntrinsics = false,
}) async {
  debugCheckIntrinsicSizes = checkIntrinsics;
  try {
    await tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: width,
            child: HtmlEmailView(
              html: html,
              config: HtmlRenderConfig(defaultLineHeight: defaultLineHeight),
            ),
          ),
        ),
      ),
    );
  } finally {
    debugCheckIntrinsicSizes = false;
  }
}

/// The global top-left corner of the first [word] drawn, in whichever
/// paragraph holds it.
Offset _word(WidgetTester tester, String word) {
  for (final paragraph in tester.renderObjectList<RenderParagraph>(
    find.byType(RichText),
  )) {
    final text = paragraph.text.toPlainText(includeSemanticsLabels: false);
    final index = text.indexOf(word);
    if (index < 0) continue;
    final boxes = paragraph.getBoxesForSelection(
      TextSelection(baseOffset: index, extentOffset: index + word.length),
    );
    if (boxes.isEmpty) continue;
    return paragraph.localToGlobal(Offset(boxes.first.left, boxes.first.top));
  }
  throw StateError('no $word');
}

double _height(WidgetTester tester) =>
    tester.getSize(find.byType(HtmlEmailView)).height;

const _sentence =
    'this is a long sentence that will need to wrap across several lines in '
    'this column';

void main() {
  group('a middle-aligned span of a smaller font', () {
    const html =
        '<p style="margin:0">Hi <span style="vertical-align:middle;'
        'font-size:12px">$_sentence</span> end</p>';

    testWidgets('starts after the text before it and wraps', (tester) async {
      // Chrome (Ahem, 14px text, 200px wide): the span starts at x=42 on
      // the first line, "end" follows its last line at (146, 73.6), and the
      // paragraph is 87.6px tall (six lines a little taller than 14px: the
      // raised span's box grows them). It used to start on a line of its
      // own (this at (0, 14)) with "end" alone below it (0, 87).
      await _pump(tester, html, checkIntrinsics: true);
      expect(tester.takeException(), isNull);
      final first = _word(tester, 'this');
      expect(first.dx, closeTo(42, 0.5));
      expect(first.dy, lessThan(4));
      final end = _word(tester, 'end');
      expect(end.dx, closeTo(146, 0.5));
      expect(end.dy, closeTo(73.6, 4));
      expect(_height(tester), closeTo(87.6, 4));
    });

    testWidgets('is copied as the text of its paragraph', (tester) async {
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
      await _pump(tester, html);
      tester
          .state<SelectableRegionState>(find.byType(SelectableRegion))
          .selectAll(SelectionChangedCause.keyboard);
      Actions.invoke(
        tester.element(find.byType(RichText).first),
        CopySelectionTextIntent.copy,
      );
      await tester.pump();
      expect(clipboard, 'Hi $_sentence end');
    });

    testWidgets('is read once by screen readers', (tester) async {
      final handle = tester.ensureSemantics();
      await _pump(tester, html);
      final labels = <String>[];
      void visit(SemanticsNode node) {
        final label = node.getSemanticsData().label;
        if (label.isNotEmpty) labels.add(label);
        node.visitChildren((child) {
          visit(child);
          return true;
        });
      }

      visit(tester.getSemantics(find.byType(HtmlEmailView)));
      final label = labels.join('\n');
      // The span's words are read as one phrase, not word by word, and
      // only once.
      expect(label, contains(_sentence));
      expect(RegExp('this').allMatches(label).length, 2);
      handle.dispose();
    });
  });

  testWidgets('a text-top span under a line height wraps with its line', (
    tester,
  ) async {
    // Chrome (Ahem, defaultLineHeight 1.35): the first fragment of a
    // text-top span of the parent's font starts at (42, 4), lowered by its
    // half-leading, and the paragraph is 144.2px tall. It used to start
    // on the second line (0, 21.6), 152px tall.
    await _pump(
      tester,
      '<p style="margin:0">Hi <span style="vertical-align:text-top">'
      '$_sentence</span> end</p>',
      defaultLineHeight: 1.35,
      checkIntrinsics: true,
    );
    expect(tester.takeException(), isNull);
    final first = _word(tester, 'this');
    expect(first.dx, closeTo(42, 0.5));
    expect(first.dy, closeTo(4, 4));
    expect(_height(tester), closeTo(144.2, 4));
  });

  testWidgets('a line of only a shifted word takes the line height', (
    tester,
  ) async {
    // Chrome: the second line holds only the span's last word and is as
    // tall as the 30px line height of the paragraph (the line's strut);
    // the text engine added the leading once more around the word's box.
    await _pump(
      tester,
      '<p style="margin:0;line-height:30px">Hi <span style="vertical-align:'
      'middle;font-size:12px">aaaaaaaaaaaa bbbbbbbbbbbbbbb</span></p>',
    );
    expect(_word(tester, 'bbb').dy, greaterThan(30));
    expect(_height(tester), closeTo(60, 0.5));
  });

  testWidgets('a full stop after the span stays on its last line', (
    tester,
  ) async {
    // Chrome: no line break before the "." that follows the span.
    await _pump(
      tester,
      '<p style="margin:0">Hi <span style="vertical-align:middle;'
      'font-size:12px">aaaaaaaaaaaa bbbbbbbbbbbbbb</span>.</p>',
    );
    final b = _word(tester, 'bbb');
    final stop = _word(tester, '.');
    expect(stop.dy, closeTo(b.dy, 4));
    expect(stop.dx, greaterThan(b.dx));
  });

  testWidgets('a one-word span stays one inline box', (tester) async {
    // A label or a price chip keeps the exact alignment of an atomic box:
    // its paragraph holds it as one placeholder.
    await _pump(
      tester,
      '<p style="margin:0">Total <span style="vertical-align:middle;'
      'font-size:20px">\$42</span> now</p>',
    );
    final outer = tester
        .renderObjectList<RenderParagraph>(find.byType(RichText))
        .firstWhere(
          (paragraph) => paragraph.text
              .toPlainText(includeSemanticsLabels: false)
              .contains('Total'),
        );
    // (A zero-width no-break space follows each inline box.)
    expect(
      outer.text
          .toPlainText(includeSemanticsLabels: false)
          .replaceAll(RegExp('[﻿﷐]'), ''),
      'Total ￼ now',
    );
  });

  testWidgets('a span inside a link stays one link', (tester) async {
    // The link is one node for screen readers, labelled with its text,
    // rather than one node per word.
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 200,
            child: HtmlEmailView(
              html:
                  '<p style="margin:0">Hi <a href="https://example.com/x">'
                  '<span style="vertical-align:middle;font-size:12px">'
                  'read the whole message online</span></a></p>',
              config: HtmlRenderConfig(onLinkTap: (_, _) {}),
            ),
          ),
        ),
      ),
    );
    final links = <SemanticsNode>[];
    void visit(SemanticsNode node) {
      if (node.getSemanticsData().flagsCollection.isLink) links.add(node);
      node.visitChildren((child) {
        visit(child);
        return true;
      });
    }

    visit(tester.getSemantics(find.byType(HtmlEmailView)));
    expect(links, hasLength(1));
    expect(
      links.single.getSemanticsData().label,
      contains('read the whole message online'),
    );
    handle.dispose();
  });

  testWidgets('a very long shifted span stays text of its paragraph', (
    tester,
  ) async {
    // Each word is a box of its own, which the text engine lays out
    // super-linearly in one paragraph: past 120 words the span is text on
    // the parent's baseline.
    final words = List.filled(130, 'word').join(' ');
    await _pump(
      tester,
      '<p style="margin:0">Hi <span style="vertical-align:middle;'
      'font-size:12px">$words</span></p>',
      width: 400,
    );
    final paragraphs = tester
        .renderObjectList<RenderParagraph>(find.byType(RichText))
        .toList();
    expect(paragraphs, hasLength(1));
    expect(
      paragraphs.single.text.toPlainText(includeSemanticsLabels: false),
      'Hi $words',
    );
  });

  group('a shifted span is text of its paragraph', () {
    for (final (name, html) in [
      (
        'inside a link',
        '<p style="margin:0">Hi <a href="https://example.com/x"><span '
            'style="vertical-align:middle;font-size:12px">$_sentence</span>'
            '</a> end</p>',
      ),
      (
        'as a link',
        '<p style="margin:0">Hi <a href="https://example.com/x" '
            'style="vertical-align:middle;font-size:12px">$_sentence</a> '
            'end</p>',
      ),
    ]) {
      testWidgets('$name: flows with its line', (tester) async {
        // Chrome (Ahem): 'this' at (42, 0), 'end' at (146, 73.6), 87.6px
        // tall. It started a line of its own, 'end' on another below.
        await _pump(tester, html);
        final first = _word(tester, 'this');
        expect(first.dx, closeTo(42, 0.5));
        expect(first.dy, lessThan(4));
        final end = _word(tester, 'end');
        expect(end.dx, closeTo(146, 0.5));
        expect(end.dy, closeTo(73.6, 4));
        expect(_height(tester), closeTo(87.6, 4));
      });
    }

    testWidgets('with a line break: flows with its line', (tester) async {
      await _pump(
        tester,
        '<p style="margin:0">Hi <span style="vertical-align:middle;'
        'font-size:12px">this is<br>a sentence</span> end</p>',
      );
      // 'this is' after 'Hi ' on the first line, 'a sentence end' on the
      // second (Chrome: the same lines).
      expect(_word(tester, 'this').dx, closeTo(42, 0.5));
      expect(_word(tester, 'this').dy, lessThan(4));
      expect(_word(tester, 'a sentence').dx, 0);
      expect(
        _word(tester, 'end').dy,
        closeTo(_word(tester, 'a sentence').dy, 4),
      );
    });

    testWidgets('is one paragraph: found across words and read as one line', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final controller = HtmlEmailController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 400,
              child: HtmlEmailView(
                html:
                    '<p style="margin:0">Hi <span style="vertical-align:'
                    'middle;font-size:12px">read the whole message online '
                    'today</span> end</p>',
                controller: controller,
              ),
            ),
          ),
        ),
      );
      final result = await controller.find('whole message');
      expect(result.matchCount, 1);
      expect(
        tester.renderObjectList<RenderParagraph>(find.byType(RichText)),
        hasLength(1),
      );
      final labels = <String>[];
      void visit(SemanticsNode node) {
        final label = node.getSemanticsData().label;
        if (label.isNotEmpty) labels.add(label);
        node.visitChildren((child) {
          visit(child);
          return true;
        });
      }

      visit(tester.getSemantics(find.byType(HtmlEmailView)));
      expect(labels.join('\n'), contains('Hi read the whole message online'));
      expect(labels.join('\n'), isNot(contains('\n')));
      handle.dispose();
    });

    testWidgets('its background and underline cover the spaces', (
      tester,
    ) async {
      // Chrome paints the span's background (and underline) continuously;
      // the spaces between its words were left blank.
      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: RepaintBoundary(
              key: const ValueKey('shot'),
              child: SizedBox(
                width: 300,
                child: HtmlEmailView(
                  html:
                      '<p style="margin:0">Hi <span style="vertical-align:'
                      'middle;font-size:12px;background:#ffff00;'
                      'color:#ff0000">aaa bbb ccc</span> end</p>',
                ),
              ),
            ),
          ),
        ),
      );
      final aaa = _word(tester, 'aaa');
      final bbb = _word(tester, 'bbb');
      // The middle of the space between 'aaa' and 'bbb'.
      final space = Offset((aaa.dx + 36 + bbb.dx) / 2, aaa.dy + 6);
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(const ValueKey('shot')),
      );
      late int pixel;
      await tester.runAsync(() async {
        final image = await boundary.toImage();
        final data = (await image.toByteData())!;
        pixel = data.getUint32(
          ((space.dy.round() * image.width) + space.dx.round()) * 4,
        );
        image.dispose();
      });
      expect(pixel.toRadixString(16), 'ffff00ff');
    });

    testWidgets('its glyphs are drawn on the shifted baseline', (tester) async {
      // The paragraph lays the text out where it would be unshifted and
      // draws it invisibly; the overlay draws it raised by the shift.
      await _pump(
        tester,
        '<p style="margin:0">Hi <span style="vertical-align:text-top;'
        'font-size:7px">aaa bbb ccc</span> end</p>',
      );
      expect(RenderShiftedTextOverlay.debugLayoutCount, greaterThan(0));
      final overlay = tester.renderObject<RenderShiftedTextOverlay>(
        find.byType(ShiftedTextOverlay),
      );
      expect(overlay.debugShifts, hasLength(1));
      // text-top: the 7px text's top at the 14px text's top, 5.6px up.
      expect(overlay.debugShifts.single, closeTo(5.6, 0.5));
    });
  });
}
