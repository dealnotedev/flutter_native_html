import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/widget/fit_to_width.dart';
import 'package:flutter_test/flutter_test.dart';

Finder _rich(String text) => find.byWidgetPredicate(
  (w) => w is RichText && w.text.toPlainText().contains(text),
);

Future<void> _pumpFit(WidgetTester tester, String html) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 320,
          child: SingleChildScrollView(
            child: HtmlEmailView(
              html: html,
              config: const HtmlRenderConfig(
                fitToWidth: true,
                enableTextSelection: false,
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

double _fitScale(WidgetTester tester) =>
    tester.renderObject<RenderFitToWidth>(find.byType(FitToWidth)).scale;

const _longUrl =
    'https://tracking.example.com/click/abcdefghijklmnopqrstuvwxyz0123456789'
    '?campaign=welcome-series&recipient=0123456789abcdef&utm_source=email';

void main() {
  group('intrinsic sizing parents', () {
    testWidgets('inside an AlertDialog', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => const AlertDialog(
                      title: Text('Message'),
                      content: HtmlEmailView(
                        html: '<p>Hello from example.com in a dialog.</p>',
                      ),
                    ),
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final view = tester.getRect(find.byType(HtmlEmailView));
      final text = tester.getRect(_rich('Hello from example.com'));
      expect(view.width, greaterThan(100));
      expect(view.height, greaterThanOrEqualTo(text.height));
      expect(view.contains(text.center), isTrue);
    });

    testWidgets('beside a quote bar in an IntrinsicHeight row', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      key: const Key('bar'),
                      width: 4,
                      color: Colors.grey,
                    ),
                    const Expanded(
                      child: HtmlEmailView(
                        html:
                            '<p>First quoted line.</p><p>Second quoted line.</p>'
                            '<p>Third quoted line.</p>',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final bar = tester.getRect(find.byKey(const Key('bar')));
      final last = tester.getRect(_rich('Third quoted line.'));
      // The bar spans the whole message.
      expect(bar.height, greaterThan(0));
      expect(bar.bottom, greaterThanOrEqualTo(last.bottom - 0.5));
      expect(
        tester.getSize(find.byType(HtmlEmailView)).height,
        closeTo(bar.height, 0.5),
      );
    });
  });

  testWidgets('an unbounded width lays out at a sane fallback width', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: HtmlEmailView(
              html:
                  '<p>Some wrapping text from example.com that is long '
                  'enough to need several lines at any phone width.</p>',
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    // min(screen width, 600)
    expect(tester.getSize(find.byType(HtmlEmailView)).width, 400);
  });

  group('fitToWidth min-content', () {
    testWidgets('break-all text does not shrink the message', (tester) async {
      await _pumpFit(
        tester,
        '<p style="word-break:break-all">$_longUrl$_longUrl</p>',
      );
      expect(_fitScale(tester), 1);
    });

    testWidgets('overflow-wrap:anywhere text does not shrink the message', (
      tester,
    ) async {
      await _pumpFit(
        tester,
        '<p style="overflow-wrap:anywhere">$_longUrl$_longUrl</p>',
      );
      expect(_fitScale(tester), 1);
    });

    testWidgets('a long plain URL is measured as break-word', (tester) async {
      await _pumpFit(tester, '<p>Track your order: $_longUrl</p>');
      expect(_fitScale(tester), 1);
    });

    testWidgets('a long ordinary word still counts', (tester) async {
      await _pumpFit(
        tester,
        '<p style="font-size:40px">Donaudampfschifffahrtsgesellschaft</p>',
      );
      expect(_fitScale(tester), lessThan(1));
    });

    testWidgets('blocked image alt text does not shrink the message', (
      tester,
    ) async {
      await _pumpFit(
        tester,
        '<p>Hello</p><img src="https://example.com/banner.png" '
        'alt="A very long alternative text describing the promotional '
        'banner of this example newsletter in great detail">',
      );
      expect(_fitScale(tester), 1);
    });

    testWidgets('content painting past its box is scaled to fit', (
      tester,
    ) async {
      await tester.pumpWidget(
        const Directionality(
          textDirection: TextDirection.ltr,
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 400,
              child: FitToWidth(
                declaredWidthHint: 0,
                child: Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox(
                    width: 300,
                    height: 50,
                    // Reports 300 px of min-content but paints 600 px.
                    child: OverflowBox(
                      alignment: Alignment.topLeft,
                      maxWidth: 600,
                      minWidth: 600,
                      child: SizedBox(width: 600, height: 50),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      final fit = tester.renderObject<RenderFitToWidth>(
        find.byType(FitToWidth),
      );
      expect(fit.scale, closeTo(400 / 600, 0.001));
      expect(measurePaintedRight(fit.child!), 600);
    });
  });

  testWidgets('fit-to-width reports its scaled minimum width', (tester) async {
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: FitToWidth(
            declaredWidthHint: 600,
            minScale: 0.5,
            child: SizedBox(height: 10),
          ),
        ),
      ),
    );
    final fit = tester.renderObject<RenderFitToWidth>(find.byType(FitToWidth));
    // A 600 px layout fits any width down to 600 * minScale.
    expect(fit.getMinIntrinsicWidth(double.infinity), 300);
    expect(fit.getDryLayout(const BoxConstraints(maxWidth: 300)).width, 300);
  });

  group('double-tap zoom', () {
    Future<HtmlZoomController> pumpZoom(WidgetTester tester) async {
      final controller = HtmlZoomController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: HtmlEmailView(
                html: '<p>Zoomable text from example.com.</p>',
                zoomController: controller,
                config: const HtmlRenderConfig(zoom: HtmlZoomConfig()),
              ),
            ),
          ),
        ),
      );
      return controller;
    }

    Future<void> doubleTap(WidgetTester tester, PointerDeviceKind kind) async {
      final at = tester.getCenter(_rich('Zoomable text'));
      await tester.tapAt(at, kind: kind);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(at, kind: kind);
      await tester.pumpAndSettle();
    }

    testWidgets('a touch double tap zooms', (tester) async {
      final controller = await pumpZoom(tester);
      await doubleTap(tester, PointerDeviceKind.touch);
      expect(controller.scale, 2);
    });

    testWidgets('a mouse double click does not zoom', (tester) async {
      final controller = await pumpZoom(tester);
      await doubleTap(tester, PointerDeviceKind.mouse);
      expect(controller.scale, 1);
    });
  });

  group('document direction', () {
    Future<TextDirection?> paragraphDirection(
      WidgetTester tester,
      HtmlRenderConfig config, {
      String html = '<p>English text</p>',
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              body: HtmlEmailView(html: html, config: config),
            ),
          ),
        ),
      );
      return tester.widget<RichText>(_rich('text')).textDirection;
    }

    testWidgets('an RTL host renders a message without dir as LTR', (
      tester,
    ) async {
      expect(
        await paragraphDirection(tester, const HtmlRenderConfig()),
        TextDirection.ltr,
      );
    });

    testWidgets('documentDirection sets the base direction', (tester) async {
      expect(
        await paragraphDirection(
          tester,
          const HtmlRenderConfig(documentDirection: TextDirection.rtl),
        ),
        TextDirection.rtl,
      );
    });

    testWidgets('the message dir attribute still wins', (tester) async {
      expect(
        await paragraphDirection(
          tester,
          const HtmlRenderConfig(),
          html: '<div dir="rtl"><p>Hebrew text</p></div>',
        ),
        TextDirection.rtl,
      );
    });

    test('analysis helpers default to the document direction', () {
      final document = HtmlEmailParser().parse(
        '<p style="padding-left:24px;padding-right:0">Text</p>',
      );
      final ltr = estimateHtmlDocumentInsets(document, availableWidth: 300);
      final rtl = estimateHtmlDocumentInsets(
        document,
        availableWidth: 300,
        config: const HtmlRenderConfig(documentDirection: TextDirection.rtl),
      );
      final explicit = estimateHtmlDocumentInsets(
        document,
        availableWidth: 300,
        textDirection: TextDirection.rtl,
      );
      expect(ltr.left, 24);
      expect(rtl.left, explicit.left);
      expect(rtl.right, explicit.right);
      expect(
        hasNoHtmlPageLayout(
          document,
          availableWidth: 300,
          config: const HtmlRenderConfig(documentDirection: TextDirection.rtl),
        ),
        hasNoHtmlPageLayout(
          document,
          availableWidth: 300,
          textDirection: TextDirection.rtl,
        ),
      );
    });
  });

  testWidgets('a new message gets new link recognizers', (tester) async {
    final taps = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: HtmlEmailView(
          html: '<p><a href="https://example.com/x">First</a></p>',
          config: HtmlRenderConfig(onLinkTap: (url, _) => taps.add(url)),
        ),
      ),
    );
    final first = _recognizerOf(tester, 'First');
    await tester.pumpWidget(
      MaterialApp(
        home: HtmlEmailView(
          html: '<p><a href="https://example.com/y">Second</a></p>',
          config: HtmlRenderConfig(onLinkTap: (url, _) => taps.add(url)),
        ),
      ),
    );
    expect(_recognizerOf(tester, 'Second'), isNot(same(first)));
    _recognizerOf(tester, 'Second').onTap!();
    expect(taps, ['https://example.com/y']);
  });
}

TapGestureRecognizer _recognizerOf(WidgetTester tester, String text) {
  TapGestureRecognizer? found;
  tester.widget<RichText>(_rich(text)).text.visitChildren((span) {
    if (span is TextSpan && span.recognizer is TapGestureRecognizer) {
      found = span.recognizer! as TapGestureRecognizer;
    }
    return true;
  });
  return found!;
}
