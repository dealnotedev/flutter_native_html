import 'package:material_ui/material_ui.dart';

import 'demo/demo_mailbox.dart';
import 'demo/demo_settings.dart';
import 'demo/inbox_page.dart';

void main() => runApp(const FlutterHtmlDemoApp());

class FlutterHtmlDemoApp extends StatefulWidget {
  const FlutterHtmlDemoApp({super.key, this.mailbox});

  final DemoMailbox? mailbox;

  @override
  State<FlutterHtmlDemoApp> createState() => _FlutterHtmlDemoAppState();
}

class _FlutterHtmlDemoAppState extends State<FlutterHtmlDemoApp> {
  final _settings = DemoSettings();

  @override
  void dispose() {
    _settings.dispose();
    super.dispose();
  }

  ThemeData _theme(Brightness brightness, {double contrast = 0}) => ThemeData(
    colorScheme: ColorScheme.fromSeed(
      seedColor: const Color(0xFF17635C),
      brightness: brightness,
      contrastLevel: contrast,
    ),
  );

  @override
  Widget build(BuildContext context) => DemoSettingsScope(
    settings: _settings,
    child: ListenableBuilder(
      listenable: _settings,
      builder: (context, child) {
        final overrideContrast = _settings.highContrast ? 1.0 : 0.0;
        return MaterialApp(
          title: 'Email renderer demo',
          debugShowCheckedModeBanner: false,
          theme: _theme(Brightness.light, contrast: overrideContrast),
          darkTheme: _theme(Brightness.dark, contrast: overrideContrast),
          highContrastTheme: _theme(Brightness.light, contrast: 1),
          highContrastDarkTheme: _theme(Brightness.dark, contrast: 1),
          themeMode: _settings.themeMode,
          builder: (context, child) {
            final media = MediaQuery.of(context);
            return MediaQuery(
              data: media.copyWith(
                textScaler: TextScaler.linear(_settings.textSize),
                highContrast: _settings.highContrast || media.highContrast,
              ),
              child: Directionality(
                textDirection: _settings.rightToLeft
                    ? TextDirection.rtl
                    : TextDirection.ltr,
                child: child!,
              ),
            );
          },
          home: InboxPage(mailbox: widget.mailbox),
        );
      },
    ),
  );
}
