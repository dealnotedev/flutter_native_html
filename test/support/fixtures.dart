import 'dart:io';

String readFixture(String path) =>
    File('test/fixtures/$path').readAsStringSync().replaceAll('\r\n', '\n');

String readSyntheticFixture(String name, {String host = 'img.example.test'}) =>
    readFixture('synthetic/$name').replaceAll('{{host}}', host);

List<String> syntheticFixtures() =>
    Directory('test/fixtures/synthetic')
        .listSync()
        .whereType<File>()
        .map((file) => file.uri.pathSegments.last)
        .where((name) => name.endsWith('.html'))
        .toList()
      ..sort();
