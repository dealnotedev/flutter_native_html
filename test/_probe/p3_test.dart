import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('spacing', () {
    void run(
      String name,
      List<InlineSpan> spans,
      int probe, {
      double maxWidth = 1000,
      bool ph = false,
    }) {
      final p = TextPainter(
        text: TextSpan(style: const TextStyle(fontSize: 10), children: spans),
        textDirection: TextDirection.ltr,
      );
      if (ph)
        p.setPlaceholderDimensions(const [
          PlaceholderDimensions(
            size: Size(10, 10),
            alignment: ui.PlaceholderAlignment.bottom,
          ),
        ]);
      p.layout(maxWidth: maxWidth);
      final b = p.getBoxesForSelection(
        TextSelection(baseOffset: probe, extentOffset: probe + 1),
      );
      final all = p.getBoxesForSelection(
        TextSelection(baseOffset: 0, extentOffset: probe + 1),
      );
      debugPrint(
        '$name probe@$probe=${b.first.left},${b.first.top} width=${p.maxIntrinsicWidth} boxes=${all.map((e) => '${e.left}-${e.right}').toList()}',
      );
    }

    const s = TextStyle(letterSpacing: 10);
    run('start2', [
      const TextSpan(text: '⁠'),
      const TextSpan(text: '⁠', style: s),
      const TextSpan(text: 'cd'),
    ], 2);
    run(
      'afterPh',
      [
        const WidgetSpan(child: SizedBox()),
        const TextSpan(text: '⁠', style: s),
        const TextSpan(text: 'cd'),
      ],
      2,
      ph: true,
    );
    run(
      'afterPh2',
      [
        const WidgetSpan(child: SizedBox()),
        const TextSpan(text: '⁠'),
        const TextSpan(text: '⁠', style: s),
        const TextSpan(text: 'cd'),
      ],
      3,
      ph: true,
    );
    run(
      'wrapStart2',
      [
        const TextSpan(text: 'aaaa bbbb '),
        const TextSpan(text: '⁠'),
        const TextSpan(text: '⁠', style: s),
        const TextSpan(text: 'cd'),
      ],
      12,
      maxWidth: 95,
    );
    run(
      'wrapStart1',
      [
        const TextSpan(text: 'aaaa bbbb '),
        const TextSpan(text: '⁠', style: s),
        const TextSpan(text: 'cd'),
      ],
      11,
      maxWidth: 95,
    );
    run('endpad', [
      const TextSpan(text: 'ab'),
      const TextSpan(text: '⁠', style: s),
      const TextSpan(text: ' xy'),
    ], 4);
  });
}
