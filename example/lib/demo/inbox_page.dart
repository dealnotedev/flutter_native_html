import 'dart:async';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:html_email_renderer_mime/html_email_renderer_mime.dart';

import 'demo_display.dart';
import 'demo_mailbox.dart';
import 'demo_settings.dart';
import 'email_input.dart';
import 'message_page.dart';
import 'thread_page.dart';

class InboxPage extends StatefulWidget {
  const InboxPage({super.key, this.mailbox});

  final DemoMailbox? mailbox;

  @override
  State<InboxPage> createState() => _InboxPageState();
}

class _InboxPageState extends State<InboxPage> {
  static const _channel = MethodChannel('tech.plink.flutter_html/eml');
  late final _input = DemoEmailInput(onDecoded: _showFile, onError: _toast);
  DemoMailbox? _mailbox;
  DemoMailboxEntry? _pendingFile;
  DemoMailboxThread? _selected;
  ValueNotifier<DemoMailboxThread>? _reader;
  bool _loadingFailed = false;
  bool _dragging = false;

  bool get _android =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  bool get _canDrop =>
      !kIsWeb &&
      switch (defaultTargetPlatform) {
        TargetPlatform.windows ||
        TargetPlatform.macOS ||
        TargetPlatform.linux => true,
        _ => false,
      };

  @override
  void initState() {
    super.initState();
    _mailbox = widget.mailbox;
    if (_mailbox == null) unawaited(_load());
    if (_android) {
      _channel.setMethodCallHandler(_handlePlatformMessage);
      unawaited(_loadInitial());
    }
  }

  Future<void> _load() async {
    try {
      final mailbox = await DemoMailbox.load();
      if (!mounted) return;
      setState(() => _mailbox = mailbox);
      if (_pendingFile case final opened?) _showFile(opened);
    } catch (_) {
      if (mounted) setState(() => _loadingFailed = true);
    }
  }

  Future<void> _loadInitial() async {
    final revision = _input.revision;
    try {
      final data = await _channel.invokeMapMethod<String, Object?>(
        'getInitialEml',
      );
      if (mounted && revision == _input.revision) {
        await _readPlatformPayload(data);
      }
    } on PlatformException {
      if (mounted) _toast('Could not read the email file');
    } on MissingPluginException {
      // The host uses the picker and drop target when the bridge is absent.
    }
  }

  Future<void> _handlePlatformMessage(MethodCall call) async {
    if (call.method == 'onEml' && call.arguments is Map) {
      await _readPlatformPayload(
        Map<String, Object?>.from(call.arguments as Map),
      );
    }
  }

  Future<void> _readPlatformPayload(Map<String, Object?>? payload) async {
    if (!mounted || payload == null) return;
    if (payload['error'] case final String error) {
      _input.cancel();
      _toast(error);
      return;
    }
    if (payload['bytes'] case final Uint8List bytes) {
      final name = payload['name'] as String? ?? 'message.eml';
      await _input.load(name, () async => bytes);
    }
  }

  Future<void> _pick() async {
    final revision = _input.begin();
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: emailInputExtensions,
        withData: false,
        withReadStream: true,
      );
      if (!mounted || result == null || revision != _input.revision) return;
      final file = result.files.single;
      await _input.load(file.name, () async {
        if (file.size > maxEmailInputBytes) {
          throw _sizeLimit(file.size);
        }
        return file.bytes ??
            await readMimeEmailBytes(
              file.readStream ?? file.xFile.openRead(),
              maxBytes: maxEmailInputBytes,
            );
      }, revision: revision);
    } catch (_) {
      if (revision == _input.revision) _toast('Could not open the email file');
    }
  }

  static MimeEmailLimitException _sizeLimit(int actual) =>
      MimeEmailLimitException(
        MimeEmailLimit.messageBytes,
        observed: actual,
        allowed: maxEmailInputBytes,
      );

  Future<void> _drop(DropDoneDetails details) async {
    if (!mounted) return;
    setState(() => _dragging = false);
    final file = details.files
        .where(
          (file) => emailInputExtensions.contains(
            file.name.split('.').last.toLowerCase(),
          ),
        )
        .firstOrNull;
    if (file == null) {
      _toast('Drop an .eml, .html or .txt file');
      return;
    }
    await _input.load(file.name, () async {
      final size = await file.length();
      if (size > maxEmailInputBytes) throw _sizeLimit(size);
      return readMimeEmailBytes(file.openRead(), maxBytes: maxEmailInputBytes);
    });
  }

  void _showFile(DemoMailboxEntry entry) {
    if (!mounted) return;
    final mailbox = _mailbox;
    if (mailbox == null) {
      _pendingFile = entry;
      return;
    }
    final updated = mailbox.withOpenedFile(entry);
    setState(() {
      _mailbox = updated;
      _pendingFile = null;
    });
    _show(updated.threads.first);
  }

  void _show(DemoMailboxThread thread, {bool cancelInput = false}) {
    if (cancelInput) _input.cancel();
    setState(() => _selected = thread);
    if (MediaQuery.sizeOf(context).width >= 840) return;
    if (_reader case final current?) {
      current.value = thread;
      return;
    }
    final reader = _reader = ValueNotifier(thread);
    unawaited(
      Navigator.of(context)
          .push<void>(
            MaterialPageRoute(
              builder: (_) => ValueListenableBuilder(
                valueListenable: reader,
                builder: (context, selected, child) => _buildReader(selected),
              ),
            ),
          )
          .whenComplete(() {
            if (identical(_reader, reader)) _reader = null;
            reader.dispose();
          }),
    );
  }

  Widget _buildReader(DemoMailboxThread thread, {bool embedded = false}) =>
      thread.messages.length == 1
      ? MessagePage(entry: thread.newest, embedded: embedded)
      : ThreadPage(thread: thread, embedded: embedded);

  void _toast(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  void dispose() {
    if (_android) _channel.setMethodCallHandler(null);
    _input.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mailbox = _mailbox;
    Widget body = switch (mailbox) {
      null when _loadingFailed => Center(
        child: TextButton.icon(
          onPressed: () {
            setState(() => _loadingFailed = false);
            unawaited(_load());
          },
          icon: const Icon(Icons.refresh),
          label: const Text('Reload inbox'),
        ),
      ),
      null => const Center(
        child: CircularProgressIndicator(semanticsLabel: 'Loading mailbox'),
      ),
      final value => LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 840;
          final current =
              _selected ?? (wide ? value.threads.firstOrNull : null);
          final list = ListView.separated(
            key: const PageStorageKey('mailbox-list'),
            itemCount: value.threads.length,
            separatorBuilder: (context, index) => const Divider(height: 1),
            itemBuilder: (context, index) {
              final thread = value.threads[index];
              return _MessageRow(
                thread: thread,
                selected: identical(current, thread),
                onTap: () => _show(thread, cancelInput: true),
              );
            },
          );
          if (!wide) return list;
          return Row(
            children: [
              SizedBox(width: 360, child: list),
              const VerticalDivider(width: 1),
              Expanded(
                child: current == null
                    ? const Center(child: Text('Select a message'))
                    : _buildReader(current, embedded: true),
              ),
            ],
          );
        },
      ),
    };
    if (_canDrop) {
      body = DropTarget(
        onDragDone: _drop,
        onDragEntered: (_) => setState(() => _dragging = true),
        onDragExited: (_) => setState(() => _dragging = false),
        child: Stack(
          fit: StackFit.expand,
          children: [
            body,
            if (_dragging)
              IgnorePointer(
                child: ColoredBox(
                  color: Theme.of(
                    context,
                  ).colorScheme.primaryContainer.withAlpha(230),
                  child: const Center(child: Text('Drop an email file')),
                ),
              ),
          ],
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('Inbox'),
        actions: [
          IconButton(
            tooltip: 'Open .eml / .html file',
            onPressed: _pick,
            icon: const Icon(Icons.folder_open_outlined),
          ),
          const DemoThemeButton(),
          IconButton(
            tooltip: 'Settings',
            onPressed: () => showDemoSettings(context),
            icon: const Icon(Icons.settings_outlined),
          ),
        ],
      ),
      body: body,
    );
  }
}

class _MessageRow extends StatelessWidget {
  const _MessageRow({
    required this.thread,
    required this.selected,
    required this.onTap,
  });
  final DemoMailboxThread thread;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final entry = thread.newest;
    final date = formatMailDate(context, entry.mime.date);
    final count = entry.mime.attachments.length;
    final sender = isolatedText(entry.sender);
    final subject = isolatedText(entry.subject);
    final indicators = <(String, IconData)>[
      if (count > 0)
        (
          '$count ${count == 1 ? 'attachment' : 'attachments'}',
          Icons.attach_file,
        ),
      if (entry.analysis.hasRemoteContent)
        ('Remote content', Icons.image_not_supported_outlined),
      if (entry.analysis.likelyTrackerCount > 0)
        ('Likely tracking image', Icons.privacy_tip_outlined),
      if (thread.messages.length > 1)
        ('${thread.messages.length} messages in thread', Icons.forum_outlined),
    ];
    return MergeSemantics(
      child: Semantics(
        button: true,
        selected: selected,
        onTap: onTap,
        label: [
          sender,
          subject,
          date,
          for (final (name, _) in indicators) name,
        ].join(', '),
        child: ExcludeSemantics(
          child: ListTile(
            selected: selected,
            selectedTileColor: Theme.of(context).colorScheme.secondaryContainer,
            onTap: onTap,
            title: Text(subject, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(sender, maxLines: 1, overflow: TextOverflow.ellipsis),
                if (entry.analysis.previewText.isNotEmpty)
                  Text(
                    isolatedText(entry.analysis.previewText),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                Wrap(
                  spacing: 10,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(date, style: Theme.of(context).textTheme.labelSmall),
                    for (final (name, icon) in indicators)
                      Tooltip(message: name, child: Icon(icon, size: 16)),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
