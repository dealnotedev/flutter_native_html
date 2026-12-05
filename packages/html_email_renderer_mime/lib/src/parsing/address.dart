part of 'mime_email.dart';

/// A mailbox address and its decoded display name.
@immutable
final class MimeEmailAddress {
  /// Creates one address.
  const MimeEmailAddress(this.address, {this.name});

  /// The mailbox as written, including any internationalized domain.
  final String address;

  /// A decoded display name, when present.
  final String? name;

  /// The name, falling back to the mailbox.
  String get displayName => name ?? address;

  /// Reads a list, flattening address groups and skipping malformed entries.
  static List<MimeEmailAddress> parseList(String value) =>
      _addresses(value, const MimeEmailParseOptions(), (_, {limit}) {});

  @override
  bool operator ==(Object other) =>
      other is MimeEmailAddress &&
      other.address == address &&
      other.name == name;

  @override
  int get hashCode => Object.hash(address, name);

  @override
  String toString() => 'MimeEmailAddress(${address.length} units)';
}

List<MimeEmailAddress> _addresses(
  String value,
  MimeEmailParseOptions options,
  _Warning warn,
) {
  final results = <MimeEmailAddress>[];
  final scanner = _FieldScanner(value);
  final phrase = StringBuffer();
  final comment = StringBuffer();
  String? address;
  var quoted = false;
  var sawAt = false;
  void finish() {
    final token = phrase.toString().trim();
    final candidate = _oneLine(address ?? token);
    final at = candidate.lastIndexOf('@');
    final valid =
        at > 0 &&
        at < candidate.length - 1 &&
        !candidate.codeUnits.any(
          (unit) => unit == 60 || unit == 62 || unit == 0,
        );
    if (valid) {
      final apparentName = address == null || token.isEmpty
          ? comment.toString()
          : token;
      final name = decodeMimeEmailHeader(
        apparentName.trim(),
        fallbackCharset: options.fallbackCharset,
        charsets: options.charsets,
      );
      results.add(MimeEmailAddress(candidate, name: _nonEmpty(name)));
    } else if (token.isNotEmpty || address != null) {
      warn(MimeEmailWarningKind.malformedHeader);
    }
    phrase.clear();
    comment.clear();
    address = null;
    sawAt = false;
  }

  while (scanner.more && results.length < 1000) {
    final unit = scanner.code;
    if (!quoted && unit == 40) {
      final start = scanner.index + 1;
      _skipMimeComment(scanner);
      final end = scanner.index - 1;
      if (end > start) comment.write(value.substring(start, end));
      continue;
    }
    scanner.index++;
    if (unit == 92 && quoted && scanner.more) {
      phrase.writeCharCode(scanner.take());
      continue;
    }
    if (unit == 34) {
      quoted = !quoted;
      continue;
    }
    if (!quoted) {
      if (unit == 60) {
        final start = scanner.index;
        var inQuote = false;
        while (scanner.more) {
          if (scanner.code == 34) inQuote = !inQuote;
          if (!inQuote && scanner.code == 62) break;
          if (scanner.take() == 92 && inQuote && scanner.more) scanner.index++;
        }
        address = value.substring(start, scanner.index).trim();
        if (scanner.more) scanner.index++;
        continue;
      }
      if (unit == 44 || unit == 59) {
        finish();
        continue;
      }
      if (unit == 58 && address == null && !sawAt) {
        phrase.clear();
        comment.clear();
        continue;
      }
    }
    if (unit == 64) sawAt = true;
    phrase.writeCharCode(unit);
  }
  if (results.length < 1000) finish();
  return List.unmodifiable(results);
}

String _withoutComments(String value) {
  final scanner = _FieldScanner(value);
  final out = StringBuffer();
  while (scanner.more) {
    if (scanner.code == 40) {
      _skipMimeComment(scanner);
      out.write(' ');
    } else {
      out.writeCharCode(scanner.take());
    }
  }
  return out.toString();
}

const _monthNames = [
  'jan',
  'feb',
  'mar',
  'apr',
  'may',
  'jun',
  'jul',
  'aug',
  'sep',
  'oct',
  'nov',
  'dec',
];

DateTime? _mimeDate(String? value) {
  if (value == null) return null;
  final scanner = _FieldScanner(_withoutComments(value));
  final parts = <String>[];
  while (scanner.more && parts.length < 8) {
    if (_space(scanner.code) || scanner.code == 44) {
      scanner.index++;
    } else {
      parts.add(scanner.scan((unit) => _space(unit) || unit == 44));
    }
  }
  final from = parts.isNotEmpty && int.tryParse(parts.first) == null ? 1 : 0;
  if (parts.length - from != 5) return null;
  final day = int.tryParse(parts[from]);
  final month = _monthNames.indexOf(parts[from + 1].toLowerCase()) + 1;
  var year = int.tryParse(parts[from + 2]);
  final time = parts[from + 3].split(':').map(int.tryParse).toList();
  final zone = parts[from + 4].toUpperCase();
  if (day == null ||
      day < 1 ||
      day > 31 ||
      month == 0 ||
      year == null ||
      year < 0 ||
      time.length < 2 ||
      time.length > 3 ||
      time.any((n) => n == null)) {
    return null;
  }
  final yearUnits = parts[from + 2].length;
  if (yearUnits == 2) year += year < 50 ? 2000 : 1900;
  if (yearUnits == 3) year += 1900;
  if (year > 9999) return null;
  final hour = time[0]!;
  final minute = time[1]!;
  final second = time.length == 3 ? time[2]! : 0;
  if (hour < 0 ||
      hour > 23 ||
      minute < 0 ||
      minute > 59 ||
      second < 0 ||
      second > 60) {
    return null;
  }
  const namedZones = {
    'UT': 0,
    'GMT': 0,
    'Z': 0,
    'EST': -300,
    'EDT': -240,
    'CST': -360,
    'CDT': -300,
    'MST': -420,
    'MDT': -360,
    'PST': -480,
    'PDT': -420,
  };
  int? offset = namedZones[zone];
  if (offset == null &&
      zone.length == 1 &&
      zone.codeUnitAt(0) >= 65 &&
      zone.codeUnitAt(0) <= 90) {
    offset = 0;
  }
  if (offset == null &&
      zone.length == 5 &&
      (zone.startsWith('+') || zone.startsWith('-'))) {
    final hours = int.tryParse(zone.substring(1, 3));
    final minutes = int.tryParse(zone.substring(3));
    if (hours != null &&
        hours >= 0 &&
        hours < 24 &&
        minutes != null &&
        minutes >= 0 &&
        minutes < 60) {
      offset = (hours * 60 + minutes) * (zone.startsWith('-') ? -1 : 1);
    }
  }
  if (offset == null) return null;
  final local = DateTime.utc(
    year,
    month,
    day,
    hour,
    minute,
    second == 60 ? 59 : second,
  );
  if (local.day != day || local.month != month) return null;
  return local.subtract(
    Duration(minutes: offset, seconds: second == 60 ? -1 : 0),
  );
}

Iterable<String> _angleValues(String? value) sync* {
  if (value == null) return;
  var index = 0;
  while (index < value.length) {
    final start = value.indexOf('<', index);
    if (start < 0) break;
    final stop = value.indexOf('>', start + 1);
    if (stop < 0) break;
    final token = value.substring(start + 1, stop).trim();
    if (token.isNotEmpty) yield token;
    index = stop + 1;
  }
}

List<String> _messageIds(String? value) {
  final tokens = _angleValues(value).take(1000).toList();
  if (tokens.isEmpty) {
    if (_contentId(value) case final id?) tokens.add(id);
  }
  return List.unmodifiable(tokens);
}
