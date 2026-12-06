import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:html_email_renderer_mime/html_email_renderer_mime.dart';

import 'demo_display.dart';
import 'demo_images.dart';
import 'demo_mailbox.dart';
import 'demo_settings.dart';
import 'find_bar.dart';

class ThreadPage extends StatefulWidget {
  const ThreadPage({super.key, required this.thread, this.embedded = false});

  final DemoMailboxThread thread;
  final bool embedded;

  @override
  State<ThreadPage> createState() => _ThreadPageState();
}

class _ThreadPageState extends State<ThreadPage> {
  final _controllers = <DemoMailboxEntry, HtmlEmailController>{};
  DemoMailboxEntry? _finding;
  final _expanded = <DemoMailboxEntry>{};
  final _consented = <DemoMailboxEntry>{};
  final _configs = <DemoMailboxEntry, (Object, HtmlRenderConfig)>{};
  late DemoSettings _settings;
  static const _plain = HtmlPlainTextStyle();
  static const _mono = HtmlPlainTextStyle(monospace: true);

  @override
  void initState() {
    super.initState();
    _expanded.add(widget.thread.newest);
    _createControllers();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _settings = DemoSettings.of(context);
    _syncConfigs();
  }

  @override
  void didUpdateWidget(covariant ThreadPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.thread, oldWidget.thread)) {
      _expanded
        ..clear()
        ..add(widget.thread.newest);
      final oldControllers = _controllers.values.toList();
      _controllers.clear();
      _createControllers();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        for (final controller in oldControllers) {
          controller.dispose();
        }
      });
      _finding = null;
      _consented.clear();
      _configs.clear();
      _syncConfigs();
    }
  }

  void _createControllers() {
    for (final entry in widget.thread.messages) {
      _controllers[entry] = HtmlEmailController();
    }
  }

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  void _closeFind() {
    _controllers[_finding]?.clearFind();
    setState(() => _finding = null);
  }

  void _openFind(DemoMailboxEntry entry) {
    if (_finding == entry) return;
    _controllers[_finding]?.clearFind();
    setState(() {
      _expanded.add(entry);
      _finding = entry;
    });
  }

  void _showImages(DemoMailboxEntry entry) {
    if (_controllers[entry]!.loadRemoteImages()) {
      setState(() => _consented.add(entry));
    }
  }

  void _syncConfigs() {
    final brightness = Theme.of(context).brightness;
    for (final entry in widget.thread.messages) {
      final allow = _settings.automaticImages || _consented.contains(entry);
      final inputs = (
        allow,
        brightness,
        _settings.messageColor,
        _settings.overflow,
        _settings.quoteCollapse,
        _settings.collapseSignatures,
        _settings.zoom,
      );
      if (_configs[entry]?.$1 == inputs) continue;
      final policy =
          (allow ? HtmlRemoteImagePolicy.allowAll : HtmlRemoteImagePolicy.block)
              .copyWith(byteCache: entry.bundled ? demoImageCache : null);
      _configs[entry] = (
        inputs,
        HtmlRenderConfig(
          baseUri: entry.mime.htmlLocation,
          documentDirection: entry.direction,
          accessibility: const HtmlAccessibilityConfig(),
          colorMode: _settings.messageColor,
          brightness: brightness,
          overflow: _settings.overflow,
          zoom: _settings.zoom
              ? const HtmlZoomConfig(maxScale: 4, semanticsLabel: 'Zoom')
              : null,
          imageResolver: demoImageResolver(entry, policy),
          quotedText: HtmlQuotedTextConfig(
            collapse: _settings.quoteCollapse,
            collapseSignatures: _settings.collapseSignatures,
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final entries = widget.thread.messages;
    final scrollView = SelectionArea(
      child: CustomScrollView(
        key: const PageStorageKey('message-thread'),
        slivers: [
          for (final entry in entries) ...[
            SliverToBoxAdapter(
              key: ValueKey(('header', entry)),
              child: _header(entry),
            ),
            if (_expanded.contains(entry))
              entry.mime.toSliverHtmlEmail(
                    key: ValueKey(('body', entry)),
                    controller: _controllers[entry],
                    config: _configs[entry]!.$2,
                    plainTextStyle: _settings.monospace ? _mono : _plain,
                  ) ??
                  const SliverToBoxAdapter(child: Text('No readable body.')),
          ],
        ],
      ),
    );
    final finding = _finding;
    final body = Column(
      children: [
        if (finding != null)
          DemoFindBar(
            key: ValueKey(finding),
            controller: _controllers[finding]!,
            onClose: _closeFind,
          ),
        Expanded(child: scrollView),
      ],
    );
    if (widget.embedded) return body;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          isolatedText(widget.thread.newest.subject),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          const DemoThemeButton(),
          IconButton(
            tooltip: 'Settings',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => showDemoSettings(context),
          ),
        ],
      ),
      body: body,
    );
  }

  Widget _header(DemoMailboxEntry entry) {
    final expanded = _expanded.contains(entry);
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainer,
      child: Column(
        children: [
          ListTile(
            title: Text(isolatedText(entry.sender)),
            subtitle: Text(
              '${formatMailDate(context, entry.mime.date)} • ${isolatedText(entry.analysis.previewText)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: Icon(expanded ? Icons.expand_less : Icons.expand_more),
            onTap: () => setState(() {
              if (_expanded.add(entry)) return;
              _expanded.remove(entry);
              if (_finding == entry) {
                _controllers[entry]!.clearFind();
                _finding = null;
              }
              _syncConfigs();
            }),
          ),
          if (expanded)
            Row(
              children: [
                IconButton(
                  tooltip: 'Find in this message',
                  onPressed: () => _openFind(entry),
                  icon: const Icon(Icons.search),
                ),
                if (!_settings.automaticImages &&
                    !_consented.contains(entry) &&
                    entry.analysis.hasRemoteContent)
                  TextButton(
                    onPressed: () => _showImages(entry),
                    child: const Text('Show images'),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}
