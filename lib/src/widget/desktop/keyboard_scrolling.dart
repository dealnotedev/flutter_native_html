import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'click_focus.dart';

/// Makes keyboard scrolling target the vertical viewport inside a message.
class HtmlKeyboardScrolling extends StatelessWidget {
  const HtmlKeyboardScrolling({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final apple = switch (defaultTargetPlatform) {
      TargetPlatform.iOS || TargetPlatform.macOS => true,
      _ => false,
    };
    const next = ScrollIntent(
      direction: AxisDirection.down,
      type: ScrollIncrementType.page,
    );
    const previous = ScrollIntent(
      direction: AxisDirection.up,
      type: ScrollIncrementType.page,
    );
    return Actions(
      actions: {
        ScrollIntent: _MessageScrollAction(context),
        _ScrollEdge: CallbackAction<_ScrollEdge>(
          onInvoke: (intent) {
            final position = _findVerticalViewport(context)?.position;
            if (position != null && _canScroll(position)) {
              _moveToEdge(context, position, intent.end);
            }
            return null;
          },
        ),
      },
      child: Shortcuts(
        shortcuts: {
          const SingleActivator(LogicalKeyboardKey.space): next,
          const SingleActivator(LogicalKeyboardKey.space, shift: true):
              previous,
          const SingleActivator(LogicalKeyboardKey.pageDown): next,
          const SingleActivator(LogicalKeyboardKey.pageUp): previous,
          const SingleActivator(LogicalKeyboardKey.arrowDown):
              const ScrollIntent(direction: AxisDirection.down),
          const SingleActivator(LogicalKeyboardKey.arrowUp): const ScrollIntent(
            direction: AxisDirection.up,
          ),
          for (final control in [false, true]) ...{
            SingleActivator(LogicalKeyboardKey.home, control: control):
                const _ScrollEdge(false),
            SingleActivator(LogicalKeyboardKey.end, control: control):
                const _ScrollEdge(true),
          },
          if (apple) ...{
            const SingleActivator(LogicalKeyboardKey.arrowUp, meta: true):
                const _ScrollEdge(false),
            const SingleActivator(LogicalKeyboardKey.arrowDown, meta: true):
                const _ScrollEdge(true),
          },
        },
        child: HtmlClickFocus(child: child),
      ),
    );
  }
}

class _ScrollEdge extends Intent {
  const _ScrollEdge(this.end);

  final bool end;
}

class _MessageScrollAction extends Action<ScrollIntent> {
  _MessageScrollAction(this.viewportContext);

  final BuildContext viewportContext;

  @override
  bool isEnabled(ScrollIntent intent) =>
      axisDirectionToAxis(intent.direction) == Axis.vertical &&
      _findVerticalViewport(viewportContext) != null;

  @override
  Object? invoke(ScrollIntent intent) {
    final viewport = _findVerticalViewport(viewportContext);
    if (viewport == null || !_canScroll(viewport.position)) return null;
    final position = viewport.position;
    final increment = ScrollAction.getDirectionalIncrement(viewport, intent);
    _moveTo(position, position.pixels + increment);
    return null;
  }
}

ScrollableState? _findVerticalViewport(BuildContext context) {
  ScrollableState? result;
  void visit(Element element) {
    if (result != null) return;
    if (element case StatefulElement(state: final ScrollableState scrollable)) {
      if (axisDirectionToAxis(scrollable.axisDirection) == Axis.vertical) {
        result = scrollable;
        return;
      }
    }
    element.visitChildElements(visit);
  }

  context.visitChildElements(visit);
  return result;
}

bool _canScroll(ScrollPosition position) =>
    position.hasPixels &&
    position.hasContentDimensions &&
    position.physics.shouldAcceptUserOffset(position);

Future<void> _moveTo(ScrollPosition position, double pixels) => position.moveTo(
  pixels,
  duration: const Duration(milliseconds: 100),
  curve: Curves.easeInOut,
);

Future<void> _moveToEdge(
  BuildContext context,
  ScrollPosition position,
  bool end,
) async {
  double edge() => end ? position.maxScrollExtent : position.minScrollExtent;
  final initial = edge();
  await _moveTo(position, initial);
  if (!context.mounted ||
      !identical(_findVerticalViewport(context)?.position, position) ||
      !_canScroll(position)) {
    return;
  }
  // A lazy message may refine its estimated extent during the animation.
  // Correct only if the original target was reached without interruption.
  final updated = edge();
  if ((position.pixels - initial).abs() < 0.5 &&
      (updated - position.pixels).abs() > 0.5) {
    position.jumpTo(updated);
  }
}
