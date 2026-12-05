import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart' as rendering show ScrollCacheExtent;
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

/// Lays out the same message at the same width and scroll viewport.
Future<void> pumpSliverParity(
  WidgetTester tester, {
  required String html,
  required HtmlEmailController controller,
  required bool asSliver,
  double width = 375,
  Brightness brightness = Brightness.light,
  bool allBuilt = false,
  ScrollController? scrollController,
}) async {
  final config = HtmlRenderConfig(brightness: brightness);
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(brightness: brightness),
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: width,
            height: 150,
            child: asSliver
                ? CustomScrollView(
                    controller: scrollController,
                    scrollCacheExtent: rendering.ScrollCacheExtent.pixels(
                      allBuilt ? 1e5 : 0,
                    ),
                    slivers: [
                      SliverHtmlEmail(
                        html: html,
                        config: config,
                        controller: controller,
                      ),
                    ],
                  )
                : SingleChildScrollView(
                    controller: scrollController,
                    child: HtmlEmailView(
                      html: html,
                      config: config,
                      controller: controller,
                    ),
                  ),
          ),
        ),
      ),
    ),
  );
}
