import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/analysis/html_plain_text.dart';
import 'package:flutter_test/flutter_test.dart';

/// A newsletter of [rows] table rows, each with text, a link, an image, a
/// background and an auto-detected address.
String _newsletter(int rows) {
  final body = StringBuffer(
    '<style>.row td{padding:4px}.cta{color:#06c}'
    '@media (max-width:480px){.wide{display:none}}</style>'
    '<div style="display:none">Weekly digest</div><table class="row">',
  );
  for (var i = 0; i < rows; i++) {
    body.write(
      '<tr><td style="background:url(https://example.com/bg$i.png)">'
      '<p>Story $i: read more at news$i.example.com</p>'
      '<a class="cta" href="https://example.com/story/$i">Read story $i</a>'
      '<img src="https://example.com/img/$i.png" width="64" height="64" '
      'alt="Story $i"></td><td class="wide">Side $i</td></tr>',
    );
  }
  body.write('</table>');
  return body.toString();
}

Duration _best(void Function() run, {int times = 3}) {
  var best = const Duration(days: 1);
  for (var i = 0; i < times; i++) {
    final watch = Stopwatch()..start();
    run();
    watch.stop();
    if (watch.elapsed < best) best = watch.elapsed;
  }
  return best;
}

void main() {
  test('a 4,000-row newsletter scales linearly', () {
    final small = _newsletter(2000);
    final large = _newsletter(4000);
    // Warm up.
    analyzeHtmlEmail(_newsletter(200));
    analyzeHtmlEmail(small);
    final n = _best(() => analyzeHtmlEmail(small), times: 2);
    late HtmlEmailAnalysis analysis;
    final twoN = _best(() => analysis = analyzeHtmlEmail(large), times: 2);
    expect(
      twoN.inMicroseconds,
      lessThan(n.inMicroseconds * 3),
      reason: 'N: $n, 2N: $twoN',
    );
    expect(analysis.preheader, 'Weekly digest');
    expect(analysis.links, hasLength(5000));
    expect(analysis.resources, hasLength(5000));
  });

  test("each element's style is resolved at most once", () {
    final html = _newsletter(300);
    final email = HtmlEmailParser().parse(html);
    final elements = email.root.querySelectorAll('*').length + 1;
    HtmlAnalysisContext.debugResolvedStates = 0;
    analyzeParsedEmail(email);
    expect(
      HtmlAnalysisContext.debugResolvedStates,
      lessThanOrEqualTo(elements),
    );
    expect(HtmlAnalysisContext.debugResolvedStates, greaterThan(elements ~/ 2));
  });

  test('6,000 links and images respect maxLinks and maxResources', () {
    final html = StringBuffer();
    for (var i = 0; i < 6000; i++) {
      html.write(
        '<a href="https://example.com/$i"><img src="https://example.com/$i.png">'
        '</a>',
      );
    }
    final analysis = analyzeHtmlEmail(
      html.toString(),
      config: const HtmlRenderConfig(maxDomNodes: 100000),
    );
    expect(analysis.links, hasLength(5000));
    expect(analysis.resources, hasLength(5000));
    expect(
      analysis.warnings.singleWhere(
        (warning) => warning.kind == HtmlAnalysisWarningKind.truncated,
      ),
      const HtmlAnalysisWarning(
        HtmlAnalysisWarningKind.truncated,
        2000,
        detail: 'resources, links',
      ),
    );
    final capped = analyzeHtmlEmail(
      html.toString(),
      config: const HtmlRenderConfig(maxDomNodes: 100000),
      options: const HtmlAnalysisOptions(maxLinks: 10, maxResources: 20),
    );
    expect(capped.links, hasLength(10));
    expect(capped.resources, hasLength(20));
  });

  test('the url of a data: resource is bounded whatever the payload', () {
    for (final size in [10, 100000, 2000000]) {
      final analysis = analyzeHtmlEmail(
        '<img src="data:image/png;base64,${'A' * size}">',
      );
      final resource = analysis.resources.single;
      expect(resource.url, 'data:image/png;base64');
      expect(resource.dataLength, size);
    }
    // A pathological header is cut as well.
    final header = analyzeHtmlEmail(
      '<img src="data:image/png;${'x' * 100000},AAAA">',
    ).resources.single;
    expect(header.url.length, lessThanOrEqualTo(256));
  });

  test('plain text with a small cap stops early', () {
    final html = _newsletter(2000);
    final email = HtmlEmailParser().parse(html);
    // Warm up.
    extractHtmlPlainText(email, options: const HtmlPlainTextOptions());
    final full = _best(() => extractHtmlPlainText(email));
    final capped = _best(
      () => extractHtmlPlainText(
        email,
        options: const HtmlPlainTextOptions(maxLength: 200),
      ),
    );
    expect(
      capped.inMicroseconds * 5,
      lessThan(full.inMicroseconds),
      reason: 'full: $full, capped: $capped',
    );
    expect(
      extractHtmlPlainText(
        email,
        options: const HtmlPlainTextOptions(maxLength: 200),
      ).length,
      lessThanOrEqualTo(200),
    );
  });
}
