// The flexbox properties in the cascade: what each declaration computes to
// in HtmlStyle.flexbox (and the older lossy fields), which values are
// valid (as Chrome's CSS.supports() answers), the shorthands and the
// -webkit- aliases.

import 'package:flutter/widgets.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/css/css_parser.dart';
import 'package:flutter_native_html/src/css/css_property_registry.dart';
import 'package:flutter_native_html/src/css/style_resolver.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/parser.dart' as html_parser;

HtmlStyle _style(String inline, {String css = '', String parent = ''}) {
  final document = html_parser.parse(
    '<div id="parent" style="$parent"><div id="child" style="$inline">x'
    '</div></div>',
  );
  final resolver = StyleResolver(
    stylesheet: CssParser.parseStylesheet(css),
    rootStyle: const HtmlStyle(fontSize: 16),
    availableWidth: 600,
  );
  final html = document.documentElement!;
  final body = document.body!;
  final htmlStyle = resolver.resolve(html, const HtmlStyle(fontSize: 16));
  final bodyStyle = resolver.resolve(body, htmlStyle.inheritedOnly());
  final parentStyle = resolver.resolve(
    document.getElementById('parent')!,
    bodyStyle.inheritedOnly(),
  );
  return resolver.resolve(
    document.getElementById('child')!,
    parentStyle.inheritedOnly(),
  );
}

CssFlexbox _flex(String inline, {String css = '', String parent = ''}) =>
    _style(inline, css: css, parent: parent).flexbox ?? const CssFlexbox();

const _baseline = CssBoxAlign(CssBoxAlignKeyword.baseline);

void main() {
  group('values', () {
    test('direction and wrapping, with flex-flow', () {
      expect(
        _flex('flex-direction:row-reverse').direction,
        CssFlexDirection.rowReverse,
      );
      expect(
        _flex('flex-direction:column-reverse').direction,
        CssFlexDirection.columnReverse,
      );
      expect(_flex('flex-wrap:wrap-reverse').wrap, CssFlexWrap.wrapReverse);
      final flow = _flex('flex-flow:column wrap');
      expect(flow.direction, CssFlexDirection.column);
      expect(flow.wrap, CssFlexWrap.wrap);
      // One value resets the other longhand.
      expect(_flex('flex-wrap:wrap;flex-flow:column').wrap, CssFlexWrap.nowrap);
      // The older fields keep their lossy view.
      final style = _style(
        'flex-direction:column-reverse;flex-wrap:wrap-reverse',
      );
      expect(style.flexDirection, Axis.vertical);
      expect(style.flexWrap, isTrue);
    });

    test('alignment keywords, safe and baselines', () {
      expect(
        _flex('justify-content:space-evenly').justifyContent,
        const CssBoxAlign(CssBoxAlignKeyword.spaceEvenly),
      );
      expect(
        _flex('justify-content:safe center').justifyContent,
        const CssBoxAlign(CssBoxAlignKeyword.center, safe: true),
      );
      expect(
        _flex('justify-content:left').justifyContent,
        const CssBoxAlign(CssBoxAlignKeyword.left),
      );
      expect(_flex('align-items:first baseline').alignItems, _baseline);
      expect(
        _flex('align-items:last baseline').alignItems,
        const CssBoxAlign(CssBoxAlignKeyword.lastBaseline),
      );
      expect(
        _flex('align-self:self-end').alignSelf,
        const CssBoxAlign(CssBoxAlignKeyword.selfEnd),
      );
      expect(
        _flex('align-content:space-around').alignContent,
        const CssBoxAlign(CssBoxAlignKeyword.spaceAround),
      );
      final place = _flex('place-content:center space-between');
      expect(place.alignContent, const CssBoxAlign(CssBoxAlignKeyword.center));
      expect(
        place.justifyContent,
        const CssBoxAlign(CssBoxAlignKeyword.spaceBetween),
      );
    });

    test('order, gaps and the flex shorthand', () {
      expect(_flex('order:-2').order, -2);
      final gaps = _flex('gap:4px 5%');
      expect(gaps.rowGap, const CssLength(4, CssLengthUnit.px));
      expect(gaps.columnGap, const CssLength(5, CssLengthUnit.percent));
      // `normal` overrides an earlier gap.
      expect(
        _style(
          'column-gap:normal',
          css: '#child{column-gap:9px}',
        ).flexbox?.columnGap,
        CssLength.zero,
      );
      final none = _style('flex:none');
      expect((none.flexGrow, none.flexShrink), (0, 0));
      final auto = _style('flex:auto');
      expect(
        (auto.flexGrow, auto.flexShrink, auto.flexBasis?.isAuto),
        (1, 1, true),
      );
      final initial = _style('flex:initial');
      expect((initial.flexGrow, initial.flexShrink), (0, 1));
      final unitless = _style('flex:2');
      expect(unitless.flexGrow, 2);
      expect(unitless.flexBasis, const CssLength(0, CssLengthUnit.percent));
    });

    test('display makes a flex container', () {
      expect(_style('display:flex').isFlexContainer, isTrue);
      final inlineFlex = _style('display:inline-flex');
      expect(inlineFlex.display, CssDisplay.inlineBlock);
      expect(inlineFlex.isFlexContainer, isTrue);
      expect(_style('display:inline flex').isFlexContainer, isTrue);
      expect(_style('display:-webkit-flex').display, CssDisplay.flex);
      expect(_style('display:-webkit-inline-flex').isFlexContainer, isTrue);
      final box = _style('display:-webkit-box');
      expect(box.display, CssDisplay.flex);
      expect(box.flexbox?.container, CssFlexContainer.webkitBox);
      // A later display overrides an earlier flex one.
      expect(
        _style(
          'display:block',
          css: '#child{display:inline-flex}',
        ).isFlexContainer,
        isFalse,
      );
      expect(_style('display:inline-block').isFlexContainer, isFalse);
      expect(_style('display:contents').display, CssDisplay.contents);
      expect(_style('display:table-caption').display, CssDisplay.table);
      expect(_style('display:table-column').display, CssDisplay.none);
    });

    test('the legacy box properties', () {
      final box = _flex(
        'display:-webkit-box;-webkit-box-orient:vertical;'
        '-webkit-box-direction:reverse;-webkit-box-pack:justify;'
        '-webkit-box-align:center;-webkit-box-flex:2;'
        '-webkit-box-ordinal-group:3;-webkit-line-clamp:2',
      );
      expect(box.boxOrient, CssFlexDirection.column);
      expect(box.boxReverse, isTrue);
      expect(box.boxPack, const CssBoxAlign(CssBoxAlignKeyword.spaceBetween));
      expect(box.boxAlign, const CssBoxAlign(CssBoxAlignKeyword.center));
      expect(box.boxFlex, 2);
      expect(box.boxOrdinalGroup, 3);
      expect(box.lineClamp, 2);
      expect(_flex('-webkit-line-clamp:none').lineClamp, 0);
    });

    test('the -webkit- aliases', () {
      final style = _style(
        '-webkit-flex:1 0 10px;-webkit-flex-direction:column;'
        '-webkit-justify-content:center;-webkit-align-items:flex-end;'
        '-webkit-order:4;-webkit-align-self:stretch',
      );
      expect(style.flexGrow, 1);
      expect(style.flexShrink, 0);
      expect(style.flexBasis, const CssLength(10, CssLengthUnit.px));
      expect(style.flexbox?.direction, CssFlexDirection.column);
      expect(
        style.flexbox?.justifyContent,
        const CssBoxAlign(CssBoxAlignKeyword.center),
      );
      expect(
        style.flexbox?.alignItems,
        const CssBoxAlign(CssBoxAlignKeyword.flexEnd),
      );
      expect(style.flexbox?.order, 4);
      expect(
        style.flexbox?.alignSelf,
        const CssBoxAlign(CssBoxAlignKeyword.stretch),
      );
    });

    test('inherit and initial', () {
      expect(
        _flex(
          'justify-content:inherit',
          parent: 'justify-content:center',
        ).justifyContent,
        const CssBoxAlign(CssBoxAlignKeyword.center),
      );
      expect(_flex('order:initial', css: '#child{order:5}').order, 0);
      expect(
        _flex(
          'flex-direction:unset',
          css: '#child{flex-direction:column}',
        ).direction,
        CssFlexDirection.row,
      );
    });
  });

  group('validity', () {
    // (property, value, valid): what Chrome's CSS.supports() answers.
    const cases = [
      ('flex-direction', 'row-reverse', true),
      ('flex-direction', 'reverse', false),
      ('flex-wrap', 'wrap-reverse', true),
      ('flex-flow', 'column wrap', true),
      ('flex-flow', 'wrap column', true),
      ('flex-flow', 'row column', false),
      ('justify-content', 'left', true),
      ('justify-content', 'safe flex-end', true),
      ('justify-content', 'baseline', false),
      ('justify-content', 'self-start', false),
      ('align-items', 'first baseline', true),
      ('align-items', 'last baseline', true),
      ('align-items', 'left', false),
      ('align-items', 'space-between', false),
      ('align-self', 'auto', true),
      ('align-self', 'unsafe end', true),
      ('align-content', 'space-evenly', true),
      ('align-content', 'self-start', false),
      ('place-content', 'center', true),
      ('place-content', 'end space-between', true),
      ('order', '3', true),
      ('order', '-1', true),
      ('order', '1.5', false),
      ('gap', '4px 2%', true),
      ('row-gap', '-1px', false),
      ('display', 'contents', true),
      ('display', 'inline-flex', true),
      ('display', '-webkit-box', true),
      ('display', '-webkit-inline-box', true),
      ('display', 'table-caption', true),
      ('display', 'table-column-group', true),
      ('-webkit-flex', '1', true),
      ('-webkit-box-orient', 'vertical', true),
      ('-webkit-box-orient', 'diagonal', false),
      ('-webkit-box-pack', 'justify', true),
      ('-webkit-box-flex', '-1', false),
      ('-webkit-line-clamp', '3', true),
      ('-webkit-line-clamp', '0', false),
    ];
    for (final (property, value, valid) in cases) {
      test('$property: $value is ${valid ? 'valid' : 'invalid'}', () {
        expect(CssPropertyRegistry.isValidValue(property, value), valid);
      });
    }

    test('an invalid later value keeps the earlier one', () {
      expect(
        _flex('align-items:center;align-items:left').alignItems,
        const CssBoxAlign(CssBoxAlignKeyword.center),
      );
    });

    test('@supports answers for inline-flex and contents', () {
      final style = _style(
        '',
        css:
            '@supports (display: inline-flex) { #child { order: 1 } } '
            '@supports (display: contents) { #child { row-gap: 2px } } '
            '@supports (display: grid) { #child { order: 9 } }',
      );
      expect(style.flexbox?.order, 1);
      expect(style.flexbox?.rowGap, const CssLength(2, CssLengthUnit.px));
    });
  });
}
