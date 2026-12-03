import 'package:flutter_test/flutter_test.dart';
import 'probe_util.dart';

void main() {
  testWidgets('lh0', (t) async {
    await pumpHtml(
      t,
      '<p style="line-height:0;margin:0">text</p><p style="margin:0">after</p>',
    );
    print('lh0 ${dump(t, ['text', 'after'])}');
    await pumpHtml(
      t,
      '<div style="line-height:0"><img width=40 height=40></div><p style="margin:0">after</p>',
    );
    print('lh0img ${dump(t, ['after'])}');
    await pumpHtml(
      t,
      '<div style="line-height:0px">a<br>b</div><p style="margin:0">after</p>',
    );
    print('lh0br ${dump(t, ['a', 'b', 'after'])}');
  });
}
