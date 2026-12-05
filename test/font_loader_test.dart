import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show ByteData, FontLoader, Uint8List;
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/synthetic_font.dart';

String _fontData([int advance = 2000]) =>
    'data:font/ttf;base64,${base64Encode(syntheticFont(advance: advance))}';

String _html(String source, {String family = 'Brand', String? range}) =>
    '<style>@font-face { font-family:"$family"; src:url("$source") '
    'format("TRUETYPE"); font-weight:400; '
    '${range == null ? '' : 'unicode-range:$range;'} }'
    'p {font:14px "$family"} </style><p>AB</p>';

Widget _view(
  String html,
  HtmlRenderConfig config, {
  HtmlEmailController? controller,
}) => MaterialApp(
  home: Material(
    child: HtmlEmailView(html: html, config: config, controller: controller),
  ),
);

double _width(WidgetTester tester) {
  final paragraph = tester
      .renderObjectList<RenderParagraph>(find.byType(RichText))
      .lastWhere((paragraph) => paragraph.text.toPlainText() == 'AB');
  final painter = TextPainter(
    text: paragraph.text,
    textDirection: paragraph.textDirection,
  )..layout();
  final width = painter.width;
  painter.dispose();
  return width;
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pumpAndSettle();
  // FontLoader posts a system message from outside the fake test clock.
  // Let Flutter receive it and pump the relayout it schedules.
  await tester.runAsync(() => Future<void>(() {}));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('disabled font loader keeps installed fallback', (tester) async {
    await tester.pumpWidget(
      _view(_html(_fontData()), const HtmlRenderConfig()),
    );
    await _settle(tester);
    expect(_width(tester), 28);
  });

  testWidgets('inline face swaps once and reopens with its registered font', (
    tester,
  ) async {
    final requests = <HtmlFontRequest>[];
    final gate = Completer<void>();
    Future<Uint8List?> load(HtmlFontRequest request) async {
      requests.add(request);
      await gate.future;
      return HtmlFontRequest.loadWithPolicy(request);
    }

    final html = _html(_fontData());
    final config = HtmlRenderConfig(fontLoader: load);
    final before = HtmlEmailView.debugDocumentBuildCount;
    await tester.pumpWidget(_view(html, config));
    expect(_width(tester), 28);
    gate.complete();
    await _settle(tester);
    expect(_width(tester), closeTo(56, 0.001));
    expect(HtmlEmailView.debugDocumentBuildCount, before + 2);
    final request = requests.single;
    expect(request.kind, HtmlFontSourceKind.inline);
    expect(request.format, 'truetype');
    expect(request.weight, '400');
    expect(request.family, 'Brand');
    expect(request.toString().length, lessThan(100));
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(_view(html, config));
    expect(_width(tester), closeTo(56, 0.001));
    expect(requests, hasLength(1));
  });

  testWidgets('private, single-label and unsafe port fonts stay blocked', (
    tester,
  ) async {
    final requests = <HtmlFontRequest>[];
    final config = HtmlRenderConfig(
      imageResolver: const DefaultHtmlImageResolver(allowRemoteImages: true),
      fontLoader: (request) async {
        requests.add(request);
        return null;
      },
    );
    for (final source in [
      'https://127.0.0.1/font.ttf',
      'https://intranet/font.ttf',
      'https://fonts.example.test:25/font.ttf',
    ]) {
      await tester.pumpWidget(_view(_html(source), config));
      await _settle(tester);
    }
    expect(requests, isEmpty);
    expect(_width(tester), 28);
  });

  testWidgets('remote fonts enter the loader only after consent', (
    tester,
  ) async {
    final requests = <HtmlFontRequest>[];
    final controller = HtmlEmailController();
    addTearDown(controller.dispose);
    final config = HtmlRenderConfig(
      fontLoader: (request) async {
        requests.add(request);
        return null;
      },
    );
    await tester.pumpWidget(
      _view(
        _html('https://fonts.example.test/font.ttf'),
        config,
        controller: controller,
      ),
    );
    expect(requests, isEmpty);
    expect(controller.loadRemoteImages(), isTrue);
    await _settle(tester);
    expect(requests.single.kind, HtmlFontSourceKind.remote);
  });

  testWidgets('relative fonts use the same URL rewriter as images', (
    tester,
  ) async {
    final requests = <HtmlFontRequest>[];
    final config = HtmlRenderConfig(
      baseUri: Uri.parse('https://fonts.example.test/message/'),
      imageResolver: DefaultHtmlImageResolver(
        remoteImages: HtmlRemoteImagePolicy.allowAll.copyWith(
          urlRewriter: HtmlImageProxy(
            Uri.parse('https://proxy.example.test/fetch'),
          ),
        ),
      ),
      fontLoader: (request) async {
        requests.add(request);
        return null;
      },
    );
    await tester.pumpWidget(_view(_html('font.ttf'), config));
    await _settle(tester);
    final request = requests.single;
    expect(request.originalSource, 'font.ttf');
    final fetched = Uri.parse(request.source);
    expect(fetched.host, 'proxy.example.test');
    expect(
      fetched.queryParameters['url'],
      'https://fonts.example.test/message/font.ttf',
    );
  });

  testWidgets('unused families and unmatched Unicode subsets are skipped', (
    tester,
  ) async {
    final requests = <HtmlFontRequest>[];
    final config = HtmlRenderConfig(
      fontLoader: (request) async {
        requests.add(request);
        return null;
      },
    );
    await tester.pumpWidget(
      _view(
        '<style>@font-face{font-family:Unused;src:url(cid:unused)}'
        '@font-face{font-family:Brand;src:url(cid:emoji);unicode-range:U+1F6??}'
        '@font-face{font-family:Brand;src:url(cid:latin);unicode-range:U+4?}'
        'p{font-family:Brand}</style><p>AB</p>',
        config,
      ),
    );
    await _settle(tester);
    expect(requests.map((request) => request.source), ['cid:latin']);
  });

  testWidgets('eligible font attempts are capped at sixteen', (tester) async {
    final requests = <HtmlFontRequest>[];
    final config = HtmlRenderConfig(
      fontLoader: (request) async {
        requests.add(request);
        return null;
      },
    );
    final faces = [
      for (var i = 0; i < 20; i++)
        '@font-face{font-family:Brand;src:url(cid:face$i)}',
    ].join();
    await tester.pumpWidget(
      _view('<style>${faces}p{font-family:Brand}</style><p>AB</p>', config),
    );
    await _settle(tester);
    expect(requests.length, HtmlFontRequest.maxFacesPerMessage);
  });

  testWidgets('invalid and oversized faces fall through in source order', (
    tester,
  ) async {
    final seen = <String>[];
    final errors = <Object>[];
    final config = HtmlRenderConfig(
      onError: (error, _) => errors.add(error),
      fontLoader: (request) async {
        seen.add(request.source);
        return switch (request.source) {
          'cid:large' => Uint8List(HtmlFontRequest.maxFaceBytes + 1),
          'cid:invalid' => Uint8List(10),
          _ => throw StateError('unavailable'),
        };
      },
    );
    await tester.pumpWidget(
      _view(
        '<style>@font-face{font-family:Brand;src:local("Brand"),'
        'url(cid:large),url(cid:invalid),url(cid:error)}'
        'p{font:14px Brand}</style><p>AB</p>',
        config,
      ),
    );
    await _settle(tester);
    expect(seen, ['cid:large', 'cid:invalid', 'cid:error']);
    expect(errors.single, isA<StateError>());
    expect(_width(tester), 28);
  });

  testWidgets('disposing a view abandons pending fonts', (tester) async {
    final errors = <Object>[];
    final answer = Completer<Uint8List?>();
    await tester.pumpWidget(
      _view(
        _html('cid:face'),
        HtmlRenderConfig(
          fontLoader: (_) => answer.future,
          onError: (error, _) => errors.add(error),
        ),
      ),
    );
    await tester.pumpWidget(const SizedBox());
    answer.completeError(StateError('late error'));
    await _settle(tester);
    expect(errors, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a cached app family is shadowed only in its declaring message', (
    tester,
  ) async {
    final font = FontLoader('IsolationBrand')
      ..addFont(
        Future.value(ByteData.sublistView(syntheticFont(advance: 1500))),
      );
    await font.load();
    final config = HtmlRenderConfig(fontLoader: HtmlFontRequest.loadWithPolicy);
    await tester.pumpWidget(
      _view(_html(_fontData(), family: 'IsolationBrand'), config),
    );
    await _settle(tester);
    expect(_width(tester), closeTo(56, 0.001));
    await tester.pumpWidget(
      _view('<p style="font:14px IsolationBrand">AB</p>', config),
    );
    await _settle(tester);
    expect(_width(tester), closeTo(42, 0.001));
  });

  testWidgets('sliver restyles after its CSS font registers', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: CustomScrollView(
          slivers: [
            SliverHtmlEmail(
              html: _html(_fontData()),
              config: const HtmlRenderConfig(
                fontLoader: HtmlFontRequest.loadWithPolicy,
              ),
            ),
          ],
        ),
      ),
    );
    await _settle(tester);
    expect(_width(tester), closeTo(56, 0.001));
  });

  testWidgets('a font-only media condition responds to width changes', (
    tester,
  ) async {
    final requests = <HtmlFontRequest>[];
    final config = HtmlRenderConfig(
      fontLoader: (request) {
        requests.add(request);
        return HtmlFontRequest.loadWithPolicy(request);
      },
    );
    final html =
        '<style>@media (min-width: 500px) {'
        '@font-face{font-family:Brand;src:url("${_fontData()}")} }'
        'p{font:14px Brand}</style><p>AB</p>';
    Future<void> pump(double width) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: width,
              child: HtmlEmailView(html: html, config: config),
            ),
          ),
        ),
      );
      await _settle(tester);
    }

    await pump(400);
    expect(_width(tester), 28);
    expect(requests, isEmpty);
    await pump(600);
    expect(_width(tester), closeTo(56, 0.001));
    expect(requests, hasLength(1));
    await pump(400);
    expect(_width(tester), 28);
  });

  testWidgets('a timed-out source falls through to a bounded CID font', (
    tester,
  ) async {
    final pending = Completer<Uint8List?>();
    final requests = <String>[];
    final errors = <Object>[];
    final config = HtmlRenderConfig(
      imageResolver: DefaultHtmlImageResolver(
        inlineAttachments: {'wide': syntheticFont()},
      ),
      fontLoader: (request) {
        requests.add(request.source);
        return request.source == 'cid:slow'
            ? pending.future
            : HtmlFontRequest.loadWithPolicy(request);
      },
      onError: (error, _) => errors.add(error),
    );
    await tester.pumpWidget(
      _view(
        '<style>@font-face{font-family:Brand;src:url(cid:slow),url(cid:wide)}'
        'p{font:14px Brand}</style><p>AB</p>',
        config,
      ),
    );
    expect(_width(tester), 28);
    await tester.pump(const Duration(seconds: 10));
    await _settle(tester);
    expect(requests, ['cid:slow', 'cid:wide']);
    expect(errors.single, isA<TimeoutException>());
    expect(_width(tester), closeTo(56, 0.001));
    pending.complete(null);
  });

  test(
    'request equality includes bytes and analysis respects loader opt-in',
    () {
      HtmlFontRequest value() => HtmlFontRequest(
        family: 'A',
        source: 'data:font/ttf;base64,AA==',
        originalSource: 'data:font/ttf;base64,AA==',
        kind: HtmlFontSourceKind.inline,
        inlineBytes: Uint8List(1),
      );
      expect(value(), value());
      expect(value().hashCode, value().hashCode);
      final html = _html('https://fonts.example.test/a.ttf');
      final before = analyzeHtmlEmail(html);
      final after = analyzeHtmlEmail(
        html,
        config: const HtmlRenderConfig(
          fontLoader: HtmlFontRequest.loadWithPolicy,
        ),
      );
      expect(
        before.warnings.map((warning) => warning.kind),
        contains(HtmlAnalysisWarningKind.remoteFontIgnored),
      );
      expect(
        after.warnings.map((warning) => warning.kind),
        isNot(contains(HtmlAnalysisWarningKind.remoteFontIgnored)),
      );
    },
  );
}
