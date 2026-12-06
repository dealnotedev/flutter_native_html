import 'package:flutter/rendering.dart' show SelectedContent;
import 'package:flutter/widgets.dart';

import 'html_selection_controls.dart';

/// The selection region shared by the box and self-scrolling views.
class HtmlSelectionHost {
  final _key = GlobalKey<SelectableRegionState>();

  SelectableRegionState? get region => _key.currentState;

  Widget build({
    required FocusNode focusNode,
    required SelectableRegionContextMenuBuilder? contextMenuBuilder,
    required ValueChanged<SelectedContent?>? onSelectionChanged,
    required Color? selectionColor,
    required TextSelectionControls? selectionControls,
    required Widget child,
  }) {
    final region = SelectableRegion(
      key: _key,
      focusNode: focusNode,
      selectionControls: selectionControls ?? htmlTextSelectionControls,
      contextMenuBuilder: contextMenuBuilder ?? buildHtmlSelectionMenu,
      onSelectionChanged: onSelectionChanged,
      child: child,
    );
    return selectionColor == null
        ? region
        : DefaultSelectionStyle.merge(
            selectionColor: selectionColor,
            child: region,
          );
  }
}
