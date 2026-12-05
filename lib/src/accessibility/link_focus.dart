import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../rendering/link_gestures.dart';
import 'document_order.dart';

/// Supplies document-ordered focus without introducing a render object.
class HtmlLinkFocusScope extends StatefulWidget {
  const HtmlLinkFocusScope({
    super.key,
    required this.child,
    required this.enabled,
    this.onEdge,
    this.selectionFocusNode,
  });

  final Widget child;
  final bool enabled;
  final FocusNode? selectionFocusNode;
  final Future<bool> Function(TraversalDirection direction)? onEdge;

  static HtmlLinkFocusRegistry? of(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<_LinkFocusInherited>()
      ?.registry;

  @override
  State<HtmlLinkFocusScope> createState() => _HtmlLinkFocusScopeState();
}

class _HtmlLinkFocusScopeState extends State<HtmlLinkFocusScope> {
  final _registry = HtmlLinkFocusRegistry();
  late final _policy = HtmlDocumentTraversalPolicy(
    edge: () => widget.onEdge,
    selectionFocusNode: () => widget.selectionFocusNode,
  );

  @override
  void dispose() {
    _registry.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    return FocusTraversalGroup(
      policy: _policy,
      child: _LinkFocusInherited(registry: _registry, child: widget.child),
    );
  }
}

class _LinkFocusInherited extends InheritedWidget {
  const _LinkFocusInherited({required this.registry, required super.child});

  final HtmlLinkFocusRegistry registry;

  @override
  bool updateShouldNotify(_LinkFocusInherited oldWidget) =>
      oldWidget.registry != registry;
}

/// Orders renderer stops by their source position while retaining reading
/// order for the host's custom controls.
class HtmlDocumentTraversalPolicy extends ReadingOrderTraversalPolicy {
  HtmlDocumentTraversalPolicy({this.edge, this.selectionFocusNode});

  final Future<bool> Function(TraversalDirection direction)? Function()? edge;
  final FocusNode? Function()? selectionFocusNode;

  HtmlDocumentPosition? _position(FocusNode node) {
    if (node is HtmlLinkFocusNode) return node.order;
    final context = node.context;
    if (context == null) return null;
    final order = FocusTraversalOrder.maybeOf(context);
    return order is HtmlDocumentFocusOrder ? order.position : null;
  }

  @override
  Iterable<FocusNode> sortDescendants(
    Iterable<FocusNode> descendants,
    FocusNode currentNode,
  ) {
    final boundaries = descendants.whereType<HtmlDocumentBoundaryFocusNode>();
    final readingOrder = super
        .sortDescendants(
          descendants.where((node) => node is! HtmlDocumentBoundaryFocusNode),
          currentNode,
        )
        .toList();
    final selection = selectionFocusNode?.call();
    if (selection != currentNode &&
        readingOrder.any((node) => node is HtmlLinkFocusNode)) {
      // Text selection still receives pointer focus and keyboard selection
      // commands. With links, Tab enters at the first message control.
      readingOrder.remove(selection);
    }
    final documentOrder =
        readingOrder.where((node) => _position(node) != null).toList()..sort(
          (a, b) => compareDocumentPositions(_position(a)!, _position(b)!),
        );
    var index = 0;
    return [
      ...boundaries.where((node) => node.leading),
      for (final node in readingOrder)
        _position(node) == null ? node : documentOrder[index++],
      ...boundaries.where((node) => !node.leading),
    ];
  }

  @override
  bool next(FocusNode currentNode) => _advance(currentNode, true);

  @override
  bool previous(FocusNode currentNode) => _advance(currentNode, false);

  bool _advance(FocusNode node, bool forward) {
    final callback = edge?.call();
    if (callback != null) {
      final descendants = node.enclosingScope?.traversalDescendants;
      final group = node.context == null
          ? null
          : FocusTraversalGroup.maybeOf(node.context!);
      if (descendants != null && group != null) {
        final memberNodes = descendants.where((candidate) {
          final context = candidate.context;
          return context != null &&
              identical(FocusTraversalGroup.maybeOf(context), group);
        });
        final sorted = sortDescendants(memberNodes, node);
        final edge = forward ? sorted.lastOrNull : sorted.firstOrNull;
        if (identical(edge, node)) {
          callback(
            forward ? TraversalDirection.right : TraversalDirection.left,
          ).then((handled) {
            if (handled || !node.hasFocus) return;
            if (forward) {
              super.next(node);
            } else {
              super.previous(node);
            }
          });
          return true;
        }
      }
    }
    return forward ? super.next(node) : super.previous(node);
  }
}

/// A non-semantic entry point for a document whose first or last control
/// has not yet been laid out.
class HtmlDocumentBoundaryFocusNode extends FocusNode {
  HtmlDocumentBoundaryFocusNode({required this.leading})
    : super(skipTraversal: true, debugLabel: 'HTML message traversal entry');

  final bool leading;
}

int compareDocumentPositions(HtmlDocumentPosition a, HtmlDocumentPosition b) {
  final nodes = a.$1.compareTo(b.$1);
  return nodes == 0 ? a.$2.compareTo(b.$2) : nodes;
}

/// Documents positions of non-link controls such as quote toggles.
class HtmlDocumentFocusOrder extends FocusOrder {
  const HtmlDocumentFocusOrder(this.position);

  final HtmlDocumentPosition position;

  @override
  int doCompare(covariant HtmlDocumentFocusOrder other) =>
      compareDocumentPositions(position, other.position);
}

typedef HtmlLinkFocusRect = Rect? Function();
typedef HtmlRevealLinkFocus = void Function();

/// Connects every mounted fragment of a link to one focus node.
class HtmlLinkFocusRegistry {
  final _nodes = <Object, HtmlLinkFocusNode>{};

  HtmlLinkFocusNode? register(
    HtmlLinkTarget target,
    BuildContext context, {
    required HtmlLinkFocusRect rect,
    required HtmlRevealLinkFocus reveal,
    required VoidCallback onChanged,
  }) {
    if (!target.hasTap && !target.hasSecondaryTap) return null;
    final key = target.order ?? target;
    final node = _nodes.putIfAbsent(key, () => HtmlLinkFocusNode(target.order));
    node._fragments[onChanged] = (
      target: target,
      context: context,
      parent:
          Focus.maybeOf(context, scopeOk: true, createDependency: false) ??
          FocusManager.instance.rootScope,
      rect: rect,
      reveal: reveal,
    );
    node.addListener(onChanged);
    node._attach();
    return node;
  }

  void unregister(HtmlLinkFocusNode node, VoidCallback onChanged) {
    node.removeListener(onChanged);
    final key = node._fragments.remove(onChanged)?.target;
    if (node._fragments.isNotEmpty) {
      node._attach();
      return;
    }
    // Widgets replaced in the same build can register before this callback
    // runs. Keeping the node until then preserves focus across reflow.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (node._fragments.isNotEmpty || key == null) return;
      if (_nodes.remove(node.order ?? key) == node) node.dispose();
    });
  }

  void dispose() {
    for (final node in _nodes.values) {
      node.dispose();
    }
    _nodes.clear();
  }
}

typedef _FocusFragment = ({
  HtmlLinkTarget target,
  BuildContext context,
  FocusNode parent,
  HtmlLinkFocusRect rect,
  HtmlRevealLinkFocus reveal,
});

class HtmlLinkFocusNode extends FocusNode {
  HtmlLinkFocusNode(this.order) {
    onKeyEvent = _handleKey;
    addListener(_reveal);
  }

  final HtmlDocumentPosition? order;
  final _fragments = <VoidCallback, _FocusFragment>{};
  FocusAttachment? _attachment;

  void _attach() {
    final fragment = _fragments.values.first;
    final current = fragment.context;
    if (context != current) {
      // Attaching restores the node's parent on a replacement fragment.
      // It leaves the node itself and its focus state in place.
      _attachment = attach(current, onKeyEvent: _handleKey);
    }
    _attachment?.reparent(parent: fragment.parent);
  }

  void _reveal() {
    if (hasFocus && _fragments.isNotEmpty) _fragments.values.first.reveal();
  }

  @override
  Rect get rect {
    Rect? result;
    for (final fragment in _fragments.values) {
      final next = fragment.rect();
      if (next != null) result = result?.expandToInclude(next) ?? next;
    }
    return result ?? Rect.zero;
  }

  KeyEventResult _handleKey(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent || _fragments.isEmpty) {
      return KeyEventResult.ignored;
    }
    final target = _fragments.values.first.target;
    final key = event.logicalKey;
    final keyboard = HardwareKeyboard.instance;
    if (keyboard.isControlPressed ||
        keyboard.isMetaPressed ||
        keyboard.isAltPressed) {
      return KeyEventResult.ignored;
    }
    if (target.hasTap &&
        (key == LogicalKeyboardKey.enter ||
            key == LogicalKeyboardKey.numpadEnter ||
            key == LogicalKeyboardKey.space)) {
      target.tap(rect);
      return KeyEventResult.handled;
    }
    if (target.hasSecondaryTap &&
        (key == LogicalKeyboardKey.contextMenu ||
            (key == LogicalKeyboardKey.f10 && keyboard.isShiftPressed))) {
      target.secondaryTap(rect);
      return KeyEventResult.handled;
    }
    // An inline link can be a descendant of SelectableRegion. Its arrows
    // belong to focus traversal while the link has primary focus.
    if (hasPrimaryFocus && !keyboard.isShiftPressed) {
      final direction = switch (key) {
        LogicalKeyboardKey.arrowLeft => TraversalDirection.left,
        LogicalKeyboardKey.arrowRight => TraversalDirection.right,
        LogicalKeyboardKey.arrowUp => TraversalDirection.up,
        LogicalKeyboardKey.arrowDown => TraversalDirection.down,
        _ => null,
      };
      final buildContext = context;
      if (direction != null && buildContext != null) {
        final intent = DirectionalFocusIntent(direction);
        final action = Actions.maybeFind<DirectionalFocusIntent>(buildContext);
        if (action != null && action.isEnabled(intent)) {
          Actions.of(buildContext).invokeAction(action, intent, buildContext);
          return KeyEventResult.handled;
        }
      }
    }
    return KeyEventResult.ignored;
  }
}

/// Paints the keyboard focus indicator used for text and box links.
void paintHtmlFocusRing(Canvas canvas, Rect rect, Color? color) {
  final shape = RRect.fromRectAndRadius(rect, const Radius.circular(2));
  if (color == null) {
    canvas.drawRRect(
      shape,
      Paint()
        ..color = const Color(0xffffffff)
        ..strokeWidth = 4
        ..style = PaintingStyle.stroke,
    );
  }
  canvas.drawRRect(
    shape,
    Paint()
      ..color = color ?? const Color(0xff101010)
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke,
  );
}
