import 'dart:isolate';

import 'package:flutter/widgets.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/dom.dart' as dom;

const _html =
    '<html lang="en"><head><title>Receipt</title><style>'
    '@media (max-width:480px){.wide{display:none}}'
    '@media (prefers-color-scheme:dark){body{color:#fff}}</style></head>'
    '<body><div style="display:none">Your receipt is ready</div>'
    '<p class="wide">Wide layout</p>'
    '<p>Thanks for your order. Visit www.example.com for details.</p>'
    '<a href="https://example.com/track"><img src="https://example.com/logo.png"'
    ' width="120" height="40" alt="Logo"></a>'
    '<img src="https://example.com/open.gif" width="1" height="1">'
    '<div class="gmail_quote"><div class="gmail_attr">On Mon, Mar 3, 2025, '
    'Ann &lt;ann@example.com&gt; wrote:</div><blockquote class="gmail_quote">'
    'Old</blockquote></div></body></html>';

void main() {
  test('Isolate.run of the analysis equals the synchronous result', () async {
    final sync = analyzeHtmlEmail(_html);
    final viaRun = await Isolate.run(() => analyzeHtmlEmail(_html));
    expect(viaRun, sync);
  });

  test('analyzeHtmlEmailInIsolate equals the synchronous result', () async {
    const options = HtmlAnalysisOptions(
      width: 320,
      trackerHosts: {'tracker.example'},
    );
    final sync = analyzeHtmlEmail(_html, options: options);
    final isolated = await analyzeHtmlEmailInIsolate(_html, options: options);
    expect(isolated, sync);
    expect(isolated.plainText, isNot(contains('Wide layout')));
    expect(isolated.preheader, 'Your receipt is ready');
    expect(isolated.quotedSections, hasLength(1));
    expect(isolated.likelyTrackerCount, 1);
  });

  test('a config with closures over unsendable objects works', () async {
    final port = ReceivePort();
    addTearDown(port.close);
    final config = HtmlRenderConfig(
      onError: (error, stack) => port.sendPort.send('$error'),
      links: HtmlLinkCallbacks(onTap: (link) => port.sendPort.send(link.url)),
      onRenderReport: (report) => port.sendPort.send(report.outcome.name),
      blockedImageInfoBuilder: (context, info) => const SizedBox(),
    );
    final isolated = await analyzeHtmlEmailInIsolate(_html, config: config);
    expect(isolated, analyzeHtmlEmail(_html, config: config));
    expect(isolated.links, isNotEmpty);
  });

  test('an unsendable custom detector gives the isolate error', () async {
    final port = ReceivePort();
    addTearDown(port.close);
    await expectLater(
      analyzeHtmlEmailInIsolate(
        _html,
        options: HtmlAnalysisOptions(
          quoteDetectors: [_PortDetector(port), ...HtmlQuoteDetector.defaults],
        ),
      ),
      throwsArgumentError,
    );
  });

  test('a rejected message is analysed in the isolate too', () async {
    const config = HtmlRenderConfig(maxHtmlCharacters: 40);
    final isolated = await analyzeHtmlEmailInIsolate(_html, config: config);
    expect(isolated.rejectedBy?.limit, HtmlContentLimit.htmlCharacters);
    expect(isolated, analyzeHtmlEmail(_html, config: config));
  });
}

/// A detector that holds a port, which cannot be sent to another isolate.
class _PortDetector extends HtmlQuoteDetector {
  _PortDetector(this.port);

  final ReceivePort port;

  @override
  String get id => 'port';

  @override
  HtmlSectionMatch? matchElement(dom.Element element) => null;
}
