import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'probe_util.dart';

void main() {
  final cases = {
    'imgrow':
        '<div style="text-align:center"><div style="display:inline-block"><img width=32 height=32></div> <div style="display:inline-block"><img width=32 height=32></div></div><p style="margin:0">after</p>',
    'goimg':
        '<p style="margin:0">x<span style="display:inline-block">Go <img width=20 height=20></span></p><p style="margin:0">after</p>',
    'goib':
        '<p style="margin:0">x<span style="display:inline-block">Go<span style="display:inline-block;width:10px;height:30px"></span></span></p><p style="margin:0">after</p>',
    'emc':
        '<p style="margin:0">x<span style="display:inline-block">Emc<sup>2</sup></span></p><p style="margin:0">after</p>',
    'suplh0':
        '<p style="margin:0">x<sup style="line-height:0">2</sup></p><p style="margin:0">after</p>',
    'plain': '<p style="margin:0">x2</p><p style="margin:0">after</p>',
    'cols':
        '<div style="max-width:600px"><div style="display:inline-block;max-width:280px;width:100%;vertical-align:top"><p style="margin:0">Alpha</p></div><div style="display:inline-block;max-width:280px;width:100%;vertical-align:top"><p style="margin:0">Bravo</p></div></div><p style="margin:0">Charlie</p>',
  };
  for (final e in cases.entries) {
    testWidgets(e.key, (t) async {
      await pumpHtml(t, e.value);
      debugPrint(
        '${e.key}: ${dump(t, ['x', 'Go', 'Emc', '2', 'after', 'Alpha', 'Bravo', 'Charlie'])}',
      );
    });
  }
}
