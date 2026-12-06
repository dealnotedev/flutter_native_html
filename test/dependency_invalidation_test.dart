import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/dom.dart' as dom;

/// Counts document builds and optionally reads the theme through the
/// handler's build context, like a host handler would.
class _Probe extends HtmlElementHandler {
  _Probe({this.readTheme = false});

  final bool readTheme;
  int builds = 0;
  Brightness? lastBrightness;

  @override
  Set<String> get tags => const {'x-probe'};

  @override
  List<HtmlBuildResult> build(dom.Element element, HtmlRenderContext context) {
    builds++;
    if (readTheme) lastBrightness = Theme.of(context.buildContext).brightness;
    return const [];
  }
}

class _ThemeHost extends StatefulWidget {
  const _ThemeHost({required this.config});

  final HtmlRenderConfig config;

  @override
  State<_ThemeHost> createState() => _ThemeHostState();
}

class _ThemeHostState extends State<_ThemeHost> {
  ThemeMode mode = ThemeMode.light;

  void toggle() => setState(
    () => mode = mode == ThemeMode.light ? ThemeMode.dark : ThemeMode.light,
  );

  @override
  Widget build(BuildContext context) => MaterialApp(
    theme: ThemeData(brightness: Brightness.light),
    darkTheme: ThemeData(brightness: Brightness.dark),
    themeMode: mode,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
        platformBrightness: mode == ThemeMode.dark
            ? Brightness.dark
            : Brightness.light,
      ),
      child: child!,
    ),
    home: Scaffold(
      body: SingleChildScrollView(
        child: HtmlEmailView(
          html: '<x-probe></x-probe><p>Hello from example.com</p>',
          config: widget.config,
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('an animated theme switch rebuilds the message at most twice', (
    tester,
  ) async {
    final probe = _Probe();
    await tester.pumpWidget(
      _ThemeHost(config: HtmlRenderConfig(handlers: [probe])),
    );
    expect(probe.builds, 1);

    tester.state<_ThemeHostState>(find.byType(_ThemeHost)).toggle();
    // Step through MaterialApp's theme animation frame by frame.
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pumpAndSettle();
    expect(probe.builds, inInclusiveRange(2, 3));
  });

  testWidgets('a theme switch does not rebuild a message with fixed colours', (
    tester,
  ) async {
    final probe = _Probe();
    await tester.pumpWidget(
      _ThemeHost(
        config: HtmlRenderConfig(
          handlers: [probe],
          colorMode: HtmlEmailColorMode.original,
        ),
      ),
    );
    expect(probe.builds, 1);
    tester.state<_ThemeHostState>(find.byType(_ThemeHost)).toggle();
    await tester.pumpAndSettle();
    expect(probe.builds, 1);
  });

  testWidgets('a handler that reads the theme is rebuilt when it changes', (
    tester,
  ) async {
    final probe = _Probe(readTheme: true);
    await tester.pumpWidget(
      _ThemeHost(
        config: HtmlRenderConfig(
          handlers: [probe],
          colorMode: HtmlEmailColorMode.original,
        ),
      ),
    );
    expect(probe.lastBrightness, Brightness.light);
    tester.state<_ThemeHostState>(find.byType(_ThemeHost)).toggle();
    await tester.pumpAndSettle();
    expect(probe.lastBrightness, Brightness.dark);
  });

  testWidgets('keyboard inset changes rebuild only the blocked placeholder', (
    tester,
  ) async {
    final probe = _Probe();
    var placeholderBuilds = 0;
    final config = HtmlRenderConfig(
      handlers: [probe],
      blockedImageBuilder: (context, src, attributes) {
        placeholderBuilds++;
        // A natural whole-MediaQuery lookup in a host builder.
        final insets = MediaQuery.of(context).viewInsets;
        return SizedBox(width: 40, height: 20 + insets.bottom * 0);
      },
    );
    Widget app(double inset) => MediaQuery(
      data: MediaQueryData(
        size: const Size(400, 800),
        viewInsets: EdgeInsets.only(bottom: inset),
      ),
      child: MaterialApp(
        home: Scaffold(
          resizeToAvoidBottomInset: false,
          body: SingleChildScrollView(
            child: HtmlEmailView(
              html:
                  '<x-probe></x-probe><p>Text</p>'
                  '<img src="https://example.com/remote.png" alt="Remote">',
              config: config,
            ),
          ),
        ),
      ),
    );
    await tester.pumpWidget(app(0));
    expect(probe.builds, 1);
    expect(placeholderBuilds, 1);
    for (final inset in [50.0, 120.0, 240.0, 300.0, 0.0]) {
      await tester.pumpWidget(app(inset));
    }
    expect(probe.builds, 1);
    expect(placeholderBuilds, greaterThan(1));
  });

  testWidgets('a font family change rebuilds; an unrelated style does not', (
    tester,
  ) async {
    final probe = _Probe();
    final config = HtmlRenderConfig(handlers: [probe]);
    Widget app(TextStyle style) => MaterialApp(
      home: DefaultTextStyle(
        style: style,
        child: SingleChildScrollView(
          child: HtmlEmailView(html: '<x-probe></x-probe>Text', config: config),
        ),
      ),
    );
    await tester.pumpWidget(app(const TextStyle(fontFamily: 'Example A')));
    expect(probe.builds, 1);
    await tester.pumpWidget(
      app(const TextStyle(fontFamily: 'Example A', color: Color(0xff336699))),
    );
    expect(probe.builds, 1);
    await tester.pumpWidget(app(const TextStyle(fontFamily: 'Example B')));
    expect(probe.builds, 2);
  });
}
