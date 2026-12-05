import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../text_wrapping.dart';

/// Gives the text copied from the message its structure, like a browser's
/// plain-text copy.
///
/// Flutter joins the selected text of separate paragraphs without
/// anything between them. Below this widget, two selected runs of text
/// that belong to different paragraphs are joined by:
/// - a tab when the second starts to the right of the first on the same
///   row (table cells and side-by-side columns: `A\tB`);
/// - a line feed when it starts below (blocks, list items, table rows);
/// - two line feeds when a gap of at least half a line separates them
///   (paragraphs and headings with their margins, Gmail's `<div><br></div>`
///   blank lines), the way Chrome adds a blank line after a `<p>`.
///
/// It also drops the [selectionFiller]s that stand for text that copies
/// as nothing (hidden text, the spaces that widen a tab).
class HtmlSelectionStructure extends StatefulWidget {
  /// Structures the text copied from [child].
  const HtmlSelectionStructure({
    super.key,
    this.trimsFinalLineBreak = false,
    required this.child,
  });

  /// The selectable content.
  final Widget child;

  /// Whether a copy drops the line break that ends its last line (the
  /// root of a message: a copy ends with its last line's text, as the
  /// lines of a message are joined, not terminated).
  final bool trimsFinalLineBreak;

  /// The structured text currently selected below the
  /// [HtmlSelectionStructure] with [key] (what a copy gives); null when
  /// nothing is selected or the widget is not mounted.
  static String? selectedTextOf(GlobalKey key) {
    final state = key.currentState;
    if (state is! _HtmlSelectionStructureState) return null;
    return state._delegate.getSelectedContent()?.plainText;
  }

  @override
  State<HtmlSelectionStructure> createState() => _HtmlSelectionStructureState();
}

class _HtmlSelectionStructureState extends State<HtmlSelectionStructure> {
  late final _delegate = HtmlSelectionDelegate()
    ..trimsFinalLineBreak = widget.trimsFinalLineBreak;

  @override
  void didUpdateWidget(HtmlSelectionStructure oldWidget) {
    super.didUpdateWidget(oldWidget);
    _delegate.trimsFinalLineBreak = widget.trimsFinalLineBreak;
  }

  @override
  Widget build(BuildContext context) {
    if (SelectionContainer.maybeOf(context) == null) return widget.child;
    return SelectionContainer(delegate: _delegate, child: widget.child);
  }

  @override
  void dispose() {
    _delegate.dispose();
    super.dispose();
  }
}

/// The selection delegate of [HtmlSelectionStructure].
class HtmlSelectionDelegate extends StaticSelectionContainerDelegate {
  /// See [HtmlSelectionStructure.trimsFinalLineBreak].
  bool trimsFinalLineBreak = false;

  /// Whether a selectable was added; the base class takes it in only after
  /// the frame.
  bool _hasAdditions = false;

  @override
  void add(Selectable selectable) {
    super.add(selectable);
    if (!_hasAdditions) {
      _hasAdditions = true;
      // Report content now, so the container registers with the selection
      // region in this frame rather than one frame after its selectables
      // (select-all right after the first frame reaches them).
      notifyListeners();
    }
  }

  @override
  SelectionGeometry get value {
    final value = super.value;
    if (value.hasContent || !_hasAdditions) return value;
    return value.copyWith(hasContent: true);
  }

  @override
  SelectedContent? getSelectedContent() {
    final buffer = StringBuffer();
    Selectable? previous;
    var previousText = '';
    var any = false;
    for (final selectable in selectables) {
      final content = selectable.getSelectedContent();
      if (content == null) continue;
      any = true;
      final text = withoutSelectionFillers(content.plainText);
      if (text.isEmpty) continue;
      if (previous != null) {
        var separator = separatorBetween(previous, selectable, scope: this);
        // Side-by-side pieces that hold several lines (table cells with
        // blocks, columns): the line breaks of their blocks win over the
        // tab, as in a browser's copy.
        if (separator == '\t' &&
            (previousText.contains('\n') || text.contains('\n'))) {
          separator = previousText.contains('\n\n') || text.contains('\n\n')
              ? '\n\n'
              : '\n';
        }
        // A paragraph that already ends with its line break (the text
        // written last; reading the buffer would copy it all each time).
        if (separator.startsWith('\n') && previousText.endsWith('\n')) {
          separator = separator.substring(1);
        }
        buffer.write(separator);
      }
      buffer.write(text);
      previous = selectable;
      previousText = text;
    }
    if (!any) return null;
    var text = buffer.toString();
    // The last line's own line break (a final `<br>`, a final blank line's
    // break) terminates nothing in a copy.
    if (trimsFinalLineBreak && text.endsWith('\n')) {
      text = text.substring(0, text.length - 1);
    }
    return SelectedContent(plainText: text);
  }

  /// What separates the text of [before] from the text of [after] that
  /// follows it in reading order.
  ///
  /// The toggle rows registered for [scope] (the selection container that
  /// holds both, see [selectionGapBetween]) do not count as space between
  /// them.
  static String separatorBetween(
    Selectable before,
    Selectable after, {
    Object? scope,
    Iterable<Object> adjoiningScopes = const [],
  }) {
    // Runs of lines of one paragraph laid out apart (beside floats): the
    // lines continue, unless a forced break ended the run before.
    final run = _SelectionRunState._runs[before]?.widget;
    final next = _SelectionRunState._runs[after]?.widget;
    if (run != null &&
        next != null &&
        identical(run.paragraph, next.paragraph) &&
        run.index != next.index) {
      return next.index > run.index && next.breakBefore ? '\n' : '';
    }
    final beforeTransform = before.getTransformTo(null);
    final afterTransform = after.getTransformTo(null);
    // The runs of one paragraph (split by its inline boxes) share its
    // transform and size.
    if (beforeTransform == afterTransform && before.size == after.size) {
      return '';
    }
    final beforeBoxes = before.boundingBoxes;
    final afterBoxes = after.boundingBoxes;
    if (beforeBoxes.isEmpty || afterBoxes.isEmpty) return '\n';
    final a = MatrixUtils.transformRect(beforeTransform, beforeBoxes.last);
    final b = MatrixUtils.transformRect(afterTransform, afterBoxes.first);
    final overlap =
        (a.bottom < b.bottom ? a.bottom : b.bottom) -
        (a.top > b.top ? a.top : b.top);
    final shorter = a.height < b.height ? a.height : b.height;
    if (overlap > shorter / 2 && b.left >= a.right - 1) return '\t';
    if (b.top >= a.bottom - 1) {
      var gap = b.top - a.bottom - selectionGapBetween(scope, a.bottom, b.top);
      for (final adjoining in adjoiningScopes) {
        gap -= selectionGapBetween(adjoining, a.bottom, b.top);
      }
      if (gap >= _lastLineHeight(before, beforeTransform, a) / 2 - 0.01) {
        return '\n\n';
      }
    }
    return '\n';
  }

  /// The height of the last selected line of [before] (whose last box is
  /// [box] globally): a gap of half a line is a blank line. A selectable
  /// that is a container reports one box for all its lines, so the line
  /// comes from its selection edge that is lowest; without one, [box].
  static double _lastLineHeight(
    Selectable before,
    Matrix4 transform,
    Rect box,
  ) {
    final geometry = before.value;
    SelectionPoint? lowest;
    for (final point in [
      geometry.startSelectionPoint,
      geometry.endSelectionPoint,
    ]) {
      if (point == null || point.lineHeight <= 0) continue;
      if (lowest == null || point.localPosition.dy > lowest.localPosition.dy) {
        lowest = point;
      }
    }
    if (lowest == null) return box.height;
    final line = MatrixUtils.transformRect(
      transform,
      Rect.fromLTWH(0, 0, 0, lowest.lineHeight),
    ).height;
    return line > 0 && line < box.height ? line : box.height;
  }
}

/// The global vertical extents of rows that a copy does not count as space
/// between blocks (the toggle rows of folded quotes, which stand for a
/// block boundary, not a blank line), by the selection container (the
/// [SelectionRegistrar]) the row is in. Each entry gives the extent while
/// its row is laid out, or null. Internal to the package.
final Map<Object, Set<Rect? Function()>> selectionGapExtents = {};

/// Registers [extent] as a gap of the selection container [scope].
/// Internal to the package.
void addSelectionGap(Object scope, Rect? Function() extent) {
  (selectionGapExtents[scope] ??= {}).add(extent);
}

/// Removes [extent] from the gaps of [scope]. Internal to the package.
void removeSelectionGap(Object scope, Rect? Function() extent) {
  final gaps = selectionGapExtents[scope];
  if (gaps == null) return;
  gaps.remove(extent);
  if (gaps.isEmpty) selectionGapExtents.remove(scope);
}

/// The height of the gaps of the selection container [scope] that lie
/// between [top] and [bottom] (global coordinates). Gaps of other
/// containers (another view, another table cell) never count. Internal to
/// the package.
double selectionGapBetween(Object? scope, double top, double bottom) {
  final gaps = scope == null ? null : selectionGapExtents[scope];
  if (gaps == null) return 0;
  var height = 0.0;
  for (final extent in gaps) {
    final rect = extent();
    if (rect == null) continue;
    if (rect.top >= top - 1 && rect.bottom <= bottom + 1) {
      height += rect.height;
    }
  }
  return height;
}

/// Marks the text of [child] as run [index] of the lines of [paragraph],
/// a paragraph laid out in separate pieces (the lines beside a float and
/// below it): [HtmlSelectionStructure] joins the copied text of its runs
/// without a separator, as one paragraph, or with a line feed when a
/// forced line break ended the run before ([breakBefore]).
class SelectionRun extends StatefulWidget {
  /// Marks [child] as run [index] of [paragraph].
  const SelectionRun({
    super.key,
    required this.paragraph,
    required this.index,
    this.breakBefore = false,
    required this.child,
  });

  /// The paragraph the run belongs to: the same object for all its runs.
  final Object paragraph;

  /// The run's place in the paragraph.
  final int index;

  /// Whether a forced line break ends the run before this one.
  final bool breakBefore;

  /// The run's text.
  final Widget child;

  @override
  State<SelectionRun> createState() => _SelectionRunState();
}

class _SelectionRunState extends State<SelectionRun> {
  /// The run each selectable registered through a [SelectionRun] is in.
  static final _runs = Expando<_SelectionRunState>('SelectionRun');

  SelectionRegistrar? _parent;

  // A new registrar object when the parent changes, so the selectables
  // register again (with the new parent).
  _RunRegistrar? _registrar;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final parent = SelectionContainer.maybeOf(context);
    if (!identical(parent, _parent)) {
      _parent = parent;
      _registrar = parent == null ? null : _RunRegistrar(this, parent);
    }
  }

  @override
  Widget build(BuildContext context) {
    final registrar = _registrar;
    if (registrar == null) return widget.child;
    return SelectionRegistrarScope(registrar: registrar, child: widget.child);
  }
}

/// Registers selectables with [parent], marking them as in [run].
class _RunRegistrar implements SelectionRegistrar {
  _RunRegistrar(this.run, this.parent);

  final _SelectionRunState run;
  final SelectionRegistrar parent;

  @override
  void add(Selectable selectable) {
    _SelectionRunState._runs[selectable] = run;
    parent.add(selectable);
  }

  @override
  void remove(Selectable selectable) {
    if (identical(_SelectionRunState._runs[selectable], run)) {
      _SelectionRunState._runs[selectable] = null;
    }
    parent.remove(selectable);
  }
}
