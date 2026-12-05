import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/widget/fallback_horizontal_padding.dart';
import 'package:flutter_test/flutter_test.dart';

const _text =
    '<p>A message with enough ordinary words to wrap across the available '
    'width, written for example.com readers.</p>';

// A fixed-width table leaves the CSS estimate's sides unknown, so the gutter
// decision has to measure laid-out text.
const _fixedTable =
    '<table width="600" cellpadding="0" cellspacing="0"><tr>'
    '<td width="300">Left column text for the reader</td>'
    '<td width="300">Right column text for the reader</td></tr></table>';

class _Host extends StatefulWidget {
  const _Host({required this.html, required this.config});

  final String html;
  final HtmlRenderConfig Function() config;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  void rebuild() => setState(() {});

  @override
  Widget build(BuildContext context) => MaterialApp(
    theme: ThemeData(brightness: Brightness.dark),
    home: Scaffold(
      body: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 360,
          child: SingleChildScrollView(
            child: HtmlEmailView(html: widget.html, config: widget.config()),
          ),
        ),
      ),
    ),
  );
}

RenderHtmlFallbackHorizontalPadding _padding(WidgetTester tester) =>
    tester.renderObject<RenderHtmlFallbackHorizontalPadding>(
      find.byType(HtmlFallbackHorizontalPadding),
    );

void main() {
  for (final (name, html, fit) in [
    ('known CSS insets', _text, false),
    ('measured text insets', _fixedTable, true),
  ]) {
    testWidgets('$name: one decision; no rebuild on relayout', (tester) async {
      final before = HtmlEmailView.debugDocumentBuildCount;
      await tester.pumpWidget(
        _Host(
          html: html,
          config: () => HtmlRenderConfig(
            fallbackHorizontalPadding: 16,
            fitToWidth: fit,
            enableTextSelection: false,
          ),
        ),
      );
      final initialBuilds = HtmlEmailView.debugDocumentBuildCount - before;
      // Known insets decide without a probe; unknown ones probe the full
      // width once and then build at the padded width.
      expect(initialBuilds, fit ? lessThanOrEqualTo(2) : 1);
      final padding = _padding(tester);
      expect(padding.debugDecisionCount, 1);
      expect(padding.appliedPadding, isNot(EdgeInsets.zero));
      final builds = HtmlEmailView.debugDocumentBuildCount;

      // A parent rebuild with an equal config.
      tester.state<_HostState>(find.byType(_Host)).rebuild();
      await tester.pump();
      // A descendant relayout, as after an image finishes loading.
      tester
          .renderObjectList<RenderParagraph>(
            find.descendant(
              of: find.byType(HtmlEmailView),
              matching: find.byType(RichText),
            ),
          )
          .first
          .markNeedsLayout();
      await tester.pump();

      expect(HtmlEmailView.debugDocumentBuildCount, builds);
      expect(padding.debugDecisionCount, 1);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('gutters are painted with the message canvas', (tester) async {
    await tester.pumpWidget(
      _Host(
        html: _text,
        config: () => const HtmlRenderConfig(
          fallbackHorizontalPadding: 16,
          // A white message inside a dark app.
          colorMode: HtmlEmailColorMode.original,
          enableTextSelection: false,
        ),
      ),
    );
    final padding = _padding(tester);
    expect(padding.appliedPadding.left, 16);
    expect(padding.appliedPadding.right, 16);
    final height = padding.size.height;
    expect(
      padding,
      paints
        ..rect(
          rect: Rect.fromLTWH(0, 0, 16, height),
          color: const Color(0xffffffff),
        )
        ..rect(
          rect: Rect.fromLTWH(344, 0, 16, height),
          color: const Color(0xffffffff),
        ),
    );
  });

  testWidgets('dark canvas gutters follow the adapted canvas', (tester) async {
    await tester.pumpWidget(
      _Host(
        html: _text,
        config: () => const HtmlRenderConfig(
          fallbackHorizontalPadding: 16,
          colorMode: HtmlEmailColorMode.dark,
          darkBackgroundColor: Color(0xff202124),
          enableTextSelection: false,
        ),
      ),
    );
    final padding = _padding(tester);
    expect(
      padding,
      paints..rect(
        rect: Rect.fromLTWH(0, 0, 16, padding.size.height),
        color: const Color(0xff202124),
      ),
    );
  });
}
