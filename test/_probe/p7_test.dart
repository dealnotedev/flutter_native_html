import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'probe_util.dart';

void main() {
  testWidgets('nowrap', (t) async {
    await pumpHtml(
      t,
      '<p style="width:120px;margin:0">aaaa <span style="white-space:nowrap">\$19<sup>99</sup>dd</span></p>',
    );
    print('price ${dump(t, ['aaaa', '\$', '99', 'dd'])}');
    await pumpHtml(
      t,
      '<p style="width:120px;margin:0">aaaa <span style="white-space:nowrap">bb<img width=20 height=10>cc</span></p>',
    );
    print('img ${dump(t, ['aaaa', 'bb', 'cc'])}');
    await pumpHtml(
      t,
      '<p style="width:120px;margin:0">aaaa <nobr>bb<span style="display:inline-block;width:10px;height:10px"></span>cc</nobr></p>',
    );
    print('nobr ${dump(t, ['aaaa', 'bb', 'cc'])}');
    await pumpHtml(
      t,
      '<p style="width:120px;margin:0">aaaaaa <img width=20 height=10><span style="white-space:nowrap">bb</span></p>',
    );
    print('edge ${dump(t, ['aaaa', 'bb'])}');
    await pumpHtml(
      t,
      '<table width=300><tr><td>Run <span style="white-space:nowrap">aaaaaaaaaa <b style="white-space:normal">bbbbbbbbbbb ccc</b> dd</span> x</td></tr></table>',
    );
    final tb = t.renderObjectList<RenderBox>(find.byType(RichText)).first;
    print(
      'minc ${dump(t, ['Run', 'aaa', 'bbb', 'ccc', 'dd', 'x'])} tablew=${t.getSize(find.byType(RichText).first)}',
    );
  });
  testWidgets('opacity', (t) async {
    await pumpHtml(
      t,
      '<p>Before <span style="opacity:0.3">faded <img width=20 height=20> <span style="display:inline-block;background:#f00;width:10px;height:10px"></span></span> after</p>',
    );
    final ops = t
        .renderObjectList<RenderOpacity>(find.byType(Opacity))
        .toList();
    print('opacity count=${ops.length} ${ops.map((o) => o.opacity).toList()}');
  });
}
