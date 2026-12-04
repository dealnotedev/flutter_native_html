import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/css/css_stylesheet.dart';
import 'package:flutter_native_html/src/preparation/preparation_worker.dart';
import 'package:flutter_test/flutter_test.dart';

/// Synthetic messages covering what the parser does before a build.
final _fixtures = <String, String>{
  'gmail-like divs': '''
<div dir="ltr">Hello Alex,<div><br></div><div>The report is attached.</div>
<div class="gmail_quote"><div class="gmail_attr">On Mon, Jane wrote:</div>
<blockquote class="gmail_quote" style="margin:0 0 0 .8ex;border-left:1px #ccc solid;padding-left:1ex">
<div>Earlier text</div></blockquote></div></div>''',
  'outlook separators': '''
<html><head><style>p.MsoNormal{margin:0;font-family:Calibri}
div.WordSection1{page:WordSection1}</style></head><body>
<div class="WordSection1"><p class="MsoNormal">Reply text</p>
<div style="border:none;border-top:solid #E1E1E1 1.0pt;padding:3.0pt 0in 0in 0in">
<p class="MsoNormal"><b>From:</b> Someone</p></div>
<p class="MsoNormal">Quoted body</p></div></body></html>''',
  'nested quote chain': '''
<p>Top</p><blockquote type="cite"><p>One</p><blockquote type="cite">
<p>Two</p><blockquote type="cite"><p>Three</p></blockquote></blockquote>
</blockquote>''',
  'newsletter with media, dark rules and layers': '''
<!DOCTYPE html PUBLIC "-//W3C//DTD XHTML 1.0 Transitional//EN"
"http://www.w3.org/TR/xhtml1/DTD/xhtml1-transitional.dtd">
<html><head><meta name="color-scheme" content="light dark">
<style>
@layer base, theme;
@layer base { td { padding: 4px } }
@layer theme { .title { color: #333 } }
.wrap { width: 600px; margin: 0 auto }
@media (max-width: 600px) { .wrap { width: 100% !important } }
@media (prefers-color-scheme: dark) { .title { color: #eee } body { background: #111 } }
[data-ogsc] .title { color: #fafafa }
</style></head><body><table class="wrap" role="presentation"><tr>
<td class="title">Weekly news</td></tr><tr><td><p>Item one</p><p>Item two</p>
</td></tr></table></body></html>''',
  'noscript': '''
<p>Before</p><noscript><p class="fallback">No script</p>
<img src="cid:logo" alt="Logo"></noscript><p>After</p>''',
  'depth flattening': '${'<div>' * 40}deep text${'</div>' * 40}',
  'data URIs': '''
<p>Pixel <img alt="dot" src="data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=="></p>''',
  'color-scheme meta': '''
<html><head><meta name="supported-color-schemes" content="light only">
</head><body><p style="color:#222">Light only</p></body></html>''',
};

/// The parse settings of the tests: a low depth limit, so that the depth
/// fixture is flattened.
const _config = HtmlRenderConfig(maxDomDepth: 24);

/// A value-comparable description of a stylesheet rule.
Object _ruleKey(CssRule rule) => (
  rule.order,
  rule.selector.specificity,
  rule.layer,
  rule.layerId,
  rule.media == null,
  rule.media?.dependencies,
  rule.declarations.values.entries.map((e) => '${e.key}:${e.value}').join(';'),
  (rule.declarations.important.toList()..sort()).join(','),
);

/// Everything the identity guarantee covers, as comparable values.
Object _describe(ParsedEmail email) => (
  email.root.parent?.outerHtml ?? email.root.outerHtml,
  email.stylesheet.rules.length,
  [for (final rule in email.stylesheet.rules) _ruleKey(rule)].join('|'),
  email.colorScheme,
  email.lineHeightQuirk,
  email.limits,
  email.allowDataUriImages,
  email.facts.nodeCount,
);

void main() {
  for (final MapEntry(key: name, value: html) in _fixtures.entries) {
    testWidgets('prepared $name equals the synchronous parse', (tester) async {
      final reference = HtmlEmailParser.fromConfig(_config).parse(html);
      final sync = prepareHtmlEmailSync(html, config: _config);
      final background = await tester.runAsync(
        () => prepareHtmlEmail(
          html,
          config: _config,
          hints: const HtmlPreparationHints(width: 375),
        ),
      );
      expect(_describe(sync.email), _describe(reference));
      expect(_describe(background!.email), _describe(reference));
      // The lazy facts arrive computed and equal.
      expect(
        background.email.usesViewportHeightUnits,
        reference.usesViewportHeightUnits,
      );
      expect(
        background.email.stylesheet.dependsOnPositionOrContent,
        reference.stylesheet.dependsOnPositionOrContent,
      );
      expect(
        background.email.stylesheet.mediaDependencies,
        reference.stylesheet.mediaDependencies,
      );
      expect(background.stats.backgroundIsolate, isTrue);
      expect(sync.stats.backgroundIsolate, isFalse);
    });
  }

  testWidgets('the depth fixture is flattened in every path', (tester) async {
    final html = _fixtures['depth flattening']!;
    final background = await tester.runAsync(
      () => prepareHtmlEmail(html, config: _config),
    );
    expect(background!.email.limits.flattenedDepth, isTrue);
    expect(
      prepareHtmlEmailSync(html, config: _config).email.limits.flattenedTags,
      background.email.limits.flattenedTags,
    );
  });

  test('the worker entry runs on a plain isolate without bindings', () async {
    final html = _fixtures['newsletter with media, dark rules and layers']!;
    // The defaults of HtmlRenderConfig, as plain data.
    final outcome = await debugRunOnPlainIsolate(
      PreparationRequest(
        html: html,
        sanitizer: const HtmlSanitizer(),
        maxHtmlCharacters: 2 * 1024 * 1024,
        maxDataUriCharacters: 8 * 1024 * 1024,
        maxDomNodes: 50000,
        maxDomDepth: 512,
        maxCssCharacters: 512 * 1024,
        maxCssRules: 10000,
        maxCssMatchVisits: 2000000,
      ),
    );
    expect(outcome, isA<PreparationSuccess>());
    final email = (outcome as PreparationSuccess).email;
    expect(_describe(email), _describe(HtmlEmailParser().parse(html)));
  });

  testWidgets('a prepared analysis equals analyzeParsedEmail', (tester) async {
    final html = _fixtures['gmail-like divs']!;
    final prepared = await tester.runAsync(
      () => prepareHtmlEmail(html, analyze: true),
    );
    expect(prepared!.analysis, isNotNull);
    expect(
      prepared.analysis,
      analyzeParsedEmail(HtmlEmailParser().parse(html)),
    );
  });
}
