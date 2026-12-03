import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'probe_util.dart';

void main() {
  testWidgets('spacing', (t) async {
    for (final st in [
      'letter-spacing:10%',
      'letter-spacing:1ex',
      'word-spacing:50%',
      'letter-spacing:0.5em',
    ]) {
      await pumpHtml(
        t,
        '<p style="margin:0"><span style="$st">abc</span>|</p><p style="margin:0"><span style="$st">a b</span>|</p>',
      );
      final ps = t
          .renderObjectList<RenderParagraph>(find.byType(RichText))
          .toList();
      print(
        'sp $st ${ps.map((p) => p.getMaxIntrinsicWidth(double.infinity) - 14).toList()}',
      );
    }
  });
}
