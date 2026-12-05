import 'package:flutter/widgets.dart' show Key;
import 'package:flutter_native_html/flutter_native_html.dart';

import '../parsing/mime_email.dart';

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
      config: config,
      controller: controller,
      quotedTextController: quotedTextController,
      zoomController: zoomController,
    );
  }

  /// Displays the selected body in a sliver, reusing prepared plain text
  /// between builds.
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
      config: config,
      controller: controller,
      quotedTextController: quotedTextController,
      zoomController: zoomController,
      keepAlive: keepAlive,
      estimatedExtent: estimatedExtent,
    );
  }
}
