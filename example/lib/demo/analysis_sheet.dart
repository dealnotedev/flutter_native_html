import 'package:material_ui/material_ui.dart';
import 'package:html_email_renderer_mime/html_email_renderer_mime.dart';

import 'demo_display.dart';
import 'demo_mailbox.dart';
import 'interaction_sheets.dart';

Future<void> showMessageAnalysis(BuildContext context, DemoMailboxEntry entry) {
  final analysis = entry.analysis;
  final mime = entry.mime;
  final hosts = {
    for (final resource in analysis.resources)
      if (resource.isRemote)
        if (resource.uri case final uri? when uri.host.isNotEmpty) uri.host,
  };
  return showDemoSheet(context, 'About this message', (context) {
    final style = Theme.of(context).textTheme.titleMedium;
    return [
      if (analysis.preheader case final preheader?)
        Text('Preheader ${isolatedText(preheader)}'),
      Text('Preview ${isolatedText(analysis.previewText)}'),
      Text('Remote resources ${analysis.remoteResourceCount}'),
      if (hosts.isNotEmpty) Text('Hosts ${isolatedText(hosts.join(', '))}'),
      Text('Likely trackers ${analysis.likelyTrackerCount}'),
      for (final resource in analysis.resources.where(
        (resource) => resource.isLikelyTracker,
      ))
        Text(
          '${isolatedText(resource.url)} • ${resource.trackerSignals.map((signal) => signal.name).join(', ')}',
        ),
      const Divider(),
      Text('Links', style: style),
      for (final link in analysis.links)
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(
            isolatedText(
              link.info.text.isEmpty ? link.info.url : link.info.text,
            ),
          ),
          subtitle: Text(
            [
              isolatedText('${link.resolvedUri ?? link.info.url}'),
              if (link.info.isDeceptive)
                'Displayed address differs from destination',
              if (link.isHidden) 'Hidden',
              if (link.wrapsImage) 'Image link',
              if (link.isInQuote) 'In quote',
            ].join('\n'),
          ),
        ),
      Text(
        'Quoted sections ${analysis.quotedSections.length} • Signatures ${analysis.signatures.length}',
      ),
      Text('Declared colour scheme ${analysis.colorScheme.declared ?? 'None'}'),
      Text(
        'Dark theme ${analysis.colorScheme.supportsDark ? 'Supported' : 'Absent'}',
      ),
      if (analysis.colorScheme.onlyLight)
        const Text('Author requests light mode only'),
      if (analysis.facts.declaredCharset case final charset?)
        Text('HTML charset $charset'),
      if (analysis.unsupportedFeatures.isNotEmpty)
        Text('Unsupported features', style: style),
      for (final feature in analysis.unsupportedFeatures)
        Text(feature.kind.name),
      if (analysis.warnings.isNotEmpty) Text('Analysis warnings', style: style),
      for (final warning in analysis.warnings) Text(warning.kind.name),
      const Divider(),
      Text('MIME part tree', style: style),
      Text('Body ${mime.bodyKind.name}'),
      if (mime.plainText?.charset case final charset?)
        Text('Plain-text charset $charset'),
      if (mime.isSigned) const Text('Signed'),
      if (mime.isEncrypted) const Text('Encrypted'),
      for (final line in _partLines(mime.root)) Text(line),
      Text(
        'Inline parts ${mime.inlineParts.length} • Attachments ${mime.attachments.length}',
      ),
      for (final part in mime.inlineParts)
        Text(
          '${part.partPath} ${part.mediaType} ${formatBytes(part.bytes.length)}',
        ),
      for (final part in mime.attachments)
        Text('${isolatedText(part.safeFileName)} • ${formatBytes(part.size)}'),
      for (final target in mime.listUnsubscribe)
        Text('Unsubscribe ${isolatedText('$target')}'),
      for (final warning in mime.warnings)
        Text('${warning.kind.name} (part ${warning.partPath})'),
    ];
  });
}

Iterable<String> _partLines(MimeEmailPart part) sync* {
  final path = part.path.isEmpty ? 'root' : 'Part ${part.path}';
  yield '$path • ${part.contentType.mediaType} • ${part.transferEncoding} • ${formatBytes(part.encodedLength)}';
  for (final child in part.children) {
    yield* _partLines(child);
  }
}
