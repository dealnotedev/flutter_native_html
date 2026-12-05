import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/images/image_fetcher_io.dart';
import 'package:flutter_native_html/src/images/svg_sanitizer.dart';
import 'package:flutter_native_html/src/widget/html_image_placeholder.dart';
import 'package:flutter_test/flutter_test.dart';

/// Real sockets for the loopback server (the test binding answers every
/// request with 400).
class _RealHttp extends HttpOverrides {}

const _hostile =
    '<p>Hi <svg width="40" height="20" viewBox="0 0 40 20" onload="x()" '
    'xmlns:xlink="http://www.w3.org/1999/xlink" class="logo">'
    '<title>Company logo</title>'
    '<script>alert(1)</script>'
    '<foreignObject><div>html inside</div></foreignObject>'
    '<defs><linearGradient id="g"><stop offset="0" stop-color="#f00"/>'
    '</linearGradient></defs>'
    '<a href="https://evil.example/"><rect id="local" width="10" height="10" '
    'fill="url(http://t.example/p)" '
    'style="fill:url(#g);stroke:url(https://t.example/s)"/></a>'
    '<image href="https://t.example/i.png" width="5" height="5"/>'
    '<image href="data:image/png;base64,AAAA" width="5" height="5"/>'
    '<use xlink:href="https://t.example/u.svg#x"/><use href="#local"/>'
    '<animate attributeName="x" to="10"/><set attributeName="y" to="2"/>'
    '<style>@import url(https://t.example/a.css); '
    'rect { fill: url(https://t.example/b) }</style>'
    '</svg></p>';

const _simpleSvg =
    '<svg xmlns="http://www.w3.org/2000/svg" width="40" height="20" '
    'viewBox="0 0 40 20"><rect width="40" height="20" fill="#08f"/></svg>';

String _markupOf(String dataUri) {
  final comma = dataUri.indexOf(',');
  return Uri.decodeComponent(dataUri.substring(comma + 1));
}

Future<void> _pump(WidgetTester tester, String html, HtmlRenderConfig config) =>
    tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 400,
              child: HtmlEmailView(html: html, config: config),
            ),
          ),
        ),
      ),
    );

Future<void> _settle(WidgetTester tester, bool Function() done) async {
  for (var i = 0; i < 200 && !done(); i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump();
  }
}

void main() {
  group('inline svg', () {
    test(
      'becomes an image with sanitized markup and an alt from its title',
      () {
        final root = HtmlEmailParser().parse(_hostile).root;
        expect(root.querySelector('svg'), isNull);
        final image = root.querySelector('img')!;
        expect(image.attributes['alt'], 'Company logo');
        expect(image.attributes['width'], '40');
        expect(image.attributes['height'], '20');
        expect(image.attributes['class'], 'logo');
        final src = image.attributes['src']!;
        expect(src, startsWith('data:image/svg+xml;charset=utf-8,'));
        final markup = _markupOf(src);
        expect(markup, contains('xmlns="http://www.w3.org/2000/svg"'));
        expect(markup, contains('viewBox="0 0 40 20"'));
        expect(markup, contains('linearGradient'));
        expect(markup, contains('<rect'));
        expect(markup, contains('href="#local"'));
        expect(markup, contains('data:image/png;base64,AAAA'));
        expect(markup, contains('url(#g)'));
        for (final banned in [
          '<script',
          'alert(1)',
          'foreignObject',
          'html inside',
          'onload',
          'evil.example',
          't.example',
          '<animate',
          '<set',
          '@import',
        ]) {
          expect(markup, isNot(contains(banned)), reason: banned);
        }
      },
    );

    test('aria-hidden and decorative roles give an empty alt', () {
      for (final attributes in [
        'aria-hidden="true"',
        'role="presentation"',
        'role="none"',
      ]) {
        final root = HtmlEmailParser()
            .parse('<svg $attributes width="10" height="10"><rect/></svg>')
            .root;
        expect(
          root.querySelector('img')!.attributes['alt'],
          '',
          reason: attributes,
        );
      }
      final labelled = HtmlEmailParser()
          .parse('<svg aria-label="Chart" aria-hidden="true"><rect/></svg>')
          .root;
      expect(labelled.querySelector('img')!.attributes['alt'], 'Chart');
    });

    test('a percentage size becomes a style width', () {
      final root = HtmlEmailParser()
          .parse(
            '<svg width="50%" height="30" style="display:block"><rect/></svg>',
          )
          .root;
      final image = root.querySelector('img')!;
      expect(image.attributes['style'], 'width:50%;display:block');
      expect(image.attributes['height'], '30');
      expect(image.attributes.containsKey('width'), isFalse);
    });

    test('oversized markup or no data images removes the svg', () {
      final oversized = HtmlEmailParser(
        sanitizer: const HtmlSanitizer(maxInlineSvgCharacters: 50),
      ).parse('<p>A<svg width="10"><rect width="10" height="10"/></svg>B</p>');
      expect(oversized.root.querySelector('img'), isNull);
      expect(oversized.root.querySelector('svg'), isNull);
      final noData = HtmlEmailParser(
        sanitizer: const HtmlSanitizer(allowDataUriImages: false),
      ).parse('<p>A<svg><rect/></svg>B</p>');
      expect(noData.root.querySelector('img'), isNull);
      expect(noData.root.querySelector('svg'), isNull);
    });
  });

  group('the SVG builder', () {
    testWidgets('receives the sanitized markup and the size', (tester) async {
      final seen = <HtmlSvgImage>[];
      await _pump(
        tester,
        _hostile,
        HtmlRenderConfig(
          svgBuilder: (context, svg) {
            seen.add(svg);
            return const ColoredBox(
              key: ValueKey('svg'),
              color: Color(0xFF0088FF),
            );
          },
        ),
      );
      await _settle(tester, () => seen.isNotEmpty);
      final svg = seen.last;
      expect(svg.markup, isNot(contains('<script')));
      expect(svg.markup, contains('<rect'));
      expect(svg.intrinsicSize, const Size(40, 20));
      expect(svg.aspectRatio, 2);
      expect(svg.info.alt, 'Company logo');
      // The builder's widget fills the image's box.
      expect(
        tester.getSize(find.byKey(const ValueKey('svg'))),
        const Size(40, 20),
      );
    });

    testWidgets('an img with an SVG data source', (tester) async {
      final seen = <HtmlSvgImage>[];
      final uri =
          'data:image/svg+xml;base64,${base64Encode(utf8.encode(_simpleSvg))}';
      await _pump(
        tester,
        '<img src="$uri" alt="Badge">',
        HtmlRenderConfig(
          svgBuilder: (context, svg) {
            seen.add(svg);
            return const SizedBox.expand(key: ValueKey('svg'));
          },
        ),
      );
      await _settle(tester, () => seen.isNotEmpty);
      // Sized by the SVG's own width and height.
      expect(
        tester.getSize(find.byKey(const ValueKey('svg'))),
        const Size(40, 20),
      );
    });

    testWidgets('a cid attachment recognised by its bytes', (tester) async {
      final seen = <HtmlSvgImage>[];
      await _pump(
        tester,
        '<img src="cid:badge" width="80" height="40">',
        HtmlRenderConfig(
          imageResolver: DefaultHtmlImageResolver(
            inlineAttachments: {'badge': utf8.encode('﻿  $_simpleSvg')},
          ),
          svgBuilder: (context, svg) {
            seen.add(svg);
            return const SizedBox.expand(key: ValueKey('svg'));
          },
        ),
      );
      await _settle(tester, () => seen.isNotEmpty);
      expect(seen.single.markup, contains('<rect'));
      // The declared size wins.
      expect(
        tester.getSize(find.byKey(const ValueKey('svg'))),
        const Size(80, 40),
      );
    });

    testWidgets('without a builder the alt text shows, as before', (
      tester,
    ) async {
      final uri = 'data:image/svg+xml,${Uri.encodeComponent(_simpleSvg)}';
      final errors = <Object>[];
      await _pump(
        tester,
        '<p>Badge: <img src="$uri" alt="Verified"></p>',
        HtmlRenderConfig(onImageError: (_, error) => errors.add(error)),
      );
      await _settle(tester, () => find.text('Verified').evaluate().isNotEmpty);
      expect(find.text('Verified'), findsOneWidget);
      expect(
        errors.single,
        isA<HtmlImageLoadException>().having(
          (e) => e.failure,
          'failure',
          HtmlImageLoadFailure.undecodable,
        ),
      );
    });

    testWidgets('without a builder an inline svg keeps an empty box', (
      tester,
    ) async {
      final errors = <Object>[];
      await _pump(
        tester,
        '<p>Star <svg width="24" height="24" viewBox="0 0 24 24">'
        '<path d="M0 0h24v24H0z"/></svg> rated</p>'
        '<p>Logo <svg width="120" height="40"><title>ACME</title>'
        '<rect width="120" height="40"/></svg></p>'
        '<p>Wide <svg viewBox="0 0 600 100"><rect/></svg>end</p>',
        HtmlRenderConfig(onImageError: (_, error) => errors.add(error)),
      );
      for (var i = 0; i < 5; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)),
        );
        await tester.pump();
      }
      expect(find.byType(HtmlImagePlaceholder), findsNothing);
      expect(find.text('ACME'), findsNothing);
      expect(errors, isEmpty);
      // The declared boxes are kept: 'rated' sits 24px after 'Star '.
      final star = tester.getRect(
        find.textContaining('Star', findRichText: true),
      );
      expect(star.height, greaterThanOrEqualTo(24));
      // No declared box: no room taken.
      final wide = tester.getRect(
        find.textContaining('Wide', findRichText: true),
      );
      expect(wide.height, lessThan(30));
      // The parsed image says where it came from.
      final image = HtmlEmailParser()
          .parse('<svg width="10" height="10"><rect/></svg>')
          .root
          .querySelector('img')!;
      expect(image.attributes[HtmlSanitizer.inlineSvgAttribute], '');
    });

    testWidgets('relative and missing sizes follow the browser', (
      tester,
    ) async {
      await _pump(
        tester,
        '<p style="font-size:20px;margin:0"><svg width="1em" height="1em" '
        'viewBox="0 0 10 10" class="em"><rect/></svg></p>'
        '<div><svg viewBox="0 0 600 100" class="full"><rect/></svg></div>',
        HtmlRenderConfig(
          svgBuilder: (context, svg) =>
              SizedBox.expand(key: ValueKey(svg.info.attributes['class']!)),
        ),
      );
      await _settle(
        tester,
        () => find.byKey(const ValueKey('full')).evaluate().isNotEmpty,
      );
      expect(
        tester.getSize(find.byKey(const ValueKey('em'))),
        const Size(20, 20),
      );
      final full = tester.getSize(find.byKey(const ValueKey('full')));
      expect(full.width, 400);
      expect(full.height, closeTo(400 / 6, 0.5));
    });

    test('the markup handed to the host is well-formed XML text', () {
      final markup = htmlSanitizeSvg(
        '<svg width="10" height="10"><text>a b &amp; c</text></svg>',
      )!.markup;
      expect(markup, contains('a&#160;b &amp; c'));
      expect(markup, isNot(contains('&nbsp;')));
    });

    testWidgets('a builder that returns null shows the fallback', (
      tester,
    ) async {
      final uri = 'data:image/svg+xml,${Uri.encodeComponent(_simpleSvg)}';
      await _pump(
        tester,
        '<p><img src="$uri" alt="Verified"></p>',
        HtmlRenderConfig(svgBuilder: (context, svg) => null),
      );
      await _settle(tester, () => find.text('Verified').evaluate().isNotEmpty);
      expect(find.text('Verified'), findsOneWidget);
    });

    group('remote', () {
      HttpOverrides? previous;
      setUp(() {
        previous = HttpOverrides.current;
        HttpOverrides.global = _RealHttp();
        debugResetHtmlImageNetwork();
      });
      tearDown(() {
        debugResetHtmlImageNetwork();
        HttpOverrides.global = previous;
      });

      testWidgets('a remote image recognised by its bytes', (tester) async {
        late HttpServer server;
        await tester.runAsync(() async {
          server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
          server.listen((request) async {
            // A wrong content type: the bytes are sniffed.
            request.response
              ..headers.contentType = ContentType('application', 'octet-stream')
              ..write('<?xml version="1.0"?>\n<!-- logo -->\n$_simpleSvg');
            await request.response.close();
          });
        });
        addTearDown(() => tester.runAsync(() => server.close(force: true)));
        final seen = <HtmlSvgImage>[];
        await _pump(
          tester,
          '<img src="http://127.0.0.1:${server.port}/logo">',
          HtmlRenderConfig(
            imageResolver: const DefaultHtmlImageResolver(
              remoteImages: HtmlRemoteImagePolicy(
                mode: HtmlRemoteImageMode.allow,
                blockPrivateNetworks: false,
              ),
            ),
            svgBuilder: (context, svg) {
              seen.add(svg);
              return const SizedBox.expand();
            },
          ),
        );
        await _settle(tester, () => seen.isNotEmpty);
        expect(seen, isNotEmpty);
        expect(seen.last.markup, contains('<rect'));
        debugResetHtmlImageNetwork();
      });
    });
  });

  group('size rules', () {
    test('the declared size wins, then the SVG size, then its ratio', () {
      expect(
        htmlSvgObjectSize(width: 50, height: 60, svgSize: const Size(40, 20)),
        const Size(50, 60),
      );
      expect(
        htmlSvgObjectSize(svgSize: const Size(40, 20), ratio: 2),
        const Size(40, 20),
      );
      expect(htmlSvgObjectSize(width: 100, ratio: 2), const Size(100, 50));
      // Contained in the 300x150 default object size.
      expect(htmlSvgObjectSize(ratio: 4), const Size(300, 75));
      expect(htmlSvgObjectSize(ratio: 1), const Size(150, 150));
      expect(htmlSvgObjectSize(), const Size(300, 150));
    });

    test('absolute lengths and the viewBox are read', () {
      final svg = htmlSanitizeSvg(
        '<svg width="1in" height="48pt" viewBox="0 0 30 10"><rect/></svg>',
      )!;
      expect(svg.size, const Size(96, 64));
      expect(svg.aspectRatio, 3);
      expect(htmlSanitizeSvg('<svg width="50%"><rect/></svg>')!.size, isNull);
      expect(htmlSanitizeSvg('<p>not svg</p>'), isNull);
    });
  });
}
