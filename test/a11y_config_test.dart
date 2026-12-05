import 'package:flutter/painting.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

void _skip(HtmlLinkInfo _) {}

class _Strings extends DefaultHtmlEmailLocalizations {
  const _Strings();
}

void main() {
  test('accessibility configuration has value equality and copyWith', () {
    const defaults = HtmlAccessibilityConfig();
    final equivalent = defaults.copyWith();
    expect(equivalent, defaults);
    expect(equivalent.hashCode, defaults.hashCode);
    expect(defaults.keyboardNavigation, isTrue);
    expect(defaults.highContrast, HtmlHighContrastMode.followPlatform);
    expect(defaults.imageAnimation, HtmlImageAnimation.followPlatform);
    final settings = defaults.copyWith(
      focusRingColor: const Color(0xff112233),
      exposeLinkUrls: false,
      highContrast: HtmlHighContrastMode.always,
    );
    expect(settings, isNot(defaults));
    expect(settings.toString(), contains('exposeLinkUrls: false'));
    expect(settings.copyWith(clearFocusRingColor: true).focusRingColor, isNull);
    expect(settings.copyWith(clearExposeLinkUrls: true).exposeLinkUrls, isNull);
  });

  test('actions compare their label and callback', () {
    const a = HtmlLinkAction(label: 'Open', onInvoke: _skip);
    const b = HtmlLinkAction(label: 'Open', onInvoke: _skip);
    expect(a, b);
    expect(a.hashCode, b.hashCode);
    expect(a, isNot(const HtmlLinkAction(label: 'Close', onInvoke: _skip)));
  });

  test('render configuration compares accessibility and localizations', () {
    const defaults = HtmlRenderConfig();
    final custom = defaults.copyWith(localizations: const _Strings());
    expect(custom, isNot(defaults));
    expect(custom.copyWith(clearLocalizations: true), defaults);
    expect(
      defaults.copyWith(
        accessibility: const HtmlAccessibilityConfig(keyboardNavigation: false),
      ),
      isNot(defaults),
    );
  });
}
