import 'package:flutter/foundation.dart' show internal;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart';

import '../accessibility/document_order.dart';
import '../accessibility/tap_target_bands.dart';
import '../analysis/html_message_sections.dart';

/// What a toggle of a folded section shows and does (see
/// `HtmlQuotedTextConfig.toggleBuilder`).
///
/// Value equality over every field except [onToggle], which is always set
/// and compared by presence.
@immutable
class HtmlQuoteToggleInfo {
  /// The toggle of [section].
  const HtmlQuoteToggleInfo({
    required this.section,
    required this.expanded,
    required this.onToggle,
    required this.label,
    required this.textColor,
    required this.backdropColor,
    this.textDirection = TextDirection.ltr,
  });

  /// The folded section: an [HtmlQuotedSection] (quoted history or a
  /// forwarded message) or an [HtmlSignatureSection].
  final HtmlMessageSection section;

  /// Whether the section is shown below the toggle.
  final bool expanded;

  /// Shows or hides the section (through the view's
  /// `HtmlQuotedTextController`).
  final VoidCallback onToggle;

  /// The configured show or hide label for this section's kind and state,
  /// such as `Show quoted text`; the toggle's screen reader name.
  final String label;

  /// The message's computed text colour where the section starts, adapted
  /// to dark mode like the message.
  final Color textColor;

  /// The opaque colour behind the toggle: the background of the section's
  /// parent as painted.
  final Color backdropColor;

  /// The direction of the section's text; the toggle sits on its start
  /// side.
  final TextDirection textDirection;

  /// Whether the section is a signature.
  bool get isSignature => section.kind == HtmlMessageSectionKind.signature;

  @override
  bool operator ==(Object other) =>
      other is HtmlQuoteToggleInfo &&
      other.section == section &&
      other.expanded == expanded &&
      other.label == label &&
      other.textColor == textColor &&
      other.backdropColor == backdropColor &&
      other.textDirection == textDirection;

  @override
  int get hashCode => Object.hash(
    section,
    expanded,
    label,
    textColor,
    backdropColor,
    textDirection,
  );

  @override
  String toString() =>
      'HtmlQuoteToggleInfo(${section.kind.name}, '
      '${expanded ? 'expanded' : 'collapsed'}, "$label")';
}

/// The default toggle of a folded section, after Gmail's "•••": a rounded
/// pill with three dots, kept above the section while it is shown.
///
/// The pill is 36x18 logical pixels (radius 9) with three 3.5px dots, drawn
/// as paths (no font, no Material widget, so it works under `CupertinoApp`
/// and `WidgetsApp`). Its fill is [HtmlQuoteToggleInfo.textColor] at 10%
/// over [HtmlQuoteToggleInfo.backdropColor] (16% while hovered or
/// focused), its dots the text colour at 70%, and its focus ring 2px of the
/// text colour at 50%. It takes a 48x32 hit area at the start of its row,
/// shows a click cursor, is focusable in document order, and toggles on a
/// tap, Enter or Space. A screen reader announces it as a button with its
/// expanded state and [HtmlQuoteToggleInfo.label], such as "Show quoted
/// text, collapsed, button".
///
/// With `HtmlRenderConfig.zoom` and a double-tap scale, a tap waits for the
/// double-tap timeout before it toggles, as link taps do.
///
/// Custom toggles (`HtmlQuotedTextConfig.toggleBuilder`) may wrap or reuse
/// it.
class HtmlQuoteToggle extends StatefulWidget {
  /// The toggle [info] describes.
  const HtmlQuoteToggle(this.info, {super.key})
    : _registerTapBands = false,
      _order = null;

  @internal
  const HtmlQuoteToggle.withTapBands(
    this.info, {
    super.key,
    HtmlDocumentPosition? order,
  }) : _registerTapBands = true,
       _order = order;

  final bool _registerTapBands;
  final HtmlDocumentPosition? _order;

  /// What the toggle shows and does.
  final HtmlQuoteToggleInfo info;

  /// The width of the pill.
  static const double pillWidth = 36;

  /// The height of the pill.
  static const double pillHeight = 18;

  /// The width of the toggle's hit area.
  static const double hitWidth = 48;

  /// The height of the toggle's row.
  static const double rowHeight = 32;

  @override
  State<HtmlQuoteToggle> createState() => _HtmlQuoteToggleState();
}

class _HtmlQuoteToggleState extends State<HtmlQuoteToggle> {
  bool _hovered = false;
  bool _focused = false;

  static const _shortcuts = <ShortcutActivator, Intent>{
    SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
    SingleActivator(LogicalKeyboardKey.numpadEnter): ActivateIntent(),
    SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
  };

  late final Map<Type, Action<Intent>> _actions = {
    ActivateIntent: CallbackAction<ActivateIntent>(
      onInvoke: (_) {
        widget.info.onToggle();
        return null;
      },
    ),
  };

  @override
  Widget build(BuildContext context) {
    final info = widget.info;
    return HtmlTapTargetBand(
      registerBand: widget._registerTapBands,
      order: widget._order,
      expanded: info.expanded,
      label: info.label,
      onTap: info.onToggle,
      onExpand: info.expanded ? null : info.onToggle,
      onCollapse: info.expanded ? info.onToggle : null,
      child: FocusableActionDetector(
        shortcuts: _shortcuts,
        actions: _actions,
        mouseCursor: SystemMouseCursors.click,
        onShowHoverHighlight: (value) => setState(() => _hovered = value),
        onShowFocusHighlight: (value) => setState(() => _focused = value),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: info.onToggle,
          excludeFromSemantics: true,
          child: SizedBox(
            width: HtmlQuoteToggle.hitWidth,
            height: HtmlQuoteToggle.rowHeight,
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: CustomPaint(
                size: const Size(
                  HtmlQuoteToggle.pillWidth,
                  HtmlQuoteToggle.pillHeight,
                ),
                painter: _PillPainter(
                  textColor: info.textColor,
                  backdropColor: info.backdropColor,
                  emphasized: _hovered || _focused,
                  focused: _focused,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Paints the "•••" pill.
class _PillPainter extends CustomPainter {
  _PillPainter({
    required this.textColor,
    required this.backdropColor,
    required this.emphasized,
    required this.focused,
  });

  final Color textColor;
  final Color backdropColor;
  final bool emphasized;
  final bool focused;

  static const double _dotDiameter = 3.5;
  static const double _dotGap = 3.5;

  Color _withOpacity(double opacity) =>
      textColor.withValues(alpha: textColor.a * opacity);

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final pill = RRect.fromRectAndRadius(
      rect,
      Radius.circular(size.height / 2),
    );
    final fill = Color.alphaBlend(
      _withOpacity(emphasized ? 0.16 : 0.10),
      backdropColor,
    );
    canvas.drawRRect(pill, Paint()..color = fill);
    final dots = Path();
    final total = 3 * _dotDiameter + 2 * _dotGap;
    var x = (size.width - total) / 2 + _dotDiameter / 2;
    final y = size.height / 2;
    for (var i = 0; i < 3; i++) {
      dots.addOval(
        Rect.fromCircle(center: Offset(x, y), radius: _dotDiameter / 2),
      );
      x += _dotDiameter + _dotGap;
    }
    canvas.drawPath(dots, Paint()..color = _withOpacity(0.7));
    if (focused) {
      canvas.drawRRect(
        pill.inflate(1),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = _withOpacity(0.5),
      );
    }
  }

  @override
  bool shouldRepaint(_PillPainter oldDelegate) =>
      oldDelegate.textColor != textColor ||
      oldDelegate.backdropColor != backdropColor ||
      oldDelegate.emphasized != emphasized ||
      oldDelegate.focused != focused;
}
