import 'package:flutter/rendering.dart';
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
  });

  final String label;
  final double scale;
  final double? increaseTo;
  final double? decreaseTo;
  final VoidCallback? increase;
  final VoidCallback? decrease;

  String get value => _percent(scale);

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

/// The zoom-only semantics node. The document remains a separate subtree.
class HtmlZoomControl extends StatelessWidget {
  const HtmlZoomControl({
    super.key,
    required this.semantics,
    required this.child,
  });

  final HtmlZoomSemantics semantics;
  final Widget child;

  @override
  Widget build(BuildContext context) => HtmlZoomSemanticsScope(
    semantics: semantics,
    child: Stack(
      fit: StackFit.passthrough,
      children: [
        child,
        Positioned.fill(
          child: Semantics(
            container: true,
            sortKey: const OrdinalSortKey(-1),
            label: semantics.label,
            value: semantics.value,
            increasedValue: semantics.increasedValue,
            decreasedValue: semantics.decreasedValue,
            onIncrease: semantics.increase,
            onDecrease: semantics.decrease,
            child: const SizedBox.expand(),
          ),
        ),
      ],
    ),
  );
}
