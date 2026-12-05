String syntheticNewsletter(int cards) => _document('''
<style>.cards{display:flex;flex-wrap:wrap;gap:8px}.card{width:190px;padding:8px;background:#f0f7ff}
@media(max-width:600px){.cards{display:block}} .card a{color:#15374a}</style>
<h1>Field Notes</h1><section class="cards">
${List.generate(cards, (index) => '''
<article class="card"><h2>Bulletin $index</h2><p>Track the next milestone.</p>
 <a href="https://example.test/bulletin/$index">Open bulletin $index</a></article>''').join()}
</section>''');

String syntheticThread(int paragraphs) => _document(
  List.generate(
    paragraphs,
    (index) => index % 13 == 0
        ? '<blockquote type="cite">Earlier observation $index</blockquote>'
        : '<p id="p-$index">Message paragraph $index with '
              '<a href="https://example.test/thread/$index">thread link $index</a>.</p>',
  ).join(),
);

String syntheticDataTable(int rows, int columns) => _document(
  '<table style="border-collapse:collapse"><caption>Grid samples</caption>'
  '${List.generate(rows, (row) => '<tr>${List.generate(columns, (column) => '<td style="border:1px solid #abc">Cell $row:$column</td>').join()}</tr>').join()}'
  '</table>',
);

String syntheticNestedTables(int depth) => _document(
  '${'<table width="90%"><tr><td>' * depth}Nested destination${'</td></tr></table>' * depth}',
);

String syntheticBrLines(int lines) => _document(
  '<p>${List.generate(lines, (line) => 'Observation $line').join('<br>')}</p>',
);

String syntheticStylesheetHeavy(int rules, int elements) => _document(
  '<style>${List.generate(rules, (rule) => '.rule$rule{color:#173d61;padding:${rule % 7}px}').join()}</style>'
  '${List.generate(elements, (element) => '<p class="rule${rules > 0 ? element % rules : 0}">Clause $element</p>').join()}',
);

String syntheticPlainText(int kilobytes) {
  const line = 'A synthetic note with words and numbers 12345.\r\n';
  final bytes = kilobytes * 1024;
  return (line * ((bytes + line.length - 1) ~/ line.length)).substring(
    0,
    bytes,
  );
}

String _document(String body) =>
    '<!doctype html><html><body>$body</body></html>';
