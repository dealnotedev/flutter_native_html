import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';

class DemoSettings extends ChangeNotifier {
  ThemeMode themeMode = ThemeMode.system;
  HtmlEmailColorMode messageColor = HtmlEmailColorMode.auto;
  HtmlOverflowStrategy overflow = HtmlOverflowStrategy.fitToWidth;
  HtmlQuoteCollapse quoteCollapse = HtmlQuoteCollapse.trailing;
  bool collapseSignatures = true;
  bool monospace = false;
  bool automaticImages = false;
  bool zoom = true;
  double textSize = 1;
  bool highContrast = false;
  bool rightToLeft = false;
  final _trustedSenders = <String>{};

  bool trustsSender(String? address) => _trustedSenders.contains(address);

  void trustSender(String address) {
    if (_trustedSenders.add(address)) notifyListeners();
  }

  void change(VoidCallback update) {
    update();
    notifyListeners();
  }

  void toggleTheme(Brightness brightness) => change(
    () => themeMode = brightness == Brightness.dark
        ? ThemeMode.light
        : ThemeMode.dark,
  );

  static DemoSettings of(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<DemoSettingsScope>()!
      .notifier!;
}

class DemoSettingsScope extends InheritedNotifier<DemoSettings> {
  const DemoSettingsScope({
    super.key,
    required DemoSettings settings,
    required super.child,
  }) : super(notifier: settings);
}

class DemoThemeButton extends StatelessWidget {
  const DemoThemeButton({super.key});

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'Toggle app theme',
    icon: const Icon(Icons.brightness_6_outlined),
    onPressed: () =>
        DemoSettings.of(context).toggleTheme(Theme.of(context).brightness),
  );
}

Future<void> showDemoSettings(BuildContext context) {
  final settings = DemoSettings.of(context);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => _SettingsSheet(settings),
  );
}

class _SettingsSheet extends StatelessWidget {
  const _SettingsSheet(this.settings);
  final DemoSettings settings;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SizedBox(
      height: MediaQuery.sizeOf(context).height * .78,
      child: ListenableBuilder(
        listenable: settings,
        builder: (context, child) => ListView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          children: [
            Text('Settings', style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 12),
            _Choice<HtmlEmailColorMode>(
              label: 'Message colours',
              value: settings.messageColor,
              options: const {
                HtmlEmailColorMode.auto: 'Auto',
                HtmlEmailColorMode.original: 'Original',
                HtmlEmailColorMode.dark: 'Dark',
              },
              onChanged: (value) =>
                  settings.change(() => settings.messageColor = value),
            ),
            _Choice<HtmlOverflowStrategy>(
              label: 'Wide content',
              value: settings.overflow,
              options: const {
                HtmlOverflowStrategy.fitToWidth: 'Fit to width',
                HtmlOverflowStrategy.clip: 'Clip',
                HtmlOverflowStrategy.horizontalScroll: 'Scroll full message',
                HtmlOverflowStrategy.scrollableBlocks:
                    'Scroll individual blocks',
              },
              onChanged: (value) =>
                  settings.change(() => settings.overflow = value),
            ),
            _Choice<HtmlQuoteCollapse>(
              label: 'Quoted text',
              value: settings.quoteCollapse,
              options: const {
                HtmlQuoteCollapse.trailing: 'Trimmed',
                HtmlQuoteCollapse.all: 'All',
                HtmlQuoteCollapse.none: 'Never',
              },
              onChanged: (value) =>
                  settings.change(() => settings.quoteCollapse = value),
            ),
            SwitchListTile(
              title: const Text('Fold signatures'),
              value: settings.collapseSignatures,
              onChanged: (value) =>
                  settings.change(() => settings.collapseSignatures = value),
            ),
            SwitchListTile(
              title: const Text('Monospace plain text'),
              value: settings.monospace,
              onChanged: (value) =>
                  settings.change(() => settings.monospace = value),
            ),
            SwitchListTile(
              title: const Text('Load remote images automatically'),
              value: settings.automaticImages,
              onChanged: (value) =>
                  settings.change(() => settings.automaticImages = value),
            ),
            SwitchListTile(
              title: const Text('Zoom'),
              value: settings.zoom,
              onChanged: (value) =>
                  settings.change(() => settings.zoom = value),
            ),
            _Choice<double>(
              label: 'Text size',
              value: settings.textSize,
              options: {1: '100%', 1.3: '130%', 2: '200%'},
              onChanged: (value) =>
                  settings.change(() => settings.textSize = value),
            ),
            SwitchListTile(
              title: const Text('High contrast'),
              value: settings.highContrast,
              onChanged: (value) =>
                  settings.change(() => settings.highContrast = value),
            ),
            SwitchListTile(
              title: const Text('Right-to-left app direction'),
              value: settings.rightToLeft,
              onChanged: (value) =>
                  settings.change(() => settings.rightToLeft = value),
            ),
          ],
        ),
      ),
    ),
  );
}

class _Choice<T> extends StatelessWidget {
  const _Choice({
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
  });
  final String label;
  final T value;
  final Map<T, String> options;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: Theme.of(context).textTheme.titleSmall),
      DropdownButton<T>(
        isExpanded: true,
        value: value,
        items: [
          for (final entry in options.entries)
            DropdownMenuItem(value: entry.key, child: Text(entry.value)),
        ],
        onChanged: (value) {
          if (value != null) onChanged(value);
        },
      ),
      const SizedBox(height: 10),
    ],
  );
}
