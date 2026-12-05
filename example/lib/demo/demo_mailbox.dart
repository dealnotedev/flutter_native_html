import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show TextDirection;
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:html_email_renderer_mime/html_email_renderer_mime.dart';

import 'demo_messages.dart';

/// A parsed message and the analysis the reader and inbox share.
class DemoMailboxEntry {
  const DemoMailboxEntry({
    required this.mime,
    required this.analysis,
    this.openedFile,
    this.direction = TextDirection.ltr,
  });

  factory DemoMailboxEntry.fromMime(MimeEmail mime, {String? openedFile}) {
    final html = mime.html;
    final plain = mime.plainText;
    final documentDirection =
        html != null &&
            _rightToLeft.hasMatch(html.substring(0, html.length.clamp(0, 4096)))
        ? TextDirection.rtl
        : TextDirection.ltr;
    final config = HtmlRenderConfig(
      baseUri: mime.htmlLocation,
      documentDirection: documentDirection,
    );
    final analysis = mime.hasHtml && html != null
        ? analyzeHtmlEmail(html, config: config)
        : analyzeParsedEmail(
            parsePlainTextEmail(
              plain?.text ?? '',
              format: plain?.format ?? HtmlPlainTextFormat.fixed,
              delSp: plain?.delSp ?? false,
            ),
            config: config,
          );
    return DemoMailboxEntry(
      mime: mime,
      analysis: analysis,
      openedFile: openedFile,
      direction: documentDirection,
    );
  }

  final MimeEmail mime;
  final HtmlEmailAnalysis analysis;
  final String? openedFile;
  final TextDirection direction;

  bool get bundled => openedFile == null;
  bool get isDigest => mime.messageId == 'digest@example.com';
  String get subject => mime.subject ?? openedFile ?? '(No subject)';
  String get sender =>
      mime.from.firstOrNull?.displayName ??
      (bundled ? 'Unknown sender' : 'Opened file');
  String? get senderAddress => mime.from.firstOrNull?.address;
}

final _rightToLeft = RegExp(
  r'''<(?:html|body)\b[^>]*\bdir\s*=\s*["']?rtl\b''',
  caseSensitive: false,
);

class DemoMailboxThread {
  const DemoMailboxThread(this.messages);
  final List<DemoMailboxEntry> messages;
  DemoMailboxEntry get newest => messages.last;
}

class DemoMailbox {
  DemoMailbox(List<DemoMailboxEntry> entries)
    : messages = List.unmodifiable(entries),
      threads = List.unmodifiable(_groupThreads(entries));

  final List<DemoMailboxEntry> messages;
  final List<DemoMailboxThread> threads;

  /// Parsing and analysis run together on a worker isolate on native hosts.
  static Future<DemoMailbox> load() => compute(_load, demoMessages);

  static DemoMailbox loadSync() => _load(demoMessages);

  DemoMailbox withOpenedFile(DemoMailboxEntry message) =>
      DemoMailbox([message, ...messages.where((entry) => entry.bundled)]);
}

DemoMailbox _load(List<String> sources) => DemoMailbox([
  for (final source in sources)
    DemoMailboxEntry.fromMime(
      parseMimeEmail(Uint8List.fromList(ascii.encode(source.trimLeft()))),
    ),
]);

List<DemoMailboxThread> _groupThreads(List<DemoMailboxEntry> entries) {
  final sorted = [...entries]..sort(_compareDates);
  final parents = List.generate(sorted.length, (index) => index);

  int root(int index) {
    while (index != parents[index]) {
      parents[index] = parents[parents[index]];
      index = parents[index];
    }
    return index;
  }

  void link(int first, int second) {
    parents[root(second)] = root(first);
  }

  final byId = <String, int>{};
  for (var index = 0; index < sorted.length; index++) {
    if (!sorted[index].bundled) continue;
    if (sorted[index].mime.messageId case final id?) {
      byId.putIfAbsent(id, () => index);
    }
  }

  final connected = <int>{};
  for (var index = 0; index < sorted.length; index++) {
    final entry = sorted[index];
    if (!entry.bundled) continue;
    for (final reference in [
      ...entry.mime.references,
      ...entry.mime.inReplyTo,
    ]) {
      if (byId[reference] case final parent? when parent != index) {
        link(parent, index);
        connected
          ..add(parent)
          ..add(index);
      }
    }
  }

  final bySubject = <String, int>{};
  for (var index = 0; index < sorted.length; index++) {
    final entry = sorted[index];
    if (!entry.bundled) continue;
    final subject = entry.subject
        .replaceFirst(_replyPrefixes, '')
        .toLowerCase();
    if (subject.isEmpty || subject == '(no subject)') continue;
    final previous = bySubject.putIfAbsent(subject, () => index);
    if (previous != index && !connected.contains(index)) link(previous, index);
  }
  final groups = <int, List<DemoMailboxEntry>>{};
  for (var index = 0; index < sorted.length; index++) {
    groups.putIfAbsent(root(index), () => []).add(sorted[index]);
  }
  return [
    for (final group in groups.values)
      DemoMailboxThread(List.unmodifiable(group)),
  ]..sort((a, b) => _compareDates(b.newest, a.newest));
}

final _replyPrefixes = RegExp(
  r'^(?:(?:re|fwd|fw|aw|sv):\s*)+',
  caseSensitive: false,
);

int _compareDates(DemoMailboxEntry a, DemoMailboxEntry b) {
  if (!a.bundled) return b.bundled ? 1 : 0;
  if (!b.bundled) return -1;
  return (a.mime.date?.millisecondsSinceEpoch ?? 0).compareTo(
    b.mime.date?.millisecondsSinceEpoch ?? 0,
  );
}
