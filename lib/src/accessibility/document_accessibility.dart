import 'package:flutter/widgets.dart';

import '../config/html_email_localizations.dart';
import '../config/html_render_config.dart';
import 'link_focus.dart';
import 'tap_target_bands.dart';

/// The shared scope and semantics boundary of a message.
class HtmlDocumentAccessibility extends StatelessWidget {
  const HtmlDocumentAccessibility({
    super.key,
    required this.config,
    required this.child,
    this.document,
    this.selectionFocusNode,
  });

  final HtmlRenderConfig config;
  final Object? document;
  final FocusNode? selectionFocusNode;
  final Widget child;

  @override
  Widget build(BuildContext context) => HtmlEmailLocalizationsScope(
    strings: config.localizations,
    child: HtmlLinkFocusScope(
      key: document == null ? null : ObjectKey(document!),
      enabled: config.accessibility.keyboardNavigation,
      selectionFocusNode: selectionFocusNode,
      child: HtmlTapTargetBands(
        child: HtmlDocumentSemantics(
          direction: config.effectiveDocumentDirection,
          child: child,
        ),
      ),
    ),
  );
}

/// Keeps the message's reading order independent of the surrounding app.
class HtmlDocumentSemantics extends StatelessWidget {
  const HtmlDocumentSemantics({
    super.key,
    required this.direction,
    required this.child,
  });

  final TextDirection direction;
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    explicitChildNodes: true,
    textDirection: direction,
    child: child,
  );
}
