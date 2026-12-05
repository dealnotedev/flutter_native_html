import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/rendering/link_gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/dom.dart' as dom;

// A link's hit area is its border box (content, padding, border) and
// whatever its content draws, as in Chrome: never its margins or the
// alignment space beside a box narrower than its container. Geometry is
// measured against Chrome with the 14px test font in a 400px view (as
// test/inline_link_layout_test.dart does); the view has no body margin.

final _taps = <HtmlLinkInfo>[];
final _hovers = <HtmlLinkInfo?>[];

Future<void> _pump(
  WidgetTester tester,
  String html, {
  List<HtmlElementHandler> handlers = const [],
  bool callbacks = true,
}) => tester.pumpWidget(
  MaterialApp(
    home: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 400,
        child: HtmlEmailView(
          html: html,
          config: HtmlRenderConfig(
            enableTextSelection: false,
            handlers: handlers,
            links: callbacks
                ? HtmlLinkCallbacks(onTap: _taps.add, onHover: _hovers.add)
                : null,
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

/// Taps at ([x], [y]) and returns the url reported, or null.
Future<String?> _tapAt(WidgetTester tester, double x, double y) async {
  _taps.clear();
  await tester.tapAt(Offset(x, y));
  await tester.pump(const Duration(milliseconds: 500));
  return _taps.isEmpty ? null : _taps.single.url;
}

/// A host handler for `div.btn`: its CSS box is the link (through
/// [HtmlRenderContext.decorateBlock] with `link:`), or with [wholeBox] the
/// whole widget is ([HtmlRenderContext.linkBox]).
class _ButtonHandler extends HtmlElementHandler {
  const _ButtonHandler({this.wholeBox = false});

  final bool wholeBox;

  @override
  Set<String> get tags => const {'div'};

  @override
  bool matches(dom.Element element) => element.classes.contains('btn');

  @override
  List<HtmlBuildResult> build(dom.Element element, HtmlRenderContext context) {
    final link = context.linkInfo(
      'https://example.com/handler',
      text: element.text,
    );
    final content = context.flow(context.buildChildren(element));
    if (wholeBox) {
      return [BlockResult(context.linkBox(link, context.decorate(content)))];
    }
    return [context.decorateBlock(content, link: link)];
  }
}

void main() {
  setUp(() {
    _taps.clear();
    _hovers.clear();
  });

  testWidgets('an inline-block link is not hit in its margins', (tester) async {
    // Chrome: the box is drawn at 72–118 ('aa ' is 42px, then the 30px
    // margin). A click at x=59 or x=146 hits P; at 74 and 116 the link.
    await _pump(
      tester,
      '<p>aa <a href="https://example.com/btn" '
      'style="display:inline-block;margin:0 30px;padding:2px">btn</a> bb</p>',
    );
    final glyphs = _glyphs(tester, 'btn');
    expect(glyphs.left, closeTo(74, 0.6));
    final y = glyphs.center.dy;
    expect(await _tapAt(tester, 59, y), isNull);
    expect(await _tapAt(tester, 146, y), isNull);
    expect(await _tapAt(tester, 74, y), 'https://example.com/btn');
    expect(await _tapAt(tester, 116, y), 'https://example.com/btn');
  });

  testWidgets('a centred block link is not hit beside its box', (tester) async {
    // Chrome: the 100px box sits at 150–250; clicks at x=80 and x=135 hit
    // BODY, at 152 and 248 the link.
    await _pump(
      tester,
      '<a href="https://example.com/block" '
      'style="display:block;width:100px;margin:0 auto">btn</a>',
    );
    final y = _glyphs(tester, 'btn').center.dy;
    expect(_glyphs(tester, 'btn').left, closeTo(150, 0.6));
    expect(await _tapAt(tester, 80, y), isNull);
    expect(await _tapAt(tester, 135, y), isNull);
    expect(await _tapAt(tester, 152, y), 'https://example.com/block');
    expect(await _tapAt(tester, 248, y), 'https://example.com/block');
  });

  testWidgets('a block link centred in a cell is not hit in the cell', (
    tester,
  ) async {
    // Chrome: clicks in the cell beside the 100px link box hit TD.
    await _pump(
      tester,
      '<table width="300"><tr><td align="center">'
      '<a href="https://example.com/cell" style="display:block;width:100px">'
      'btn</a></td></tr></table>',
    );
    final glyphs = _glyphs(tester, 'btn');
    final y = glyphs.center.dy;
    // Chrome: the cell's content box is 3–297 (2px spacing, 1px padding),
    // the 100px link box is centred in it at 100–200 and its text centred
    // in the box (the cell's legacy centring is inherited).
    expect(glyphs.left, closeTo(129, 0.6));
    expect(await _tapAt(tester, 20, y), isNull);
    expect(await _tapAt(tester, 95, y), isNull);
    expect(await _tapAt(tester, 205, y), isNull);
    expect(await _tapAt(tester, 280, y), isNull);
    expect(await _tapAt(tester, 102, y), 'https://example.com/cell');
    expect(await _tapAt(tester, 198, y), 'https://example.com/cell');
  });

  testWidgets('an inline link around a block is hit beside the block', (
    tester,
  ) async {
    // Chrome (elementFromPoint) hits A beside a block an inline link wraps:
    // the block-in-inline wrapper belongs to the link.
    await _pump(
      tester,
      '<a href="https://example.com/y"><div style="width:100px;margin:0 auto">'
      'btn</div></a>',
    );
    var y = _glyphs(tester, 'btn').center.dy;
    expect(_glyphs(tester, 'btn').left, closeTo(150, 0.6));
    expect(await _tapAt(tester, 100, y), 'https://example.com/y');
    expect(await _tapAt(tester, 160, y), 'https://example.com/y');

    await _pump(
      tester,
      '<div>lead <a href="https://example.com/s">before<div '
      'style="margin:0 40px">blk</div>after</a></div>',
    );
    y = _glyphs(tester, 'blk').center.dy;
    expect(await _tapAt(tester, 20, y), 'https://example.com/s');
    expect(await _tapAt(tester, 60, y), 'https://example.com/s');

    await _pump(
      tester,
      '<div>lead <a href="https://example.com/c">before<div '
      'style="width:100px;margin:0 auto">blk</div>after</a></div>',
    );
    y = _glyphs(tester, 'blk').center.dy;
    expect(await _tapAt(tester, 100, y), 'https://example.com/c');
  });

  testWidgets('a floated link is hit in its padding, not its margins', (
    tester,
  ) async {
    // Chrome: the float's border box is 20–70 (4px padding around the
    // 42px label); its 20px margins on each side hit the DIV.
    await _pump(
      tester,
      '<div><a href="https://example.com/float" '
      'style="float:left;margin:0 20px;padding:4px">btn</a>text</div>',
    );
    final glyphs = _glyphs(tester, 'btn');
    expect(glyphs.left, closeTo(24, 0.6));
    final y = glyphs.center.dy;
    expect(await _tapAt(tester, 10, y), isNull);
    expect(await _tapAt(tester, 21, y), 'https://example.com/float');
    expect(await _tapAt(tester, 69, y), 'https://example.com/float');
    expect(await _tapAt(tester, 80, y), isNull);
  });

  testWidgets('a block link pulled past its parent by negative margins is hit '
      'across its border box', (tester) async {
    // Chrome: the link's box is 50–350 (the parent's content box 100–300
    // widened by the -50px margins); elementFromPoint gives A at 55 and 345.
    await _pump(
      tester,
      '<div style="padding:0 100px"><a href="https://example.com/n" '
      'style="display:block;margin:0 -50px">btn</a></div>',
    );
    expect(_glyphs(tester, 'btn').left, 50);
    expect(await _tapAt(tester, 55, 7), 'https://example.com/n');
    expect(await _tapAt(tester, 70, 7), 'https://example.com/n');
    expect(await _tapAt(tester, 345, 7), 'https://example.com/n');
    expect(await _tapAt(tester, 20, 7), isNull);
    expect(await _tapAt(tester, 380, 7), isNull);
  });

  testWidgets('a list-item link is hit across its border box', (tester) async {
    // Chrome: the box is 50–350; elementFromPoint gives A at 345.
    await _pump(
      tester,
      '<a href="https://example.com/li" '
      'style="display:list-item;margin:0 50px;list-style:none">btn</a>',
    );
    expect(_glyphs(tester, 'btn').left, 50);
    expect(await _tapAt(tester, 200, 7), 'https://example.com/li');
    expect(await _tapAt(tester, 345, 7), 'https://example.com/li');
    expect(await _tapAt(tester, 20, 7), isNull);
    expect(await _tapAt(tester, 380, 7), isNull);
  });

  testWidgets('a padded block link is hit across a child with margins', (
    tester,
  ) async {
    // Chrome hits A in its padding and in the margins of the DIV inside
    // it: they are inside the link's border box.
    await _pump(
      tester,
      '<a href="https://example.com/padded" style="display:block;'
      'padding:10px"><div style="margin:0 40px">inner</div></a>',
    );
    final glyphs = _glyphs(tester, 'inner');
    expect(glyphs.left, closeTo(50, 0.6));
    final y = glyphs.center.dy;
    expect(await _tapAt(tester, 5, y), 'https://example.com/padded');
    expect(await _tapAt(tester, 25, y), 'https://example.com/padded');
    expect(await _tapAt(tester, 395, y), 'https://example.com/padded');
    // Above the content, in the link's top padding.
    expect(await _tapAt(tester, 25, 3), 'https://example.com/padded');
  });

  testWidgets('hovering starts at the border edge, not in the margin', (
    tester,
  ) async {
    await _pump(
      tester,
      '<p>aa <a href="https://example.com/btn" '
      'style="display:inline-block;margin:0 30px;padding:2px">btn</a> bb</p>',
    );
    final y = _glyphs(tester, 'btn').center.dy;
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset(5, y));
    await tester.pump();
    for (final x in [50.0, 60.0, 71.0]) {
      await mouse.moveTo(Offset(x, y));
      await tester.pump();
    }
    expect(_hovers, isEmpty);
    await mouse.moveTo(Offset(73, y));
    await tester.pump();
    expect(_hovers.map((link) => link?.url), ['https://example.com/btn']);
    // The hover rect is the border box (Chrome: 72–118).
    expect(_hovers.single!.globalRect!.left, closeTo(72, 0.6));
    expect(_hovers.single!.globalRect!.right, closeTo(118, 0.6));
    await mouse.moveTo(Offset(130, y));
    await tester.pump();
    expect(_hovers.map((link) => link?.url), ['https://example.com/btn', null]);
  });

  testWidgets('a tapped box link reports its border box as globalRect', (
    tester,
  ) async {
    await _pump(
      tester,
      '<p>aa <a href="https://example.com/btn" '
      'style="display:inline-block;margin:0 30px;padding:2px">btn</a> bb</p>',
    );
    final glyphs = _glyphs(tester, 'btn');
    expect(await _tapAt(tester, 80, glyphs.center.dy), isNotNull);
    final rect = _taps.single.globalRect!;
    // Chrome: 72–118 wide, the 14px line plus 2px padding above and below.
    expect(rect.left, closeTo(72, 0.6));
    expect(rect.right, closeTo(118, 0.6));
    expect(rect.top, closeTo(glyphs.top - 2, 0.6));
    expect(rect.bottom, closeTo(glyphs.bottom + 2, 0.6));
  });

  testWidgets('decorate(link:) leaves the margins out; linkBox does not', (
    tester,
  ) async {
    const html =
        '<div class="btn" style="margin:0 40px;padding:4px">Press</div>';
    await _pump(tester, html, handlers: const [_ButtonHandler()]);
    var glyphs = _glyphs(tester, 'Press');
    expect(glyphs.left, closeTo(44, 0.6));
    expect(await _tapAt(tester, 20, glyphs.center.dy), isNull);
    expect(await _tapAt(tester, 380, glyphs.center.dy), isNull);
    expect(await _tapAt(tester, 42, glyphs.center.dy), isNotNull);
    expect(_taps.single.url, 'https://example.com/handler');
    expect(await _tapAt(tester, 300, glyphs.center.dy), isNotNull);

    // HtmlRenderContext.linkBox makes the whole widget the link.
    await _pump(tester, html, handlers: const [_ButtonHandler(wholeBox: true)]);
    glyphs = _glyphs(tester, 'Press');
    expect(await _tapAt(tester, 20, glyphs.center.dy), isNotNull);
  });

  testWidgets('without link callbacks no border box is marked', (tester) async {
    const html =
        '<p><a href="https://example.com/a" style="display:inline-block;'
        'margin:0 10px;padding:4px">a</a></p>'
        '<a href="https://example.com/b" style="display:block;width:50%;'
        'margin:0 auto;padding:4px"><div style="margin:4px">b</div></a>';
    await _pump(tester, html, callbacks: false);
    expect(find.byType(CssBorderBox), findsNothing);
    expect(find.byType(HtmlLinkBox), findsNothing);

    await _pump(tester, html);
    expect(find.byType(CssBorderBox), findsWidgets);
  });
}
