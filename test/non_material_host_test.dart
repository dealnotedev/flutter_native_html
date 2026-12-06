// ignore: deprecated_member_use
import 'package:flutter/cupertino.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart' show MaterialApp, Scaffold, ThemeData;
import 'package:flutter/rendering.dart' show SelectedContent;
import 'package:flutter/services.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

const _darkCanvas = Color(0xff202124);
const _html = '<p>Plain text mail from example.com.</p>';

const _config = HtmlRenderConfig(darkBackgroundColor: _darkCanvas);

/// The message canvas (the ColoredBox at the document root).
Color _canvas(WidgetTester tester) => tester
    .widget<ColoredBox>(
      find
          .descendant(
            of: find.byType(HtmlEmailView),
            matching: find.byType(ColoredBox),
          )
          .first,
    )
    .color;

void main() {
  testWidgets('CupertinoApp in dark mode: dark message, platform selection', (
    tester,
  ) async {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    await tester.pumpWidget(
      const CupertinoApp(
        home: CupertinoPageScaffold(
          child: SafeArea(
            child: SingleChildScrollView(
              child: HtmlEmailView(html: _html, config: _config),
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.textContaining('Plain text mail'), findsOneWidget);
    expect(_canvas(tester), _darkCanvas);
    expect(find.byType(SelectableRegion), findsOneWidget);
    final region = tester.widget<SelectableRegion>(
      find.byType(SelectableRegion),
    );
    expect(region.contextMenuBuilder, isNotNull);
  });

  testWidgets('explicit theme brightness wins over platform brightness', (
    tester,
  ) async {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    await tester.pumpWidget(
      CupertinoApp(
        theme: const CupertinoThemeData(brightness: Brightness.dark),
        home: SingleChildScrollView(
          child: Builder(
            builder: (context) => HtmlEmailView(
              html: _html,
              config: _config.copyWith(
                brightness: CupertinoTheme.of(context).brightness,
              ),
            ),
          ),
        ),
      ),
    );
    expect(_canvas(tester), _darkCanvas);
  });

  testWidgets('WidgetsApp with a dark platform renders and selects', (
    tester,
  ) async {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    SelectedContent? selected;
    final view = HtmlEmailView(
      html: _html,
      config: HtmlRenderConfig(
        darkBackgroundColor: _darkCanvas,
        selection: HtmlSelectionConfig(
          onSelectionChanged: (content) => selected = content,
          selectionColor: const Color(0x6633aa33),
        ),
      ),
    );

    // A bare builder has no overlay for selection handles: the message
    // renders without selection instead of failing.
    await tester.pumpWidget(
      WidgetsApp(
        color: const Color(0xff000000),
        builder: (context, _) => SingleChildScrollView(child: view),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(_canvas(tester), _darkCanvas);
    expect(find.byType(SelectableRegion), findsNothing);

    await tester.pumpWidget(
      WidgetsApp(
        color: const Color(0xff000000),
        onGenerateRoute: (settings) => PageRouteBuilder<void>(
          pageBuilder: (context, _, _) => SingleChildScrollView(child: view),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(_canvas(tester), _darkCanvas);
    final region = find.byType(SelectableRegion);
    expect(region, findsOneWidget);
    expect(
      tester.widget<SelectableRegion>(region).contextMenuBuilder,
      isNotNull,
    );
    expect(
      DefaultSelectionStyle.of(
        tester.element(find.textContaining('Plain text mail')),
      ).selectionColor,
      const Color(0x6633aa33),
    );

    // Keyboard select-all reaches the host callback.
    tester.state<SelectableRegionState>(region).selectAll();
    await tester.pump();
    expect(selected?.plainText, contains('Plain text mail'));
  });

  testWidgets('a WidgetsApp can copy through the default selection menu', (
    tester,
  ) async {
    final clipboard = <Object?>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') clipboard.add(call.arguments);
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );

    await tester.pumpWidget(
      WidgetsApp(
        color: const Color(0xff000000),
        onGenerateRoute: (settings) => PageRouteBuilder<void>(
          pageBuilder: (context, _, _) => const SingleChildScrollView(
            child: HtmlEmailView(html: '<p>Text to copy</p>'),
          ),
        ),
      ),
    );
    final region = tester.state<SelectableRegionState>(
      find.byType(SelectableRegion),
    );
    region.selectAll(SelectionChangedCause.toolbar);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Copy'));
    expect(clipboard, [
      {'text': 'Text to copy'},
    ]);
  });

  testWidgets('a disabled selection adds no selection region', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: HtmlEmailView(
            html: _html,
            config: HtmlRenderConfig(
              selection: HtmlSelectionConfig(enabled: false),
            ),
          ),
        ),
      ),
    );
    expect(find.byType(SelectableRegion), findsNothing);
    // enableTextSelection keeps working when no selection config is given.
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: HtmlEmailView(
            html: _html,
            config: HtmlRenderConfig(enableTextSelection: false),
          ),
        ),
      ),
    );
    expect(find.byType(SelectableRegion), findsNothing);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(),
        home: const Scaffold(body: HtmlEmailView(html: _html)),
      ),
    );
    expect(find.byType(SelectableRegion), findsOneWidget);
  });
}
