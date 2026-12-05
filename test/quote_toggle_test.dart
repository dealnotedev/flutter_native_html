import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

const _reply =
    '<div>Thanks, see you then.</div><div class="gmail_quote">'
    '<div class="gmail_attr">On Mon, 3 Mar 2025 at 10:00, Ann '
    '&lt;ann@example.com&gt; wrote:</div><blockquote class="gmail_quote">'
    'Lunch on Friday?</blockquote></div>';

const _signed =
    '<div>Thanks, see you then.</div><div class="gmail_signature" '
    'data-smartmail="gmail_signature">Bob Example<br>Example Inc.</div>';

Widget _app(Widget view) => MaterialApp(
  home: Scaffold(
    body: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 400, child: SingleChildScrollView(child: view)),
    ),
  ),
);

Finder get _toggle => find.byType(HtmlQuoteToggle);

Future<void> _pump(
  WidgetTester tester,
  String html,
  HtmlRenderConfig config,
) async {
  await tester.pumpWidget(_app(HtmlEmailView(html: html, config: config)));
  await tester.pump();
}

Widget _labelToggle(BuildContext context, HtmlQuoteToggleInfo info) =>
    GestureDetector(onTap: info.onToggle, child: Text('[${info.label}]'));

void main() {
  test('HtmlQuoteToggleInfo has value equality without the callback', () {
    const section = HtmlQuotedSection(
      detector: 'gmail',
      range: HtmlDomRange(HtmlDomBoundary([0], 0), HtmlDomBoundary([0], 1)),
    );
    HtmlQuoteToggleInfo info({
      bool expanded = false,
      String label = 'Show quoted text',
      Color text = const Color(0xff000000),
      Color backdrop = const Color(0xffffffff),
      TextDirection direction = TextDirection.ltr,
      VoidCallback? onToggle,
    }) => HtmlQuoteToggleInfo(
      section: section,
      expanded: expanded,
      onToggle: onToggle ?? () {},
      label: label,
      textColor: text,
      backdropColor: backdrop,
      textDirection: direction,
    );
    expect(info(), info(onToggle: () {}));
    expect(info().hashCode, info(onToggle: () {}).hashCode);
    expect(info(), isNot(info(expanded: true)));
    expect(info(), isNot(info(label: 'More')));
    expect(info(), isNot(info(text: const Color(0xffeeeeee))));
    expect(info(), isNot(info(backdrop: const Color(0xff181818))));
    expect(info(), isNot(info(direction: TextDirection.rtl)));
    expect(info().isSignature, isFalse);
  });

  testWidgets('the default toggle is a focusable button with an expanded '
      'state and the label', (tester) async {
    final semantics = tester.ensureSemantics();
    await _pump(
      tester,
      _reply,
      const HtmlRenderConfig(quotedText: HtmlQuotedTextConfig()),
    );
    expect(
      tester.getSemantics(_toggle),
      isSemantics(
        label: 'Show quoted text',
        isButton: true,
        hasExpandedState: true,
        isExpanded: false,
        hasTapAction: true,
        isFocusable: true,
      ),
    );
    await tester.tap(_toggle);
    await tester.pump();
    await tester.pump();
    expect(
      tester.getSemantics(_toggle),
      isSemantics(
        label: 'Hide quoted text',
        isButton: true,
        hasExpandedState: true,
        isExpanded: true,
        hasTapAction: true,
      ),
    );
    // The pill: 36x18 in a 48x32 hit area at the row's start.
    expect(tester.getSize(_toggle), const Size(48, 32));
    expect(
      tester.getSize(
        find.descendant(of: _toggle, matching: find.byType(CustomPaint)),
      ),
      const Size(36, 18),
    );
    semantics.dispose();
  });

  testWidgets('Enter and Space toggle the focused toggle', (tester) async {
    await _pump(
      tester,
      _reply,
      const HtmlRenderConfig(quotedText: HtmlQuotedTextConfig()),
    );
    final pill = find.descendant(
      of: _toggle,
      matching: find.byType(CustomPaint),
    );
    Focus.of(tester.element(pill)).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.pump();
    expect(find.text('Lunch on Friday?', findRichText: true), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(find.text('Lunch on Friday?', findRichText: true), findsNothing);
  });

  testWidgets('works without Material (WidgetsApp, CupertinoApp)', (
    tester,
  ) async {
    await tester.pumpWidget(
      const CupertinoApp(
        home: SingleChildScrollView(
          child: HtmlEmailView(
            html: _reply,
            config: HtmlRenderConfig(quotedText: HtmlQuotedTextConfig()),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(_toggle, findsOneWidget);
    await tester.tap(_toggle);
    await tester.pump();
    await tester.pump();
    expect(find.text('Lunch on Friday?', findRichText: true), findsOneWidget);
  });

  testWidgets('a custom builder gets the signature labels for a signature', (
    tester,
  ) async {
    final infos = <HtmlQuoteToggleInfo>[];
    await _pump(
      tester,
      _signed,
      HtmlRenderConfig(
        quotedText: HtmlQuotedTextConfig(
          collapseSignatures: true,
          toggleBuilder: (context, info) {
            infos.add(info);
            return _labelToggle(context, info);
          },
        ),
      ),
    );
    final info = infos.last;
    expect(info.section, isA<HtmlSignatureSection>());
    expect(info.isSignature, isTrue);
    expect(info.expanded, isFalse);
    expect(info.label, 'Show signature');
    expect(info.textDirection, TextDirection.ltr);
    expect(find.text('[Show signature]'), findsOneWidget);
    await tester.tap(find.text('[Show signature]'));
    await tester.pump();
    await tester.pump();
    expect(infos.last.expanded, isTrue);
    expect(infos.last.label, 'Hide signature');
    expect(
      find.textContaining('Bob Example', findRichText: true),
      findsOneWidget,
    );
  });

  testWidgets('the colours follow the dark presentation', (tester) async {
    final infos = <HtmlQuoteToggleInfo>[];
    await _pump(
      tester,
      _reply,
      HtmlRenderConfig(
        colorMode: HtmlEmailColorMode.dark,
        quotedText: HtmlQuotedTextConfig(
          toggleBuilder: (context, info) {
            infos.add(info);
            return HtmlQuoteToggle(info);
          },
        ),
      ),
    );
    final info = infos.last;
    // The adapted default text colour on the default dark canvas.
    expect(info.backdropColor, const Color(0xff181818));
    expect(info.textColor.computeLuminance(), greaterThan(0.6));
  });

  testWidgets('a new builder closure rebuilds the toggles, not the message', (
    tester,
  ) async {
    HtmlRenderConfig config(String text) => HtmlRenderConfig(
      quotedText: HtmlQuotedTextConfig(
        toggleBuilder: (context, info) => Text(text),
      ),
    );
    await _pump(tester, _reply, config('first'));
    expect(find.text('first'), findsOneWidget);
    final builds = HtmlEmailView.debugDocumentBuildCount;
    await _pump(tester, _reply, config('second'));
    expect(find.text('second'), findsOneWidget);
    expect(find.text('first'), findsNothing);
    expect(HtmlEmailView.debugDocumentBuildCount, builds);
  });

  testWidgets('a throwing builder falls back to the default toggle and is '
      'reported', (tester) async {
    final errors = <Object>[];
    await _pump(
      tester,
      _reply,
      HtmlRenderConfig(
        onError: (error, _) => errors.add(error),
        quotedText: HtmlQuotedTextConfig(
          toggleBuilder: (context, info) => throw StateError('broken toggle'),
        ),
      ),
    );
    expect(tester.takeException(), isA<StateError>());
    expect(errors.whereType<StateError>(), isNotEmpty);
    expect(_toggle, findsOneWidget);
  });

  testWidgets('a toggle never adds its label to a copy', (tester) async {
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
    await _pump(
      tester,
      _reply,
      const HtmlRenderConfig(
        quotedText: HtmlQuotedTextConfig(toggleBuilder: _labelToggle),
      ),
    );
    await tester.tap(find.text('[Show quoted text]'));
    await tester.pump();
    await tester.pump();
    tester
        .state<SelectableRegionState>(find.byType(SelectableRegion))
        .selectAll(SelectionChangedCause.keyboard);
    await tester.pump();
    Actions.invoke(
      tester.element(find.text('Thanks, see you then.', findRichText: true)),
      CopySelectionTextIntent.copy,
    );
    await tester.pump();
    expect(clipboard, contains('Lunch on Friday?'));
    expect(clipboard, isNot(contains('quoted text')));
    expect(clipboard, isNot(contains('[')));
  });
}
