import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_native_html/src/images/image_fetcher_io.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fixtures.dart';
import 'support/hosts.dart';
import 'support/html_fuzz.dart';
import 'support/network_sentinel.dart';
import 'support/painted_shapes.dart';
import 'support/perf.dart';
import 'support/render_contract.dart';
import 'support/synthetic_emails.dart';

void main() {
  testWidgets(
    'paint recorder includes decorations and transforms before clipping',
    (tester) async {
      const paint = Color(0xff119933);
      final marker = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: RepaintBoundary(
              key: marker,
              child: const ClipRect(
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: ColoredBox(color: paint),
                ),
              ),
            ),
          ),
        ),
      );
      final shapes = paintedShapes(tester, find.byKey(marker));
      expect(filledWith(shapes, paint), hasLength(1), reason: '$shapes');
      expect(
        filledWith(shapes, paint).single.bounds,
        const Rect.fromLTWH(0, 0, 20, 20),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: RepaintBoundary(
              key: marker,
              child: ClipRect(
                child: Transform.scale(
                  scale: 2,
                  alignment: Alignment.topLeft,
                  child: const SizedBox(
                    width: 20,
                    height: 20,
                    child: ColoredBox(color: paint),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      expect(
        filledWith(
          paintedShapes(tester, find.byKey(marker)),
          paint,
        ).single.bounds,
        const Rect.fromLTWH(0, 0, 20, 20),
      );
    },
  );

  testWidgets('text rectangles follow layout without using semantics labels', (
    tester,
  ) async {
    await pumpHtmlEmail(
      tester,
      '<p style="width:120px">Words enter another line below</p>',
      width: 120,
    );
    expect(
      textRect(tester, 'below').top,
      greaterThan(textRect(tester, 'Words').top),
    );
    expect(renderedText(tester), contains('Words enter another line below'));
  });

  testWidgets(
    'network sentinel separately counts clients, sockets, lookups and requests',
    (tester) async {
      final previousHttp = HttpOverrides.current;
      final previousIo = IOOverrides.current;
      final sentinel = await NetworkSentinel.start(tester);
      try {
        await tester.runAsync(() async {
          await debugHtmlImageLookup('img.example.test');
          final client = HttpClient();
          try {
            final request = await client.getUrl(
              Uri.parse('http://${sentinel.loopbackHost}/fixture'),
            );
            await (await request.close()).drain<void>();
          } finally {
            client.close(force: true);
          }
        });
        expect(sentinel.httpClientsCreated, 1);
        expect(sentinel.socketConnects, greaterThan(0));
        expect(sentinel.lookups, ['img.example.test']);
        expect(sentinel.acceptedConnections, 1);
        expect(sentinel.requestedPaths, {'/fixture'});
      } finally {
        await sentinel.stop(tester);
      }
      expect(HttpOverrides.current, same(previousHttp));
      expect(IOOverrides.current, same(previousIo));
    },
  );

  test('fixture files use reserved domains and normalize line endings', () {
    final files = syntheticFixtures();
    expect(
      files,
      containsAll([
        'newsletter_full.html',
        'privacy_everything.html',
        'rtl_document.html',
      ]),
    );
    for (final file in files) {
      final html = readSyntheticFixture(file);
      expect(html, isNot(contains('\r')));
      expect(
        html.length,
        lessThanOrEqualTo(
          file == 'newsletter_full.html' ? 48 * 1024 : 12 * 1024,
        ),
      );
      for (final match in RegExp(
        r'https?://([A-Za-z0-9.\-]+)',
      ).allMatches(html)) {
        final host = match[1]!;
        expect(
          host == 'example.com' ||
              host == 'example.org' ||
              host.endsWith('.test') ||
              host.endsWith('.invalid'),
          isTrue,
          reason: file,
        );
      }
    }
    expect(syntheticNewsletter(3), syntheticNewsletter(3));
    expect(syntheticThread(20), syntheticThread(20));
    expect(syntheticPlainText(5).length, 5120);
  });

  test('fuzz generation, byte limits and minimization are deterministic', () {
    for (final profile in HtmlFuzzProfile.values) {
      final first = HtmlFuzzGenerator(51, profile: profile, maxBytes: 400);
      final second = HtmlFuzzGenerator(51, profile: profile, maxBytes: 400);
      for (var index = 0; index < 12; index++) {
        final a = first.next();
        final b = second.next();
        expect(a.html, b.html);
        expect(a.markers, b.markers);
        expect(a.html.length, lessThanOrEqualTo(400));
      }
    }
    expect(
      minimizeHtml(
        '<p>discard</p><p title="extra">retain</p>',
        (value) => value.contains('retain'),
      ),
      '<p>retain</p>',
    );
  });

  test('sample medians and renderer classification use stable values', () {
    final odd = HtmlPerfSample(
      'test',
      'run',
      2,
      [10, 3, 7].map((n) => Duration(milliseconds: n)).toList(),
    );
    final even = HtmlPerfSample(
      'test',
      'run',
      2,
      [10, 3].map((n) => Duration(milliseconds: n)).toList(),
    );
    expect(odd.median, const Duration(milliseconds: 7));
    expect(even.median, const Duration(microseconds: 6500));
    expect(
      renderClassesIn(
        'class RenderA extends RenderBox {} class _RenderB extends RenderProxyBox {}',
      ),
      {'RenderA', '_RenderB'},
    );
  });
}
