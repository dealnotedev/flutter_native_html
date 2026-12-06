import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:html_email_renderer_mime/html_email_renderer_mime.dart';

import 'analysis_sheet.dart';
import 'capture_dialog.dart';
import 'demo_display.dart';
import 'demo_images.dart';
import 'demo_mailbox.dart';
import 'demo_settings.dart';
import 'find_bar.dart';
import 'interaction_sheets.dart';
import 'report_sheet.dart';

class MessagePage extends StatefulWidget {
  const MessagePage({super.key, required this.entry, this.embedded = false});

  final DemoMailboxEntry entry;
  final bool embedded;

  @override
  State<MessagePage> createState() => _MessagePageState();
}

enum _ReaderAction { analysis, report, expand, collapse, capture, copy, digest }

class _MessagePageState extends State<MessagePage> {
  final _controller = HtmlEmailController();
  final _scroll = ScrollController();
  final _reports = ValueNotifier<HtmlRenderReport?>(null);
  final _images = ValueNotifier(HtmlImageReport.empty);
  final _hoveredLink = ValueNotifier<HtmlLinkInfo?>(null);
  final _findKey = GlobalKey<DemoFindBarState>();
  final _readerFocus = FocusNode(debugLabel: 'Message shortcuts');
  late DemoSettings _settings;
  late HtmlRenderConfig _config;
  Object? _configInputs;
  bool _showPlainText = false;
  bool _findOpen = false;
  bool _capturing = false;

  static const _normalPlain = HtmlPlainTextStyle();
  static const _monoPlain = HtmlPlainTextStyle(monospace: true);
  HtmlPlainTextStyle get _plainStyle =>
      _settings.monospace ? _monoPlain : _normalPlain;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _settings = DemoSettings.of(context);
    _controller.highlightStyle = Theme.of(context).brightness == Brightness.dark
        ? const HtmlFindHighlightStyle(
            matchColor: Color(0xFF8D7300),
            currentMatchColor: Color(0xFFD16608),
          )
        : const HtmlFindHighlightStyle(
            matchColor: Color(0xFFFFE566),
            currentMatchColor: Color(0xFFFFAE50),
          );
    _syncConfig();
  }

  @override
  void didUpdateWidget(covariant MessagePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.entry, oldWidget.entry)) {
      _showPlainText = false;
      _resetBody();
      _syncConfig();
    }
  }

  void _resetBody() {
    unawaited(_controller.zoom.reset());
    _reports.value = null;
    _images.value = HtmlImageReport.empty;
    _hoveredLink.value = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_scroll.hasClients) _scroll.jumpTo(0);
      _findKey.currentState?.search();
    });
  }

  void _syncConfig() {
    final entry = widget.entry;
    final sender = entry.bundled ? entry.senderAddress : null;
    final trusted = sender != null && _settings.trustsSender(sender);
    final brightness = Theme.of(context).brightness;
    final inputs = (
      entry,
      brightness,
      _settings.messageColor,
      _settings.overflow,
      _settings.quoteCollapse,
      _settings.collapseSignatures,
      _settings.automaticImages,
      _settings.zoom,
      _settings.highContrast,
      trusted,
    );
    if (inputs == _configInputs) return;
    _configInputs = inputs;
    final cache = entry.bundled ? demoImageCache : null;
    final policy = _settings.automaticImages
        ? HtmlRemoteImagePolicy.allowAll.copyWith(byteCache: cache)
        : trusted
        ? HtmlRemoteImagePolicy(
            mode: HtmlRemoteImageMode.allowListed,
            trustedSenders: {sender},
            sender: sender,
            byteCache: cache,
          )
        : HtmlRemoteImagePolicy.block.copyWith(byteCache: cache);
    _config = HtmlRenderConfig(
      baseUri: entry.mime.htmlLocation,
      documentDirection: entry.direction,
      imageResolver: demoImageResolver(entry, policy),
      overflow: _settings.overflow,
      colorMode: _settings.messageColor,
      brightness: brightness,
      accessibility: const HtmlAccessibilityConfig(),
      quotedText: HtmlQuotedTextConfig(
        collapse: _settings.quoteCollapse,
        collapseSignatures: _settings.collapseSignatures,
      ),
      zoom: _settings.zoom
          ? const HtmlZoomConfig(maxScale: 4, semanticsLabel: 'Zoom')
          : null,
      onRenderReport: _onReport,
      onImageReport: _onImages,
      blockedImageInfoBuilder: _blockedImage,
      links: HtmlLinkCallbacks(
        onTap: _openLink,
        onLongPress: _linkActions,
        onSecondaryTap: _linkActions,
        onHover: _onHover,
      ),
      onImageInfoTap: _openImage,
      onImageLongPress: _imageActions,
      onImageSecondaryTap: _imageActions,
    );
  }

  @override
  void dispose() {
    _scroll.dispose();
    _reports.dispose();
    _images.dispose();
    _hoveredLink.dispose();
    _readerFocus.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _onReport(HtmlRenderReport value) => _reports.value = value;
  void _onImages(HtmlImageReport value) => _images.value = value;
  void _onHover(HtmlLinkInfo? value) => _hoveredLink.value = value;

  void _openLink(HtmlLinkInfo link) =>
      unawaited(showLinkDetails(context, link));

  void _linkActions(HtmlLinkInfo link) =>
      unawaited(showLinkActions(context, link));

  HtmlImageResolver get _viewerResolver => _controller.remoteImagesLoaded
      ? _config.imageResolver.allowingRemoteImages() ?? _config.imageResolver
      : _config.imageResolver;

  void _openImage(HtmlImageInfo image) =>
      unawaited(showImageDetails(context, image, _viewerResolver));

  void _imageActions(HtmlImageInfo image) =>
      unawaited(showImageActions(context, image, _viewerResolver));

  Widget _blockedImage(BuildContext context, HtmlImageInfo image) =>
      TextButton.icon(
        icon: const Icon(Icons.image_not_supported_outlined),
        label: Text(
          image.alt?.isNotEmpty == true
              ? 'Load image: ${isolatedText(image.alt!)}'
              : 'Load image',
        ),
        onPressed: _showImages,
      );

  void _showImages() => _controller.loadRemoteImages();

  void _alwaysForSender() {
    final sender = widget.entry.senderAddress;
    if (!widget.entry.bundled || sender == null) return;
    _settings.trustSender(sender);
  }

  void _openFind() {
    if (_findOpen) {
      _findKey.currentState?.focus();
    } else {
      setState(() => _findOpen = true);
    }
  }

  void _closeFind() {
    if (!_findOpen) return;
    _controller.clearFind();
    setState(() => _findOpen = false);
    _readerFocus.requestFocus();
  }

  void _togglePlainText(bool selected) {
    setState(() => _showPlainText = selected);
    _resetBody();
  }

  Future<void> _copyAll() async {
    _controller.selectAll();
    final selected = _controller.selectedText;
    if (selected == null) {
      final text = _controller.plainText;
      if (await _controller.copyDocumentText() && mounted) _copied(text.length);
      return;
    }
    if (await _controller.copySelection() && mounted) _copied(selected.length);
  }

  void _copied(int characters) => ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: Text('Copied $characters characters')));

  Future<void> _capture() async {
    if (_capturing) return;
    _capturing = true;
    try {
      await captureMessage(context, _controller);
    } finally {
      _capturing = false;
    }
  }

  void _runAction(_ReaderAction action) {
    switch (action) {
      case _ReaderAction.analysis:
        unawaited(showMessageAnalysis(context, widget.entry));
      case _ReaderAction.report:
        unawaited(showRenderReport(context, _reports, _images));
      case _ReaderAction.expand:
        _controller.quotedText.expandAll();
      case _ReaderAction.collapse:
        _controller.quotedText.collapseAll();
      case _ReaderAction.capture:
        unawaited(_capture());
      case _ReaderAction.copy:
        unawaited(_copyAll());
      case _ReaderAction.digest:
        final entry = widget.entry;
        final config = _config.copyWith(
          clearOnRenderReport: true,
          clearOnImageReport: true,
        );
        unawaited(
          Navigator.of(context).push<void>(
            MaterialPageRoute(
              builder: (context) => _DigestPage(
                entry: entry,
                config: config,
                automaticImages: _settings.automaticImages,
              ),
            ),
          ),
        );
    }
  }

  Widget _menu() => ListenableBuilder(
    listenable: _controller.quotedText,
    builder: (context, child) => PopupMenuButton<_ReaderAction>(
      tooltip: 'Message actions',
      onSelected: _runAction,
      itemBuilder: (context) => [
        const PopupMenuItem(
          value: _ReaderAction.analysis,
          child: Text('About this message'),
        ),
        const PopupMenuItem(
          value: _ReaderAction.report,
          child: Text('Render report'),
        ),
        PopupMenuItem(
          value: _ReaderAction.expand,
          enabled: _controller.quotedText.hasCollapsedSections,
          child: const Text('Show quoted text'),
        ),
        PopupMenuItem(
          value: _ReaderAction.collapse,
          enabled: _controller.quotedText.sections.isNotEmpty,
          child: const Text('Hide quoted text'),
        ),
        const PopupMenuItem(
          value: _ReaderAction.capture,
          child: Text('Capture as images'),
        ),
        const PopupMenuItem(
          value: _ReaderAction.copy,
          child: Text('Copy all text'),
        ),
        if (widget.entry.isDigest)
          const PopupMenuItem(
            value: _ReaderAction.digest,
            child: Text('Open in scroll view'),
          ),
      ],
    ),
  );

  List<Widget> _actions() => [
    IconButton(
      tooltip: 'Find in message',
      onPressed: _openFind,
      icon: const Icon(Icons.search),
    ),
    if (!widget.embedded) const DemoThemeButton(),
    _menu(),
  ];

  @override
  Widget build(BuildContext context) {
    final entry = widget.entry;
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.embedded)
          Row(
            children: [
              const Expanded(
                child: Padding(
                  padding: EdgeInsetsDirectional.only(start: 16),
                  child: Text('Message'),
                ),
              ),
              ..._actions(),
            ],
          ),
        _controls(),
        if (_findOpen)
          DemoFindBar(
            key: _findKey,
            controller: _controller,
            onClose: _closeFind,
          ),
        Expanded(
          child: Stack(
            children: [
              Scrollbar(
                controller: _scroll,
                child: SingleChildScrollView(
                  controller: _scroll,
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _header(context, entry),
                      _imageBanner(entry),
                      entry.mime.toHtmlEmailView(
                            config: _config,
                            controller: _controller,
                            plainTextStyle: _plainStyle,
                            preferPlainText: _showPlainText,
                          ) ??
                          const Text('This message has no readable body.'),
                    ],
                  ),
                ),
              ),
              PositionedDirectional(
                start: 12,
                bottom: 8,
                end: 12,
                child: IgnorePointer(
                  child: ValueListenableBuilder(
                    valueListenable: _hoveredLink,
                    builder: (context, link, child) => link == null
                        ? const SizedBox()
                        : Align(
                            alignment: AlignmentDirectional.bottomStart,
                            child: Material(
                              color: Theme.of(
                                context,
                              ).colorScheme.surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(8),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 6,
                                ),
                                child: Text(
                                  isolatedText(link.url),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ),
                          ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
    return Actions(
      actions: {
        OpenMessageFind: CallbackAction<OpenMessageFind>(
          onInvoke: (_) {
            _openFind();
            return null;
          },
        ),
        CloseMessageFind: CallbackAction<CloseMessageFind>(
          onInvoke: (_) {
            _closeFind();
            return null;
          },
        ),
      },
      child: Shortcuts(
        shortcuts: {
          const SingleActivator(LogicalKeyboardKey.keyF, control: true):
              const OpenMessageFind(),
          const SingleActivator(LogicalKeyboardKey.keyF, meta: true):
              const OpenMessageFind(),
          if (_findOpen)
            const SingleActivator(LogicalKeyboardKey.escape):
                const CloseMessageFind(),
        },
        child: Focus(
          autofocus: true,
          skipTraversal: true,
          focusNode: _readerFocus,
          child: widget.embedded
              ? body
              : Scaffold(
                  appBar: AppBar(
                    title: const Text('Message'),
                    actions: _actions(),
                  ),
                  body: body,
                ),
        ),
      ),
    );
  }

  Widget _controls() => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 12),
    child: Wrap(
      spacing: 8,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        DropdownButton<HtmlEmailColorMode>(
          key: const ValueKey('message-color-mode'),
          value: _settings.messageColor,
          items: const [
            DropdownMenuItem(
              value: HtmlEmailColorMode.auto,
              child: Text('Auto'),
            ),
            DropdownMenuItem(
              value: HtmlEmailColorMode.original,
              child: Text('Original'),
            ),
            DropdownMenuItem(
              value: HtmlEmailColorMode.dark,
              child: Text('Dark'),
            ),
          ],
          onChanged: (mode) {
            if (mode != null) {
              _settings.change(() => _settings.messageColor = mode);
            }
          },
        ),
        if (_settings.zoom)
          ValueListenableBuilder(
            valueListenable: _controller.zoom,
            builder: (context, zoom, child) => Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                IconButton(
                  tooltip: 'Zoom out',
                  icon: const Icon(Icons.remove),
                  onPressed: zoom.canZoomOut
                      ? () => _controller.zoom.zoomTo(zoom.scale / 1.25)
                      : null,
                ),
                Text('${(zoom.scale * 100).round()}%'),
                IconButton(
                  tooltip: 'Zoom in',
                  icon: const Icon(Icons.add),
                  onPressed: zoom.canZoomIn
                      ? () => _controller.zoom.zoomTo(zoom.scale * 1.25)
                      : null,
                ),
                IconButton(
                  tooltip: 'Reset zoom',
                  icon: const Icon(Icons.restart_alt),
                  onPressed: zoom.isZoomed ? _controller.zoom.reset : null,
                ),
              ],
            ),
          ),
        if (widget.entry.mime.hasHtml && widget.entry.mime.hasPlainText)
          FilterChip(
            label: const Text('Plain text'),
            selected: _showPlainText,
            onSelected: _togglePlainText,
          ),
        if (_settings.zoom && MediaQuery.sizeOf(context).width >= 840)
          const Text('Ctrl/Cmd +/- to zoom • Ctrl/Cmd 0 to reset'),
      ],
    ),
  );

  Widget _header(BuildContext context, DemoMailboxEntry entry) {
    final mime = entry.mime;
    String addresses(List<MimeEmailAddress> list) => list
        .map(
          (recipient) => isolatedText(
            recipient.name == null
                ? recipient.address
                : '${recipient.name} <${recipient.address}>',
          ),
        )
        .join(', ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            isolatedText(entry.subject),
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 8),
          if (mime.from.isNotEmpty) Text('From ${addresses(mime.from)}'),
          if (mime.to.isNotEmpty) Text('To ${addresses(mime.to)}'),
          if (mime.cc.isNotEmpty) Text('Cc ${addresses(mime.cc)}'),
          if (mime.date case final date?) Text(formatMailDate(context, date)),
          if (mime.listUnsubscribe.isNotEmpty || mime.attachments.isNotEmpty)
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                if (mime.listUnsubscribe.isNotEmpty)
                  ActionChip(
                    label: const Text('Unsubscribe'),
                    onPressed: () => showUnsubscribeDetails(context, mime),
                  ),
                for (final attachment in mime.attachments)
                  ActionChip(
                    avatar: Icon(switch (attachment.kind) {
                      MimeEmailAttachmentKind.file => Icons.attach_file,
                      MimeEmailAttachmentKind.message => Icons.mail_outline,
                      MimeEmailAttachmentKind.calendar => Icons.event_outlined,
                      MimeEmailAttachmentKind.signature =>
                        Icons.verified_outlined,
                    }),
                    label: Text(
                      '${isolatedText(attachment.safeFileName)} • ${formatBytes(attachment.size)}',
                    ),
                    onPressed: () => showAttachmentDetails(context, attachment),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _imageBanner(DemoMailboxEntry entry) => ListenableBuilder(
    listenable: Listenable.merge([_images, _controller]),
    builder: (context, child) {
      final report = _images.value;
      final blocked =
          report.hasBlockedRemoteContent && !_controller.remoteImagesLoaded;
      final trackers = !blocked && report.blockedTrackers > 0;
      final failed = report.failedImages > 0;
      if (!blocked && !trackers && !failed) return const SizedBox.shrink();
      final sender = entry.senderAddress;
      return MaterialBanner(
        forceActionsBelow: true,
        content: Text(
          blocked
              ? 'Images are hidden to protect your privacy'
              : trackers
              ? '${report.blockedTrackers} tracking images blocked'
              : '${report.failedImages} images failed to load',
        ),
        actions: [
          if (blocked)
            TextButton(
              onPressed: _showImages,
              child: const Text('Show images'),
            ),
          if (blocked &&
              entry.bundled &&
              sender != null &&
              !_settings.trustsSender(sender))
            TextButton(
              onPressed: _alwaysForSender,
              child: Text('Always for ${isolatedText(entry.sender)}'),
            ),
          if (failed)
            TextButton(
              onPressed: _controller.retryFailedImages,
              child: Text('Retry images (${report.failedImages})'),
            ),
          if (!blocked && !failed) const SizedBox.shrink(),
        ],
      );
    },
  );
}

class _DigestPage extends StatefulWidget {
  const _DigestPage({
    required this.entry,
    required this.config,
    required this.automaticImages,
  });

  final DemoMailboxEntry entry;
  final HtmlRenderConfig config;
  final bool automaticImages;

  @override
  State<_DigestPage> createState() => _DigestPageState();
}

class _DigestPageState extends State<_DigestPage> {
  final _controller = HtmlEmailController();
  bool _finding = false;
  late final _config = widget.config.copyWith(
    blockedImageInfoBuilder: (context, image) => TextButton.icon(
      icon: const Icon(Icons.image_not_supported_outlined),
      label: Text(
        image.alt?.isNotEmpty == true
            ? 'Load image: ${isolatedText(image.alt!)}'
            : 'Load image',
      ),
      onPressed: _showImages,
    ),
    onImageInfoTap: (image) =>
        unawaited(showImageDetails(context, image, _viewerResolver)),
    onImageLongPress: _imageActions,
    onImageSecondaryTap: _imageActions,
  );

  HtmlImageResolver get _viewerResolver {
    final resolver = widget.config.imageResolver;
    return _controller.remoteImagesLoaded
        ? resolver.allowingRemoteImages() ?? resolver
        : resolver;
  }

  void _showImages() {
    if (_controller.loadRemoteImages()) setState(() {});
  }

  void _imageActions(HtmlImageInfo image) =>
      unawaited(showImageActions(context, image, _viewerResolver));

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Digest scroll view'),
      actions: [
        IconButton(
          tooltip: 'Find in digest',
          onPressed: () => setState(() => _finding = true),
          icon: const Icon(Icons.search),
        ),
        if (!widget.automaticImages &&
            widget.entry.analysis.hasRemoteContent &&
            !_controller.remoteImagesLoaded)
          IconButton(
            tooltip: 'Show images in digest',
            onPressed: _showImages,
            icon: const Icon(Icons.image_outlined),
          ),
      ],
    ),
    body: Column(
      children: [
        if (_finding)
          DemoFindBar(
            controller: _controller,
            onClose: () {
              _controller.clearFind();
              setState(() => _finding = false);
            },
          ),
        Expanded(
          child: HtmlEmailScrollView(
            html: widget.entry.mime.html!,
            config: _config,
            controller: _controller,
            header: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(isolatedText(widget.entry.subject)),
            ),
          ),
        ),
      ],
    ),
  );
}
