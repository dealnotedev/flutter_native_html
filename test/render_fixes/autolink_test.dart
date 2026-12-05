import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/render_fixes_helpers.dart';

void main() {
  testWidgets('bare domain (example.com) is auto-linked', (tester) async {
    String? tapped;
    await tester.pumpWidget(
      renderFixHost(
        '<span>Read more at example.com. Please wait</span>',
        config: HtmlRenderConfig(
          pauseOffscreenImageAnimations: false,
          onLinkTap: (url, _) => tapped = url,
        ),
      ),
    );
    final span = renderFixSpanWithText(tester, 'example.com');
    expect(span, isNotNull);
    expect(span!.style?.color, const Color(0xFF1155CC));
    expect(span.style?.decoration, TextDecoration.underline);
    expect(span.recognizer, isNotNull);
    (span.recognizer as dynamic).onTap();
    expect(tapped, 'https://example.com');
  });

  testWidgets('autoLinkColor opts into Gmail-style colored, underlined links', (
    tester,
  ) async {
    await tester.pumpWidget(
      renderFixHost(
        '<span style="color:#888888">DEMO.READER@EXAMPLE.COM</span>',
        config: const HtmlRenderConfig(
          pauseOffscreenImageAnimations: false,
          autoLinkColor: Color(0xFF1155CC),
        ),
      ),
    );
    final span = renderFixSpanWithText(tester, 'DEMO.READER@EXAMPLE.COM');
    expect(span!.style?.color, const Color(0xFF1155CC));
    expect(span.style?.decoration, TextDecoration.underline);
  });

  testWidgets(
    'author a{color} colors an auto-linked email like the email does',
    (tester) async {
      String? tapped;
      await tester.pumpWidget(
        renderFixHost(
          '<html><head><style>a {color: #1a73e8;}</style></head><body>'
          '<p style="color:#424242">inviter@example.com invited you</p>'
          '</body></html>',
          config: HtmlRenderConfig(
            pauseOffscreenImageAnimations: false,
            onLinkTap: (url, _) => tapped = url,
          ),
        ),
      );
      final span = renderFixSpanWithText(tester, 'inviter@example.com');
      expect(span, isNotNull);
      expect(span!.style?.color, const Color(0xFF1A73E8));
      expect(span.style?.decoration, TextDecoration.underline);
      expect(span.recognizer, isNotNull);
      (span.recognizer as dynamic).onTap();
      expect(tapped, 'mailto:inviter@example.com');
    },
  );

  testWidgets('author a link-reset keeps an auto-linked email as plain text', (
    tester,
  ) async {
    await tester.pumpWidget(
      renderFixHost(
        '<html><head><style>a {color: inherit; text-decoration: none;}</style>'
        '</head><body>'
        '<p style="color:#b0aea5">sent to demo.reader@example.com.</p>'
        '</body></html>',
      ),
    );
    final span = renderFixSpanWithText(tester, 'demo.reader@example.com');
    expect(span, isNotNull);
    expect(span!.style?.color, const Color(0xFFB0AEA5));
    expect(span.style?.decoration ?? TextDecoration.none, TextDecoration.none);
  });

  testWidgets('autoLinkify:false leaves bare email as plain text', (
    tester,
  ) async {
    await tester.pumpWidget(
      renderFixHost(
        '<span style="color:#888888">a@example.com</span>',
        config: const HtmlRenderConfig(
          pauseOffscreenImageAnimations: false,
          autoLinkify: false,
        ),
      ),
    );
    final span = renderFixSpanWithText(tester, 'a@example.com');
    expect(span!.recognizer, isNull);
    expect(span.style?.color, const Color(0xFF888888));
  });
}
