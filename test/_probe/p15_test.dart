import 'package:flutter_test/flutter_test.dart';
import 'probe_util.dart';

void main() {
  testWidgets('li', (t) async {
    for (final x in [
      '<li style="line-height:0"></li>',
      '<li style="line-height:4px"></li>',
      '<li style="line-height:0.25"></li>',
      '<li style="line-height:8px"></li>',
      '<li style="line-height:0"><span></span></li>',
      '<li></li>',
    ]) {
      await pumpHtml(
        t,
        '<div style="font-size:16px;line-height:20px"><ul style="margin:0"><li>Alpha</li>$x<li>Bravo</li></ul></div>',
      );
      print('li $x ${dump(t, ['Alpha', 'Bravo'])}');
    }
  });
}
