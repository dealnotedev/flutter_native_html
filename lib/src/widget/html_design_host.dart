import 'package:cupertino_ui/cupertino_ui.dart' as cupertino;
// Keep supporting applications using the original SDK design libraries.
// ignore: deprecated_member_use
import 'package:flutter/cupertino.dart' as legacy_cupertino;
// ignore: deprecated_member_use
import 'package:flutter/material.dart' as legacy_material;
import 'package:flutter/rendering.dart' show SelectedContent;
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' as material;

/// The appearance supplied by either generation of Cupertino application.
Brightness? htmlHostBrightness(BuildContext context) =>
    context
        .dependOnInheritedWidgetOfExactType<cupertino.InheritedCupertinoTheme>()
        ?.theme
        .data
        .brightness ??
    context
        .dependOnInheritedWidgetOfExactType<
          legacy_cupertino.InheritedCupertinoTheme
        >()
        ?.theme
        .data
        .brightness ??
    MediaQuery.maybePlatformBrightnessOf(context);

/// Builds selection tools from the same design library as the host app.
class HtmlSelectionHost {
  final _key = GlobalKey<State<StatefulWidget>>();

  SelectableRegionState? get region {
    final state = _key.currentState;
    if (state == null || !state.mounted) return null;
    // The Material wrappers' region is populated during their first build.
    try {
      return switch (state) {
        material.SelectionAreaState() => state.selectableRegion,
        legacy_material.SelectionAreaState() => state.selectableRegion,
        SelectableRegionState() => state,
        _ => null,
      };
    } on TypeError {
      return null;
    }
  }

  Widget build(
    BuildContext context, {
    required FocusNode focusNode,
    required SelectableRegionContextMenuBuilder? contextMenuBuilder,
    required ValueChanged<SelectedContent?>? onSelectionChanged,
    required Color? selectionColor,
    required Widget child,
  }) {
    final Widget result;
    if (Localizations.of<material.MaterialLocalizations>(
          context,
          material.MaterialLocalizations,
        ) !=
        null) {
      result = material.SelectionArea(
        key: _key,
        focusNode: focusNode,
        contextMenuBuilder:
            contextMenuBuilder ??
            (_, state) =>
                material.AdaptiveTextSelectionToolbar.selectableRegion(
                  selectableRegionState: state,
                ),
        onSelectionChanged: onSelectionChanged,
        child: child,
      );
    } else if (Localizations.of<legacy_material.MaterialLocalizations>(
          context,
          legacy_material.MaterialLocalizations,
        ) !=
        null) {
      result = legacy_material.SelectionArea(
        key: _key,
        focusNode: focusNode,
        contextMenuBuilder:
            contextMenuBuilder ??
            (_, state) =>
                legacy_material.AdaptiveTextSelectionToolbar.selectableRegion(
                  selectableRegionState: state,
                ),
        onSelectionChanged: onSelectionChanged,
        child: child,
      );
    } else {
      final controls = _platformControls(context);
      result = SelectableRegion(
        key: _key,
        focusNode: focusNode,
        selectionControls: controls.selectionControls,
        contextMenuBuilder: contextMenuBuilder ?? controls.contextMenuBuilder,
        onSelectionChanged: onSelectionChanged,
        child: child,
      );
    }
    return selectionColor == null
        ? result
        : DefaultSelectionStyle.merge(
            selectionColor: selectionColor,
            child: result,
          );
  }

  ({
    TextSelectionControls selectionControls,
    SelectableRegionContextMenuBuilder? contextMenuBuilder,
  })
  _platformControls(BuildContext context) {
    if (Localizations.of<cupertino.CupertinoLocalizations>(
          context,
          cupertino.CupertinoLocalizations,
        ) !=
        null) {
      return (
        selectionControls: cupertino.cupertinoTextSelectionHandleControls,
        contextMenuBuilder: (_, state) =>
            cupertino.CupertinoAdaptiveTextSelectionToolbar.buttonItems(
              anchors: state.contextMenuAnchors,
              buttonItems: state.contextMenuButtonItems,
            ),
      );
    }
    if (Localizations.of<legacy_cupertino.CupertinoLocalizations>(
          context,
          legacy_cupertino.CupertinoLocalizations,
        ) !=
        null) {
      return (
        selectionControls:
            legacy_cupertino.cupertinoTextSelectionHandleControls,
        contextMenuBuilder: (_, state) =>
            legacy_cupertino.CupertinoAdaptiveTextSelectionToolbar.buttonItems(
              anchors: state.contextMenuAnchors,
              buttonItems: state.contextMenuButtonItems,
            ),
      );
    }
    return (
      selectionControls: emptyTextSelectionControls,
      contextMenuBuilder: null,
    );
  }
}
