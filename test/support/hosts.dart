import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

/// Completes the host text-action queries from SelectableRegion during fuzzing.
/// The headless test engine has no Android text-processing service to answer
/// them. An unanswered request can retain an entire unmounted widget tree.
void stubHostTextActions(WidgetTester tester) {
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(SystemChannels.processText, (call) async {
    if (call.method == 'ProcessText.queryTextActions') {
      return <String, String>{};
    }
    throw MissingPluginException();
  });
  addTearDown(() {
    messenger.setMockMethodCallHandler(SystemChannels.processText, null);
  });
}

Widget htmlEmailTestHost(
  Widget child, {
  double width = 400,
  Brightness brightness = Brightness.light,
  TextDirection hostDirection = TextDirection.ltr,
  double textScale = 1,
  bool scrollable = true,
}) {
  final body = Align(
    alignment: Alignment.topLeft,
    child: SizedBox(width: width, child: child),
  );
  return MaterialApp(
    theme: ThemeData(brightness: brightness),
    builder: (context, child) => Directionality(
      textDirection: hostDirection,
      child: MediaQuery(
        data: MediaQuery.of(context).copyWith(
          platformBrightness: brightness,
          textScaler: TextScaler.linear(textScale),
        ),
        child: child!,
      ),
    ),
    home: Scaffold(
      body: scrollable ? SingleChildScrollView(child: body) : body,
    ),
  );
}

Future<RenderBox> pumpHtmlEmail(
  WidgetTester tester,
  String html, {
  double width = 400,
  HtmlRenderConfig config = const HtmlRenderConfig(),
  Brightness brightness = Brightness.light,
  TextDirection hostDirection = TextDirection.ltr,
  double textScale = 1,
  double? devicePixelRatio,
  HtmlEmailController? controller,
  bool scrollable = true,
}) async {
  if (devicePixelRatio != null) {
    final logicalSize = tester.view.physicalSize / tester.view.devicePixelRatio;
    tester.view.devicePixelRatio = devicePixelRatio;
    tester.view.physicalSize = logicalSize * devicePixelRatio;
    addTearDown(tester.view.reset);
  }
  await tester.pumpWidget(
    htmlEmailTestHost(
      HtmlEmailView(html: html, config: config, controller: controller),
      width: width,
      brightness: brightness,
      hostDirection: hostDirection,
      textScale: textScale,
      scrollable: scrollable,
    ),
  );
  return tester.renderObject<RenderBox>(find.byType(HtmlEmailView));
}

Future<void> settle(WidgetTester tester, {int frames = 10}) async {
  for (var frame = 0; frame < frames; frame++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump();
  }
}

Iterable<RenderParagraph> _renderedParagraphs(
  WidgetTester tester,
  Finder? within,
) sync* {
  final finder = within == null
      ? find.byType(RichText)
      : find.descendant(
          of: within,
          matching: find.byType(RichText),
          matchRoot: true,
        );
  yield* tester.renderObjectList<RenderParagraph>(finder);
}

String renderedText(WidgetTester tester, {Finder? within}) =>
    _renderedParagraphs(tester, within)
        .map(
          (paragraph) =>
              paragraph.text.toPlainText(includeSemanticsLabels: false),
        )
        .join('\n');

Rect textRect(WidgetTester tester, String text, {int occurrence = 0}) {
  if (text.isEmpty || occurrence < 0) {
    throw ArgumentError(
      'Expected non-empty text and a non-negative occurrence',
    );
  }
  var remaining = occurrence;
  for (final paragraph in _renderedParagraphs(tester, null)) {
    final plain = paragraph.text.toPlainText(includeSemanticsLabels: false);
    var from = 0;
    while (from < plain.length) {
      final match = plain.indexOf(text, from);
      if (match < 0) break;
      from = match + text.length;
      if (remaining-- != 0) continue;
      final boxes = paragraph.getBoxesForSelection(
        TextSelection(baseOffset: match, extentOffset: from),
      );
      if (boxes.isEmpty) throw TestFailure('No glyph boxes for "$text"');
      final bounds = boxes
          .map((box) => box.toRect())
          .reduce((first, next) => first.expandToInclude(next));
      return MatrixUtils.transformRect(paragraph.getTransformTo(null), bounds);
    }
  }
  throw TestFailure('Text "$text" occurrence $occurrence was not rendered');
}
