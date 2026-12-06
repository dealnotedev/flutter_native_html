import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/widgets.dart';

/// Text handles for a message hosted by a widgets-only Flutter app.
final TextSelectionControls htmlTextSelectionControls =
    _HtmlTextSelectionControls();

/// Displays Flutter's actions for the current text selection.
Widget buildHtmlSelectionMenu(
  BuildContext context,
  SelectableRegionState state,
) {
  if (!state.mounted) return const SizedBox.shrink();
  // The menu lives in the root overlay. Read the locale from the selection
  // region so overrides around a specific reader reach the menu as well.
  final localizations = Localizations.of<WidgetsLocalizations>(
    state.context,
    WidgetsLocalizations,
  );
  final strings = localizations ?? const DefaultWidgetsLocalizations();
  final buttons = <Widget>[];
  for (final item in state.contextMenuButtonItems) {
    final label =
        item.label ??
        switch (item.type) {
          ContextMenuButtonType.copy => strings.copyButtonLabel,
          ContextMenuButtonType.selectAll => strings.selectAllButtonLabel,
          ContextMenuButtonType.share => strings.shareButtonLabel,
          _ => null,
        };
    final onPressed = item.onPressed;
    if (label != null && onPressed != null) {
      buttons.add(_SelectionMenuButton(label: label, onPressed: onPressed));
    }
  }
  if (buttons.isEmpty) return const SizedBox.shrink();

  final dark = MediaQuery.maybePlatformBrightnessOf(context) == Brightness.dark;
  final foreground = dark ? const Color(0xfff5f5f5) : const Color(0xff171717);
  final background = dark ? const Color(0xff292929) : const Color(0xffffffff);
  final padding =
      (MediaQuery.maybePaddingOf(context) ?? EdgeInsets.zero) +
      const EdgeInsets.all(8);
  final anchors = state.contextMenuAnchors;
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  final overlayBox = overlay?.context.findRenderObject();
  Offset localAnchor(Offset point) =>
      (overlayBox is RenderBox ? overlayBox.globalToLocal(point) : point) -
      padding.topLeft;
  final secondary = anchors.secondaryAnchor;

  return Padding(
    padding: padding,
    child: CustomSingleChildLayout(
      delegate: _SelectionMenuLayout(
        primary: localAnchor(anchors.primaryAnchor),
        secondary: secondary == null ? null : localAnchor(secondary),
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: background,
          border: Border.all(color: foreground.withValues(alpha: 0.35)),
          borderRadius: BorderRadius.circular(8),
          boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 6)],
        ),
        child: Semantics(
          localeForSubtree: Localizations.maybeLocaleOf(state.context),
          child: Directionality(
            textDirection:
                localizations?.textDirection ??
                Directionality.maybeOf(context) ??
                TextDirection.ltr,
            child: DefaultTextStyle(
              style: TextStyle(color: foreground, fontSize: 14),
              child: SingleChildScrollView(
                primary: false,
                child: Wrap(children: buttons),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _HtmlTextSelectionControls extends TextSelectionControls
    with TextSelectionHandleControls {
  static const _handleSize = Size(18, 20);

  bool get _usesTouchHandles => switch (defaultTargetPlatform) {
    TargetPlatform.android ||
    TargetPlatform.iOS ||
    TargetPlatform.fuchsia => true,
    _ => false,
  };

  @override
  Size getHandleSize(double textLineHeight) =>
      _usesTouchHandles ? _handleSize : Size.zero;

  @override
  Offset getHandleAnchor(TextSelectionHandleType type, double textLineHeight) =>
      Offset(getHandleSize(textLineHeight).width / 2, 0);

  @override
  Widget buildHandle(
    BuildContext context,
    TextSelectionHandleType type,
    double textLineHeight, [
    VoidCallback? onTap,
  ]) {
    if (!_usesTouchHandles) return const SizedBox.shrink();
    final color =
        DefaultSelectionStyle.of(
          context,
        ).selectionColor?.withValues(alpha: 1) ??
        const Color(0xff2563eb);
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: SizedBox.fromSize(
        size: _handleSize,
        child: Column(
          children: [
            ColoredBox(
              color: color,
              child: const SizedBox(width: 2, height: 6),
            ),
            DecoratedBox(
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              child: const SizedBox.square(dimension: 14),
            ),
          ],
        ),
      ),
    );
  }
}

class _SelectionMenuLayout extends SingleChildLayoutDelegate {
  const _SelectionMenuLayout({required this.primary, this.secondary});

  final Offset primary;
  final Offset? secondary;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      constraints.loosen();

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final below = secondary;
    final anchor = below == null
        ? primary
        : primary.dy >= childSize.height + 8
        ? primary - Offset(childSize.width / 2, childSize.height + 8)
        : below + Offset(-childSize.width / 2, 8);
    return Offset(
      anchor.dx.clamp(0, size.width - childSize.width),
      anchor.dy.clamp(0, size.height - childSize.height),
    );
  }

  @override
  bool shouldRelayout(_SelectionMenuLayout oldDelegate) =>
      primary != oldDelegate.primary || secondary != oldDelegate.secondary;
}

class _SelectionMenuButton extends StatelessWidget {
  const _SelectionMenuButton({required this.label, required this.onPressed});

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    // Keep input focus in the region. Losing it clears the current selection.
    child: MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onPressed,
        behavior: HitTestBehavior.opaque,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Align(
              alignment: Alignment.center,
              widthFactor: 1,
              heightFactor: 1,
              child: Text(label),
            ),
          ),
        ),
      ),
    ),
  );
}
