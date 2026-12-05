import 'package:flutter/widgets.dart';

import '../config/html_email_localizations.dart';
import '../config/html_render_config.dart';
import '../widget/zoom/zoom_semantics.dart';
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
    this.viewportBuilder,
  });

  final HtmlRenderConfig config;
  final Object? document;
  final FocusNode? selectionFocusNode;
  final Widget Function(Widget document)? viewportBuilder;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final content = HtmlTapTargetBands(
      child: HtmlDocumentSemantics(
        direction: config.effectiveDocumentDirection,
        child: child,
      ),
    );
    return HtmlEmailLocalizationsScope(
      strings: config.localizations,
      child: HtmlLinkFocusScope(
        key: document == null ? null : ObjectKey(document!),
        enabled: config.accessibility.keyboardNavigation,
        selectionFocusNode: selectionFocusNode,
        child: viewportBuilder?.call(content) ?? content,
      ),
    );
  }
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
  Widget build(BuildContext context) {
    final zoom = HtmlZoomSemanticsScope.maybeOf(context);
    return Semantics(
      container: true,
      explicitChildNodes: true,
      textDirection: direction,
      label: zoom?.label,
      value: zoom?.value,
      increasedValue: zoom?.increasedValue,
      decreasedValue: zoom?.decreasedValue,
      onIncrease: zoom?.increase,
      onDecrease: zoom?.decrease,
      onScrollLeft: zoom?.scrollLeft,
      onScrollRight: zoom?.scrollRight,
      child: child,
    );
  }
}
