import 'dart:convert';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html_email_renderer_mime/html_email_renderer_mime.dart';

String _part(String type, String body, {String headers = ''}) =>
    'Content-Type: $type\r\n$headers\r\n$body';

String _multipart(
  String type,
  String boundary,
  List<String> parts, {
  String? location,
}) => _part(
  'multipart/$type; boundary=$boundary',
  '--$boundary\r\n${parts.join('\r\n--$boundary\r\n')}\r\n--$boundary--\r\n',
  headers: location == null ? '' : 'Content-Location: $location\r\n',
);

MimeEmail _parse(String source) =>
    parseMimeEmail(Uint8List.fromList(utf8.encode(source)));

String _image(
  String bytes,
  String location, {
  String id = 'map@example.test',
}) => _part(
  'image/png',
  bytes,
  headers: 'Content-ID: <$id>\r\nContent-Location: $location\r\n',
);

MimeEmail _twoHtmlParts() => _parse(
  _multipart('mixed', 'both', [
    _multipart('related', 'north', [
      _part(
        'text/html',
        '<base href="../shared/">\r\n'
            '<style>.map{background-image:URL("art/map.png")}</style>\r\n'
            '<p class="map"><a href="schedule.html">North schedule</a></p>\r\n'
            '<img src="art/map.png" srcset="cid:map%40example.test 1x, art/map.png 2x">\r\n'
            '<a href="https://north.example.test/campaign/message.html#north">North details</a>\r\n'
            '<p id="north">North notes</p>',
        headers:
            'Content-Location: https://north.example.test/campaign/message.html\r\n',
      ),
      _image('NORTH', 'https://north.example.test/shared/art/map.png'),
    ]),
    _multipart('related', 'south', [
      _part(
        'text/html',
        '<p><a href=schedule.html>South schedule</a></p>\r\n'
            '<img src=art/map.png>\r\n'
            '<div style="background:url(cid:map%40example.test)">South notes</div>\r\n'
            '<img src=missing.png>\r\n'
            '<img src=https://north.example.test/shared/art/map.png>',
        headers: 'Content-Location: agenda/message.html\r\n',
      ),
      _image('SOUTH', 'agenda/art/map.png'),
    ], location: 'https://south.example.test/portal/'),
  ]),
);

void main() {
  test('mixed HTML keeps local CIDs, locations and bases with their parts', () {
    final email = _twoHtmlParts();
    final body = email.html!;
    expect(email.htmlLocation, isNull);
    expect(body, isNot(contains('<base')));
    expect(
      body,
      contains('href="https://north.example.test/shared/schedule.html"'),
    );
    expect(
      body,
      contains('href="https://south.example.test/portal/agenda/schedule.html"'),
    );
    expect(body, contains('href="#north"'));
    expect(email.inlineParts.map((image) => image.contentId), [
      'map@example.test',
      'map@example.test',
    ]);
    final north = 'cid:${email.inlineParts[0].scopedContentId}';
    final south = 'cid:${email.inlineParts[1].scopedContentId}';
    expect(north, isNot(south));
    expect(body, contains('src="$north" srcset="$north, $north 2x"'));
    expect(body, contains('background-image:url("$north")'));
    expect(body, contains('src="$south"'));
    expect(body, contains('background:url(&quot;$south&quot;)'));
    expect(email.inlineImageBytes(north)!.bytes, ascii.encode('NORTH'));
    expect(email.inlineImageBytes(south)!.bytes, ascii.encode('SOUTH'));
    expect(email.inlineImageBytes('cid:map@example.test'), isNull);
    expect(email.inlineParts.map((image) => image.isReferenced), [true, true]);
    final resolver = email.imageResolver();
    for (final url in [
      'https://south.example.test/portal/agenda/missing.png',
      'https://north.example.test/shared/art/map.png',
    ]) {
      expect(body, contains(url));
      expect(
        resolver.resolveRequest(HtmlImageRequest(src: url)).blockedRemote,
        isTrue,
      );
    }
  });

  test(
    'an enclosing related group supplies resources to both mixed leaves',
    () {
      final email = _parse(
        _multipart('related', 'outer', [
          _multipart('mixed', 'body', [
            _part(
              'text/html',
              '<p><a href="details.html">First details</a></p>'
                  '<img src="cid:outer@example.test">',
              headers: 'Content-Location: first/index.html\r\n',
            ),
            _part(
              'text/html',
              '<p><a href="details.html">Second details</a></p>'
                  '<img src="../common.png">',
              headers: 'Content-Location: second/index.html\r\n',
            ),
          ]),
          _image('Shared', 'common.png', id: 'outer@example.test'),
        ], location: 'https://example.test/catalog/'),
      );
      expect(email.htmlLocation, Uri.parse('https://example.test/catalog/'));
      expect(
        email.html,
        contains('https://example.test/catalog/first/details.html'),
      );
      expect(
        email.html,
        contains('https://example.test/catalog/second/details.html'),
      );
      final cid = 'cid:${email.inlineParts.single.scopedContentId}';
      expect(
        RegExp(RegExp.escape('src="$cid"')).allMatches(email.html!),
        hasLength(2),
      );
      expect(email.inlineImageBytes(cid)?.bytes, ascii.encode('Shared'));
    },
  );

  test(
    'a plain footer preserves a single HTML body and its resource names',
    () {
      const html =
          '<base href="./assets/"><p>Body</p><img src="cid:map@example.test">';
      final email = _parse(
        _multipart('mixed', 'body', [
          _multipart('related', 'resources', [
            _part(
              'text/html',
              html,
              headers: 'Content-Location: https://example.test/current/\r\n',
            ),
            _image('Original name', 'photo.png'),
          ]),
          _part('text/plain', 'Footer'),
        ]),
      );
      expect(email.htmlLocation, Uri.parse('https://example.test/current/'));
      expect(email.html, startsWith(html));
      expect(email.inlineParts.single.scopedContentId, isNull);
      expect(
        email.inlineImageBytes('cid:map@example.test')?.bytes,
        ascii.encode('Original name'),
      );
    },
  );

  test('a baseless sibling does not inherit another body part location', () {
    final email = _parse(
      _multipart('mixed', 'bodies', [
        _part(
          'text/html',
          '<a href=details.html>First details</a>',
          headers:
              'Content-Location: https://first.example.test/a/index.html\r\n',
        ),
        _part(
          'text/html',
          '<a href=details.html>Second details</a><img src=logo.png>',
        ),
      ]),
    );
    expect(email.htmlLocation, isNull);
    expect(
      email.html,
      contains('href="https://first.example.test/a/details.html"'),
    );
    expect(email.html, contains('href=details.html>Second details'));
    expect(email.html, contains('src=logo.png'));
  });

  test('a direct inline image can also be referenced by its mixed siblings', () {
    final image = _part(
      'image/png',
      'Shared bytes',
      headers:
          'Content-Disposition: inline\r\nContent-ID: <photo@example.test>\r\n',
    );
    final email = _parse(
      _multipart('mixed', 'all', [
        _part('text/html', '<p>Photo</p><img src="cid:photo@example.test">'),
        _part('text/html', '<p>Closing note</p>'),
        image,
      ]),
    );
    final id = email.inlineParts.single.scopedContentId!;
    expect(
      RegExp(RegExp.escape('src="cid:$id"')).allMatches(email.html!),
      hasLength(2),
    );
    expect(
      email.inlineImageBytes('cid:$id')?.bytes,
      ascii.encode('Shared bytes'),
    );
    expect(
      email.inlineImageBytes('CID:PHOTO%40EXAMPLE.TEST')?.bytes,
      ascii.encode('Shared bytes'),
    );
  });

  test(
    'deep HTML uses the renderer nesting limit before its URLs are read',
    () {
      final email = _parse(
        _multipart('mixed', 'all', [
          _part(
            'text/html',
            '${'<span>' * 550}Deep notes${'</span>' * 550}'
                '<a href="details.html">Further details</a>',
            headers:
                'Content-Location: https://example.test/issue/index.html\r\n',
          ),
          _part('text/html', '<p>Closing note</p>'),
        ]),
      );
      final body = email.html!;
      expect(RegExp('<span>').allMatches(body).length, lessThan(550));
      expect(body, contains('Deep notes'));
      expect(body, contains('href="https://example.test/issue/details.html"'));
    },
  );

  testWidgets('links from both parts activate their own absolute targets', (
    tester,
  ) async {
    final destinations = <Uri?>[];
    final email = _parse(
      _multipart('mixed', 'body', [
        _part(
          'text/html',
          '<p><a href="schedule.html">North schedule</a></p>',
          headers:
              'Content-Location: https://north.example.test/dept/message.html\r\n',
        ),
        _part(
          'text/html',
          '<p><a href="schedule.html">South schedule</a></p>',
          headers:
              'Content-Location: https://south.example.test/portal/message.html\r\n',
        ),
      ]),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: email.toHtmlEmailView(
          config: HtmlRenderConfig(
            links: HtmlLinkCallbacks(
              onTap: (link) => destinations.add(link.uri),
            ),
          ),
        ),
      ),
    );
    for (final label in ['North schedule', 'South schedule']) {
      final text = tester.renderObject<RenderParagraph>(
        find.text(label, findRichText: true),
      );
      final ink = text
          .getBoxesForSelection(
            TextSelection(baseOffset: 0, extentOffset: label.length),
          )
          .first
          .toRect();
      await tester.tapAt(text.localToGlobal(ink.center));
      await tester.pump(const Duration(milliseconds: 350));
    }
    expect(destinations, [
      Uri.parse('https://north.example.test/dept/schedule.html'),
      Uri.parse('https://south.example.test/portal/schedule.html'),
    ]);
  });
}
