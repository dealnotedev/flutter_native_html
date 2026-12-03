import 'package:flutter_native_html/src/css/css_declaration_mapper.dart';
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

    test('agrees with the shorthands the mapper expands', () {
      CssDeclarationMapper.shorthandLonghands.forEach((shorthand, longhands) {
        expect(
          CssPropertyRegistry.lookup(shorthand)?.longhands.toSet(),
          longhands.toSet(),
          reason: shorthand,
        );
      });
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
