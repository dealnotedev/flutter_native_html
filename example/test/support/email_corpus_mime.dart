import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:html_email_renderer_mime/html_email_renderer_mime.dart';

import '../../../tool/email_corpus/flutter_layout.dart' show CorpusMimeCapture;

/// Prepares a capture from the original EML bytes without opening network URLs.
CorpusMimeCapture prepareCorpusMime(
  Uint8List bytes,
  HtmlRenderConfig config,
  double width,
) {
  final message = parseMimeEmail(
    bytes,
    options: const MimeEmailParseOptions(decodeAttachments: false),
  );
  final baseUri = config.baseUri ?? message.htmlLocation;
  final mimeConfig = config.copyWith(
    baseUri: baseUri,
    imageResolver: message.imageResolver(
      baseUri: baseUri,
      remoteImages: HtmlRemoteImagePolicy.block,
    ),
    quotedText: const HtmlQuotedTextConfig(collapse: HtmlQuoteCollapse.none),
  );
  final view = message.toHtmlEmailView(config: mimeConfig);
  if (view == null) throw StateError('MIME fixture has no display body');

  final html = message.html;
  final analysis = html == null
      ? null
      : analyzeHtmlEmail(
          html,
          config: mimeConfig,
          options: HtmlAnalysisOptions(
            width: width,
            colorScheme: config.brightness ?? Brightness.light,
          ),
        );
  if (analysis?.rejectedBy != null || analysis?.failure != null) {
    throw StateError('Could not analyze MIME fixture HTML');
  }
  return (
    view: view,
    links: [
      for (final link in analysis?.links ?? const <HtmlEmailLink>[])
        if (!link.isHidden && !link.info.isAutoDetected) link.info.url,
    ],
    attachments: [
      for (final attachment in message.attachments) attachment.safeFileName,
    ],
  );
}
