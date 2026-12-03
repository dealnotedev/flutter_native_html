import 'package:flutter_native_html/src/css/css_declaration_expander.dart';
import 'package:flutter_native_html/src/css/css_property_registry.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('CssPropertyRegistry', () {
    test('lists every property once, in lower case', () {
      final names = [for (final info in CssPropertyRegistry.all) info.name];
      expect(names.toSet(), hasLength(names.length));
      for (final name in names) {
        expect(name, name.toLowerCase());
        expect(CssPropertyRegistry.lookup(name)?.name, name);
      }
    });

    test(
      'shorthands list supported longhands that share their inheritance',
      () {
        for (final info in CssPropertyRegistry.all) {
          if (!info.isShorthand) {
            // Only font-family leaves its initial value to the user agent.
            if (info.name != 'font-family') {
              expect(info.initial, isNotNull, reason: info.name);
            }
            continue;
          }
          expect(info.initial, isNull, reason: info.name);
          for (final longhand in info.longhands) {
            final target = CssPropertyRegistry.lookup(longhand);
            expect(target, isNotNull, reason: '${info.name} -> $longhand');
            expect(target!.isShorthand, isFalse, reason: longhand);
            expect(target.inherited, info.inherited, reason: longhand);
          }
        }
      },
    );

    test('agrees with the longhands the expander sets', () {
      const samples = {
        'background': '#fff url(a.png) no-repeat center / cover',
        'font': 'italic small-caps bold condensed 12px/1.5 Arial, serif',
        'font-variant': 'small-caps tabular-nums',
        'text-decoration': 'underline red',
        'list-style': 'square inside',
        'margin': '1px 2px',
        'padding': '1px',
        'border': '1px solid red',
        'border-top': '1px solid red',
        'border-right': '1px solid red',
        'border-bottom': '1px solid red',
        'border-left': '1px solid red',
        'border-width': '1px',
        'border-style': 'solid',
        'border-color': 'red',
        'border-radius': '1px 2px / 3px',
        'overflow': 'hidden auto',
        'flex': '1 1 0%',
        'gap': '4px 8px',
        'outline': '1px solid red',
        '-webkit-box-shadow': '0 0 2px red',
        'flex-flow': 'column wrap',
        'place-content': 'center start',
        '-webkit-flex': '1 1 0%',
        '-webkit-flex-flow': 'row wrap',
        '-webkit-flex-direction': 'column',
        '-webkit-flex-wrap': 'wrap',
        '-webkit-flex-grow': '1',
        '-webkit-flex-shrink': '0',
        '-webkit-flex-basis': '10px',
        '-webkit-justify-content': 'center',
        '-webkit-align-items': 'center',
        '-webkit-align-self': 'end',
        '-webkit-align-content': 'start',
        '-webkit-order': '2',
      };
      for (final info in CssPropertyRegistry.all) {
        if (!info.isShorthand) continue;
        final sample = samples[info.name];
        expect(sample, isNotNull, reason: 'no sample for ${info.name}');
        expect(
          CssDeclarationExpander.expand(info.name, sample!)?.keys.toSet(),
          info.longhands.toSet(),
          reason: info.name,
        );
      }
    });

    test('text-decoration sets its style and thickness longhands', () {
      expect(
        CssDeclarationExpander.expand(
          'text-decoration',
          'underline wavy red 2px',
        ),
        {
          'text-decoration-line': 'underline',
          'text-decoration-style': 'wavy',
          'text-decoration-color': 'red',
          'text-decoration-thickness': '2px',
        },
      );
      // The parts a shorthand omits reset to their initial values.
      expect(CssDeclarationExpander.expand('text-decoration', 'underline'), {
        'text-decoration-line': 'underline',
        'text-decoration-style': 'solid',
        'text-decoration-color': 'currentcolor',
        'text-decoration-thickness': 'auto',
      });
      expect(
        CssDeclarationExpander.expand('text-decoration', 'dotted dashed'),
        isNull,
      );
      for (final (property, value, valid) in [
        ('text-decoration-style', 'dotted', true),
        ('text-decoration-style', 'groove', false),
        ('text-decoration-thickness', 'from-font', true),
        ('text-decoration-thickness', '10%', true),
        ('text-decoration-thickness', '-1px', false),
      ]) {
        expect(
          CssPropertyRegistry.isValidValue(property, value),
          valid,
          reason: '$property: $value',
        );
      }
    });

    test('covers every property the mapper maps', () {
      const mapped = [
        'align-items',
        'background',
        'background-color',
        'background-image',
        'background-position',
        'background-repeat',
        'background-size',
        'border',
        'border-top',
        'border-right',
        'border-bottom',
        'border-left',
        'border-width',
        'border-style',
        'border-color',
        'border-top-width',
        'border-left-style',
        'border-bottom-color',
        'border-radius',
        'border-top-left-radius',
        'border-bottom-right-radius',
        'border-collapse',
        'border-spacing',
        'box-sizing',
        'clear',
        'color',
        'color-scheme',
        'direction',
        'display',
        'flex',
        'flex-basis',
        'flex-direction',
        'flex-grow',
        'flex-shrink',
        'flex-wrap',
        'float',
        'font',
        'font-family',
        'font-size',
        'font-style',
        'font-weight',
        'height',
        'justify-content',
        'letter-spacing',
        'line-height',
        'list-style',
        'list-style-type',
        'margin',
        'margin-top',
        'margin-right',
        'margin-bottom',
        'margin-left',
        'max-height',
        'max-width',
        'min-height',
        'min-width',
        'object-fit',
        'opacity',
        'overflow',
        'overflow-wrap',
        'overflow-x',
        'overflow-y',
        'padding',
        'padding-top',
        'padding-right',
        'padding-bottom',
        'padding-left',
        'pointer-events',
        'table-layout',
        'text-align',
        'text-decoration',
        'text-decoration-color',
        'text-decoration-line',
        'text-overflow',
        'text-transform',
        'vertical-align',
        'visibility',
        'white-space',
        'width',
        'word-break',
        'aspect-ratio',
      ];
      for (final name in mapped) {
        expect(CssPropertyRegistry.isSupported(name), isTrue, reason: name);
      }
    });

    test('inheritance and initial values follow the CSS specifications', () {
      for (final (name, inherited, initial) in <(String, bool, String?)>[
        ('color', true, 'canvastext'),
        ('font-size', true, 'medium'),
        ('font-weight', true, 'normal'),
        ('line-height', true, 'normal'),
        ('text-align', true, 'start'),
        ('white-space', true, 'normal'),
        ('visibility', true, 'visible'),
        ('list-style-type', true, 'disc'),
        ('border-collapse', true, 'separate'),
        ('border-spacing', true, '0'),
        ('direction', true, 'ltr'),
        ('display', false, 'inline'),
        ('background-color', false, 'transparent'),
        ('background-position', false, '0% 0%'),
        ('text-decoration-line', false, 'none'),
        ('text-decoration-color', false, 'currentcolor'),
        ('text-decoration-style', false, 'solid'),
        ('text-decoration-thickness', false, 'auto'),
        ('vertical-align', false, 'baseline'),
        ('width', false, 'auto'),
        ('max-width', false, 'none'),
        ('margin-top', false, '0'),
        ('border-top-width', false, 'medium'),
        ('border-left-style', false, 'none'),
        ('border-right-color', false, 'currentcolor'),
        ('flex-shrink', false, '1'),
        ('flex-basis', false, 'auto'),
        ('opacity', false, '1'),
        ('table-layout', false, 'auto'),
        ('box-sizing', false, 'content-box'),
      ]) {
        final info = CssPropertyRegistry.lookup(name);
        expect(info, isNotNull, reason: name);
        expect(info!.inherited, inherited, reason: name);
        expect(info.initial, initial, reason: name);
        expect(CssPropertyRegistry.isInherited(name), inherited, reason: name);
      }
    });

    test('names are ASCII case-insensitive; aliases and custom properties', () {
      expect(CssPropertyRegistry.lookup('Color')?.name, 'color');
      expect(CssPropertyRegistry.lookup('BORDER-TOP')?.isShorthand, isTrue);
      expect(CssPropertyRegistry.lookup('frobnicate'), isNull);
      expect(CssPropertyRegistry.isSupported('frobnicate'), isFalse);
      expect(CssPropertyRegistry.isSupported('word-wrap'), isTrue);
      expect(CssPropertyRegistry.isInherited('word-wrap'), isTrue);
      expect(CssPropertyRegistry.lookup('word-wrap'), isNull);
      expect(CssPropertyRegistry.isSupported('--brand-color'), isTrue);
      expect(CssPropertyRegistry.isInherited('--brand-color'), isTrue);
      expect(CssPropertyRegistry.lookup('--brand-color'), isNull);
      expect(CssPropertyRegistry.isSupported('--'), isFalse);
      expect(CssPropertyRegistry.isInherited('frobnicate'), isFalse);
    });

    test('isValidValue needs a supported property and a value', () {
      expect(CssPropertyRegistry.isValidValue('display', 'flex'), isTrue);
      expect(CssPropertyRegistry.isValidValue('DISPLAY', 'flex'), isTrue);
      expect(CssPropertyRegistry.isValidValue('--x', 'anything'), isTrue);
      expect(CssPropertyRegistry.isValidValue('display', '  '), isFalse);
      expect(CssPropertyRegistry.isValidValue('frobnicate', '1'), isFalse);
    });
  });
}
