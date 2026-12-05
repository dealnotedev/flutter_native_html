import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_images.dart';
import 'hosts.dart';

class HtmlGoldenComparator extends LocalFileComparator {
  HtmlGoldenComparator(super.testFile, {this.tolerance = 0.005});
  final double tolerance;

  @override
  Future<bool> compare(Uint8List imageBytes, Uri golden) async {
    final result = await GoldenFileComparator.compareLists(
      imageBytes,
      await getGoldenBytes(golden),
    );
    try {
      if (result.diffPercent <= tolerance) return true;
      final feedback = await generateFailureOutput(result, golden, basedir);
      throw FlutterError(
        'Golden "$golden" differs by ${(result.diffPercent * 100).toStringAsFixed(3)}% '
        '(allowed ${(tolerance * 100).toStringAsFixed(3)}%).\n$feedback',
      );
    } finally {
      result.dispose();
    }
  }
}

Future<void> expectHtmlGolden(
  WidgetTester tester,
  String html,
  String name, {
  double width = 375,
  HtmlRenderConfig config = const HtmlRenderConfig(),
  Brightness brightness = Brightness.light,
  double textScale = 1,
  double devicePixelRatio = 1,
  double maxHeight = 2400,
}) async {
  tester.view.devicePixelRatio = devicePixelRatio;
  tester.view.physicalSize = Size(width, maxHeight) * devicePixelRatio;
  addTearDown(tester.view.reset);
  await tester.runAsync(FakeImages.init);
  final boundary = GlobalKey();
  await tester.pumpWidget(
    htmlEmailTestHost(
      RepaintBoundary(
        key: boundary,
        child: ColoredBox(
          color: brightness == Brightness.dark
              ? const Color(0xff121212)
              : Colors.white,
          child: HtmlEmailView(
            html: html,
            config: config.copyWith(
              imageResolver: const FakeRemoteResolver(allowed: true),
            ),
          ),
        ),
      ),
      width: width,
      brightness: brightness,
      textScale: textScale,
    ),
  );
  await settle(tester);
  expect(tester.takeException(), isNull);
  expect(
    tester.getSize(find.byKey(boundary)).height,
    lessThanOrEqualTo(maxHeight),
  );
  await expectLater(
    find.byKey(boundary),
    matchesGoldenFile('goldens/$name.png'),
  );
}
