import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

String _text(
  String html, {
  HtmlPlainTextOptions options = const HtmlPlainTextOptions(),
  HtmlRenderConfig config = const HtmlRenderConfig(),
  double width = 600,
}) => extractHtmlPlainText(
  HtmlEmailParser().parse(html),
  config: config,
  options: options,
  width: width,
);

void main() {
  group('innerText rules', () {
    test('blocks start their own line; inline content joins', () {
      // Chrome: document.body.innerText of the same markup.
      expect(
        _text('<div>One <b>bold</b> <i>word</i></div><div>Two</div>'),
        'One bold word\nTwo',
      );
    });

    test('a <p> has a blank line around it; <br> is a line feed', () {
      expect(
        _text('<p>First</p><p>Second<br>line</p>'),
        'First\n\nSecond\nline',
      );
      expect(_text('<div>a<br><br>b</div>'), 'a\n\nb');
    });

    test('a trailing <br> in a block adds no blank line', () {
      expect(_text('<div>Hi<br></div><div>there</div>'), 'Hi\nthere');
    });

    test('table cells are separated by tabs, rows by line feeds', () {
      expect(
        _text(
          '<table><tr><td>Item</td><td>Qty</td></tr>'
          '<tr><td>Pen</td><td>2</td></tr></table>',
        ),
        'Item\tQty\nPen\t2',
      );
    });

    test('lists have no markers by default', () {
      expect(_text('<ul><li>one</li><li>two</li></ul>'), 'one\ntwo');
    });

    test('images add nothing; white space collapses', () {
      expect(
        _text('<p>Before <img src="cid:x" alt="Logo">   after\n\n here</p>'),
        'Before after here',
      );
    });

    test('several blank lines collapse to one and the result is trimmed', () {
      expect(_text('<br><br><p>a</p><br><br><br><p>b</p><br>'), 'a\n\nb');
    });
  });

  group('white-space', () {
    test('pre keeps spaces and line feeds', () {
      expect(
        _text('<p>Code:</p><pre>  indented\n    more</pre>'),
        'Code:\n\n  indented\n    more',
      );
      // The whole result is trimmed, like a copied selection.
      expect(_text('<pre>  indented</pre>'), 'indented');
    });

    test('pre-wrap keeps them; pre-line keeps only line feeds', () {
      expect(
        _text('<div style="white-space:pre-wrap">a   b\nc</div>'),
        'a   b\nc',
      );
      expect(
        _text('<div style="white-space:pre-line">a   b\n  c</div>'),
        'a b\nc',
      );
    });

    test('nowrap collapses like normal', () {
      expect(_text('<div style="white-space:nowrap">a   b\nc</div>'), 'a b c');
    });
  });

  group('hidden content', () {
    test('display:none, visibility:hidden and font-size 0 are skipped', () {
      expect(
        _text(
          '<div style="display:none">none</div>'
          '<span style="visibility:hidden">hidden</span>'
          '<span style="font-size:0">zero</span>'
          '<p>Shown <span style="visibility:hidden">x</span>text</p>',
        ),
        'Shown text',
      );
    });

    test('stylesheet rules hide too, at the analysis width', () {
      const html =
          '<style>.desktop{display:none}'
          '@media (min-width:500px){.desktop{display:block}'
          '.mobile{display:none}}</style>'
          '<div class="desktop">Desktop</div><div class="mobile">Mobile</div>';
      expect(_text(html, width: 600), 'Desktop');
      expect(_text(html, width: 320), 'Mobile');
    });

    test('visually hidden preheaders are skipped', () {
      expect(
        _text(
          '<div style="display:none;font-size:1px;color:#ffffff;'
          'line-height:1px;max-height:0px;max-width:0px;opacity:0;'
          'overflow:hidden">Preheader</div>'
          '<div style="max-height:0;overflow:hidden">Clipped</div>'
          '<p>Body</p>',
        ),
        'Body',
      );
    });
  });

  group('filler', () {
    test('zero-width spam runs become one space or nothing', () {
      expect(
        _text('<p>Sale&nbsp;&zwnj;&nbsp;&zwnj;&nbsp;&#847; &#847; ends</p>'),
        'Sale ends',
      );
      expect(_text('<p>&zwnj;&nbsp;&zwnj;&nbsp;Start</p>'), 'Start');
      expect(_text('<p>End&#8203;&#8203;&#65279;</p>'), 'End');
    });

    test('emoji ZWJ sequences and Persian ZWNJ words survive', () {
      const family = '\u{1F468}‍\u{1F469}‍\u{1F467}';
      expect(_text('<p>Family $family here</p>'), 'Family $family here');
      const persian = 'می‌خواهم';
      expect(_text('<p>$persian</p>'), persian);
    });

    test('no bidi controls are inserted', () {
      final text = _text('<p dir="rtl">שלום</p><p>Hello</p>');
      expect(text, 'שלום\n\nHello');
      // LRM, RLM, the embeddings and overrides, and the isolates.
      const controls = {
        0x200e, 0x200f, 0x202a, 0x202b, 0x202c, 0x202d, 0x202e, //
        0x2066, 0x2067, 0x2068, 0x2069,
      };
      expect(text.codeUnits.where(controls.contains), isEmpty);
    });
  });

  test('text-transform is applied, lang-aware', () {
    expect(
      _text(
        '<p><span style="text-transform:uppercase">quiet</span> '
        '<span style="text-transform:capitalize">two words</span> '
        '<span lang="tr" style="text-transform:uppercase">istanbul</span></p>',
      ),
      'QUIET Two Words İSTANBUL',
    );
  });

  group('options', () {
    test('list markers through the counter styles', () {
      expect(
        _text(
          '<ul><li>one</li><li>two</li></ul>'
          '<ol start="3"><li>three</li><li>four</li></ol>'
          '<ol style="list-style-type:lower-roman"><li>i</li><li>ii</li></ol>'
          '<ol reversed><li>b</li><li>a</li></ol>',
          options: const HtmlPlainTextOptions(listMarkers: true),
        ),
        '• one\n• two\n3. three\n4. four\ni. i\nii. ii\n2. b\n1. a',
      );
    });

    test('image alt text', () {
      expect(
        _text(
          '<p>Logo: <img src="cid:x" alt="Example Co"><img src="cid:y" alt=""></p>',
          options: const HtmlPlainTextOptions(imageAlt: true),
        ),
        'Logo: [Example Co]',
      );
    });

    test('link targets after links whose text differs', () {
      expect(
        _text(
          '<p><a href="https://example.com/offer">See the offer</a> or '
          '<a href="https://example.com">https://example.com</a> or '
          '<a href="mailto:ann@example.com">ann@example.com</a></p>',
          options: const HtmlPlainTextOptions(linkTargets: true),
        ),
        'See the offer <https://example.com/offer> or https://example.com or '
        'ann@example.com',
      );
    });

    test('quote prefixes per level', () {
      expect(
        _text(
          '<p>Reply</p><blockquote type="cite"><p>Old</p>'
          '<blockquote type="cite"><p>Older</p></blockquote></blockquote>',
          options: const HtmlPlainTextOptions(quotePrefixes: true),
        ),
        'Reply\n\n> Old\n\n> > Older',
      );
      expect(
        _text(
          '<p>Reply</p><div class="gmail_quote"><div class="gmail_attr">On '
          'Mon, Mar 3, 2025, Ann &lt;ann@example.com&gt; wrote:</div>'
          '<blockquote class="gmail_quote">Old</blockquote></div>',
          options: const HtmlPlainTextOptions(quotePrefixes: true),
        ),
        'Reply\n\n> On Mon, Mar 3, 2025, Ann <ann@example.com> wrote:\n> Old',
      );
    });

    test('maxLength caps the text', () {
      final html = '<p>${'word ' * 2000}</p>';
      final capped = _text(
        html,
        options: const HtmlPlainTextOptions(maxLength: 50),
      );
      expect(capped.length, lessThanOrEqualTo(50));
      expect(capped, startsWith('word word'));
      expect(
        _text(
          '<p>short</p>',
          options: const HtmlPlainTextOptions(maxLength: 50),
        ),
        'short',
      );
    });

    test('options compare by value', () {
      const options = HtmlPlainTextOptions(listMarkers: true, maxLength: 5);
      expect(
        options,
        const HtmlPlainTextOptions(listMarkers: true, maxLength: 5),
      );
      expect(options.copyWith(clearMaxLength: true).maxLength, isNull);
      expect(options.copyWith(imageAlt: true).imageAlt, isTrue);
      expect(options.hashCode, options.copyWith().hashCode);
    });
  });
}
