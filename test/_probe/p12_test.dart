import 'package:flutter_test/flutter_test.dart';
import 'probe_util.dart';

void main() {
  testWidgets('clear', (t) async {
    await pumpHtml(
      t,
      '<div style="float:left;width:100px;height:60px"></div><p style="margin:10px 0;clear:left">Alpha</p>',
    );
    print('clear1 ${dump(t, ['Alpha'])}');
    await pumpHtml(
      t,
      '<div style="float:left;width:100px;height:30px"></div><p style="margin:50px 0 0;clear:left">Alpha</p>',
    );
    print('clear2 ${dump(t, ['Alpha'])}');
    await pumpHtml(
      t,
      'Alpha<div style="float:left;width:100px;height:60px"></div><div style="clear:both;margin-top:20px">Bravo</div>',
    );
    print('clear3 ${dump(t, ['Alpha', 'Bravo'])}');
  });
}
