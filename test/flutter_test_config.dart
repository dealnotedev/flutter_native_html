import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'support/test_bootstrap_stub.dart'
    if (dart.library.io) 'support/test_bootstrap_io.dart';

Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  TestWidgetsFlutterBinding.ensureInitialized();
  await configureHtmlTests();
  await testMain();
}
