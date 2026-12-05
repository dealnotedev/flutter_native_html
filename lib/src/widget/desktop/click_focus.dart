import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

/// Gives a viewport focus on a primary mouse click without adding a Tab stop.
class HtmlClickFocus extends StatefulWidget {
  const HtmlClickFocus({super.key, required this.child, this.focusNode});

  final Widget child;
  final FocusNode? focusNode;

  @override
  State<HtmlClickFocus> createState() => _HtmlClickFocusState();
}

class _HtmlClickFocusState extends State<HtmlClickFocus> {
  final _ownFocus = FocusNode(debugLabel: 'HTML email viewport');
  FocusNode get _focus => widget.focusNode ?? _ownFocus;

  @override
  Widget build(BuildContext context) => Focus(
    focusNode: _focus,
    skipTraversal: true,
    includeSemantics: false,
    child: Listener(
      onPointerDown: (event) {
        if (event.kind == PointerDeviceKind.mouse &&
            event.buttons == kPrimaryMouseButton &&
            !_focus.hasFocus) {
          _focus.requestFocus();
        }
      },
      child: widget.child,
    ),
  );

  @override
  void dispose() {
    _ownFocus.dispose();
    super.dispose();
  }
}
