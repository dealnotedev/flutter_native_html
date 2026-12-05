import 'package:flutter/rendering.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fixtures.dart';
import '../support/hosts.dart';
import '../support/render_contract.dart';

const _intrinsicHosts = <String>{
  'RenderCssTableWithCaptions',
  'RenderCssTable',
  'RenderCssFlexBox',
  'RenderCssListItem',
  'RenderCssListMarkerSymbol',
};

const kRenderContractExemptions = <String, String>{
  '_RenderChunkList': 'RenderSliverList is covered by sliver tests.',
  '_RenderDeferredMessage':
      'RenderSliver needs a viewport; sliver tests cover its scroll extents.',
  'RenderHtmlSliverZoom':
      'A RenderSliver with scaled sliver geometry covered in sliver_zoom_test.dart.',
  'RenderFitToWidth':
      'Dry layout estimates before the geometry needed to pick a scale.',
  'RenderBlockScrollViewport':
      'Dry dimensions omit the content pass that discovers overflow.',
};

void main() {
  test('registry includes the table, fit and zoom render objects', () {
    final names = declaredRenderClasses();
    expect(
      names,
      containsAll(['RenderCssTable', '_RenderEmailZoom', 'RenderFitToWidth']),
    );
    expect(names, containsAll(kRenderContractExemptions.keys));
  });

  final fixtures = [
    'tables_layout',
    'tables_collapsed_borders',
    'lists',
    'flexbox',
    'floats_and_position',
    'inline_text_decoration',
    'blocked_images',
    'block_box_model',
  ];
  final counts = <String>{};
  for (final fixture in fixtures) {
    testWidgets('$fixture keeps finite dimensions across contract widths', (
      tester,
    ) async {
      final names = declaredRenderClasses();
      for (final width in [120.0, 200.0, 320.0, 480.0, 680.0]) {
        final root = await pumpHtmlEmail(
          tester,
          readSyntheticFixture('$fixture.html'),
          width: width,
          config: const HtmlRenderConfig(
            overflow: HtmlOverflowStrategy.fitToWidth,
          ),
        );
        void visit(RenderObject node) {
          if (node is RenderBox &&
              node.hasSize &&
              names.contains(node.runtimeType.toString())) {
            final name = node.runtimeType.toString();
            counts.add(name);
            expect(
              node.size.isFinite &&
                  node.size.width >= 0 &&
                  node.size.height >= 0,
              isTrue,
              reason: name,
            );
            if (_intrinsicHosts.contains(name)) {
              checkBoxContract(node, checkIntrinsicHeight: false);
            }
          }
          node.visitChildren(visit);
        }

        visit(root);
        expect(tester.takeException(), isNull);
      }
    });
  }
  tearDownAll(() {
    expect(
      counts,
      containsAll(['RenderCssTable', 'RenderCssFlexBox', 'RenderCssListItem']),
    );
  });
}
