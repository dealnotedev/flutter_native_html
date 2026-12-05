import 'package:material_ui/material_ui.dart';

final _bidiControls = RegExp('[\u061c\u200e\u200f\u202a-\u202e\u2066-\u2069]');

/// Keeps untrusted text from changing the direction of adjacent UI.
String isolatedText(String text) =>
    '\u2068${text.replaceAll(_bidiControls, '')}\u2069';

String formatMailDate(BuildContext context, DateTime? date) {
  if (date == null) return 'No date';
  final local = date.toLocal();
  final formats = MaterialLocalizations.of(context);
  if (DateUtils.isSameDay(local, DateTime.now())) {
    return formats.formatTimeOfDay(TimeOfDay.fromDateTime(local));
  }
  return formats.formatShortDate(local);
}

String formatBytes(int count) {
  if (count < 1024) return '$count B';
  if (count < 1024 * 1024) return '${(count / 1024).toStringAsFixed(1)} KiB';
  return '${(count / (1024 * 1024)).toStringAsFixed(1)} MiB';
}
