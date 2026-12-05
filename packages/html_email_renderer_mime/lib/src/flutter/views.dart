import 'package:flutter/widgets.dart' show Key;
import 'package:flutter_native_html/flutter_native_html.dart';

import '../parsing/mime_email.dart';
import 'image_resolver.dart';

final _plainDocuments =
    Expando<
      Map<
        (HtmlPlainTextStyle, int, int),
        (PreparedHtmlEmail?, Future<PreparedHtmlEmail>?)
      >
    >();

/// Creates renderer widgets for a parsed MIME message.
extension MimeEmailViews on MimeEmail {
  /// Displays the selected body in a normal box view.
  ///
  /// The HTML view uses the message's location as its default base URI and
  /// resolves its inline parts locally when [config] uses the stock image
  /// resolver. Supply `imageResolver()` with a remote image policy to customize
  /// loading while retaining the message's inline resources.
  HtmlEmailView? toHtmlEmailView({
    Key? key,
    HtmlRenderConfig config = const HtmlRenderConfig(),
    HtmlEmailController? controller,
    HtmlQuotedTextController? quotedTextController,
    HtmlZoomController? zoomController,
    HtmlPlainTextStyle plainTextStyle = const HtmlPlainTextStyle(),
    bool preferPlainText = false,
  }) {
    final text = plainText;
    final source = html;
    if (text != null && (preferPlainText || source == null)) {
      return HtmlEmailView.plainText(
        text.text,
        key: key,
        format: text.format,
        delSp: text.delSp,
        style: plainTextStyle,
        config: config,
        controller: controller,
        quotedTextController: quotedTextController,
        zoomController: zoomController,
      );
    }
    if (source == null) return null;
    return HtmlEmailView(
      key: key,
      html: source,
      config: _htmlConfig(config),
      controller: controller,
      quotedTextController: quotedTextController,
      zoomController: zoomController,
    );
  }

  /// Displays the selected body in a sliver, reusing prepared plain text
  /// between builds. Uses the same MIME defaults as [toHtmlEmailView].
  SliverHtmlEmail? toSliverHtmlEmail({
    Key? key,
    HtmlRenderConfig config = const HtmlRenderConfig(),
    HtmlEmailController? controller,
    HtmlQuotedTextController? quotedTextController,
    HtmlZoomController? zoomController,
    HtmlPlainTextStyle plainTextStyle = const HtmlPlainTextStyle(),
    bool preferPlainText = false,
    HtmlSliverKeepAlive keepAlive = HtmlSliverKeepAlive.none,
    double? estimatedExtent,
  }) {
    final body = plainText;
    final source = html;
    if (body != null && (preferPlainText || source == null)) {
      final cache = _plainDocuments[this] ??= {};
      final (document, failure) = cache.putIfAbsent(
        (plainTextStyle, config.maxHtmlCharacters, config.maxDomNodes),
        () {
          try {
            return (
              PreparedHtmlEmail.fromParsed(
                parsePlainTextEmail(
                  body.text,
                  format: body.format,
                  delSp: body.delSp,
                  style: plainTextStyle,
                  maxCharacters: config.maxHtmlCharacters,
                  maxDomNodes: config.maxDomNodes,
                ),
              ),
              null,
            );
          } on HtmlContentLimitException catch (error) {
            final failure = Future<PreparedHtmlEmail>.error(error)..ignore();
            return (null, failure);
          }
        },
      );
      if (document != null) {
        return SliverHtmlEmail.prepared(
          key: key,
          prepared: document,
          config: config,
          controller: controller,
          quotedTextController: quotedTextController,
          zoomController: zoomController,
          keepAlive: keepAlive,
          estimatedExtent: estimatedExtent,
        );
      }
      return SliverHtmlEmail.future(
        key: key,
        future: failure!,
        config: config,
        controller: controller,
        quotedTextController: quotedTextController,
        zoomController: zoomController,
        keepAlive: keepAlive,
        estimatedExtent: estimatedExtent,
      );
    }
    if (source == null) return null;
    return SliverHtmlEmail(
      key: key,
      html: source,
      config: _htmlConfig(config),
      controller: controller,
      quotedTextController: quotedTextController,
      zoomController: zoomController,
      keepAlive: keepAlive,
      estimatedExtent: estimatedExtent,
    );
  }

  HtmlRenderConfig _htmlConfig(HtmlRenderConfig config) {
    final baseUri = config.baseUri ?? htmlLocation;
    final resolver =
        inlineParts.isNotEmpty &&
            identical(config.imageResolver, const DefaultHtmlImageResolver())
        ? imageResolver(baseUri: baseUri)
        : null;
    return baseUri == config.baseUri && resolver == null
        ? config
        : config.copyWith(baseUri: baseUri, imageResolver: resolver);
  }
}
