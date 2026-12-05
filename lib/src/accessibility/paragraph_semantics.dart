import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../config/html_email_localizations.dart';
import '../rendering/link_gestures.dart';
import '../rendering/text_wrapping.dart';
import 'link_focus.dart';

enum HtmlInlineSemantics { hidden, image, heading }

/// Retains inline semantics when the renderer trims or slices a paragraph.
class HtmlSemanticsGroupSpan extends WrappingTextSpan {
  HtmlSemanticsGroupSpan({
    required this.kind,
    required super.children,
    this.label,
    this.level,
    Object? group,
  }) : group = group ?? Object(),
       super(wrapping: null);

  final HtmlInlineSemantics kind;
  final String? label;
  final int? level;
  final Object group;

  HtmlSemanticsGroupSpan withChildren(List<InlineSpan> children) =>
      HtmlSemanticsGroupSpan(
        kind: kind,
        label: label,
        level: level,
        group: group,
        children: children,
      );

  @override
  void computeSemanticsInformation(
    List<InlineSpanSemanticsInformation> collector, {
    Locale? inheritedLocale,
    bool inheritedSpellOut = false,
  }) {
    final runs = <InlineSpanSemanticsInformation>[];
    super.computeSemanticsInformation(
      runs,
      inheritedLocale: inheritedLocale,
      inheritedSpellOut: inheritedSpellOut,
    );
    for (final run in runs) {
      collector.add(
        run is _GroupedRun && run.span.kind == HtmlInlineSemantics.hidden
            ? run
            : _GroupedRun(this, run),
      );
    }
  }
}

class _GroupedRun extends InlineSpanSemanticsInformation {
  _GroupedRun(this.span, InlineSpanSemanticsInformation info)
    : super(
        info.text,
        isPlaceholder: info.isPlaceholder,
        semanticsLabel: info.semanticsLabel,
        recognizer: info.recognizer,
        stringAttributes: info.stringAttributes,
      );

  final HtmlSemanticsGroupSpan span;
}

/// Rebuilds only the semantics of paragraphs that need link or ARIA metadata.
class HtmlParagraphSemantics extends StatefulWidget {
  const HtmlParagraphSemantics({
    super.key,
    required this.span,
    required this.child,
  });

  final InlineSpan span;
  final Widget child;

  static Widget wrap(InlineSpan span, Widget child) => needsHtmlSemantics(span)
      ? HtmlParagraphSemantics(span: span, child: child)
      : child;

  static bool needsHtmlSemantics(InlineSpan span) {
    if (span is HtmlSemanticsGroupSpan || span is HtmlLinkGroupSpan) {
      return true;
    }
    return span is TextSpan &&
        (span.recognizer is HtmlLinkRecognizer ||
            (span.children?.any(needsHtmlSemantics) ?? false));
  }

  @override
  State<HtmlParagraphSemantics> createState() => _HtmlParagraphSemanticsState();
}

class _HtmlParagraphSemanticsState extends State<HtmlParagraphSemantics> {
  final _key = GlobalKey();
  final _focus = <HtmlLinkTarget, (HtmlLinkFocusNode, VoidCallback)>{};
  HtmlLinkFocusRegistry? _registry;

  RenderHtmlParagraphSemantics? get _render =>
      _key.currentContext?.findRenderObject() as RenderHtmlParagraphSemantics?;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addHighlightModeListener(_highlightChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final registry = HtmlLinkFocusScope.of(context);
    if (_registry != registry) _clear();
    _registry = registry;
    _sync();
  }

  @override
  void didUpdateWidget(HtmlParagraphSemantics oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.span, oldWidget.span)) _sync();
  }

  void _clear() {
    for (final (node, callback) in _focus.values) {
      _registry?.unregister(node, callback);
    }
    _focus.clear();
  }

  void _sync() {
    final registry = _registry;
    if (registry == null) return;
    final targets = <HtmlLinkTarget>{};
    for (final info in widget.span.getSemanticsInformation()) {
      final recognizer = info.recognizer;
      if (recognizer is HtmlLinkRecognizer) targets.add(recognizer.target);
    }
    for (final target in _focus.keys.toList()) {
      if (!targets.contains(target)) {
        final (node, callback) = _focus.remove(target)!;
        registry.unregister(node, callback);
      }
    }
    for (final target in targets) {
      if (_focus.containsKey(target)) continue;
      void callback() {
        _render?.markNeedsSemanticsUpdate();
        _render?.markNeedsPaint();
      }

      final node = registry.register(
        target,
        context,
        rect: () => _render?.globalRect(target),
        reveal: () => _render?.reveal(target),
        onChanged: callback,
      );
      if (node != null) _focus[target] = (node, callback);
    }
  }

  void _highlightChanged(FocusHighlightMode _) => _render?.markNeedsPaint();

  @override
  void dispose() {
    FocusManager.instance.removeHighlightModeListener(_highlightChanged);
    _clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _ParagraphObject(
    key: _key,
    span: widget.span,
    strings: HtmlEmailLocalizations.of(context),
    focus: (target) => _focus[target]?.$1,
    child: widget.child,
  );
}

class _ParagraphObject extends SingleChildRenderObjectWidget {
  const _ParagraphObject({
    super.key,
    required this.span,
    required this.strings,
    required this.focus,
    required super.child,
  });

  final InlineSpan span;
  final HtmlEmailLocalizations strings;
  final HtmlLinkFocusNode? Function(HtmlLinkTarget) focus;

  @override
  RenderHtmlParagraphSemantics createRenderObject(BuildContext context) =>
      RenderHtmlParagraphSemantics(span, strings, focus);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderHtmlParagraphSemantics renderObject,
  ) {
    renderObject.update(span, strings, focus);
  }
}

class RenderHtmlParagraphSemantics extends RenderProxyBox {
  RenderHtmlParagraphSemantics(this._span, this._strings, this._focus);

  InlineSpan _span;
  HtmlEmailLocalizations _strings;
  HtmlLinkFocusNode? Function(HtmlLinkTarget) _focus;
  final _ranges = <HtmlLinkTarget, List<TextSelection>>{};
  final _nodes = <SemanticsNode>[];

  RenderParagraph? get _paragraph {
    RenderBox? current = child;
    while (current is RenderProxyBox) {
      current = current.child;
    }
    return current is RenderParagraph ? current : null;
  }

  void update(
    InlineSpan span,
    HtmlEmailLocalizations strings,
    HtmlLinkFocusNode? Function(HtmlLinkTarget) focus,
  ) {
    final changed = !identical(_span, span);
    if (changed) _ranges.clear();
    if (changed || _strings != strings) markNeedsSemanticsUpdate();
    _span = span;
    _strings = strings;
    _focus = focus;
  }

  @override
  void performLayout() {
    super.performLayout();
    markNeedsSemanticsUpdate();
  }

  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    final paragraph = _paragraph;
    if (paragraph == null) return;
    config
      ..isSemanticBoundary = true
      ..explicitChildNodes = true
      ..textDirection = paragraph.textDirection;
  }

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    final paragraph = _paragraph;
    if (paragraph == null) {
      super.visitChildrenForSemantics(visitor);
    } else {
      paragraph.visitChildrenForSemantics(visitor);
    }
  }

  @override
  void clearSemantics() {
    super.clearSemantics();
    _nodes.clear();
  }

  @override
  void assembleSemanticsNode(
    SemanticsNode node,
    SemanticsConfiguration config,
    Iterable<SemanticsNode> children,
  ) {
    final paragraph = _paragraph;
    if (paragraph == null) {
      super.assembleSemanticsNode(node, config, children);
      return;
    }
    final runs = paragraph.text.getSemanticsInformation();
    final placeholders = <WidgetSpan>[];
    _span.visitChildren((span) {
      if (span is WidgetSpan) placeholders.add(span);
      return true;
    });
    final childrenList = children.toList();
    final entries = <Object>[];
    final groups = <Object, _ParagraphSemanticsEntry>{};
    final textTargets = _linkRanges().keys.toSet();
    var position = 0;
    var placeholder = 0;
    var childIndex = 0;
    var textKey = Object();
    RenderBox? child = paragraph.firstChild;
    for (final run in runs) {
      final start = position;
      position += run.text.length;
      final group = run is _GroupedRun ? run.span : null;
      final hidden = group?.kind == HtmlInlineSemantics.hidden;
      final recognizer = run.recognizer;
      final linkedBox = run.isPlaceholder && placeholder < placeholders.length
          ? placeholders[placeholder].child
          : null;
      final target = recognizer is HtmlLinkRecognizer
          ? recognizer.target
          : linkedBox is HtmlLinkBox && textTargets.contains(linkedBox.target)
          ? linkedBox.target
          : null;
      final selection = TextSelection(
        baseOffset: start,
        extentOffset: position,
      );
      if (run.isPlaceholder) {
        final tag = PlaceholderSpanIndexSemanticsTag(placeholder++);
        final laidOut = (child?.parentData as TextParentData?)?.offset != null;
        while (childIndex < childrenList.length &&
            childrenList[childIndex].isTagged(tag)) {
          final childNode = childrenList[childIndex++];
          if (laidOut && !hidden && target == null && group == null) {
            entries.add(childNode);
          }
        }
        if (child != null) child = paragraph.childAfter(child);
        textKey = Object();
        if (!laidOut || (target == null && group == null)) continue;
      }
      if (hidden ||
          run.text.isEmpty ||
          (!run.isPlaceholder && run.semanticsLabel == '')) {
        continue;
      }
      final label = run.isPlaceholder ? '' : run.semanticsLabel ?? run.text;
      if (target == null && group == null && label.isEmpty) continue;
      final boxes = _bounds(paragraph, selection);
      if (boxes.isEmpty) continue;
      final key =
          target ?? group?.group ?? (recognizer == null ? textKey : run);
      final entry = groups.putIfAbsent(key, () {
        final entry = _ParagraphSemanticsEntry(
          target,
          group,
          recognizer,
          boxes.first.direction,
        );
        entries.add(entry);
        return entry;
      });
      entry.add(label, run.stringAttributes, boxes);
      if (target != null || group != null || recognizer != null) {
        textKey = Object();
      }
    }

    final output = <SemanticsNode>[];
    var index = 0;
    for (final item in entries) {
      if (item is SemanticsNode) {
        output.add(item);
        continue;
      }
      final entry = item as _ParagraphSemanticsEntry;
      final configuration = SemanticsConfiguration()
        ..sortKey = OrdinalSortKey(output.length.toDouble())
        ..textDirection = entry.direction
        ..attributedLabel = entry.attributedLabel;
      final target = entry.target;
      if (target != null) {
        final focus = _focus(target);
        final name = target.semantics;
        if (name.replacesContent || name.name != target.info.text) {
          configuration.label = name.name;
        }
        configuration
          ..isLink = true
          ..linkUrl = target.semanticsUrl
          ..tooltip = name.tooltip ?? '';
        if (focus != null) {
          configuration
            ..isFocused = focus.hasFocus
            ..onFocus = focus.requestFocus;
        }
        if (target.hasTap) {
          configuration.onTap = () => target.tap(null);
        }
        if (target.hasLongPress) {
          configuration.onLongPress = () =>
              target.longPress(globalRect(target));
        }
        final actions = target.semanticsActions(
          _strings,
          () => globalRect(target),
        );
        if (actions != null) configuration.customSemanticsActions = actions;
      } else if (entry.group case final group?) {
        if (group.kind == HtmlInlineSemantics.heading) {
          configuration
            ..isHeader = true
            ..headingLevel = group.level!;
        } else if (group.kind == HtmlInlineSemantics.image) {
          configuration
            ..isImage = true
            ..label = group.label!;
        }
      } else if (entry.recognizer case TapGestureRecognizer(:final onTap?)) {
        configuration.onTap = onTap;
      }
      if (index == _nodes.length) _nodes.add(SemanticsNode(key: UniqueKey()));
      final childNode = _nodes[index++];
      childNode
        ..rect = entry.rect.inflate(4)
        ..updateWith(config: configuration);
      output.add(childNode);
    }
    if (index < _nodes.length) _nodes.removeRange(index, _nodes.length);
    node.updateWith(
      config: config,
      childrenInInversePaintOrder: output.reversed.toList(),
    );
  }

  Map<HtmlLinkTarget, List<TextSelection>> _linkRanges() {
    if (_ranges.isNotEmpty) return _ranges;
    var offset = 0;
    for (final run in _span.getSemanticsInformation()) {
      final start = offset;
      offset += run.text.length;
      if (run.recognizer case HtmlLinkRecognizer(:final target)) {
        _ranges
            .putIfAbsent(target, () => [])
            .add(TextSelection(baseOffset: start, extentOffset: offset));
      }
    }
    return _ranges;
  }

  List<TextBox> _bounds(RenderParagraph paragraph, TextSelection range) =>
      paragraph
          .getBoxesForSelection(range)
          .where(
            (box) =>
                box.left.isFinite &&
                box.top.isFinite &&
                box.right.isFinite &&
                box.bottom.isFinite,
          )
          .toList();

  Rect? _localRect(HtmlLinkTarget target) {
    final paragraph = _paragraph;
    if (paragraph == null || !paragraph.attached || !paragraph.hasSize) {
      return null;
    }
    Rect? rect;
    for (final range in _linkRanges()[target] ?? const []) {
      for (final box in _bounds(paragraph, range)) {
        final next = box.toRect();
        rect = rect?.expandToInclude(next) ?? next;
      }
    }
    return rect;
  }

  Rect? globalRect(HtmlLinkTarget target) {
    final local = _localRect(target);
    return local == null
        ? null
        : MatrixUtils.transformRect(getTransformTo(null), local);
  }

  void reveal(HtmlLinkTarget target) {
    final rect = _localRect(target);
    if (rect != null) showOnScreen(rect: rect.inflate(2));
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    super.paint(context, offset);
    if (FocusManager.instance.highlightMode != FocusHighlightMode.traditional) {
      return;
    }
    final paragraph = _paragraph;
    if (paragraph == null) return;
    for (final MapEntry(:key, :value) in _linkRanges().entries) {
      if (_focus(key)?.hasFocus != true) continue;
      final lines = <int, Rect>{};
      for (final range in value) {
        for (final box in _bounds(paragraph, range)) {
          final rect = box.toRect();
          final line = rect.center.dy.round();
          lines.update(
            line,
            (old) => old.expandToInclude(rect),
            ifAbsent: () => rect,
          );
        }
      }
      for (final rect in lines.values) {
        paintHtmlFocusRing(
          context.canvas,
          rect.inflate(2).shift(offset),
          key.focusRingColor,
        );
      }
    }
  }
}

class _ParagraphSemanticsEntry {
  _ParagraphSemanticsEntry(
    this.target,
    this.group,
    this.recognizer,
    this.direction,
  );

  final HtmlLinkTarget? target;
  final HtmlSemanticsGroupSpan? group;
  final GestureRecognizer? recognizer;
  final TextDirection direction;
  final _label = StringBuffer();
  final _attributes = <StringAttribute>[];
  Rect? _rect;

  Rect get rect => _rect!;
  AttributedString get attributedLabel =>
      AttributedString(_label.toString(), attributes: _attributes);

  void add(
    String label,
    List<StringAttribute> attributes,
    List<TextBox> boxes,
  ) {
    final base = _label.length;
    for (final attribute in attributes) {
      _attributes.add(
        attribute.copy(
          range: TextRange(
            start: base + attribute.range.start,
            end: base + attribute.range.end,
          ),
        ),
      );
    }
    _label.write(label);
    for (final box in boxes) {
      final rect = box.toRect();
      _rect = _rect?.expandToInclude(rect) ?? rect;
    }
  }
}
