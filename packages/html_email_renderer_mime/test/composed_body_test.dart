import 'dart:convert';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html_email_renderer_mime/html_email_renderer_mime.dart';

String _part(String type, String body, {String headers = ''}) =>
    'Content-Type: $type\r\n$headers\r\n$body';

String _multipart(String type, String boundary, List<String> parts) => _part(
  'multipart/$type; boundary=$boundary',
  '--$boundary\r\n${parts.join('\r\n--$boundary\r\n')}\r\n--$boundary--\r\n',
);

MimeEmail _parse(String source) =>
    parseMimeEmail(Uint8List.fromList(utf8.encode(source)));

String _image(String body, {String? id, String? location}) => _part(
  'image/png',
  body,
  headers:
      '${id == null ? '' : 'Content-ID: <$id>\r\n'}'
      '${location == null ? '' : 'Content-Location: $location\r\n'}',
);

void main() {
  test('CID backgrounds and Content-Location use the chosen alternative', () {
    String related(String boundary, String name) =>
        _multipart('related', boundary, [
          _part(
            'text/html',
            '<p style="background-image:url(cid:logo@example.test)">$name</p>'
                '<img src="./photo.png">',
            headers: 'Content-Location: https://example.test/issue/\r\n',
          ),
          _image('$name logo', id: 'logo@example.test', location: './logo.png'),
          _image('$name photo', location: './photo.png'),
        ]);
    final email = _parse(
      _multipart('alternative', 'alt', [
        related('early', 'Early'),
        related('selected', 'Selected'),
      ]),
    );

    expect(email.html, contains('Selected'));
    expect(email.inlineParts.map((part) => part.partPath), ['2.2', '2.3']);
    expect(
      email.inlineImageBytes('cid:logo@example.test')?.bytes,
      ascii.encode('Selected logo'),
    );
    expect(
      email.inlineImageBytes('https://example.test/issue/logo.png')?.bytes,
      ascii.encode('Selected logo'),
    );
    expect(
      email.inlineImageBytes('https://example.test/issue/photo.png')?.bytes,
      ascii.encode('Selected photo'),
    );
    expect(email.warnings, isEmpty);
  });

  test('a selected HTML part cannot borrow a CID from a discarded branch', () {
    final email = _parse(
      _multipart('alternative', 'alt', [
        _multipart('related', 'related', [
          _part('text/html', '<p>Earlier</p>'),
          _image('earlier resource', id: 'logo@example.test'),
        ]),
        _part('text/html', '<img src="cid:logo@example.test">'),
      ]),
    );

    expect(email.inlineParts, isEmpty);
    expect(email.inlineImageBytes('cid:logo@example.test'), isNull);
  });

  test('empty later HTML leaves the previous related branch selected', () {
    String related(String boundary, String html, String primary) => _multipart(
      'related',
      boundary,
      [_part('text/html', html), _image(primary, id: 'photo@example.test')],
    );
    final email = _parse(
      _multipart('alternative', 'alt', [
        related('displayed', '<img src=cid:photo@example.test>', 'Displayed'),
        related('empty', ' ', 'Unselected'),
      ]),
    );

    expect(email.inlineParts.single.partPath, '1.2');
    expect(
      email.inlineImageBytes('cid:photo@example.test')?.bytes,
      ascii.encode('Displayed'),
    );
  });

  test(
    'loose CID attachment in the enclosing mixed part remains available',
    () {
      final email = _parse(
        _multipart('mixed', 'mixed', [
          _multipart('alternative', 'alt', [
            _multipart('mixed', 'early', [
              _part('text/html', '<p>Earlier</p>'),
              _image('earlier resource', id: 'logo@example.test'),
            ]),
            _part('text/html', '<img src="cid:logo@example.test">'),
          ]),
          _image('enclosing resource', id: 'logo@example.test'),
        ]),
      );

      expect(email.inlineParts.single.partPath, '2');
      expect(
        email.inlineImageBytes('cid:logo@example.test')?.bytes,
        ascii.encode('enclosing resource'),
      );
    },
  );

  test(
    'a related resource takes precedence over an enclosing CID attachment',
    () {
      final email = _parse(
        _multipart('mixed', 'mixed', [
          _image('Loose', id: 'photo@example.test'),
          _multipart('related', 'related', [
            _part('text/html', '<img src="cid:photo@example.test">'),
            _image('Related', id: 'photo@example.test'),
          ]),
        ]),
      );

      expect(email.inlineParts.single.partPath, '2.2');
      expect(
        email.inlineImageBytes('cid:photo@example.test')?.bytes,
        ascii.encode('Related'),
      );
      expect(email.attachments.single.bytes, ascii.encode('Loose'));
    },
  );

  test('mixed body keeps HTML text and decodes each flowed text part', () {
    final email = _parse(
      _multipart('mixed', 'mixed', [
        _part('text/html', '<p>Message <b>body</b></p>'),
        _part(
          'text/plain; format=flowed; delsp=yes',
          'Legal foot \r\ner\r\n> Previous \r\n> reply',
        ),
        _part('text/plain; format=flowed', 'Other \r\nfooter'),
      ]),
    );

    expect(email.isComposedBody, isTrue);
    expect(email.plainText?.format, HtmlPlainTextFormat.fixed);
    expect(
      email.plainText?.text,
      'Message body\nLegal footer\n> Previousreply\nOther footer',
    );
    expect(
      email.toHtmlEmailView(preferPlainText: true)?.plainText,
      email.plainText?.text,
    );
    expect(email.html, contains('Legal footer'));
  });

  test('authored plain alternative takes precedence over generated text', () {
    final email = _parse(
      _multipart('alternative', 'alt', [
        _part('text/plain', 'Authored text'),
        _multipart('mixed', 'mixed', [
          _part('text/html', '<p>Rendered body</p>'),
          _part('text/plain', 'Rendered footer'),
        ]),
      ]),
    );

    expect(email.html, contains('Rendered body'));
    expect(email.plainText?.text, 'Authored text');
  });

  test(
    'box and sliver views apply MIME image defaults and preserve overrides',
    () {
      final email = _parse(
        _multipart('related', 'related', [
          _part(
            'text/html',
            '<img src="./photo.png">',
            headers: 'Content-Location: https://example.test/issue/\r\n',
          ),
          _image('Embedded', id: 'photo@example.test', location: './photo.png'),
        ]),
      );
      for (final config in [
        email.toHtmlEmailView()!.config,
        email.toSliverHtmlEmail()!.config,
      ]) {
        expect(config.baseUri, email.htmlLocation);
        expect(config.imageResolver, isA<MimeEmailImageResolver>());
        final result = config.imageResolver.resolveRequest(
          HtmlImageRequest(
            src: './photo.png',
            kind: HtmlImageKind.background,
            documentBaseUri: config.baseUri,
          ),
        );
        expect(result.hasImage, isTrue);
        expect(
          config.imageResolver
              .resolveRequest(
                const HtmlImageRequest(
                  src: 'https://example.test/external.png',
                ),
              )
              .blockedRemote,
          isTrue,
        );
      }

      final explicitBase = Uri.parse('https://override.example.test/');
      const custom = DefaultHtmlImageResolver(maxDecodedImageDimension: 400);
      final requested = HtmlRenderConfig(
        baseUri: explicitBase,
        imageResolver: custom,
      );
      expect(email.toHtmlEmailView(config: requested)?.config, same(requested));
      expect(
        email.toSliverHtmlEmail(config: requested)?.config,
        same(requested),
      );
    },
  );

  testWidgets('both readers paint flowed text and HTML body in mixed mail', (
    tester,
  ) async {
    final email = _parse(
      _multipart('mixed', 'mixed', [
        _part('text/html', '<p>Message <b>body</b></p>'),
        _part('text/plain; format=flowed; delsp=yes', 'Legal foot \r\ner'),
      ]),
    );
    for (final preferPlainText in [false, true]) {
      for (final view in <Widget>[
        email.toHtmlEmailView(preferPlainText: preferPlainText)!,
        CustomScrollView(
          slivers: [email.toSliverHtmlEmail(preferPlainText: preferPlainText)!],
        ),
      ]) {
        await tester.pumpWidget(MaterialApp(home: Scaffold(body: view)));
        await tester.pumpAndSettle();
        final rendered = tester
            .widgetList<RichText>(find.byType(RichText))
            .map((widget) => widget.text.toPlainText())
            .join('\n');
        final mode = '${view.runtimeType}, preferPlainText=$preferPlainText';
        expect(rendered, contains('Message body'), reason: mode);
        expect(rendered, contains('Legal footer'), reason: mode);
      }
    }
  });
}
