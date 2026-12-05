import '../analysis/html_plain_text.dart';

/// Bounded plain text of raw [html] that could not be prepared.
String plainTextOfFailedSource(String html, {required int maxCharacters}) =>
    plainTextOfHtmlSource(html, maxCharacters: maxCharacters);
