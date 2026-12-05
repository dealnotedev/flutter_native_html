import 'dart:io';
import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/parsing/html_nesting_limiter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

/// The deepest node below [root] (root itself is 0), walked iteratively.
int _depthBelow(dom.Node root) {
  var max = 0;
  final pending = <(dom.Node, int)>[(root, 0)];
  while (pending.isNotEmpty) {
    final (node, depth) = pending.removeLast();
    if (depth > max) max = depth;
    for (final child in node.nodes) {
      pending.add((child, depth + 1));
    }
  }
  return max;
}

/// Parses [html] and returns the elapsed milliseconds with the result.
(ParsedEmail, int) _timedParse(String html, {HtmlEmailParser? parser}) {
  final watch = Stopwatch()..start();
  final parsed = (parser ?? HtmlEmailParser(maxDomNodes: 1 << 30)).parse(html);
  return (parsed, watch.elapsedMilliseconds);
}

void main() {
  group('pre-parse nesting limit', () {
    // Before the pre-scan, package:html needed 35 s for 49000 unclosed divs
    // (a scope walk over the whole open-element stack per block start tag),
    // and 80 s for 8000 `<div><font color=N>x</div>` (re-opening every
    // unclosed font in every block). The budgets below are >10x under the
    // old cost and generous for slow CI machines.
    test('49000 unclosed divs parse in linear time and keep their text', () {
      final html = '${'<div>' * 49000}deep text${'</div>' * 49000}after';
      final (parsed, ms) = _timedParse(html);
      expect(ms, lessThan(3000));
      expect(parsed.root.text, 'deep textafter');
      // `after` follows the outermost div: the removed tags' end tags were
      // removed with them instead of closing kept ancestors early.
      expect(parsed.root.nodes.last, isA<dom.Text>());
      expect((parsed.root.nodes.last as dom.Text).text, 'after');
      expect(_depthBelow(parsed.root), lessThanOrEqualTo(512 - 2));
      expect(parsed.limits.flattenedDepth, isTrue);
      expect(parsed.limits.applied, {HtmlContentLimit.domDepth});
    });

    test('re-opened formatting elements stay bounded', () {
      final html = List.generate(
        20000,
        (i) =>
            '<div><font color="#${i.toRadixString(16).padLeft(6, '0')}">'
            'x</div>',
      ).join();
      final (parsed, ms) = _timedParse(html);
      expect(ms, lessThan(4000));
      expect(parsed.root.text, 'x' * 20000);
      expect(_depthBelow(parsed.root), lessThan(40));
    });

    test('adoption-agency nesting (<b><div></b>) stays bounded', () {
      final (parsed, ms) = _timedParse('<b><div></b>x' * 49000);
      expect(ms, lessThan(3000));
      expect(parsed.root.text, 'x' * 49000);
      expect(_depthBelow(parsed.root), lessThanOrEqualTo(512));
    });

    test('scan work is linear in the input', () {
      for (final unit in [
        '<div>',
        '<span>x',
        '<b><div></b>',
        '<table><tr><td>',
        '<blockquote><p>x',
        '<svg><g>',
      ]) {
        final small = limitHtmlNesting(unit * 5000, maxDepth: 511);
        final large = limitHtmlNesting(unit * 40000, maxDepth: 511);
        // Eight times the input must not cost much more than eight times
        // the work (quadratic growth would be 64x).
        expect(large.operations, lessThan(small.operations * 10), reason: unit);
        expect(large.operations, lessThan(unit.length * 40000 * 2));
      }
    });

    test('a tag inside foreign content cannot hide nesting as raw text', () {
      // In SVG, <style> is not raw text and <div> breaks back out to HTML.
      final html = '<svg><style>${'<div>' * 20000}x';
      final scan = limitHtmlNesting(html, maxDepth: 100);
      expect(scan.flattenedTags, greaterThan(19000));
      // In HTML, the same markup inside <style> or <script> is text.
      for (final raw in ['style', 'script', 'textarea', 'title', 'xmp']) {
        final text = '<$raw>${'<div>' * 2000}</$raw>';
        final kept = limitHtmlNesting(text, maxDepth: 100);
        expect(kept.flattenedTags, 0, reason: raw);
        expect(identical(kept.html, text), isTrue, reason: raw);
      }
    });

    test('void elements, images and text survive flattening', () {
      final html =
          '${'<span style="color:red">' * 700}'
          'a<img src="cid:logo" alt="logo">b<br>c'
          '${'</span>' * 700}';
      final parsed = HtmlEmailParser().parse(html);
      expect(parsed.root.text, 'abc');
      expect(parsed.root.querySelector('img')?.attributes['alt'], 'logo');
      expect(parsed.root.querySelector('br'), isNotNull);
    });

    test('ordinary markup is passed to the parser unchanged', () {
      final documents = <String>[
        for (final file in [
          ...Directory('test/fixtures/emails').listSync(),
          ...Directory('tool/email_corpus/calibration').listSync(),
        ].whereType<File>().where((file) => file.path.endsWith('.html')))
          file.readAsStringSync(),
        // Implied end tags keep these shallow even when repeated.
        '<ul>${'<li>item' * 3000}</ul>',
        '<ol><li>a<ul><li>b<li>c</ul><li>d</ol>' * 500,
        '<dl>${'<dt>term<dd>definition' * 2000}</dl>',
        '<p>paragraph <b>bold' * 2000,
        '<p><font face="Arial" size="2">legacy text' * 2000,
        '<table>${'<tr><td>a<td>b<th>c' * 2000}</table>',
        '<table><tbody>${'<tr><td><div>unclosed<span>cell' * 2000}</table>',
        '<a href="https://example.com/a">link ' * 2000,
        '<select>${'<option>one<option>two' * 1000}</select>',
        '<h1>a<h2>b' * 1000,
        // Real nesting below the limit.
        '${'<table><tr><td>' * 100}x${'</td></tr></table>' * 100}',
        '${'<blockquote>' * 400}quoted${'</blockquote>' * 400}',
        // Tokenizer corners.
        '<!-- <div><div><div> --><p title="a>b" data-x=\'<div>\'>text</p>'
            '<!---><!--><?php <div> ?><![CDATA[<div>]]>',
        '<svg><foreignObject><div><p>html in svg</p></div></foreignObject>'
            '<g/><path d="M0 0"/></svg><math><mi>x</mi></math>',
        '<script>if (a < b) { document.write("<div><div>"); }</script>',
      ];
      for (final html in documents) {
        final scan = limitHtmlNesting(html, maxDepth: 511);
        expect(scan.flattenedTags, 0, reason: html.substring(0, 60));
        expect(identical(scan.html, html), isTrue);
      }
    });

    test('the depth model stays close to the parser on random markup', () {
      // The pre-scan approximates the parser's open-element stack. Where it
      // is inexact it must not drift: the parser may exceed the scan limit
      // only by the bounded re-opened formatting elements plus a few
      // levels, however long the input.
      const vocabulary = [
        '<div>', '</div>', '<p>', '</p>', '<b>', '</b>', '<i>', '</i>', //
        '<font color=#C>', '</font>', '<span>', '</span>', '<a href=x>',
        '</a>', '<table>', '</table>', '<tr>', '</tr>', '<td>', '</td>',
        '<th>', '<tbody>', '<ul>', '</ul>', '<li>', '</li>', '<dl>', '<dt>',
        '<dd>', '<svg>', '</svg>', '<g>', '<foreignObject>', '<math>', '<mi>',
        '<style>', '</style>', '<blockquote>', '</blockquote>', '<h1>',
        '<h2>', '</h1>', '<select>', '<option>', '</select>', '<button>',
        '</button>', '<form>', '</form>', '<center>', '<nobr>', '<caption>',
        '<colgroup>', '<br>', '<img src=x>', 'text ', '<object>',
        '</object>', '<noscript>', '</noscript>', '<!-- c -->', '<s>', '</s>',
      ];
      final random = Random(7);
      const limit = 40;
      var checked = 0;
      for (var round = 0; round < 300; round++) {
        final source = StringBuffer();
        final length = 50 + random.nextInt(1500);
        for (var i = 0; i < length; i++) {
          source.write(
            vocabulary[random.nextInt(vocabulary.length)].replaceFirst(
              'C',
              '${random.nextInt(100)}',
            ),
          );
        }
        final scan = limitHtmlNesting(source.toString(), maxDepth: limit);
        final dom.Document document;
        try {
          document = html_parser.HtmlParser(
            scan.html,
            generateSpans: false,
          ).parse();
        } on AssertionError {
          // package:html trips its own debug assertions on some random
          // table markup, with or without the pre-scan.
          continue;
        }
        checked++;
        expect(
          _depthBelow(document),
          lessThanOrEqualTo(limit + 16 + 24),
          reason: source.toString(),
        );
      }
      expect(checked, greaterThan(250));
    });

    test('a tight limit flattens only what is too deep', () {
      final parsed = HtmlEmailParser(
        maxDomDepth: 12,
      ).parse('<ul>${'<li>item' * 500}</ul>${'<div>' * 30}deep');
      // The list stays a list: implied </li> keeps it shallow.
      expect(parsed.root.querySelectorAll('li'), hasLength(500));
      expect(parsed.root.text, endsWith('deep'));
      expect(_depthBelow(parsed.root), lessThanOrEqualTo(10));
      expect(parsed.limits.flattenedTags, greaterThan(15));
    });
  });

  group('typed content limits', () {
    test('every parser limit reports which limit and the amounts', () {
      HtmlContentLimitException caught(void Function() parse) {
        try {
          parse();
        } on HtmlContentLimitException catch (error) {
          return error;
        }
        fail('expected a content limit');
      }

      final size = caught(
        () => HtmlEmailParser(maxHtmlCharacters: 10).parse('<p>${'x' * 30}'),
      );
      expect(size.limit, HtmlContentLimit.htmlCharacters);
      expect(size.observed, 33);
      expect(size.allowed, 10);
      expect(size.message, startsWith('HTML size limit exceeded'));

      final nodes = caught(
        () => HtmlEmailParser(maxDomNodes: 5).parse('<p>a</p><p>b</p>'),
      );
      expect(nodes.limit, HtmlContentLimit.domNodes);
      expect(nodes.observed, greaterThan(5));
      expect(nodes.allowed, 5);

      final css = caught(
        () => HtmlEmailParser(
          maxCssCharacters: 8,
        ).parse('<style>.a{color:red}</style>'),
      );
      expect(css.limit, HtmlContentLimit.cssCharacters);
      expect(css.allowed, 8);

      final rules = caught(
        () => HtmlEmailParser(
          maxCssRules: 1,
        ).parse('<style>.a{color:red}.b{color:blue}</style>'),
      );
      expect(rules.limit, HtmlContentLimit.cssRules);
      expect(rules.observed, 2);
      expect(rules.allowed, 1);
      expect(rules.toString(), contains('CSS rule limit exceeded (2 > 1)'));
    });

    test('maxDomDepth is configurable through HtmlRenderConfig', () {
      const config = HtmlRenderConfig(maxDomDepth: 40);
      expect(config.maxDomDepth, 40);
      expect(config.copyWith(maxDomDepth: 20).maxDomDepth, 20);
      expect(config.copyWith().maxDomDepth, 40);
      expect(const HtmlRenderConfig().maxDomDepth, 512);
    });

    testWidgets('the view parses with the configured depth', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: HtmlEmailView(
            html: '${'<div style="color:#ff0000">' * 60}deep',
            config: const HtmlRenderConfig(maxDomDepth: 20),
          ),
        ),
      );
      expect(find.textContaining('deep'), findsOneWidget);
      // Re-parses when only the depth changes.
      await tester.pumpWidget(
        MaterialApp(
          home: HtmlEmailView(
            html: '${'<div style="color:#ff0000">' * 60}deep',
            config: const HtmlRenderConfig(maxDomDepth: 200),
          ),
        ),
      );
      expect(find.textContaining('deep'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('data: URI allowance', () {
    final payload = 'A' * 300000;
    final inline = '<p>hi</p><img src="data:image/png;base64,$payload">';

    test('inline image data does not count against maxHtmlCharacters', () {
      final parsed = HtmlEmailParser(maxHtmlCharacters: 1000).parse(inline);
      expect(
        parsed.root.querySelector('img')?.attributes['src'],
        startsWith('data:image/png'),
      );
    });

    test('the same amount of markup is still rejected', () {
      expect(
        () => HtmlEmailParser(maxHtmlCharacters: 1000).parse('<p>$payload</p>'),
        throwsA(
          isA<HtmlContentLimitException>().having(
            (error) => error.limit,
            'limit',
            HtmlContentLimit.htmlCharacters,
          ),
        ),
      );
    });

    test('data beyond its own allowance counts as HTML', () {
      expect(
        () => HtmlEmailParser(
          maxHtmlCharacters: 1000,
          maxDataUriCharacters: 100000,
        ).parse(inline),
        throwsA(
          isA<HtmlContentLimitException>()
              .having((e) => e.limit, 'limit', HtmlContentLimit.htmlCharacters)
              .having((e) => e.observed, 'observed', greaterThan(200000)),
        ),
      );
    });

    testWidgets('the view renders a message whose size is mostly image data', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: HtmlEmailView(
            html: inline,
            config: const HtmlRenderConfig(maxHtmlCharacters: 1000),
          ),
        ),
      );
      expect(find.text('hi'), findsOneWidget);
      expect(find.text('Email content is too large to render.'), findsNothing);
    });
  });
}
