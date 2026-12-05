import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/rendering/fragment_targets.dart';
import 'package:flutter_test/flutter_test.dart';

// Link activation (a tap, a click, a screen reader's tap) through
// HtmlLinkCallbacks.onActivate, which reports whether the host handled
// it; links into the message navigate through the view's fragment
// navigator (the view's own, faked here through the debug override).
// With followFragmentLinks: false, as in a browser that does not scroll,
// links into the message reach onTap.

class _FakeNavigator implements HtmlFragmentNavigator {
  final calls = <String>[];

  @override
  bool canNavigateTo(String fragment) => true;

  @override
  Future<bool> navigateTo(String fragment) async {
    calls.add(fragment);
    return true;
  }
}

_FakeNavigator _installNavigator() {
  final navigator = _FakeNavigator();
  HtmlFragmentNavigator.debugOverride = navigator;
  addTearDown(() => HtmlFragmentNavigator.debugOverride = null);
  return navigator;
}

Future<void> _pump(WidgetTester tester, String html, HtmlRenderConfig config) =>
    tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 400,
            child: HtmlEmailView(html: html, config: config),
          ),
        ),
      ),
    );

Future<void> _tapText(WidgetTester tester, String text) async {
  for (final paragraph in tester.renderObjectList<RenderParagraph>(
    find.byType(RichText),
  )) {
    final plain = paragraph.text.toPlainText(includeSemanticsLabels: false);
    final index = plain.indexOf(text);
    if (index < 0) continue;
    final box = paragraph
        .getBoxesForSelection(
          TextSelection(baseOffset: index, extentOffset: index + text.length),
        )
        .first;
    await tester.tapAt(paragraph.localToGlobal(box.toRect().center));
    await tester.pump(const Duration(milliseconds: 500));
    return;
  }
  throw StateError('no $text');
}

const _toc =
    '<p><a href="#sec">Jump</a> <a href="https://example.com/out">Out</a></p>'
    '<h2 id="sec">Section</h2>';

void main() {
  testWidgets('onActivate gets the link with its rect; onTap is not called', (
    tester,
  ) async {
    final activated = <HtmlLinkInfo>[];
    final tapped = <HtmlLinkInfo>[];
    await _pump(
      tester,
      _toc,
      HtmlRenderConfig(
        links: HtmlLinkCallbacks(
          onTap: tapped.add,
          onActivate: (link) {
            activated.add(link);
            return true;
          },
        ),
      ),
    );
    await _tapText(tester, 'Out');
    expect(tapped, isEmpty);
    expect(activated.single.url, 'https://example.com/out');
    expect(activated.single.globalRect, isNotNull);
    expect(activated.single.fragment, isNull);
  });

  testWidgets('a false result runs the in-message default action', (
    tester,
  ) async {
    final navigator = _installNavigator();
    var handled = false;
    await _pump(
      tester,
      _toc,
      HtmlRenderConfig(links: HtmlLinkCallbacks(onActivate: (link) => handled)),
    );
    await _tapText(tester, 'Jump');
    expect(navigator.calls, ['sec']);
    // An external link has no in-message action: the view opens nothing.
    await _tapText(tester, 'Out');
    expect(navigator.calls, ['sec']);
    handled = true;
    await _tapText(tester, 'Jump');
    expect(navigator.calls, ['sec']);
  });

  testWidgets('an async result decides once it completes', (tester) async {
    final navigator = _installNavigator();
    final results = <Completer<bool>>[];
    await _pump(
      tester,
      _toc,
      HtmlRenderConfig(
        links: HtmlLinkCallbacks(
          onActivate: (link) {
            final completer = Completer<bool>();
            results.add(completer);
            return completer.future;
          },
        ),
      ),
    );
    await _tapText(tester, 'Jump');
    expect(navigator.calls, isEmpty);
    results.last.complete(false);
    await tester.pump();
    expect(navigator.calls, ['sec']);

    await _tapText(tester, 'Jump');
    results.last.complete(true);
    await tester.pump();
    expect(navigator.calls, ['sec']);

    // A result that arrives after the view is gone does nothing.
    await _tapText(tester, 'Jump');
    await tester.pumpWidget(const SizedBox());
    results.last.complete(false);
    await tester.pump();
    expect(navigator.calls, ['sec']);
  });

  testWidgets('without onActivate the navigator takes fragment links', (
    tester,
  ) async {
    final navigator = _installNavigator();
    final tapped = <HtmlLinkInfo>[];
    await _pump(
      tester,
      _toc,
      HtmlRenderConfig(links: HtmlLinkCallbacks(onTap: tapped.add)),
    );
    await _tapText(tester, 'Jump');
    expect(navigator.calls, ['sec']);
    expect(tapped, isEmpty);
    await _tapText(tester, 'Out');
    expect(tapped.single.url, 'https://example.com/out');
  });

  testWidgets('without following fragment links onTap gets them', (
    tester,
  ) async {
    final tapped = <HtmlLinkInfo>[];
    await _pump(
      tester,
      _toc,
      HtmlRenderConfig(
        links: HtmlLinkCallbacks(onTap: tapped.add),
        followFragmentLinks: false,
      ),
    );
    await _tapText(tester, 'Jump');
    expect(tapped.single.url, '#sec');
    expect(tapped.single.fragment, 'sec');
    expect(tapped.single.hasFragmentTarget, isTrue);
  });

  testWidgets('the deprecated onLinkTap still gets taps', (tester) async {
    final urls = <String>[];
    await _pump(
      tester,
      _toc,
      // ignore: deprecated_member_use_from_same_package
      HtmlRenderConfig(onLinkTap: (url, _) => urls.add(url)),
    );
    await _tapText(tester, 'Out');
    expect(urls, ['https://example.com/out']);
  });

  testWidgets('fragment targets: ids, a[name], the top and decoding', (
    tester,
  ) async {
    final tapped = <HtmlLinkInfo>[];
    await _pump(
      tester,
      '<p><a href="#byid">A</a> <a href="#byname">B</a> <a href="#">C</a> '
      '<a href="#TOP">D</a> <a href="#missing">E</a> '
      '<a href="#caf%C3%A9">F</a> <a href="#%E0%A4">G</a></p>'
      '<div id="byid">x</div><a name="byname">y</a><p id="café">z</p>',
      HtmlRenderConfig(
        links: HtmlLinkCallbacks(onTap: tapped.add),
        followFragmentLinks: false,
      ),
    );
    for (final text in ['A', 'B', 'C', 'D', 'E', 'F', 'G']) {
      await _tapText(tester, text);
    }
    expect(tapped.map((link) => link.fragment), [
      'byid',
      'byname',
      '',
      'TOP',
      'missing',
      'café',
      '%E0%A4',
    ]);
    expect(tapped.map((link) => link.hasFragmentTarget), [
      true,
      true,
      true,
      true,
      false,
      true,
      false,
    ]);
  });

  testWidgets('a link to the message URL with a fragment is in-message', (
    tester,
  ) async {
    final tapped = <HtmlLinkInfo>[];
    await _pump(
      tester,
      '<p><a href="https://mail.example/m/1#sec">Here</a></p>'
      '<h2 id="sec">Section</h2>',
      HtmlRenderConfig(
        baseUri: Uri.parse('https://mail.example/m/1'),
        links: HtmlLinkCallbacks(onTap: tapped.add),
        followFragmentLinks: false,
      ),
    );
    await _tapText(tester, 'Here');
    expect(tapped.single.fragment, 'sec');
    expect(tapped.single.hasFragmentTarget, isTrue);
  });

  testWidgets('a throwing onActivate is reported to onError', (tester) async {
    final errors = <Object>[];
    final navigator = _installNavigator();
    await _pump(
      tester,
      _toc,
      HtmlRenderConfig(
        onError: (error, _) => errors.add(error),
        links: HtmlLinkCallbacks(
          onActivate: (link) => link.fragment == null
              ? Future<bool>.error(StateError('async'))
              : throw StateError('sync'),
        ),
      ),
    );
    await _tapText(tester, 'Jump');
    expect(tester.takeException(), isA<StateError>());
    await _tapText(tester, 'Out');
    await tester.pump();
    expect(tester.takeException(), isA<StateError>());
    expect(errors.map((error) => '$error'), [
      'Bad state: sync',
      'Bad state: async',
    ]);
    // An error counts as handled: no default action.
    expect(navigator.calls, isEmpty);
  });

  testWidgets('a future that fails after the view is gone is not reported', (
    tester,
  ) async {
    final errors = <Object>[];
    final completer = Completer<bool>();
    await _pump(
      tester,
      _toc,
      HtmlRenderConfig(
        onError: (error, _) => errors.add(error),
        links: HtmlLinkCallbacks(onActivate: (link) => completer.future),
      ),
    );
    await _tapText(tester, 'Out');
    await tester.pumpWidget(const SizedBox());
    completer.completeError(StateError('late failure'));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(errors, isEmpty);

    // The same in a sliver.
    final sliverCompleter = Completer<bool>();
    await tester.pumpWidget(
      MaterialApp(
        home: CustomScrollView(
          slivers: [
            SliverHtmlEmail(
              html: _toc,
              config: HtmlRenderConfig(
                onError: (error, _) => errors.add(error),
                links: HtmlLinkCallbacks(
                  onActivate: (link) => sliverCompleter.future,
                ),
              ),
            ),
          ],
        ),
      ),
    );
    await tester.pump();
    await _tapText(tester, 'Out');
    await tester.pumpWidget(const SizedBox());
    sliverCompleter.completeError(StateError('late sliver failure'));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(errors, isEmpty);
  });

  for (final sliver in [false, true]) {
    testWidgets('a pending link is discarded when its message changes '
        '(sliver: $sliver)', (tester) async {
      final navigator = _installNavigator();
      final result = Completer<bool>();
      final config = HtmlRenderConfig(
        links: HtmlLinkCallbacks(onActivate: (_) => result.future),
      );
      Future<void> show(String html) {
        if (!sliver) return _pump(tester, html, config);
        return tester.pumpWidget(
          MaterialApp(
            home: CustomScrollView(
              slivers: [SliverHtmlEmail(html: html, config: config)],
            ),
          ),
        );
      }

      await show(_toc);
      await _tapText(tester, 'Jump');
      await show('<h2 id="sec">Another message</h2>');
      result.complete(false);
      await tester.pumpAndSettle();

      expect(navigator.calls, isEmpty);
    });
  }

  test('config equality compares the presence of onActivate', () {
    bool yes(HtmlLinkInfo link) => true;
    bool no(HtmlLinkInfo link) => false;
    expect(
      HtmlRenderConfig(links: HtmlLinkCallbacks(onActivate: yes)),
      HtmlRenderConfig(links: HtmlLinkCallbacks(onActivate: no)),
    );
    expect(
      HtmlRenderConfig(links: HtmlLinkCallbacks(onActivate: yes)).hashCode,
      HtmlRenderConfig(links: HtmlLinkCallbacks(onActivate: no)).hashCode,
    );
    expect(
      HtmlRenderConfig(
        links: HtmlLinkCallbacks(onActivate: yes, onTap: (_) {}),
      ),
      isNot(HtmlRenderConfig(links: HtmlLinkCallbacks(onTap: (_) {}))),
    );
    expect(HtmlLinkCallbacks(onActivate: yes).isEmpty, isFalse);
    expect(
      HtmlLinkCallbacks(onActivate: yes),
      isNot(HtmlLinkCallbacks(onActivate: no)),
    );
  });
}
