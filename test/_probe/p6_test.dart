import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'probe_util.dart';

void main() {
  testWidgets('indent', (t) async {
    await pumpHtml(
      t,
      '<p style="text-indent:30px;margin:0">x<sup>2</sup>y</p>',
    );
    print('supind ${dump(t, ['x', '2', 'y'])}');
    await pumpHtml(
      t,
      '<p style="text-indent:30px;margin:0">x<span style="vertical-align:4px">2</span>y</p>',
    );
    print('vaind ${dump(t, ['x', '2', 'y'])}');
    await pumpHtml(
      t,
      '<div style="text-indent:30px"><table><tr><td>cell</td></tr></table></div>',
    );
    print('tblind ${dump(t, ['cell'])}');
    await pumpHtml(
      t,
      '<p style="margin:0 0 0 48px;text-indent:-24px">&middot;&nbsp;&nbsp;Item text<sup>1</sup> and more words that wrap here</p>',
      width: 300,
    );
    print('hang ${dump(t, ['·', 'Item', '1', 'wrap'])}');
    await pumpHtml(
      t,
      '<p style="margin:0 0 0 48px;text-indent:-24px">&middot;&nbsp;&nbsp;Item <span style="background:#eee;padding:0 2px">code</span> and more words that wrap here</p>',
      width: 300,
    );
    print('hangpad ${dump(t, ['·', 'Item', 'code', 'wrap'])}');
    await pumpHtml(
      t,
      '<p style="margin:0;text-indent:-24px;padding-left:24px">aaaaaaaaaaaaaaaa bb cc</p>',
      width: 324,
    );
    print('wrapw ${dump(t, ['aaa', 'bb', 'cc'])}');
    await pumpHtml(
      t,
      '<p dir="rtl" style="margin:0 48px 0 0;text-indent:-24px">אב גד abc</p>',
      width: 300,
    );
    print('rtl ${dump(t, ['א', 'abc'])}');
  });
  testWidgets('selection', (t) async {
    await pumpHtml(
      t,
      '<p style="margin-left:48px;text-indent:-24px">Item one two</p>',
    );
    final state = t.state<SelectableRegionState>(find.byType(SelectableRegion));
    state.selectAll();
    await t.pump();
    await t.pump();
    print('sel ok ${t.takeException()}');
  });
}
