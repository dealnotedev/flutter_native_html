// Median × 3 or median + 150 ms, whichever is larger, rounded up to 1 ms.
// Debug Flutter 3.47.1 on Windows with an Intel Core i7-13700K.
const Map<String, Duration> htmlPerfBudgets = {
  'newsletter.build.60.375': Duration(milliseconds: 329), // 109.400 ms
  'newsletter.build.60.680': Duration(milliseconds: 341), // 113.443 ms
  'thread.build.2000.375': Duration(milliseconds: 1677), // 558.873 ms
  'thread.build.2000.680': Duration(milliseconds: 1221), // 406.692 ms
  'table.build.300.375': Duration(milliseconds: 1544), // 514.503 ms
  'table.build.300.680': Duration(milliseconds: 1464), // 487.849 ms
  'nested.build.24.375': Duration(milliseconds: 160), // 9.338 ms
  'nested.build.24.680': Duration(milliseconds: 159), // 8.912 ms
  'lines.build.16000.375': Duration(milliseconds: 3147), // 1048.913 ms
  'lines.build.16000.680': Duration(milliseconds: 3441), // 1146.868 ms
  'styles.prepare.3000.0': Duration(milliseconds: 217), // 66.769 ms
  'plaintext.parse.1024.0': Duration(milliseconds: 206), // 55.990 ms
  'thread.analysis.4000.0': Duration(milliseconds: 1683), // 560.913 ms
  'thread.find.4000.375': Duration(milliseconds: 153), // 2.279 ms
  'thread.scroll.5000.375': Duration(milliseconds: 158), // 7.133 ms
};
