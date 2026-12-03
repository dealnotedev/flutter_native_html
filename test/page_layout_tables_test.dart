// hasNoHtmlPageLayout and tables: only a table's own rows and cells decide
// whether it is a data table, and a data table's own sizing or decoration
// still counts as page design.

import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

bool _unstyled(String html) =>
    hasNoHtmlPageLayout(HtmlEmailParser().parse(html), availableWidth: 360);

void main() {
  test('a layout table holding a data table keeps its page layout', () {
    // A receipt: a centred, coloured 600px wrapper around an item table
    // with header cells. The header cells belong to the nested table.
    expect(
      _unstyled(
        '<table width="600" bgcolor="#f4f4f4" align="center"><tr><td>'
        '<p>Thanks for your order, here is your receipt.</p>'
        '<table><tr><th>Item</th><th>Price</th></tr>'
        '<tr><td>Coffee</td><td>3.50</td></tr></table>'
        '</td></tr></table>',
      ),
      isFalse,
    );
  });

  test('a Foundation th.columns grid is a page layout', () {
    expect(
      _unstyled(
        '<table class="container" width="580" align="center"><tr><td>'
        '<table class="row"><tr>'
        '<th class="small-12 large-6 columns"><table><tr><th>'
        '<p>Left column copy that makes up the message.</p>'
        '</th><th class="expander"></th></tr></table></th>'
        '<th class="small-12 large-6 columns"><table><tr><th>'
        '<p>Right column copy that makes up the message.</p>'
        '</th><th class="expander"></th></tr></table></th>'
        '</tr></table></td></tr></table>',
      ),
      isFalse,
    );
  });

  test("a data table's own width and background are page design", () {
    for (final html in [
      '<table width="600"><tr><th>Name</th><th>Qty</th></tr>'
          '<tr><td>Apple</td><td>3</td></tr></table>',
      '<table bgcolor="#eeeeee"><tr><th>Name</th><th>Qty</th></tr>'
          '<tr><td>Apple</td><td>3</td></tr></table>',
    ]) {
      expect(_unstyled(html), isFalse, reason: html);
    }
  });

  test('an unstyled data table is still ordinary content', () {
    expect(
      _unstyled(
        '<table><caption>Results</caption><tr><th>Name</th><th>Qty</th>'
        '</tr><tr><td>Apple</td><td>3</td></tr></table>',
      ),
      isTrue,
    );
  });
}
