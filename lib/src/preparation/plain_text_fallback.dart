/// The plain-text fallback of a message that failed to prepare, computed
/// where it failed (also on a background isolate).
///
/// The same algorithm as the view's fallback for a message that cannot be
/// parsed (`_plainTextOfSource` in `html_email_view.dart`), so a prepared
/// message that fails shows the text the view would show. Internal to the
/// package.
library;

// The same class as the view's: space, tab, CR, form feed and U+00A0.
final _spaces = RegExp('[ \\t\\r\\f ]+');
final _blankLines = RegExp(r'\n\s*\n\s*(\n\s*)+');

String _normalizePlainText(String text) => text
    .split('\n')
    .map((line) => line.replaceAll(_spaces, ' ').trim())
    .join('\n')
    .replaceAll(_blankLines, '\n\n')
    .trim();

final _tag = RegExp(r'<[^>]*>');
final _hidden = RegExp(
  r'<(script|style|head)\b[^>]*>.*?</\1\s*>',
  caseSensitive: false,
  dotAll: true,
);
final _breakTag = RegExp(
  r'<(br|/p|/div|/tr|/li|/h[1-6])\b[^>]*>',
  caseSensitive: false,
);

/// Plain text of raw [html] that could not be prepared.
String plainTextOfFailedSource(String html) {
  final text = html
      .replaceAll(_hidden, ' ')
      .replaceAll(_breakTag, '\n')
      .replaceAll(_tag, ' ')
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&amp;', '&');
  return _normalizePlainText(text);
}
