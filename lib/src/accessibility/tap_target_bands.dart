import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../rendering/link_gestures.dart';
import '../widget/html_ink_overflow.dart';
import 'document_order.dart';
import 'link_focus.dart';

/// Adds the bands of the default quote toggles to the message's hit test.
class HtmlTapTargetBands extends StatefulWidget {
  const HtmlTapTargetBands({super.key, required this.child});

  final Widget child;

  /// Whether the normal route reached an interactive target.
  static bool hasTapAction(Iterable<HitTestEntry> path) => path.any((entry) {
    final target = entry.target;
    return target is RenderHtmlLinkHitArea ||
        target is _RenderTapTargetBand ||
        (target is TextSpan && target.recognizer != null) ||
        (target is RenderSemanticsGestureHandler && target.onTap != null);
  });
  @override
  State<HtmlTapTargetBands> createState() => _HtmlTapTargetBandsState();
}

class _HtmlTapTargetBandsState extends State<HtmlTapTargetBands> {
  final _targets = <_RenderTapTargetBand>{};

  @override
  Widget build(BuildContext context) => _BandScope(
    targets: _targets,
    child: _BandHost(targets: _targets, child: widget.child),
  );
}

class _BandScope extends InheritedWidget {
  const _BandScope({required this.targets, required super.child});

  final Set<_RenderTapTargetBand> targets;

  @override
  bool updateShouldNotify(_BandScope oldWidget) => oldWidget.targets != targets;
}

class _BandHost extends SingleChildRenderObjectWidget {
  const _BandHost({required this.targets, required super.child});

  final Set<_RenderTapTargetBand> targets;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderBandHost(targets);
}

class _RenderBandHost extends RenderProxyBox {
  _RenderBandHost(this.targets);

  final Set<_RenderTapTargetBand> targets;

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (targets.isEmpty || !size.contains(position)) {
      return super.hitTest(result, position: position);
    }
    final candidates = <(_RenderTapTargetBand, Matrix4)>[];
    for (final target in targets) {
      if (!target.attached || !target.hasSize) continue;
      final transform = target.getTransformTo(this);
      final local = MatrixUtils.inverseTransformRect(
        transform,
        Rect.fromLTWH(position.dx, position.dy, 0, 0),
      ).topLeft;
      if (!target.size.contains(local) &&
          target.semanticBounds.contains(local)) {
        candidates.add((target, transform));
      }
    }
    if (candidates.isEmpty) return super.hitTest(result, position: position);
    final original = BoxHitTestResult();
    super.hitTest(original, position: position);
    if (HtmlTapTargetBands.hasTapAction(original.path)) {
      return super.hitTest(result, position: position);
    }
    candidates.sort(
      (a, b) =>
          compareDocumentPositions(a.$1.order ?? (0, 0), b.$1.order ?? (0, 0)),
    );
    for (final (target, transform) in candidates.reversed) {
      if (result.addWithPaintTransform(
        transform: transform,
        position: position,
        hitTest: (result, local) => target.hitTestBand(result, local),
      )) {
        result.add(BoxHitTestEntry(this, position));
        return true;
      }
    }
    return super.hitTest(result, position: position);
  }
}

/// Semantics of a 48 px toggle inside its 32 px layout box.
class HtmlTapTargetBand extends Semantics {
  HtmlTapTargetBand({
    super.key,
    required super.label,
    required super.expanded,
    required super.onTap,
    super.onExpand,
    super.onCollapse,
    required super.child,
    required this.registerBand,
    this.order,
  }) : super(container: true, button: true);

  final bool registerBand;
  final HtmlDocumentPosition? order;

  Set<_RenderTapTargetBand>? _targets(BuildContext context) => registerBand
      ? context.dependOnInheritedWidgetOfExactType<_BandScope>()?.targets
      : null;

  @override
  RenderSemanticsAnnotations createRenderObject(BuildContext context) =>
      _RenderTapTargetBand(
        properties: properties,
        textDirection: Directionality.maybeOf(context),
        targets: _targets(context),
        order: order,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    RenderSemanticsAnnotations renderObject,
  ) {
    super.updateRenderObject(context, renderObject);
    (renderObject as _RenderTapTargetBand)
      ..targets = _targets(context)
      ..order = order;
  }
}

class _RenderTapTargetBand extends RenderSemanticsAnnotations
    implements HtmlInkOverflow {
  _RenderTapTargetBand({
    required super.properties,
    required super.textDirection,
    required this._targets,
    this.order,
  }) : super(container: true);

  Set<_RenderTapTargetBand>? _targets;
  HtmlDocumentPosition? order;
  RenderHtmlInkOverflowScope? _ink;

  @override
  Rect? get inkOverflowRect => hasSize ? semanticBounds : null;

  set targets(Set<_RenderTapTargetBand>? value) {
    if (identical(value, _targets)) return;
    if (attached) _targets?.remove(this);
    _targets = value;
    if (attached) _targets?.add(this);
  }

  @override
  Rect get semanticBounds => Rect.fromLTWH(0, -8, size.width, size.height + 16);

  bool hitTestBand(BoxHitTestResult result, Offset position) {
    if (!semanticBounds.contains(position)) return false;
    return hitTest(
      result,
      position: Offset(position.dx, position.dy.clamp(0.0, size.height - 0.01)),
    );
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _targets?.add(this);
    _ink = RenderHtmlInkOverflowScope.of(this)
      ?..register(this, hitTestInk: hitTestBand);
  }

  @override
  void detach() {
    _targets?.remove(this);
    _ink?.unregister(this);
    _ink = null;
    super.detach();
  }
}
