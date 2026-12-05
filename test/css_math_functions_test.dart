import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/css/css_parser.dart';
import 'package:flutter_native_html/src/css/css_tokenizer.dart';
import 'package:flutter_native_html/src/css/style_resolver.dart';
import 'package:flutter_native_html/src/rendering/layout/percent_boxes.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/parser.dart' as html_parser;

// calc(), min(), max() and clamp(): parsing and type checking as Chrome does
// them, evaluation with mixed units, computed values per property, and
// layout of percentages against the containing block.

CssMathExpression? _parse(
  String source, [
  CssMathType type = CssMathType.lengthPercentage,
]) {
  final values = parseComponentValues(source);
  return values.length == 1
      ? CssMathExpression.tryParse(values.single, type)
      : null;
}

double? _eval(String source, {double? base = 400}) => _parse(source)?.evaluate(
  fontSize: 16,
  rootFontSize: 10,
  percentBase: base,
  viewportWidth: 400,
  viewportHeight: 800,
);

HtmlStyle _style(String inline, {double parentFontSize = 16}) {
  final document = html_parser.parse('<div style="$inline">x</div>');
  final resolver = StyleResolver(
    stylesheet: CssParser.parseStylesheet(''),
    rootStyle: const HtmlStyle(fontSize: 16),
    availableWidth: 400,
  );
  return resolver.resolve(
    document.querySelector('div')!,
    HtmlStyle(fontSize: parentFontSize),
  );
}

Future<void> _pump(WidgetTester tester, String html, {double width = 400}) {
  tester.view.physicalSize = Size(width, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  return tester.pumpWidget(
    MaterialApp(
      home: Material(
        child: SingleChildScrollView(
          child: SizedBox(
            width: width,
            child: HtmlEmailView(
              html:
                  '<div style="font-family:Arial;font-size:16px;'
                  'line-height:20px">$html</div>',
              config: const HtmlRenderConfig(
                enableTextSelection: false,
                overflow: HtmlOverflowStrategy.clip,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// The used width of the (only) math-sized block.
double _usedWidth(WidgetTester tester) => tester
    .renderObject<RenderCssWidthBox>(find.byType(CssWidthBox))
    .child!
    .size
    .width;

void main() {
  group('parsing and evaluation', () {
    for (final (source, expected) in <(String, double)>[
      ('calc(1px + 2px)', 3),
      ('calc(100% - 40px)', 360),
      ('calc(50% + 1em)', 216),
      ('calc(1rem + 1in)', 106),
      ('calc(2 * 3px)', 6),
      ('calc(10px / 4)', 2.5),
      ('calc((10px + 2px) * 2)', 24),
      ('calc(calc(2px * 3) + (4px / 2))', 8),
      ('calc(10vw - 1vh)', 32),
      ('CALC(1PX + 1PX)', 2),
      ('-webkit-calc(100% - 10px)', 390),
      ('min(10px, 5%)', 10),
      ('min(100%, 1000px)', 400),
      ('max(10px, 5%)', 20),
      ('max(1em, 2rem, 3px)', 20),
      ('clamp(10px, 50%, 300px)', 200),
      ('clamp(10px, 10%, 300px)', 40),
      ('clamp(100px, 10%, 300px)', 100),
      ('calc(min(10px, 20px) + max(1px, 2px))', 12),
      ('calc((480px - 100%) * 480)', 38400),
      ('calc(1e3px + 0px)', 1000),
      ('calc(pi * 1px)', 3.141592653589793),
      ('calc(1px * infinity)', CssMathExpression.maxMagnitude),
      ('calc(10px / 0)', CssMathExpression.maxMagnitude),
      ('calc(-1px * infinity)', -CssMathExpression.maxMagnitude),
      ('calc(1px * NaN)', 0),
    ]) {
      test('$source = $expected', () {
        expect(_eval(source), closeTo(expected, 1e-9));
      });
    }

    for (final source in [
      'calc(1px+2px)', // + needs whitespace
      'calc(1px -2px)', // a negative number, not an operator
      'calc(1px * 2px)', // length * length
      'calc(1px / 2px)', // division by a length
      'calc(10px + 5)', // length + number
      'calc(5 + 5%)', // number + percentage
      'calc(1px + 1deg)', // length + angle
      'calc()',
      'calc(1px 2px)',
      'calc(1qq)',
      'min()',
      'clamp(1px, 2px)',
      'calc(1px, 2px)',
      'calc(foo)',
      'calc(0)', // a number is not a length
    ]) {
      test('$source is invalid', () {
        expect(_parse(source), isNull);
      });
    }

    test('the public parse() reads one math function', () {
      final expression = CssMathExpression.parse(' calc(100% - 2em) ')!;
      expect(expression.evaluate(fontSize: 10, percentBase: 300), 280);
      expect(CssMathExpression.parse('calc(1px) calc(2px)'), isNull);
      expect(CssMathExpression.parse('10px'), isNull);
      expect(
        CssMathExpression.parse('max(1, 2)', CssMathType.number)!.evaluate(),
        2,
      );
    });

    test('nesting deeper than the limit is invalid', () {
      final deep = '${'calc(' * 40}1px${')' * 40}';
      final shallow = '${'calc(' * 20}1px${')' * 20}';
      expect(_parse(deep), isNull);
      expect(_eval(shallow), 1);
    });

    test('percentages need a base', () {
      expect(_eval('calc(100% - 40px)', base: null), isNull);
      expect(_parse('calc(100% - 40px)')!.hasPercentage, isTrue);
      expect(_parse('calc(1em + 4px)')!.hasPercentage, isFalse);
    });

    test('simplify folds known units into px and keeps the percentage', () {
      final simplified = _parse(
        'calc(50% + 1em - 2rem + 1in)',
      )!.simplify(fontSize: 10, rootFontSize: 20);
      expect(simplified.linear, (fraction: 0.5, offset: 66.0));
      expect(simplified.evaluate(percentBase: 200), 166);
      final minimum = _parse(
        'min(100%, 30em)',
      )!.simplify(fontSize: 10, rootFontSize: 10);
      expect(minimum.linear, isNull);
      expect(minimum.evaluate(percentBase: 500), 300);
      expect(minimum.evaluate(percentBase: 200), 200);
    });

    test('numbers, angles and number-or-percentage types', () {
      expect(_parse('calc(1 / 2)', CssMathType.number)!.evaluate(), 0.5);
      expect(_parse('calc(1px)', CssMathType.number), isNull);
      expect(
        _parse('calc(0.5turn)', CssMathType.angle)!.evaluate(),
        closeTo(180, 1e-9),
      );
      expect(
        _parse(
          'calc(50% / 2)',
          CssMathType.numberPercentage,
        )!.evaluate(percentBase: 1),
        0.25,
      );
      expect(_parse('calc(50% + 1px)', CssMathType.length), isNull);
    });
  });

  group('computed values', () {
    test('font-size: calc() against the parent size', () {
      // Chrome: parent 16px, calc(1em + 2px) = 18px; calc(150% - 4px) = 20px.
      expect(_style('font-size:calc(1em + 2px)').fontSize, 18);
      expect(_style('font-size:calc(150% - 4px)').fontSize, 20);
      expect(_style('font-size:clamp(12px, 5vw, 18px)').fontSize, 18);
    });

    test('line-height: calc() against the own font size', () {
      // Chrome: font-size 20px, line-height calc(1em + 4px) = 24px.
      final style = _style('font-size:20px;line-height:calc(1em + 4px)');
      expect(style.lineHeightPx, 24);
      expect(_style('line-height:calc(1 + 0.5)').lineHeight, 1.5);
      expect(_style('line-height:calc(150% + 0px)').lineHeightPx, 24);
    });

    test('border-width and border-radius accept calc()', () {
      final style = _style(
        'border:calc(1px + 1px) solid red;'
        'border-radius:calc(10px + 1em)',
      );
      expect(style.borders?.top?.width, 2);
      expect(style.borderRadius, 26);
    });

    test('margin and padding without percentages compute to px', () {
      final style = _style(
        'margin-left:calc(1em - 20px);padding-top:calc(4px - 10px)',
      );
      expect(style.margin?.left, const CssLength(-4, CssLengthUnit.px));
      // Padding cannot be negative: the math result is clamped.
      expect(style.padding?.top, CssLength.zero);
    });

    test('a pure percentage calc() becomes a percentage', () {
      expect(
        _style('width:calc(25% * 2)').width,
        const CssLength(50, CssLengthUnit.percent),
      );
    });

    test('sizes with percentages keep the expression for layout', () {
      final style = _style('width:calc(100% - 2em);max-width:min(80%, 600px)');
      expect(style.width?.isCalc, isTrue);
      expect(
        style.width!.resolve(fontSize: 16, rootFontSize: 16, percentBase: 400),
        368,
      );
      expect(
        style.maxWidth!.resolve(
          fontSize: 16,
          rootFontSize: 16,
          percentBase: 1000,
        ),
        600,
      );
    });

    test('gap accepts math functions', () {
      final decls = CssParser.parseInlineDeclarations(
        'gap:calc(10% + 4px) min(8px, 1em)',
      );
      expect(decls.values['row-gap'], 'calc(10% + 4px)');
      expect(decls.values['column-gap'], 'min(8px, 1em)');
    });
  });

  group('layout', () {
    testWidgets('width:calc(100% - 40px) is 360px of 400px', (tester) async {
      // Chrome: 360px.
      await _pump(
        tester,
        '<div style="width:calc(100% - 40px);background:#eee">Alpha</div>',
      );
      expect(_usedWidth(tester), closeTo(360, 0.01));
    });

    testWidgets('margin auto centers a calc() block', (tester) async {
      // Chrome: 300px wide, 50px from each side.
      await _pump(
        tester,
        '<div style="width:calc(50% + 100px);margin:0 auto">Alpha</div>',
      );
      expect(_usedWidth(tester), closeTo(300, 0.01));
      expect(tester.getRect(find.textContaining('Alpha')).left, 50);
    });

    testWidgets('max-width caps a calc() width', (tester) async {
      // Chrome: min(calc(50% + 10px), 150px) = 150px.
      await _pump(
        tester,
        '<div style="width:calc(50% + 10px);max-width:150px">Alpha</div>',
      );
      expect(_usedWidth(tester), closeTo(150, 0.01));
    });

    testWidgets('content-box padding adds to a calc() width', (tester) async {
      // Chrome: 200px content + 2 * 10px padding = 220px border box.
      await _pump(
        tester,
        '<div style="width:calc(50%);padding:0 10px;'
        'width:calc(25% + 100px)">Alpha</div>',
      );
      expect(_usedWidth(tester), closeTo(220, 0.01));
    });

    for (final (width, expected) in [(400.0, 400.0), (600.0, 300.0)]) {
      testWidgets('Fab Four column at ${width.toInt()}px is ${expected}px', (
        tester,
      ) async {
        // Chrome: below 480px the column takes 100%, above it 50%.
        await _pump(
          tester,
          '<div style="min-width:50%;max-width:100%;'
          'width:calc((480px - 100%) * 480)">Alpha</div>',
          width: width,
        );
        expect(_usedWidth(tester), closeTo(expected, 0.01));
      });
    }

    testWidgets('min(), max() and clamp() widths', (tester) async {
      // Chrome at 400px: min(50%, 300px) = 200, max(50%, 300px) = 300,
      // clamp(100px, 10%, 300px) = 100.
      for (final (value, expected) in [
        ('min(50%, 300px)', 200.0),
        ('max(50%, 300px)', 300.0),
        ('clamp(100px, 10%, 300px)', 100.0),
      ]) {
        await _pump(tester, '<div style="width:$value">Alpha</div>');
        expect(_usedWidth(tester), closeTo(expected, 0.01), reason: value);
      }
    });

    testWidgets('padding:calc(10% + 5px) pads by 45px of 400px', (
      tester,
    ) async {
      // Chrome: 10% of 400px + 5px = 45px before the text.
      await _pump(
        tester,
        '<div style="padding-left:calc(10% + 5px)">Alpha</div>',
      );
      expect(
        tester.getRect(find.textContaining('Alpha')).left,
        closeTo(45, 0.01),
      );
    });
  });
}
