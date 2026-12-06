import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/analysis/email_color_policy.dart';
import 'package:flutter_native_html/src/analysis/html_plain_text.dart'
    show plainTextOfHtmlSource;
import 'package:flutter_native_html/src/widget/plain_text_fallback.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/dom.dart' as dom;

import 'support/perf_budget.dart';

class _Throwing extends HtmlElementHandler {
  @override
  Set<String> get tags => const {'x-boom'};

  @override
  List<HtmlBuildResult> build(dom.Element element, HtmlRenderContext context) =>
      throw StateError('handler failed');
}

const _failing =
    '<h1>Order update</h1><p>Your parcel from example.com ships today.</p>'
    '<x-boom></x-boom><table><tr><td>Item</td><td>Qty 2</td></tr></table>';

Future<void> _pump(WidgetTester tester, String html, HtmlRenderConfig config) =>
    tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: HtmlEmailView(html: html, config: config),
          ),
        ),
      ),
    );

/// Whether the rendered message contains [color] in any text span.
bool _hasTextColor(WidgetTester tester, Color color) {
  var found = false;
  for (final text in tester.widgetList<RichText>(
    find.descendant(
      of: find.byType(HtmlEmailView),
      matching: find.byType(RichText),
    ),
  )) {
    text.text.visitChildren((span) {
      if (span.style?.color == color) found = true;
      return true;
    });
  }
  return found;
}

void main() {
  testWidgets('a throwing handler is reported and the plain text is shown', (
    tester,
  ) async {
    final errors = <Object>[];
    await _pump(
      tester,
      _failing,
      HtmlRenderConfig(
        handlers: [_Throwing()],
        onError: (error, stack) => errors.add(error),
      ),
    );
    // Reported through FlutterError.reportError...
    expect(tester.takeException(), isA<StateError>());
    // ...and through the host hook.
    expect(errors, [isA<StateError>()]);
    expect(find.byType(ErrorWidget), findsNothing);
    final text = tester.widget<Text>(
      find.descendant(
        of: find.byType(HtmlEmailView),
        matching: find.byType(Text),
      ),
    );
    expect(text.data, contains('Order update'));
    expect(text.data, contains('Your parcel from example.com ships today.'));
    expect(text.data, contains('Item Qty 2'));
  });

  testWidgets('errorBuilder replaces a message that failed to render', (
    tester,
  ) async {
    Object? builtFor;
    String? plain;
    await _pump(
      tester,
      _failing,
      HtmlRenderConfig(
        handlers: [_Throwing()],
        errorBuilder: (context, error, plainText) {
          builtFor = error;
          plain = plainText;
          return const Text('Could not display this message');
        },
      ),
    );
    expect(tester.takeException(), isA<StateError>());
    expect(builtFor, isA<StateError>());
    expect(plain, startsWith('Order update'));
    expect(find.text('Could not display this message'), findsOneWidget);
  });

  testWidgets('content limits use the builder or the localizable notice', (
    tester,
  ) async {
    await _pump(
      tester,
      '<p>${'x' * 200}</p>',
      const HtmlRenderConfig(
        maxHtmlCharacters: 50,
        contentLimitMessage: 'Nachricht ist zu groß.',
      ),
    );
    expect(find.text('Nachricht ist zu groß.'), findsOneWidget);

    HtmlContentLimitException? limit;
    await _pump(
      tester,
      '<p>${'x' * 200}</p>',
      HtmlRenderConfig(
        maxHtmlCharacters: 50,
        contentLimitBuilder: (context, exception) {
          limit = exception;
          return const Text('View original');
        },
      ),
    );
    expect(limit, isA<HtmlContentLimitException>());
    expect(find.text('View original'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an exhausted selector budget drops the author CSS only', (
    tester,
  ) async {
    final errors = <Object>[];
    await _pump(
      tester,
      '<style>p { color: #ff0000 } .a .b { font-weight: bold }</style>'
      '<p>Readable text</p><p style="color:#00aa00">Inline style</p>',
      HtmlRenderConfig(
        maxCssMatchVisits: 1,
        onError: (error, _) => errors.add(error),
        enableTextSelection: false,
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.textContaining('Readable text'), findsOneWidget);
    expect(find.text('Email content is too large to render.'), findsNothing);
    expect(errors, isNotEmpty);
    // Inline styles still apply; the stylesheet does not.
    expect(_hasTextColor(tester, const Color(0xff00aa00)), isTrue);
    expect(_hasTextColor(tester, const Color(0xffff0000)), isFalse);
  });

  testWidgets('dark mode never rejects CSS that light mode renders', (
    tester,
  ) async {
    final body = StringBuffer(
      '<style>td p { color: #ff0000 } @media (prefers-color-scheme: dark) '
      '{ .x { color: #00ff00 } }</style><table>',
    );
    for (var i = 0; i < 40; i++) {
      body.write('<tr><td><p>Row $i</p></td><td><p>Cell $i</p></td></tr>');
    }
    body.write('</table>');
    final html = body.toString();

    // Each render gets a fresh document: rebuilds of one document in the
    // same media interval reuse its cascade and match no selector at all,
    // which would make every budget after the first sufficient.
    var renders = 0;
    Future<bool> rendersAuthorCss(
      int budget,
      HtmlEmailColorMode mode, {
      Brightness? brightness,
    }) async {
      var limited = false;
      await _pump(
        tester,
        '$html<!-- render ${renders++} -->',
        HtmlRenderConfig(
          maxCssMatchVisits: budget,
          colorMode: mode,
          brightness: brightness,
          enableTextSelection: false,
          onError: (error, _) => limited = true,
        ),
      );
      return !limited;
    }

    // The smallest budget (within 5%) at which light mode keeps the CSS.
    var low = 1;
    var high = 1 << 20;
    expect(await rendersAuthorCss(high, HtmlEmailColorMode.original), isTrue);
    while (high - low > high ~/ 20) {
      final mid = (low + high) ~/ 2;
      if (await rendersAuthorCss(mid, HtmlEmailColorMode.original)) {
        high = mid;
      } else {
        low = mid;
      }
    }
    // The dark colour analysis walks the document with a budget of its own.
    expect(await rendersAuthorCss(high, HtmlEmailColorMode.dark), isTrue);
    // Auto mode in a dark host walks every element to decide the policy.
    expect(
      await rendersAuthorCss(
        high,
        HtmlEmailColorMode.auto,
        brightness: Brightness.dark,
      ),
      isTrue,
    );
  });

  testWidgets('onError receives parse-limit rejections', (tester) async {
    final errors = <Object>[];
    await _pump(
      tester,
      '<p>${'x' * 200}</p>',
      HtmlRenderConfig(
        maxHtmlCharacters: 50,
        onError: (error, _) => errors.add(error),
      ),
    );
    // Not reported through FlutterError: a rejection is expected input.
    expect(tester.takeException(), isNull);
    expect(errors, hasLength(1));
    expect(
      (errors.single as HtmlContentLimitException).limit,
      HtmlContentLimit.htmlCharacters,
    );

    errors.clear();
    await _pump(
      tester,
      '<div><span>a</span><span>b</span></div>',
      HtmlRenderConfig(
        maxDomNodes: 3,
        onError: (error, _) => errors.add(error),
      ),
    );
    expect(
      (errors.single as HtmlContentLimitException).limit,
      HtmlContentLimit.domNodes,
    );
    // A rebuild does not report the same rejection again.
    await tester.pump();
    expect(errors, hasLength(1));
  });

  testWidgets('the default limit notice is followed by the plain text', (
    tester,
  ) async {
    await _pump(
      tester,
      '<style>p{color:red}</style><p>Hello &amp; welcome</p>'
      '<p>${'More text. ' * 20}</p>',
      const HtmlRenderConfig(maxHtmlCharacters: 120),
    );
    expect(find.text('Email content is too large to render.'), findsOneWidget);
    // The bounded tag-stripping text of the first 120 characters.
    final text = find.textContaining('Hello & welcome');
    expect(text, findsOneWidget);
    expect(tester.widget<Text>(text).data, isNot(contains('color:red')));
    // Selectable like the rendered message.
    expect(
      find.ancestor(of: text, matching: find.byType(SelectableRegion)),
      findsOneWidget,
    );
  });

  testWidgets('the default limit text lays out in bounded time', (
    tester,
  ) async {
    // Flutter lays out a run without break opportunities in time that
    // grows with the square of its length: one Text of the 400,000 '&' of
    // this message took about 5 s, and the default 2 MiB minutes.
    const n = 400000;
    final watch = Stopwatch()..start();
    await _pump(
      tester,
      '&' * (n + 1),
      const HtmlRenderConfig(maxHtmlCharacters: n),
    );
    watch.stop();
    expect(
      watch.elapsedMilliseconds,
      lessThan(perfBudget(const Duration(milliseconds: 2000)).inMilliseconds),
    );
    // All of the text is shown, in pieces.
    final pieces = [
      for (final text in tester.widgetList<Text>(
        find.descendant(
          of: find.byType(HtmlEmailView),
          matching: find.byType(Text),
        ),
      ))
        if (text.data!.startsWith('&')) text.data!,
    ];
    expect(pieces.length, greaterThan(1));
    expect(pieces.join(), '&' * n);
  }, tags: [perfTag]);

  testWidgets('the pieces of the default limit text copy as the text', (
    tester,
  ) async {
    String? clipboard;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        clipboard = (call.arguments as Map)['text'] as String;
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    // Lines grouped up to a line feed (one before a blank line), a run
    // without spaces cut, and a long line cut after a space.
    final html = [
      '<div>${'ab ' * 1400}</div><p></p>',
      '<div>${'&' * 2500}</div>',
      '<div>${'x ' * 9000}</div>',
      '<div>end</div><div>more</div>',
    ].join();
    final max = html.length - 1;
    await _pump(tester, html, HtmlRenderConfig(maxHtmlCharacters: max));
    final text = plainTextOfHtmlSource(html, maxCharacters: max);
    final pieces = plainTextPieces(text);
    expect(pieces.length, 5);
    expect(pieces.where((piece) => piece.breakBefore), isNotEmpty);
    expect(pieces.skip(1).where((piece) => !piece.breakBefore), isNotEmpty);
    expect(
      pieces.where((piece) => text.startsWith('\n', piece.start)),
      isNotEmpty,
    );
    tester
        .state<SelectableRegionState>(find.byType(SelectableRegion))
        .selectAll(SelectionChangedCause.keyboard);
    Actions.invoke(
      tester.element(find.byType(RichText).first),
      CopySelectionTextIntent.copy,
    );
    await tester.pump();
    expect(clipboard, 'Email content is too large to render.\n\n$text');
  });

  test('the colour policy degrades to light when its budget runs out', () {
    final document = HtmlEmailParser().parse(
      '<style>p { color: red }</style><p>Text</p><p>More</p>',
    );
    final policy = resolveEmailColorPolicy(
      document,
      width: 400,
      config: const HtmlRenderConfig(maxCssMatchVisits: 1),
      brightness: Brightness.dark,
    );
    expect(policy.brightness, Brightness.light);
    expect(policy.adapt, isFalse);
  });
}
