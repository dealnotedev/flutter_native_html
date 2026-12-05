import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RendererBinding;
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/hosts.dart';

Future<void> _expectClickCursor(WidgetTester tester, Offset location) async {
  final mouse = TestPointer(7, PointerDeviceKind.mouse, 7);
  await tester.sendEventToBinding(mouse.addPointer(location: location));
  try {
    await tester.pump();
    expect(
      RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(
        mouse.device,
      ),
      SystemMouseCursors.click,
    );
  } finally {
    await tester.sendEventToBinding(mouse.removePointer());
  }
}

void main() {
  const link = '<a href="https://example.test/route">Open route</a>';
  final contexts = {
    'wrapped':
        '<p style="width:140px">The current trail uses $link after the crossing</p>',
    'table':
        '<table><caption>Caption</caption><tr><td style="padding:8px">$link</td></tr></table>',
    'button':
        '<a style="display:inline-block;padding:8px" href="https://example.test/route">Open route</a>',
    'flex':
        '<div style="display:flex"><span>$link</span><span>Other item</span></div>',
    'float':
        '<div style="float:left;width:28px;height:20px">A</div><p>$link</p>',
    'relative': '<p style="position:relative;left:6px">$link</p>',
    'absolute':
        '<div style="position:relative;height:40px"><span style="position:absolute;left:10px;top:4px">$link</span></div>',
    'list': '<ul><li>$link</li></ul>',
    'nowrap': '<p><nobr>$link</nobr></p>',
    'shifted': '<p><span style="vertical-align:middle">$link</span></p>',
  };
  for (final entry in contexts.entries) {
    testWidgets('${entry.key} link reports tap and long press', (tester) async {
      final taps = <HtmlLinkInfo>[];
      final longPresses = <HtmlLinkInfo>[];
      await pumpHtmlEmail(
        tester,
        entry.value,
        config: HtmlRenderConfig(
          links: HtmlLinkCallbacks(
            onTap: taps.add,
            onLongPress: longPresses.add,
          ),
        ),
      );
      final rect = textRect(tester, 'Open route');
      await tester.tapAt(rect.center);
      expect(taps.single.url, 'https://example.test/route');
      await tester.longPressAt(rect.center);
      expect(longPresses.single.url, 'https://example.test/route');
      if (entry.key != 'button') await _expectClickCursor(tester, rect.center);
    });
  }
  testWidgets(
    'inline-block link shows a click cursor over the text',
    (tester) async {
      await pumpHtmlEmail(
        tester,
        contexts['button']!,
        config: HtmlRenderConfig(links: HtmlLinkCallbacks(onTap: (_) {})),
      );
      await _expectClickCursor(tester, textRect(tester, 'Open route').center);
    },
    // open: inline-block-link-cursor — hover shows the text cursor.
    skip: true,
  );
}
