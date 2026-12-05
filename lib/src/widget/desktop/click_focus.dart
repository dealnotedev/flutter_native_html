import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

/// Gives a viewport focus on a primary mouse click without adding a Tab stop.
class HtmlClickFocus extends StatefulWidget {
  const HtmlClickFocus({super.key, required this.child});

  final Widget child;

  @override
  State<HtmlClickFocus> createState() => _HtmlClickFocusState();
}

class _HtmlClickFocusState extends State<HtmlClickFocus> {
  final _focus = FocusNode(debugLabel: 'HTML email viewport');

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
    _focus.dispose();
    super.dispose();
  }
}
