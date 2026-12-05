import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../desktop/click_focus.dart';

/// A discrete zoom action.
enum HtmlZoomStep {
  /// Enlarge the message by one stop.
  zoomIn,

  /// Shrink the message by one stop.
  zoomOut,

  /// Return to the first stop.
  reset,
}

/// Binds a host shortcut to the zoom controls of a focused message.
@immutable
class HtmlZoomIntent extends Intent {
  /// Requests the given zoom [step].
  const HtmlZoomIntent(this.step);

  /// The requested action.
  final HtmlZoomStep step;

  @override
  bool operator ==(Object other) =>
      other is HtmlZoomIntent && other.step == step;

  @override
  int get hashCode => step.hashCode;
}

/// Adds zoom and pan actions while preserving descendant focus traversal.
class HtmlZoomKeyboard extends StatefulWidget {
  const HtmlZoomKeyboard({
    super.key,
    required this.keyboardZoom,
    required this.zoom,
    required this.canPan,
    required this.pan,
    this.sliverFocusNode,
    required this.child,
  });

  final bool keyboardZoom;
  final void Function(HtmlZoomStep) zoom;
  final bool Function(double) canPan;
  final void Function(double) pan;
  final FocusNode? sliverFocusNode;
  final Widget child;

  @override
  State<HtmlZoomKeyboard> createState() => _HtmlZoomKeyboardState();
}

class _HtmlZoomKeyboardState extends State<HtmlZoomKeyboard> {
  final _ownedFocus = FocusNode(debugLabel: 'HTML zoom viewport');
  FocusNode get _viewport => widget.sliverFocusNode ?? _ownedFocus;

  @override
  void dispose() {
    _ownedFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final apple = switch (defaultTargetPlatform) {
      TargetPlatform.macOS || TargetPlatform.iOS => true,
      _ => false,
    };
    return Actions(
      actions: {
        HtmlZoomIntent: CallbackAction<HtmlZoomIntent>(
          onInvoke: (intent) => widget.zoom(intent.step),
        ),
        _PanIntent: _PanAction(
          (dx) => _viewport.hasPrimaryFocus && widget.canPan(dx),
          widget.pan,
        ),
      },
      child: Shortcuts(
        includeSemantics: widget.sliverFocusNode == null,
        shortcuts: {
          if (widget.keyboardZoom) ...{
            for (final key in [
              LogicalKeyboardKey.equal,
              LogicalKeyboardKey.add,
              LogicalKeyboardKey.numpadAdd,
            ])
              SingleActivator(key, control: !apple, meta: apple):
                  const HtmlZoomIntent(HtmlZoomStep.zoomIn),
            SingleActivator(
              LogicalKeyboardKey.equal,
              control: !apple,
              meta: apple,
              shift: true,
            ): const HtmlZoomIntent(
              HtmlZoomStep.zoomIn,
            ),
            for (final key in [
              LogicalKeyboardKey.minus,
              LogicalKeyboardKey.numpadSubtract,
            ])
              SingleActivator(key, control: !apple, meta: apple):
                  const HtmlZoomIntent(HtmlZoomStep.zoomOut),
            for (final key in [
              LogicalKeyboardKey.digit0,
              LogicalKeyboardKey.numpad0,
            ])
              SingleActivator(
                key,
                control: !apple,
                meta: apple,
                includeRepeats: false,
              ): const HtmlZoomIntent(
                HtmlZoomStep.reset,
              ),
          },
          const SingleActivator(LogicalKeyboardKey.arrowLeft): const _PanIntent(
            50,
          ),
          const SingleActivator(LogicalKeyboardKey.arrowRight):
              const _PanIntent(-50),
        },
        child: widget.sliverFocusNode == null
            ? HtmlClickFocus(focusNode: _viewport, child: widget.child)
            : Focus(
                focusNode: _viewport,
                skipTraversal: true,
                includeSemantics: false,
                child: widget.child,
              ),
      ),
    );
  }
}

class _PanIntent extends Intent {
  const _PanIntent(this.dx);
  final double dx;
}

class _PanAction extends Action<_PanIntent> {
  _PanAction(this.canPan, this.pan);

  final bool Function(double) canPan;
  final void Function(double) pan;

  @override
  bool isEnabled(_PanIntent intent) => canPan(intent.dx);

  @override
  Object? invoke(_PanIntent intent) {
    pan(intent.dx);
    return null;
  }
}
