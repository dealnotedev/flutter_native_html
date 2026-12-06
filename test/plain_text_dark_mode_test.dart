import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

const _text =
    'Thanks! See https://example.com/agenda for details.\n'
    '\n'
    'On Mon, Ann wrote:\n'
    '> Lunch on Friday?\n'
    '-- \n'
    'Bob';

/// Shows [_text] on a host of [brightness] with [config]; returns the
/// colour decision the view reported.
Future<HtmlEmailColorDecision> _show(
  WidgetTester tester, {
  Brightness brightness = Brightness.light,
  HtmlRenderConfig config = const HtmlRenderConfig(),
}) async {
  HtmlEmailColorDecision? decision;
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(brightness: brightness),
      themeAnimationDuration: Duration.zero,
      home: Scaffold(
        body: SingleChildScrollView(
          child: SizedBox(
            width: 400,
            child: HtmlEmailView.plainText(
              _text,
              config: config.copyWith(
                brightness: config.brightness ?? brightness,
                onColorDecision: (value) => decision = value,
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  return decision!;
}

RenderParagraph _paragraph(WidgetTester tester, String text) => {
  for (final object in tester.allRenderObjects)
    if (object is RenderParagraph) object,
}.firstWhere((paragraph) => paragraph.text.toPlainText().contains(text));

/// The colour of the first character of [text].
Color _colorOf(WidgetTester tester, String text) {
  final paragraph = _paragraph(tester, text);
  final offset = paragraph.text.toPlainText().indexOf(text);
  Color? color;
  var position = 0;
  paragraph.text.visitChildren((span) {
    if (span is TextSpan && span.text != null) {
      final end = position + span.text!.length;
      if (offset >= position && offset < end) {
        color = span.style?.color;
        return false;
      }
      position = end;
    }
    return true;
  });
  return color ?? paragraph.text.style!.color!;
}

/// The colour of the level-1 quote bar.
Color _barColor(WidgetTester tester) {
  final box = tester.widget<DecoratedBox>(
    find
        .descendant(
          of: find.byType(HtmlEmailView),
          matching: find.byType(DecoratedBox),
        )
        .first,
  );
  return ((box.decoration as BoxDecoration).border! as Border).left.color;
}

double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

void main() {
  testWidgets('a dark host shows the author dark scheme: dark canvas, light '
      'text, the dark bar palette', (tester) async {
    final decision = await _show(tester, brightness: Brightness.dark);
    expect(decision.treatment, HtmlEmailColorTreatment.authorDark);
    expect(decision.authorSupportsDark, isTrue);
    expect(decision.canvasColor, const Color(0xff181818));
    expect(_colorOf(tester, 'Thanks!').computeLuminance(), greaterThan(0.7));
    expect(_barColor(tester), HtmlPlainTextStyle.defaultDarkQuoteBarColors[0]);
  });

  testWidgets('forced dark mode looks the same', (tester) async {
    final decision = await _show(
      tester,
      config: const HtmlRenderConfig(
        colorMode: HtmlEmailColorMode.dark,
        darkBackgroundColor: Color(0xff101010),
      ),
    );
    expect(decision.treatment, HtmlEmailColorTreatment.authorDark);
    expect(decision.canvasColor, const Color(0xff101010));
    expect(_barColor(tester), HtmlPlainTextStyle.defaultDarkQuoteBarColors[0]);
  });

  testWidgets('the host default colour wins in dark mode', (tester) async {
    await _show(
      tester,
      brightness: Brightness.dark,
      config: const HtmlRenderConfig(defaultColor: Color(0xffd0d0ff)),
    );
    expect(_colorOf(tester, 'Thanks!'), const Color(0xffd0d0ff));
  });

  testWidgets('original mode and light hosts use the light palette on '
      'white', (tester) async {
    for (final (index, (brightness, config)) in [
      (
        Brightness.dark,
        const HtmlRenderConfig(colorMode: HtmlEmailColorMode.original),
      ),
      (Brightness.light, const HtmlRenderConfig()),
    ].indexed) {
      await tester.pumpWidget(Container(key: ValueKey(index)));
      final decision = await _show(
        tester,
        brightness: brightness,
        config: config,
      );
      expect(decision.canvasColor, const Color(0xffffffff));
      expect(decision.treatment, HtmlEmailColorTreatment.original);
      expect(_barColor(tester), HtmlPlainTextStyle.defaultQuoteBarColors[0]);
      expect(_colorOf(tester, 'Thanks!'), const Color(0xff000000));
    }
  });

  testWidgets('auto-links stay readable on the dark canvas', (tester) async {
    final decision = await _show(tester, brightness: Brightness.dark);
    final link = _colorOf(tester, 'https://example.com/agenda');
    expect(_contrast(link, decision.canvasColor), greaterThanOrEqualTo(4.5));
    // A dark host link colour is made readable too.
    await tester.pumpWidget(const SizedBox());
    final custom = await _show(
      tester,
      brightness: Brightness.dark,
      config: const HtmlRenderConfig(autoLinkColor: Color(0xff0000aa)),
    );
    expect(
      _contrast(
        _colorOf(tester, 'https://example.com/agenda'),
        custom.canvasColor,
      ),
      greaterThanOrEqualTo(4.5),
    );
  });

  testWidgets('the signature dimming and the toggle follow the scheme', (
    tester,
  ) async {
    final infos = <HtmlQuoteToggleInfo>[];
    await _show(
      tester,
      brightness: Brightness.dark,
      config: HtmlRenderConfig(
        quotedText: HtmlQuotedTextConfig(
          collapseSignatures: true,
          toggleBuilder: (context, info) {
            infos.add(info);
            return HtmlQuoteToggle(info);
          },
        ),
      ),
    );
    expect(infos, isNotEmpty);
    for (final info in infos) {
      expect(info.backdropColor, const Color(0xff181818));
      expect(info.textColor.computeLuminance(), greaterThan(0.7));
    }
    final infosBefore = infos.length;
    // Expanding the signature shows it dimmed on the dark canvas.
    await tester.tap(find.byType(HtmlQuoteToggle).first);
    await tester.pump();
    await tester.pump();
    expect(infos.length, greaterThan(infosBefore));
  });
}
