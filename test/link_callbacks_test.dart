import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host(String html, HtmlRenderConfig config) => MaterialApp(
  home: Scaffold(
    body: SingleChildScrollView(
      child: HtmlEmailView(html: html, config: config),
    ),
  ),
);

/// The global rect of [text] inside the paragraph that renders it.
Rect _textRect(WidgetTester tester, String text) {
  for (final element in find.byType(RichText).evaluate()) {
    final paragraph = element.renderObject! as RenderParagraph;
    final plain = paragraph.text.toPlainText(includeSemanticsLabels: false);
    final index = plain.indexOf(text);
    if (index < 0) continue;
    final boxes = paragraph.getBoxesForSelection(
      TextSelection(baseOffset: index, extentOffset: index + text.length),
    );
    var rect = boxes.first.toRect();
    for (final box in boxes.skip(1)) {
      rect = rect.expandToInclude(box.toRect());
    }
    return MatrixUtils.transformRect(paragraph.getTransformTo(null), rect);
  }
  throw StateError('no paragraph renders "$text"');
}

/// Records clipboard writes for the duration of a test.
List<String> _recordClipboard(WidgetTester tester) {
  final writes = <String>[];
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'Clipboard.setData') {
      writes.add((call.arguments as Map)['text'] as String);
    }
    return null;
  });
  addTearDown(
    () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
  );
  return writes;
}

/// Copies the current selection, if any.
Future<void> _copySelection(WidgetTester tester) async {
  Actions.invoke(
    tester.element(find.byType(RichText).first),
    CopySelectionTextIntent.copy,
  );
  await tester.pump();
}

void main() {
  group('HtmlLinkInfo.fromHref', () {
    test('flags text that shows a different host than the target', () {
      bool deceptive(String text, String href) =>
          HtmlLinkInfo.fromHref(href, text: text).isDeceptive;

      // Visible URL / domain / email on another host.
      expect(
        deceptive('https://www.example.com/login', 'https://example.net/x'),
        isTrue,
      );
      expect(
        deceptive('example.com', 'https://example.com.example.net/'),
        isTrue,
      );
      expect(deceptive('(www.example.com)', 'http://192.0.2.1/'), isTrue);
      expect(deceptive('help@example.com', 'mailto:help@example.net'), isTrue);
      expect(deceptive('help@example.com', 'https://example.org/help'), isTrue);
      // Punycode-aware: a look-alike host differs from the real one.
      expect(deceptive('example.com', 'https://xn--exmple-cua.com/'), isTrue);

      // Same host, www, subdomains, punycode spelling, and plain text.
      expect(deceptive('example.com', 'https://www.example.com/a'), isFalse);
      expect(deceptive('www.example.com', 'https://example.com'), isFalse);
      expect(
        deceptive('example.com', 'https://click.example.com/t?u=1'),
        isFalse,
      );
      expect(deceptive('bücher.de', 'https://xn--bcher-kva.de/'), isFalse);
      expect(deceptive('help@example.com', 'mailto:help@example.com'), isFalse);
      expect(deceptive('Click here', 'https://example.net/'), isFalse);
      expect(
        deceptive('Visit example.com today', 'https://example.net'),
        isFalse,
      );
      expect(deceptive('README.md', 'https://example.net/README.md'), isFalse);
      expect(deceptive('example.com', '#section'), isFalse);
    });

    test('normalizes the href and collapses the text', () {
      final info = HtmlLinkInfo.fromHref(
        '  //example.com/a\n/b ',
        text: '  Open​ the\n  page ',
        attributes: const {'class': 'cta'},
      );
      expect(info.rawHref, '  //example.com/a\n/b ');
      expect(info.url, 'https://example.com/a/b');
      expect(info.uri, Uri.parse('https://example.com/a/b'));
      expect(info.text, 'Open the page');
      expect(info.attributes, {'class': 'cta'});
      expect(info.isAutoDetected, isFalse);
      expect(info.globalRect, isNull);
      expect(
        info.withGlobalRect(const Rect.fromLTWH(1, 2, 3, 4)).globalRect,
        const Rect.fromLTWH(1, 2, 3, 4),
      );
      expect(
        info,
        HtmlLinkInfo.fromHref(
          '  //example.com/a\n/b ',
          text: 'Open the page',
          attributes: const {'class': 'cta'},
        ),
      );
    });
  });

  group('link callbacks', () {
    testWidgets('a tap reports the link with its text and rect', (
      tester,
    ) async {
      final taps = <HtmlLinkInfo>[];
      await tester.pumpWidget(
        _host(
          '<p>Read <a href=" https://example.com/post " class="x">the '
          '<b>whole</b> post</a> today</p>',
          HtmlRenderConfig(links: HtmlLinkCallbacks(onTap: taps.add)),
        ),
      );
      final whole = _textRect(tester, 'whole');
      await tester.tapAt(whole.center);
      await tester.pump(const Duration(milliseconds: 500));
      final link = taps.single;
      expect(link.url, 'https://example.com/post');
      expect(link.text, 'the whole post');
      expect(link.attributes['class'], 'x');
      expect(link.isAutoDetected, isFalse);
      expect(link.isDeceptive, isFalse);
      final rect = link.globalRect!;
      final expected = _textRect(tester, 'the whole post');
      expect(rect.left, closeTo(expected.left, 0.5));
      expect(rect.right, closeTo(expected.right, 0.5));
      expect(rect.contains(whole.center), isTrue);
    });

    testWidgets('auto-detected links are flagged and carry attributes', (
      tester,
    ) async {
      final taps = <HtmlLinkInfo>[];
      final legacy = <(String, Map<String, String>)>[];
      await tester.pumpWidget(
        _host(
          '<p>Write to demo.reader@example.com today</p>',
          HtmlRenderConfig(links: HtmlLinkCallbacks(onTap: taps.add)),
        ),
      );
      await tester.tapAt(_textRect(tester, 'demo.reader').center);
      await tester.pump(const Duration(milliseconds: 500));
      final link = taps.single;
      expect(link.isAutoDetected, isTrue);
      expect(link.url, 'mailto:demo.reader@example.com');
      expect(link.text, 'demo.reader@example.com');
      expect(link.attributes, {
        'href': 'mailto:demo.reader@example.com',
        'data-auto-link': 'email',
      });
      expect(link.globalRect, isNotNull);

      await tester.pumpWidget(
        _host(
          '<p>See example.com</p>',
          HtmlRenderConfig(
            // ignore: deprecated_member_use_from_same_package
            onLinkTap: (url, attributes) => legacy.add((url, attributes)),
          ),
        ),
      );
      await tester.tapAt(_textRect(tester, 'example.com').center);
      await tester.pump(const Duration(milliseconds: 500));
      expect(legacy.single.$1, 'https://example.com');
      expect(legacy.single.$2, {
        'href': 'https://example.com',
        'data-auto-link': 'url',
      });
    });

    testWidgets('links.onTap supersedes the deprecated onLinkTap', (
      tester,
    ) async {
      final legacy = <String>[];
      final rich = <String>[];
      final longPresses = <String>[];
      await tester.pumpWidget(
        _host(
          '<p><a href="https://example.com/a">first</a></p>',
          HtmlRenderConfig(
            // ignore: deprecated_member_use_from_same_package
            onLinkTap: (url, _) => legacy.add(url),
            links: HtmlLinkCallbacks(onTap: (link) => rich.add(link.url)),
          ),
        ),
      );
      await tester.tapAt(_textRect(tester, 'first').center);
      await tester.pump(const Duration(milliseconds: 500));
      expect(rich, ['https://example.com/a']);
      expect(legacy, isEmpty);

      // Without links.onTap, taps still reach onLinkTap.
      await tester.pumpWidget(
        _host(
          '<p><a href="https://example.com/b">second</a></p>',
          HtmlRenderConfig(
            // ignore: deprecated_member_use_from_same_package
            onLinkTap: (url, _) => legacy.add(url),
            links: HtmlLinkCallbacks(
              onLongPress: (link) => longPresses.add(link.url),
            ),
          ),
        ),
      );
      await tester.tapAt(_textRect(tester, 'second').center);
      await tester.pump(const Duration(milliseconds: 500));
      expect(legacy, ['https://example.com/b']);
      expect(longPresses, isEmpty);
    });

    testWidgets('a long press calls onLongPress instead of selecting text', (
      tester,
    ) async {
      final clipboard = _recordClipboard(tester);
      final presses = <HtmlLinkInfo>[];
      final taps = <HtmlLinkInfo>[];
      await tester.pumpWidget(
        _host(
          '<p>Before <a href="https://example.com/doc">document</a> after</p>',
          HtmlRenderConfig(
            links: HtmlLinkCallbacks(onTap: taps.add, onLongPress: presses.add),
          ),
        ),
      );
      final target = _textRect(tester, 'document');
      await tester.longPressAt(target.center);
      await tester.pumpAndSettle();
      expect(presses.single.url, 'https://example.com/doc');
      expect(presses.single.globalRect!.contains(target.center), isTrue);
      expect(taps, isEmpty);
      await _copySelection(tester);
      expect(clipboard, isEmpty, reason: 'no text selection was started');

      // Control: without onLongPress the same gesture selects the word.
      await tester.pumpWidget(
        _host(
          '<p>Before <a href="https://example.com/doc">document</a> after</p>',
          HtmlRenderConfig(links: HtmlLinkCallbacks(onTap: taps.add)),
        ),
      );
      await tester.longPressAt(_textRect(tester, 'document').center);
      await tester.pumpAndSettle();
      await _copySelection(tester);
      expect(clipboard, ['document']);
      expect(taps, isEmpty);
    });

    testWidgets('a mouse long press does not trigger onLongPress', (
      tester,
    ) async {
      final presses = <HtmlLinkInfo>[];
      await tester.pumpWidget(
        _host(
          '<p><a href="https://example.com/doc">document</a></p>',
          HtmlRenderConfig(links: HtmlLinkCallbacks(onLongPress: presses.add)),
        ),
      );
      await tester.longPressAt(
        _textRect(tester, 'document').center,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      expect(presses, isEmpty);
    });

    testWidgets('a right click calls onSecondaryTap and opens no menu', (
      tester,
    ) async {
      final clicks = <HtmlLinkInfo>[];
      final taps = <HtmlLinkInfo>[];
      const html =
          '<p>Some text <a href="https://example.com/menu">menu link</a></p>';
      await tester.pumpWidget(
        _host(
          html,
          HtmlRenderConfig(
            links: HtmlLinkCallbacks(
              onTap: taps.add,
              onSecondaryTap: clicks.add,
            ),
          ),
        ),
      );
      final target = _textRect(tester, 'menu link');
      final gesture = await tester.startGesture(
        target.center,
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await tester.pump(const Duration(milliseconds: 300));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(clicks.single.url, 'https://example.com/menu');
      expect(clicks.single.globalRect!.contains(target.center), isTrue);
      expect(taps, isEmpty);
      expect(find.byType(AdaptiveTextSelectionToolbar), findsNothing);

      // Control: without onSecondaryTap the selection menu opens.
      await tester.pumpWidget(
        _host(
          html,
          HtmlRenderConfig(links: HtmlLinkCallbacks(onTap: taps.add)),
        ),
      );
      final control = await tester.startGesture(
        _textRect(tester, 'menu link').center,
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await tester.pump(const Duration(milliseconds: 300));
      await control.up();
      await tester.pumpAndSettle();
      expect(find.byType(AdaptiveTextSelectionToolbar), findsOneWidget);
      expect(taps, isEmpty);
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    testWidgets('hover reports the link once and null after leaving', (
      tester,
    ) async {
      final hovers = <HtmlLinkInfo?>[];
      await tester.pumpWidget(
        _host(
          '<p>Plain text and <a href="https://example.com/h">hover '
          '<b>over</b> me</a> and <a href="https://example.com/i">next</a></p>',
          HtmlRenderConfig(links: HtmlLinkCallbacks(onHover: hovers.add)),
        ),
      );
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: _textRect(tester, 'Plain').center);
      await tester.pump();
      expect(hovers, isEmpty);

      await mouse.moveTo(_textRect(tester, 'hover').center);
      await tester.pump();
      expect(hovers.single!.url, 'https://example.com/h');
      expect(hovers.single!.globalRect, isNotNull);

      // Moving onto a differently styled piece of the same link is silent.
      await mouse.moveTo(_textRect(tester, 'over').center);
      await tester.pump();
      expect(hovers, hasLength(1));

      // Straight to the next link: no null in between.
      await mouse.moveTo(_textRect(tester, 'next').center);
      await tester.pump();
      expect(hovers.map((h) => h?.url), [
        'https://example.com/h',
        'https://example.com/i',
      ]);

      await mouse.moveTo(_textRect(tester, 'Plain').center);
      await tester.pump();
      expect(hovers.last, isNull);
      expect(hovers, hasLength(3));
    });

    testWidgets('hovering a button cell and its text is one hover', (
      tester,
    ) async {
      final hovers = <HtmlLinkInfo?>[];
      await tester.pumpWidget(
        _host(
          '<p>Above</p><table><tr><td style="padding:30px;background:#cccccc">'
          '<a href="https://example.com/cta">Go</a></td></tr></table>',
          // Opt-in: the whole button cell is its link (not Chrome, which
          // hovers the cell, not the link, in the cell's padding).
          HtmlRenderConfig(
            linkHitArea: HtmlLinkHitArea.buttonCells,
            links: HtmlLinkCallbacks(onHover: hovers.add),
          ),
        ),
      );
      final go = _textRect(tester, 'Go');
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: _textRect(tester, 'Above').center);
      await tester.pump();

      await mouse.moveTo(go.centerLeft - const Offset(15, 0)); // padding
      await tester.pump();
      await mouse.moveTo(go.center); // the link text
      await tester.pump();
      await mouse.moveTo(go.centerRight + const Offset(15, 0)); // padding
      await tester.pump();
      expect(hovers.map((h) => h?.url), ['https://example.com/cta']);

      await mouse.moveTo(_textRect(tester, 'Above').center);
      await tester.pump();
      expect(hovers.map((h) => h?.url), ['https://example.com/cta', null]);
    });

    testWidgets('by default the padding of a button cell is not its link', (
      tester,
    ) async {
      // Chrome: the cell's padding hovers the TD; only the link text (its
      // border box) hovers the link.
      final hovers = <HtmlLinkInfo?>[];
      await tester.pumpWidget(
        _host(
          '<p>Above</p><table><tr><td style="padding:30px;background:#cccccc">'
          '<a href="https://example.com/cta">Go</a></td></tr></table>',
          HtmlRenderConfig(links: HtmlLinkCallbacks(onHover: hovers.add)),
        ),
      );
      final go = _textRect(tester, 'Go');
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: _textRect(tester, 'Above').center);
      await tester.pump();

      await mouse.moveTo(go.centerLeft - const Offset(15, 0)); // padding
      await tester.pump();
      expect(hovers, isEmpty);
      await mouse.moveTo(go.center); // the link text
      await tester.pump();
      expect(hovers.map((h) => h?.url), ['https://example.com/cta']);
      await mouse.moveTo(go.centerRight + const Offset(15, 0)); // padding
      await tester.pump();
      expect(hovers.map((h) => h?.url), ['https://example.com/cta', null]);
    });

    testWidgets('a message replaced under the pointer does not pin a hover', (
      tester,
    ) async {
      final hovers = <HtmlLinkInfo?>[];
      final config = HtmlRenderConfig(
        links: HtmlLinkCallbacks(onHover: hovers.add),
      );
      await tester.pumpWidget(
        _host('<p><a href="https://example.com/old">old link</a></p>', config),
      );
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: _textRect(tester, 'old link').center);
      await tester.pump();
      expect(hovers.single?.url, 'https://example.com/old');

      await tester.pumpWidget(
        _host(
          '<p>Plain words here</p><p><a href="https://example.com/new">'
          'new link</a></p>',
          config,
        ),
      );
      await mouse.moveTo(_textRect(tester, 'new link').center);
      await tester.pump();
      expect(hovers.last?.url, 'https://example.com/new');
      await mouse.moveTo(_textRect(tester, 'Plain').center);
      await tester.pump();
      expect(hovers.last, isNull);
    });

    testWidgets('block and cell links report taps with their box', (
      tester,
    ) async {
      final taps = <HtmlLinkInfo>[];
      await tester.pumpWidget(
        _host(
          '<a href="https://example.com/card" style="display:block;'
          'padding:20px;background:#eeeeee"><p>Card title</p></a>'
          '<table><tr><td style="padding:30px;background:#cccccc">'
          '<a href="https://example.com/cta">Go</a></td></tr></table>',
          HtmlRenderConfig(
            enableTextSelection: false,
            // Opt-in: the whole button cell is its link (not Chrome).
            linkHitArea: HtmlLinkHitArea.buttonCells,
            links: HtmlLinkCallbacks(onTap: taps.add),
          ),
        ),
      );
      final title = _textRect(tester, 'Card title');
      await tester.tapAt(title.center);
      await tester.pump();
      expect(taps.single.url, 'https://example.com/card');
      expect(taps.single.text, 'Card title');
      expect(taps.single.globalRect!.height, greaterThan(title.height + 30));

      // The cell's padding belongs to its only link.
      final go = _textRect(tester, 'Go');
      await tester.tapAt(go.centerLeft - const Offset(15, 0));
      await tester.pump();
      expect(taps.last.url, 'https://example.com/cta');
      expect(taps, hasLength(2));
    });

    testWidgets(
      'by default a tap in the padding of a button cell reports nothing',
      (tester) async {
        // Chrome: a click in the cell's padding hits the TD, not the link;
        // a click on the link text follows it.
        final taps = <HtmlLinkInfo>[];
        await tester.pumpWidget(
          _host(
            '<table><tr><td style="padding:30px;background:#cccccc">'
            '<a href="https://example.com/cta">Go</a></td></tr></table>',
            HtmlRenderConfig(
              enableTextSelection: false,
              links: HtmlLinkCallbacks(onTap: taps.add),
            ),
          ),
        );
        final go = _textRect(tester, 'Go');
        await tester.tapAt(go.centerLeft - const Offset(15, 0));
        await tester.pump();
        expect(taps, isEmpty);
        await tester.tapAt(go.center);
        await tester.pump();
        expect(taps.single.url, 'https://example.com/cta');
      },
    );
  });

  test('the README shows the link callbacks, not the deprecated onLinkTap', () {
    final readme = File('README.md').readAsStringSync();
    final usage = readme.substring(
      readme.indexOf('## Usage'),
      readme.indexOf('```', readme.indexOf('```dart') + 7),
    );
    expect(usage, contains('links: HtmlLinkCallbacks('));
    expect(usage, contains('link.uri'));
    expect(usage, isNot(contains('onLinkTap:')));
    expect(usage, isNot(contains('Uri.parse(url)')));
  });
}
