import 'dart:convert';
import 'dart:io';

Future<void> main(List<String> args) async {
  try {
    if (args.length != 4 || args[0] != '--lcov' || args[2] != '--config') {
      throw const FormatException(
        'Usage: coverage_gate.dart --lcov <file> --config <file>',
      );
    }
    final config = jsonDecode(await File(args[3]).readAsString());
    if (config is! Map || config['paths'] is! Map) {
      throw const FormatException('Expected total and paths coverage floors');
    }
    final floors = <String, num>{'': _floor(config['total'])};
    final paths = config['paths'] as Map;
    for (final entry in paths.entries) {
      final key = entry.key;
      if (key is! String || !key.startsWith('lib/') || !key.endsWith('/')) {
        throw FormatException('Invalid coverage prefix: $key');
      }
      floors[key] = _floor(entry.value);
    }

    final sources = await _readLcov(File(args[1]));
    final table = StringBuffer()
      ..writeln('| Dart files | Covered lines | Coverage | Floor |')
      ..writeln('| --- | ---: | ---: | ---: |');
    for (final entry in floors.entries) {
      final prefix = entry.key.isEmpty ? 'lib/' : entry.key;
      var covered = 0;
      var total = 0;
      for (final source in sources.entries) {
        if (!source.key.startsWith(prefix)) continue;
        total += source.value.length;
        covered += source.value.values.where((hit) => hit).length;
      }
      if (total == 0) {
        throw FormatException('No coverage lines for $prefix');
      }
      final percent = 100 * covered / total;
      table.writeln(
        '| $prefix | $covered / $total | ${percent.toStringAsFixed(2)}% | ${entry.value}% |',
      );
      if (percent < entry.value) exitCode = 1;
    }
    stdout.write(table);
    final summary = Platform.environment['GITHUB_STEP_SUMMARY'];
    if (summary != null && summary.isNotEmpty) {
      await File(summary).writeAsString('$table\n', mode: FileMode.append);
    }
  } on FormatException catch (error) {
    stderr.writeln(error.message);
    exitCode = 2;
  } on FileSystemException catch (error) {
    stderr.writeln(error);
    exitCode = 2;
  }
}

num _floor(Object? value) {
  if (value is! num || value < 0 || value > 100) {
    throw FormatException('Invalid coverage floor: $value');
  }
  return value;
}

Future<Map<String, Map<int, bool>>> _readLcov(File file) async {
  final sources = <String, Map<int, bool>>{};
  String? source;
  var recordHasData = false;
  await for (final line
      in file
          .openRead()
          .transform(utf8.decoder)
          .transform(const LineSplitter())) {
    if (line.startsWith('SF:')) {
      if (source != null || line.length == 3) {
        throw const FormatException('Invalid LCOV source record');
      }
      source = line.substring(3).replaceAll(r'\', '/');
      final libStart = source.indexOf('/lib/');
      if (libStart >= 0) source = source.substring(libStart + 1);
      recordHasData = false;
    } else if (line.startsWith('DA:')) {
      final fields = line.substring(3).split(',');
      final number = int.tryParse(fields.first);
      final hits = fields.length < 2 ? null : int.tryParse(fields[1]);
      if (source == null ||
          fields.length > 3 ||
          number == null ||
          number <= 0 ||
          hits == null ||
          hits < 0) {
        throw const FormatException('Invalid LCOV line data');
      }
      recordHasData = true;
      if (source.startsWith('lib/')) {
        final lines = sources.putIfAbsent(source, () => {});
        lines[number] = (lines[number] ?? false) || hits > 0;
      }
    } else if (line == 'end_of_record') {
      if (source == null || !recordHasData) {
        throw const FormatException('Empty LCOV record');
      }
      source = null;
    } else if (line.isNotEmpty &&
        !RegExp(r'^(TN|FN|FNDA|FNF|FNH|BRDA|BRF|BRH|LF|LH):').hasMatch(line)) {
      throw const FormatException('Unrecognized LCOV record');
    }
  }
  if (source != null) throw const FormatException('Incomplete LCOV record');
  return sources;
}
