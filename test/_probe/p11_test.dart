import 'package:flutter_test/flutter_test.dart';
import 'probe_util.dart';

void main() {
  testWidgets('tabs', (t) async {
    await pumpHtml(
      t,
      '<div style="white-space:pre-wrap;width:200px">aaaaaaaaaaaa bb\tc</div>',
    );
    print('tab ${dump(t, ['aaa', 'bb', 'c'])}');
    await pumpHtml(
      t,
      '<div style="white-space:pre-wrap;width:200px">a\tb\nc\td</div>',
    );
    print('tab2 ${dump(t, ['a', 'b', 'c', 'd'])}');
  });
}
