import 'package:flutter/widgets.dart';

/// Values and actions for an optional adjustable zoom control.
class HtmlZoomSemantics {
  const HtmlZoomSemantics({
    required this.label,
    required this.scale,
    this.increaseTo,
    this.decreaseTo,
    this.increase,
    this.decrease,
    this.scrollLeft,
    this.scrollRight,
  });

  final String? label;
  final double scale;
  final double? increaseTo;
  final double? decreaseTo;
  final VoidCallback? increase;
  final VoidCallback? decrease;
  final VoidCallback? scrollLeft;
  final VoidCallback? scrollRight;

  String? get value => label == null ? null : _percent(scale);

  String? get increasedValue =>
      increaseTo == null ? null : _percent(increaseTo!);

  String? get decreasedValue =>
      decreaseTo == null ? null : _percent(decreaseTo!);

  String _percent(double scale) => '${(scale * 100).round()}%';
}

/// Makes the current zoom semantics available to the document container.
class HtmlZoomSemanticsScope extends InheritedWidget {
  const HtmlZoomSemanticsScope({
    super.key,
    required this.semantics,
    required super.child,
  });

  final HtmlZoomSemantics semantics;

  static HtmlZoomSemantics? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<HtmlZoomSemanticsScope>()
      ?.semantics;

  @override
  bool updateShouldNotify(HtmlZoomSemanticsScope oldWidget) =>
      oldWidget.semantics != semantics;
}
