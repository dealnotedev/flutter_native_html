import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:html_email_renderer_mime/html_email_renderer_mime.dart';

import 'demo_display.dart';

Future<void> showDemoSheet(
  BuildContext context,
  String title,
  List<Widget> Function(BuildContext) content,
) => showModalBottomSheet<void>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  builder: (context) => SafeArea(
    child: SizedBox(
      height: MediaQuery.sizeOf(context).height * .75,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        children: [
          Text(title, style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 12),
          ...content(context),
        ],
      ),
    ),
  ),
);

Future<void> showLinkDetails(
  BuildContext context,
  HtmlLinkInfo link,
) => showDemoSheet(context, 'Link details', (sheet) {
  final mail = link.mailto;
  final tel = link.tel;
  return [
    SelectableText(isolatedText(link.url)),
    if (link.uri?.host case final host? when host.isNotEmpty)
      Text('Host ${isolatedText(host)}'),
    if (link.isDeceptive)
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Text(
          'The displayed address and destination differ.',
          style: TextStyle(color: Theme.of(sheet).colorScheme.error),
        ),
      ),
    if (mail != null) ...[
      Text('To ${isolatedText(mail.to.join(', '))}'),
      if (mail.cc.isNotEmpty) Text('Cc ${isolatedText(mail.cc.join(', '))}'),
      if (mail.bcc.isNotEmpty) Text('Bcc ${isolatedText(mail.bcc.join(', '))}'),
      if (mail.subject case final subject?)
        Text('Subject ${isolatedText(subject)}'),
      if (mail.body case final body?) SelectableText(isolatedText(body)),
      for (final header in mail.headers.entries)
        Text('${isolatedText(header.key)} ${isolatedText(header.value)}'),
    ],
    if (tel != null) ...[
      Text('Number ${isolatedText(tel.number)}'),
      if (tel.extension case final extension?) Text('Extension $extension'),
    ],
    Wrap(
      spacing: 8,
      children: [
        TextButton(
          onPressed: () => _copy(sheet, link.url),
          child: const Text('Copy link'),
        ),
        TextButton(
          onPressed: () {
            Navigator.of(sheet).pop();
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Opening links is disabled in the demo'),
              ),
            );
          },
          child: const Text('Open'),
        ),
      ],
    ),
  ];
});

Future<void> showLinkActions(BuildContext context, HtmlLinkInfo link) =>
    showDemoSheet(
      context,
      'Link actions',
      (sheet) => [
        SelectableText(isolatedText(link.url)),
        TextButton(
          onPressed: () => _copy(sheet, link.url),
          child: const Text('Copy link address'),
        ),
      ],
    );

Future<void> showImageDetails(
  BuildContext context,
  HtmlImageInfo image,
  HtmlImageResolver resolver,
) {
  final bytes = resolveHtmlImageBytes(image, resolver: resolver);
  return showDemoSheet(
    context,
    'Image viewer',
    (sheet) => [
      FutureBuilder<HtmlImageBytes?>(
        future: bytes,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(
              child: CircularProgressIndicator(semanticsLabel: 'Loading image'),
            );
          }
          final image = snapshot.data;
          if (image == null) {
            return const Text('The image is blocked or unavailable.');
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                height: 260,
                child: InteractiveViewer(
                  child: Center(
                    child: Image.memory(
                      image.bytes,
                      errorBuilder: (_, _, _) =>
                          const Text('Image could not be decoded'),
                    ),
                  ),
                ),
              ),
              Text(isolatedText(image.fileName ?? 'Image')),
              Text(
                '${image.mimeType ?? 'Unknown type'} • ${formatBytes(image.bytes.length)}',
              ),
            ],
          );
        },
      ),
    ],
  );
}

Future<void> showImageActions(
  BuildContext context,
  HtmlImageInfo image,
  HtmlImageResolver resolver,
) => showDemoSheet(
  context,
  'Image actions',
  (sheet) => [
    TextButton(
      onPressed: () {
        Navigator.of(sheet).pop();
        showImageDetails(context, image, resolver);
      },
      child: const Text('View image'),
    ),
    TextButton(
      onPressed: () => _copy(sheet, image.src),
      child: const Text('Copy image address'),
    ),
  ],
);

Future<void> showAttachmentDetails(
  BuildContext context,
  MimeEmailAttachment attachment,
) => showDemoSheet(
  context,
  'Attachment details',
  (_) => [
    Text(isolatedText(attachment.safeFileName)),
    Text(attachment.mediaType),
    Text(formatBytes(attachment.size)),
    Text('Part ${attachment.partPath}'),
  ],
);

Future<void> showUnsubscribeDetails(BuildContext context, MimeEmail email) =>
    showDemoSheet(
      context,
      'Unsubscribe targets',
      (_) => [
        if (email.listUnsubscribeOneClick)
          const Text('Supports one-click unsubscribe'),
        for (final uri in email.listUnsubscribe)
          SelectableText(isolatedText('$uri')),
      ],
    );

Future<void> _copy(BuildContext context, String value) async {
  await Clipboard.setData(ClipboardData(text: value));
  if (context.mounted) Navigator.of(context).pop();
}
