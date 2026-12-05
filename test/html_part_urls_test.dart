import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('uses the part base without interpreting comments or CSS strings', () {
    const source = '''
<head><base href="../shared/"></head>
<style>
.hero { background-image: url("images/a.png"); }
.label::before { content: "url(images/literal.png)"; }
</style>
<!-- <a href="comment.html"> -->
<p data-note='keep this exactly'><a href="guide.html?one=1&amp;two=2">Guide</a></p>
''';
    final rewritten = rewriteHtmlPartUrls(
      source,
      documentUri: Uri.parse('http://dispatch.example.test/local/mail.html'),
    );

    expect(rewritten, contains('<head></head>'));
    expect(
      rewritten,
      contains('url("http://dispatch.example.test/shared/images/a.png")'),
    );
    expect(rewritten, contains('content: "url(images/literal.png)"'));
    expect(rewritten, contains('<!-- <a href="comment.html"> -->'));
    expect(rewritten, contains("data-note='keep this exactly'"));
    expect(
      rewritten,
      contains(
        'href="http://dispatch.example.test/shared/guide.html?one=1&amp;two=2"',
      ),
    );
  });

  test('keeps inline data beside a relative candidate and scopes each URL', () {
    const source =
        '<img src="cid:thumbnail@example.test" '
        'srcset="data:image/png;base64,AAAA 1x, ../art/route.png 2x" '
        'style="background:url(./badge.png)">';
    final imageUrls = <String>[];
    final base = Uri.parse('https://dispatch.example.test/updates/mail.html');
    final rewritten = rewriteHtmlPartUrls(
      source,
      documentUri: base,
      localImageUrl: (url, location) {
        expect(location, base);
        imageUrls.add(url);
        return url.startsWith('cid:') ? 'cid:part-1@example.test' : null;
      },
    );

    expect(rewritten, contains('src="cid:part-1@example.test"'));
    expect(rewritten, contains('data:image/png;base64,AAAA'));
    expect(
      rewritten,
      contains('https://dispatch.example.test/art/route.png 2x'),
    );
    expect(
      rewritten,
      contains('https://dispatch.example.test/updates/badge.png'),
    );
    expect(
      imageUrls,
      containsAll([
        'cid:thumbnail@example.test',
        'https://dispatch.example.test/art/route.png',
        'https://dispatch.example.test/updates/badge.png',
      ]),
    );
  });

  test('rewrites wire-format CRLF HTML without changing adjacent markup', () {
    const source =
        '<!doctype html>\r\n'
        '<head><base href="../public/"></head>\r\n'
        '<!-- layout marker -->\r\n'
        '<p><a href="guide.html">Open the guide</a></p>\r\n'
        '<img src="logo.png" width="48" height="32" alt="Logo">\r\n';
    final rewritten = rewriteHtmlPartUrls(
      source,
      documentUri: Uri.parse('https://dispatch.example.test/updates/mail.html'),
    );

    expect(rewritten, contains('<!-- layout marker -->'));
    expect(
      rewritten,
      contains(
        '<a href="https://dispatch.example.test/public/guide.html">Open the guide</a>',
      ),
    );
    expect(
      rewritten,
      contains(
        '<img src="https://dispatch.example.test/public/logo.png" width="48" height="32" alt="Logo">',
      ),
    );
  });

  test('noscript fallback URLs inherit the containing part base', () {
    const source =
        '<head><base href="../shared/"></head><body>'
        '<noscript><a href="guide.html"><img src="logo.png" alt="Guide"></a>'
        '</noscript></body>';
    final rewritten = rewriteHtmlPartUrls(
      source,
      documentUri: Uri.parse('https://dispatch.example.test/updates/mail.html'),
    );

    expect(
      rewritten,
      contains(
        '<noscript><a href="https://dispatch.example.test/shared/guide.html">',
      ),
    );
    expect(
      rewritten,
      contains(
        '<img src="https://dispatch.example.test/shared/logo.png" alt="Guide">',
      ),
    );
  });
}
