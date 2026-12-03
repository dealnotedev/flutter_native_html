/// Telling data tables from layout tables, from the markup alone.
library;

import 'package:html/dom.dart' as dom;

/// Whether [table] (a `<table>` element) is a data table: one that
/// accessibility services should announce with rows, columns and headers.
///
/// Mail is laid out with tables, so the answer leans to "layout":
///
/// * `role="presentation"`/`"none"` is a layout table and `role="table"`,
///   `"grid"` or `"treegrid"` a data table, whatever else it holds;
/// * a table with a nested table in one of its cells is a layout table;
/// * so is a table with fewer than two columns;
/// * otherwise a `<caption>`, a `summary` attribute, or header cells
///   (`<th>`, or `scope`/`headers` attributes) next to data cells (`<td>`)
///   make it a data table. Header cells alone (Foundation's `th.columns`
///   layout grids) do not.
///
/// Only the table's own rows and cells are inspected, never those of nested
/// tables. [containsTable] reports whether a cell holds a table; pass a
/// memoized lookup to keep nested tables linear (the default walks the
/// cell).
bool isHtmlDataTable(
  dom.Element table, {
  bool Function(dom.Element cell)? containsTable,
}) {
  final role = table.attributes['role']?.trim().toLowerCase();
  if (role == 'presentation' || role == 'none') return false;
  if (role == 'table' || role == 'grid' || role == 'treegrid') return true;
  final nested =
      containsTable ??
      (dom.Element cell) => cell.getElementsByTagName('table').isNotEmpty;
  var caption = (table.attributes['summary'] ?? '').trim().isNotEmpty;
  var headers = false;
  var data = false;
  var columns = 0;
  void row(dom.Element tr) {
    var width = 0;
    for (final cell in tr.children) {
      final tag = cell.localName;
      if (tag != 'td' && tag != 'th') continue;
      if (nested(cell)) throw const _LayoutTable();
      width += (int.tryParse(cell.attributes['colspan'] ?? '') ?? 1).clamp(
        1,
        1000,
      );
      if (tag == 'th' ||
          cell.attributes.containsKey('scope') ||
          cell.attributes.containsKey('headers')) {
        headers = true;
      } else {
        data = true;
      }
    }
    if (width > columns) columns = width;
  }

  try {
    for (final child in table.children) {
      switch (child.localName) {
        case 'caption':
          if (child.text.trim().isNotEmpty) caption = true;
        case 'thead' || 'tbody' || 'tfoot':
          for (final tr in child.children) {
            if (tr.localName == 'tr') row(tr);
          }
        case 'tr':
          row(child);
      }
    }
  } on _LayoutTable {
    return false;
  }
  if (columns < 2) return false;
  return caption || (headers && data);
}

class _LayoutTable implements Exception {
  const _LayoutTable();
}
