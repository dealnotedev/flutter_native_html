import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Supplies the text cursor when the hit path reaches a selectable glyph.
class HtmlTextCursorRegion extends SingleChildRenderObjectWidget {
  const HtmlTextCursorRegion({super.key, required super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderTextCursor();
}

class _RenderTextCursor extends RenderProxyBox {
  static const _annotation = _TextCursorAnnotation();

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    final before = result.path.length;
    final hit = super.hitTestChildren(result, position: position);
    if (!hit) return false;
    var hitSpan = false;
    for (final entry in result.path.skip(before)) {
      final target = entry.target;
      if (target is RenderParagraph && target.registrar != null && hitSpan) {
        result.add(HitTestEntry(_annotation));
        break;
      }
      hitSpan = target is InlineSpan;
    }
    return true;
  }
}

class _TextCursorAnnotation extends MouseTrackerAnnotation
    implements HitTestTarget {
  const _TextCursorAnnotation() : super(cursor: SystemMouseCursors.text);

  @override
  void handleEvent(PointerEvent event, HitTestEntry entry) {}
}
