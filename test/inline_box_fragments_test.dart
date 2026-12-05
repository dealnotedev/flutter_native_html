import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/rendering/layout/inline_box_fragments.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/perf_budget.dart';

Future<void> _pump(WidgetTester tester, String html, {double width = 400}) =>
    tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: width,
            child: HtmlEmailView(html: html),
          ),
        ),
      ),
    );

List<String> _paragraphs(WidgetTester tester) => [
  for (final paragraph in tester.renderObjectList<RenderParagraph>(
    find.byType(RichText),
  ))
    withoutFillers(paragraph.text.toPlainText(includeSemanticsLabels: false)),
];

String withoutFillers(String text) =>
    text.replaceAll(RegExp('[\uFDD0\u200B\u2060]'), '');

/// The box of the first [needle] in the paragraph that contains it.
(RenderParagraph, TextBox) _box(WidgetTester tester, String needle) {
  for (final paragraph in tester.renderObjectList<RenderParagraph>(
    find.byType(RichText),
  )) {
    final text = paragraph.text.toPlainText(includeSemanticsLabels: false);
    final index = text.indexOf(needle);
    if (index < 0) continue;
    return (
      paragraph,
      paragraph
          .getBoxesForSelection(
            TextSelection(baseOffset: index, extentOffset: index + 1),
          )
          .first,
    );
  }
  throw StateError('no $needle');
}

void main() {
  group('a padded, bordered inline box', () {
    const code =
        '<p>Run <code style="background:#eeeeee;padding:2px 4px;'
        'border:1px solid #cccccc">npm install --save-dev a-long-package'
        '</code> now</p>';

    testWidgets('stays text of its paragraph and wraps with the line', (
      tester,
    ) async {
      // Chrome: "Run" and the start of the code share the first line; the
      // code wraps at its spaces. It used to be an unbreakable box below
      // "Run".
      await _pump(tester, code, width: 200);
      // The padding and border edges are letter-spaced word joiners, not
      // inline boxes.
      expect(_paragraphs(tester), [
        'Run npm install --save-dev a-long-package now',
      ]);
      expect(
        tester.renderObject<RenderParagraph>(find.byType(RichText)).childCount,
        0,
      );
      final (_, run) = _box(tester, 'R');
      final (_, npm) = _box(tester, 'np');
      expect(npm.top, run.top);
      // The start padding and border take 5px after "Run ".
      expect(npm.left, closeTo(run.left + 4 * 14 + 5, 0.01));
      final (_, last) = _box(tester, 'a-long');
      expect(last.top, greaterThan(run.top));
    });

    testWidgets('is drawn per line fragment, sliced', (tester) async {
      await _pump(tester, code, width: 200);
      final paragraph = tester.renderObject<RenderParagraph>(
        find.byType(RichText),
      );
      final text = paragraph.text.toPlainText(includeSemanticsLabels: false);
      const box = InlineBoxStyle(
        paddingTop: 2,
        paddingBottom: 2,
        top: BorderSide(color: Color(0xffcccccc)),
        bottom: BorderSide(color: Color(0xffcccccc)),
      );
      // The box's range: from its start edge (after the zero-width space
      // before the box) to its end edge, which select as fillers.
      final start = text.indexOf('﷐') + 1;
      final end = text.lastIndexOf('﷐') + 1;
      final fragments = RenderInlineBoxDecorations.fragments(
        paragraph,
        box,
        start,
        end,
      );
      // One fragment per line the code spans, each 2px padding and a 1px
      // border taller than the text's 14px content area.
      expect(fragments.length, greaterThan(1));
      for (final fragment in fragments) {
        expect(fragment.height, closeTo(14 + 2 * 3, 0.01));
      }
      expect(
        tester.renderObject(find.byType(InlineBoxDecorations)),
        paints..rrect(color: const Color(0xffeeeeee)),
      );
    });

    testWidgets('vertical padding does not grow the line', (tester) async {
      // Chrome: vertical padding of a non-replaced inline box is drawn but
      // takes no space in the line.
      await _pump(tester, '<p>a <span>b</span> c</p>');
      final plain = tester
          .renderObject<RenderParagraph>(find.byType(RichText))
          .size
          .height;
      await _pump(
        tester,
        '<p>a <span style="padding:10px 0;background:#ff0">b</span> c</p>',
      );
      expect(
        tester.renderObject<RenderParagraph>(find.byType(RichText)).size.height,
        plain,
      );
    });

    testWidgets('margins, borders and padding take inline space', (
      tester,
    ) async {
      // Chrome (14px glyphs): "a", 10px margin, 1px border, "b", 1px
      // border, 10px margin, "c".
      await _pump(
        tester,
        '<p>a<span style="margin:0 10px;border:1px solid #000">b</span>c</p>',
      );
      expect(_box(tester, 'b').$2.left, 25);
      expect(_box(tester, 'c').$2.left, 50);
    });

    testWidgets('opacity fades its text and background', (tester) async {
      await _pump(
        tester,
        '<p><span style="opacity:0.5;background:#ff0000;color:#0000ff">'
        'x</span></p>',
      );
      TextStyle? style;
      tester
          .renderObject<RenderParagraph>(find.byType(RichText))
          .text
          .visitChildren((span) {
            if (span is TextSpan && span.text == 'x') {
              style = span.style;
              return false;
            }
            return true;
          });
      expect(style!.color!.a, closeTo(0.5, 0.01));
      expect(
        tester.renderObject(find.byType(InlineBoxDecorations)),
        paints..rrect(color: const Color(0xffff0000).withValues(alpha: 0.5)),
      );
    });
  });

  group('the edges of an inline box', () {
    testWidgets('keep the offsets of the plain text those of the paragraph', (
      tester,
    ) async {
      // The margin before a button is text of the paragraph; read as
      // nothing, its plain text still has its characters, so a selection
      // of the whole plain text covers the buttons.
      await _pump(
        tester,
        '<div style="text-align:right"><span style="margin-left:8px"><a '
        'href="https://example.com" style="display:inline-block;padding:12px '
        '20px">Label</a></span></div>',
      );
      final paragraph = tester
          .renderObjectList<RenderParagraph>(find.byType(RichText))
          .firstWhere((p) => p.text.toPlainText().contains('￼'));
      final plain = paragraph.text.toPlainText();
      expect(
        plain.length,
        paragraph.text.toPlainText(includeSemanticsLabels: false).length,
      );
      final boxes = paragraph.getBoxesForSelection(
        TextSelection(baseOffset: 0, extentOffset: plain.length),
      );
      final width = boxes.fold<double>(0, (w, box) => w + box.right - box.left);
      expect(width, greaterThan(50));
      // Screen readers read the button, not the spacer characters.
      final semantics = tester.getSemantics(
        find.text('Label', findRichText: true),
      );
      expect(semantics.label, isNot(contains('⁠')));
    });
  });

  group('many decorated inline boxes', () {
    testWidgets('lay out in linear time, without inline boxes', (tester) async {
      // The text engine lays out a paragraph with thousands of inline
      // boxes super-linearly: the padding and border edges are text.
      String paragraph(int count) =>
          '<p>${List.generate(count, (i) => '<code style="background:#eee;'
              'padding:1px 3px;border:1px solid #ccc;border-radius:3px">'
              'code$i</code>').join(' ')}</p>';
      Widget app(String html) => MaterialApp(
        home: SingleChildScrollView(
          child: SizedBox(width: 400, child: HtmlEmailView(html: html)),
        ),
      );
      await tester.pumpWidget(app(paragraph(10)));
      expect(
        tester.renderObject<RenderParagraph>(find.byType(RichText)).childCount,
        0,
      );
      final watch = Stopwatch()..start();
      await tester.pumpWidget(app(paragraph(2000)));
      // Debug build: about 0.3 s (4.6 to 6.5 s with an inline box per
      // edge, 1 s with one per span).
      expect(
        watch.elapsedMilliseconds,
        lessThan(perfBudget(const Duration(milliseconds: 2500)).inMilliseconds),
        reason: 'took ${watch.elapsedMilliseconds} ms',
      );
    }, tags: [perfTag]);
  });

  group('an inline element with opacity', () {
    testWidgets('fades the images and inline-blocks inside it', (tester) async {
      // Chrome draws the whole span, its replaced and atomic boxes
      // included, through one opacity.
      await _pump(
        tester,
        '<p>Before <span style="opacity:0.3">faded <img width="20" '
        'height="20"> <span style="display:inline-block;background:#f00;'
        'width:10px;height:10px"></span></span> after</p>',
      );
      final faded = tester
          .renderObjectList<RenderOpacity>(find.byType(Opacity))
          .where((box) => box.opacity == 0.3);
      expect(faded, hasLength(2));
    });
  });

  group('a nowrap inline element', () {
    testWidgets('keeps its words together but breaks around them', (
      tester,
    ) async {
      // Chrome: "bb cc" moves whole to the second line of 100px. (The run
      // is a box of its own, an unbreakable piece of the line, so the
      // glyphs are compared in global coordinates.)
      await _pump(
        tester,
        '<p>aaa aaa <span style="white-space:nowrap">bb cc</span></p>',
        width: 100,
      );
      double top(String needle) {
        final (paragraph, box) = _box(tester, needle);
        return paragraph.localToGlobal(Offset(box.left, box.top)).dy;
      }

      expect(top('b'), greaterThan(top('a')));
      expect(top('c'), top('b'));
    });

    testWidgets('holding an inline box moves to the next line whole', (
      tester,
    ) async {
      // Chrome: the whole nowrap span (a price with superscript cents, an
      // icon, an inline-block) moves to line 2; the text engine would
      // break on either side of the inline box.
      Rect glyph(String needle) {
        final (paragraph, box) = _box(tester, needle);
        return paragraph.localToGlobal(box.toRect().topLeft) &
            box.toRect().size;
      }

      for (final inner in const [
        '\$19<sup>99</sup>dd',
        'bb<img width="20" height="10">cc',
        'bb<span style="display:inline-block;width:10px;height:10px">'
            '</span>cc',
      ]) {
        for (final tag in const ['span style="white-space:nowrap"', 'nobr']) {
          final close = tag.split(' ').first;
          await _pump(
            tester,
            '<p style="margin:0">aaaa <$tag>$inner</$close></p>',
            width: 120,
          );
          final first = inner.substring(0, 1);
          final last = inner.substring(inner.length - 1);
          expect(glyph(first).left, 0, reason: '$tag $inner');
          expect(
            glyph(last).center.dy,
            closeTo(glyph(first).center.dy, 6),
            reason: '$tag $inner',
          );
          expect(glyph(first).top, greaterThan(glyph('a').bottom - 1));
        }
      }
    });

    testWidgets('holding a padded or bordered span moves to the next line '
        'whole', (tester) async {
      // Chrome (and 2681559): an order number badge, a padded link, a
      // highlighted fragment of a word and a <code> chip in a nowrap span
      // or <nobr> move to line 2 with the text before them, even when they
      // overflow the line ("Order #12" is 138px of 120); the start edge of
      // the padded span is no break opportunity.
      Rect glyph(String needle) {
        final (paragraph, box) = _box(tester, needle);
        return paragraph.localToGlobal(box.toRect().topLeft) &
            box.toRect().size;
      }

      for (final (inner, first, last) in const [
        (
          'Order <span style="background:#eee;padding:2px 6px;'
              'border-radius:3px">#12</span>',
          'O',
          '2',
        ),
        (
          'bb <a href="https://example.com/a" style="padding:0 4px;'
              'background:#eee">xx</a>',
          'b',
          'x',
        ),
        ('bb<span style="background:#ff0;padding:0 4px">xx</span>cc', 'b', 'c'),
        ('bb<code style="background:#eee;padding:1px 3px">xx</code>', 'b', 'x'),
      ]) {
        for (final tag in const ['span style="white-space:nowrap"', 'nobr']) {
          final close = tag.split(' ').first;
          await _pump(
            tester,
            '<p style="margin:0">aaaa <$tag>$inner</$close></p>',
            width: 120,
          );
          final html = '$tag $inner';
          expect(glyph(first).left, 0, reason: html);
          expect(glyph(first).top, greaterThan(glyph('a').bottom - 1));
          expect(
            glyph(last).center.dy,
            closeTo(glyph(first).center.dy, 1),
            reason: html,
          );
          final view = tester.getSize(find.byType(HtmlEmailView));
          expect(view.height, closeTo(28, 0.5), reason: html);
        }
      }
    });

    testWidgets('a padded span inside a word keeps the word whole', (
      tester,
    ) async {
      // Chrome: the edge of an inline box is no break opportunity, so
      // "bbxxcc" moves to line 2 whole; a space before the box still
      // breaks there.
      await _pump(
        tester,
        '<p style="margin:0">aaaa bb<span style="background:#ff0;'
        'padding:0 4px">xx</span>cc</p>',
        width: 120,
      );
      final (_, a) = _box(tester, 'a');
      final (_, b) = _box(tester, 'b');
      final (_, x) = _box(tester, 'x');
      expect(b.left, 0);
      expect(b.top, greaterThan(a.top));
      expect(x.top, b.top);
      await _pump(
        tester,
        '<p style="margin:0">aaaa bb <span style="background:#ff0;'
        'padding:0 4px">xx</span>cc</p>',
        width: 120,
      );
      final (_, b2) = _box(tester, 'b');
      final (_, x2) = _box(tester, 'x');
      expect(b2.top, 0);
      expect(x2.top, greaterThan(b2.top));
      // Where the line breaks before the box, its padding starts the line.
      expect(x2.left, closeTo(4, 0.5));
    });

    testWidgets('lets a descendant that wraps again break', (tester) async {
      // Chrome: min-content is the longest run without a break
      // opportunity, "aaaaaaaaaa bbbbbbbbbbb" (22 glyphs, 308px): the
      // `white-space:normal` <b> breaks inside, the nowrap text does not.
      await _pump(
        tester,
        '<table width="300" cellspacing="0" cellpadding="0"><tr><td>Run '
        '<span style="white-space:nowrap">aaaaaaaaaa <b style="white-space:'
        'normal">bbbbbbbbbbb ccc</b> dd</span> x</td></tr></table>',
      );
      final (paragraph, _) = _box(tester, 'R');
      expect(paragraph.size.width, closeTo(308, 0.5));
      final (_, b) = _box(tester, 'b');
      final (_, c) = _box(tester, 'c');
      expect(c.top, greaterThan(b.top));
    });

    testWidgets('copies with plain spaces', (tester) async {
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
      await _pump(
        tester,
        '<p>x <span style="white-space:nowrap">a b</span></p>',
      );
      await tester.pumpAndSettle();
      tester
          .state<SelectableRegionState>(find.byType(SelectableRegion))
          .selectAll(SelectionChangedCause.keyboard);
      Actions.invoke(
        tester.element(find.byType(RichText).first),
        CopySelectionTextIntent.copy,
      );
      await tester.pump();
      expect(clipboard, 'x a b');
    });
  });

  group('a block inside an inline element', () {
    testWidgets('splits the inline around it (CSS 2.1 9.2.1.1)', (
      tester,
    ) async {
      // Chrome: three anonymous blocks: "Before lead", "block" and
      // "trail after". The whole inline used to become a block, putting
      // "Before", "lead", "block", "trail" and "after" on five lines.
      await _pump(
        tester,
        '<p>Before <span style="color:#ff0000">lead <div>block</div> trail'
        '</span> after</p>',
      );
      expect(_paragraphs(tester), ['Before lead', 'block', 'trail after']);
    });

    testWidgets('keeps the inline styling on the fragments only', (
      tester,
    ) async {
      await _pump(
        tester,
        '<div><span style="background:#ffff00;font-weight:bold">a<div>b</div>'
        'c</span></div>',
      );
      expect(_paragraphs(tester), ['a', 'b', 'c']);
      // What the engine draws: a run's unset fields come from the runs
      // around it.
      (Color?, FontWeight?) styleOf(String text) {
        (Color?, FontWeight?)? found;
        void visit(InlineSpan span, Color? background, FontWeight? weight) {
          if (span is! TextSpan) return;
          final bg = span.style?.backgroundColor ?? background;
          final w = span.style?.fontWeight ?? weight;
          if (span.text == text) found = (bg, w);
          for (final child in span.children ?? const <InlineSpan>[]) {
            visit(child, bg, w);
          }
        }

        for (final paragraph in tester.renderObjectList<RenderParagraph>(
          find.byType(RichText),
        )) {
          visit(paragraph.text, null, null);
        }
        return found!;
      }

      // The fragments are bold and yellow; the block inside is bold (it
      // inherits) but has no background (Chrome paints the inline's
      // background on its fragments only).
      expect(styleOf('a').$1, const Color(0xffffff00));
      expect(styleOf('c').$1, const Color(0xffffff00));
      expect(styleOf('b').$1, isNull);
      expect(styleOf('b').$2, FontWeight.bold);
    });
  });
}
