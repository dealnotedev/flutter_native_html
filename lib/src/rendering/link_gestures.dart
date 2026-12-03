import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../config/html_render_config.dart';
import 'html_link_info.dart';
import 'text_wrapping.dart';

/// A rendered link: the description handed to the host and the gestures that
/// report it. Internal to the renderer.
///
/// Callbacks are read from the configuration when a gesture fires.
class HtmlLinkTarget {
  HtmlLinkTarget._(this._config, this._describe);

  /// A target for a link described by [describe], or null when [config] has
  /// no link handler at all (the link then renders as plain styled text).
  static HtmlLinkTarget? maybeCreate(
    HtmlRenderConfig config,
    HtmlLinkInfo Function() describe,
  ) => hasHandlers(config) ? HtmlLinkTarget._(config, describe) : null;

  /// Whether [config] has any link handler.
  static bool hasHandlers(HtmlRenderConfig config) {
    final links = config.links;
    return config.onLinkTap != null || (links != null && !links.isEmpty);
  }

  final HtmlRenderConfig _config;
  final HtmlLinkInfo Function() _describe;

  /// The link, without a [HtmlLinkInfo.globalRect].
  late final HtmlLinkInfo info = _describe();

  /// Live recognizers reporting this link. A link whose recognizers were all
  /// disposed is no longer on screen, even if it never saw a pointer exit.
  int _recognizers = 0;
  bool get _isLive => _recognizers > 0;

  HtmlLinkCallback? get _onTap {
    final tap = _config.links?.onTap;
    if (tap != null) return tap;
    final legacy = _config.onLinkTap;
    if (legacy == null) return null;
    return (link) {
      // The legacy callback receives a string hosts pass to Uri.parse.
      if (Uri.tryParse(link.url) == null) return;
      legacy(link.url, link.attributes);
    };
  }

  HtmlLinkHoverCallback? get _onHover => _config.links?.onHover;

  /// Whether a tap is handled.
  bool get hasTap => _config.links?.onTap != null || _config.onLinkTap != null;

  /// Whether a touch long press is handled.
  bool get hasLongPress => _config.links?.onLongPress != null;

  /// Whether a secondary click is handled.
  bool get hasSecondaryTap => _config.links?.onSecondaryTap != null;

  /// Whether hovering is reported.
  bool get hasHover => _onHover != null;

  /// Reports a tap.
  void tap(Rect? rect) => _onTap?.call(info.withGlobalRect(rect));

  /// Reports a long press.
  void longPress(Rect? rect) =>
      _config.links?.onLongPress?.call(info.withGlobalRect(rect));

  /// Reports a secondary click.
  void secondaryTap(Rect? rect) =>
      _config.links?.onSecondaryTap?.call(info.withGlobalRect(rect));

  /// Reports that the pointer entered this link.
  void enter(Rect? rect) => _LinkHover.enter(this, rect);

  /// Reports that the pointer left this link.
  void exit() => _LinkHover.exit(this);
}

/// Tracks the hovered links so that moving between the pieces of one link,
/// between nested regions of one link (a button cell around its link text),
/// or straight from one link to the next reports no null in between.
abstract final class _LinkHover {
  /// The regions under the pointer, innermost last.
  static final List<(HtmlLinkTarget, Rect?)> _entered = [];
  static HtmlLinkTarget? _reported;
  static int _epoch = 0;

  static void enter(HtmlLinkTarget target, Rect? rect) {
    _epoch++;
    _entered
      ..removeWhere((entry) => identical(entry.$1, target) || !entry.$1._isLive)
      ..add((target, rect));
    _report(target, rect);
  }

  static void exit(HtmlLinkTarget target) {
    _entered.removeWhere(
      (entry) => identical(entry.$1, target) || !entry.$1._isLive,
    );
    if (_entered.isNotEmpty) {
      final (outer, rect) = _entered.last;
      _report(outer, rect);
      return;
    }
    final epoch = ++_epoch;
    // A pointer moving to an adjacent piece of the same link exits one span
    // and enters the next in the same event; report null only if nothing
    // was entered.
    scheduleMicrotask(() {
      if (epoch != _epoch || _entered.isNotEmpty) return;
      final reported = _reported;
      _reported = null;
      reported?._onHover?.call(null);
    });
  }

  static void _report(HtmlLinkTarget target, Rect? rect) {
    final previous = _reported;
    if (identical(previous, target)) return;
    _reported = target;
    if (previous != null) {
      if (previous._onHover != target._onHover) {
        previous._onHover?.call(null);
      } else if (previous.info.url == target.info.url) {
        // Regions of one link (same handler and target) are one hover.
        return;
      }
    }
    target._onHover?.call(target.info.withGlobalRect(rect));
  }
}

const Set<PointerDeviceKind> _longPressDevices = {
  PointerDeviceKind.touch,
  PointerDeviceKind.stylus,
  PointerDeviceKind.invertedStylus,
  PointerDeviceKind.unknown,
};

/// The recognizer of a link: a [TapGestureRecognizer] (so text semantics
/// announce it as a link with a tap action) that also recognizes a touch
/// long press and claims secondary clicks when the host handles them.
class HtmlLinkRecognizer extends TapGestureRecognizer {
  /// Creates a recognizer reporting gestures to [target]. [rectAt] returns
  /// the link's global bounding box for a pointer position; by default the
  /// box of the text spans that carry this recognizer.
  HtmlLinkRecognizer(HtmlLinkTarget target, {this.rectAt})
    : super(debugOwner: target) {
    configure(target);
  }

  /// Computes the link's global rect for a pointer position (null when the
  /// gesture has no position).
  final Rect? Function(Offset? globalPosition)? rectAt;

  Rect? _rectAt(Offset? position) =>
      rectAt != null ? rectAt!(position) : textLinkRectAt(position, this);

  late HtmlLinkTarget _target;
  var _hasTarget = false;
  LongPressGestureRecognizer? _longPress;
  Offset? _downPosition;

  /// Points the recognizer at [target] (used when a widget rebuilds).
  void configure(HtmlLinkTarget target) {
    if (_hasTarget) _target._recognizers--;
    _hasTarget = true;
    _target = target;
    target._recognizers++;
    // Without a tap handler the recognizer stays out of primary-button
    // arenas, so taps on the link still reach an enclosing selection area.
    onTapDown = target.hasTap
        ? (details) => _downPosition = details.globalPosition
        : null;
    onTapCancel = target.hasTap ? () => _downPosition = null : null;
    onTap = target.hasTap
        ? () {
            final position = _downPosition;
            _downPosition = null;
            _target.tap(_rectAt(position));
          }
        : null;
    onSecondaryTapUp = target.hasSecondaryTap
        ? (details) => _target.secondaryTap(_rectAt(details.globalPosition))
        : null;
    if (target.hasLongPress) {
      _longPress ??= LongPressGestureRecognizer(
        debugOwner: this,
        supportedDevices: _longPressDevices,
      );
      _longPress!.onLongPressStart = (details) {
        _target.longPress(_rectAt(details.globalPosition));
      };
    } else {
      _longPress?.dispose();
      _longPress = null;
    }
  }

  @override
  void addPointer(PointerDownEvent event) {
    // Joining the arena first makes the link's long press fire before an
    // enclosing selection area's own long press (both use the same delay).
    _longPress?.addPointer(event);
    super.addPointer(event);
  }

  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    if (event.buttons == kSecondaryButton && onSecondaryTapUp != null) {
      // The host handles right clicks on links: win at once so the text
      // selection's context menu does not open as well.
      resolvePointer(event.pointer, GestureDisposition.accepted);
    }
  }

  @override
  void dispose() {
    _target._recognizers--;
    _longPress?.dispose();
    super.dispose();
  }

  @override
  String get debugDescription => 'link';
}

/// The global bounding box of the text spans carrying [recognizer] in the
/// paragraph under [globalPosition].
Rect? textLinkRectAt(Offset? globalPosition, GestureRecognizer recognizer) {
  if (globalPosition == null) return null;
  for (final view in RendererBinding.instance.renderViews) {
    final result = HitTestResult();
    view.hitTest(result, position: globalPosition);
    for (final entry in result.path) {
      final target = entry.target;
      if (target is! RenderParagraph || !target.attached) continue;
      final rect = _paragraphRect(target, recognizer);
      if (rect != null) return rect;
    }
  }
  return null;
}

Rect? _paragraphRect(RenderParagraph paragraph, GestureRecognizer recognizer) {
  var offset = 0;
  int? start;
  var end = 0;
  void visit(InlineSpan span) {
    if (span is TextSpan) {
      final length = span.text?.length ?? 0;
      if (length > 0 && identical(span.recognizer, recognizer)) {
        start ??= offset;
        end = offset + length;
      }
      offset += length;
      for (final child in span.children ?? const <InlineSpan>[]) {
        visit(child);
      }
    } else {
      offset++;
    }
  }

  visit(paragraph.text);
  final from = start;
  if (from == null) return null;
  final boxes = paragraph.getBoxesForSelection(
    TextSelection(baseOffset: from, extentOffset: end),
  );
  if (boxes.isEmpty) return null;
  var rect = boxes.first.toRect();
  for (final box in boxes.skip(1)) {
    rect = rect.expandToInclude(box.toRect());
  }
  return MatrixUtils.transformRect(paragraph.getTransformTo(null), rect);
}

/// Groups the text spans of one link so assistive technology sees a single
/// link with the link's whole text as its label, however many differently
/// styled pieces (`<a>click <b>here</b></a>`) it is drawn with.
///
/// Inline widgets inside the link (images) keep their own semantics.
class HtmlLinkGroupSpan extends WrappingTextSpan {
  /// Creates a group of [children] activated by [linkRecognizer].
  const HtmlLinkGroupSpan({
    required this.linkRecognizer,
    this.label,
    super.text,
    super.children,
    super.style,
    super.recognizer,
    super.mouseCursor,
    super.onEnter,
    super.onExit,
    super.semanticsLabel,
    super.locale,
    super.spellOut,
  }) : super(wrapping: null);

  /// The recognizer the link's semantics node activates.
  final GestureRecognizer linkRecognizer;

  /// The accessible name, when it differs from the text (`aria-label`).
  final String? label;

  /// A copy with the given fields replaced (see `copyTextSpan`).
  HtmlLinkGroupSpan copy({
    String? text,
    List<InlineSpan>? children,
    GestureRecognizer? recognizer,
    MouseCursor? cursor,
    String? semanticsLabel,
  }) => HtmlLinkGroupSpan(
    linkRecognizer: linkRecognizer,
    label: label,
    text: text ?? this.text,
    children: children ?? this.children,
    style: style,
    recognizer: recognizer ?? this.recognizer,
    mouseCursor: cursor ?? mouseCursor,
    onEnter: onEnter,
    onExit: onExit,
    semanticsLabel: semanticsLabel ?? this.semanticsLabel,
    locale: locale,
    spellOut: spellOut,
  );

  @override
  void computeSemanticsInformation(
    List<InlineSpanSemanticsInformation> collector, {
    Locale? inheritedLocale,
    bool inheritedSpellOut = false,
  }) {
    final text = StringBuffer();
    final spoken = StringBuffer();
    var first = true;
    void flush() {
      if (text.isEmpty) return;
      final override = first ? label : null;
      collector.add(
        InlineSpanSemanticsInformation(
          text.toString(),
          semanticsLabel: override ?? _spoken(spoken.toString()),
          recognizer: linkRecognizer,
        ),
      );
      first = false;
      text.clear();
      spoken.clear();
    }

    void visit(InlineSpan span) {
      if (span is TextSpan) {
        final value = span.text;
        if (value != null) {
          text.write(value);
          spoken.write(span.semanticsLabel ?? value);
        }
        for (final child in span.children ?? const <InlineSpan>[]) {
          visit(child);
        }
      } else {
        flush();
        span.computeSemanticsInformation(collector);
      }
    }

    visit(this);
    flush();
  }

  static final RegExp _invisible = RegExp('[​⁠­]');
  static final RegExp _whitespace = RegExp(r'\s+');

  static String _spoken(String text) =>
      text.replaceAll(_invisible, '').replaceAll(_whitespace, ' ').trim();
}

/// Makes [child] (a block, an inline box or an inline image) a link: a click
/// cursor, the gestures of [target] and one link semantics node with the
/// child's merged label.
class HtmlLinkBox extends StatefulWidget {
  /// Creates a link box around [child].
  const HtmlLinkBox({
    super.key,
    required this.target,
    required this.child,
    this.behavior,
  });

  /// The link.
  final HtmlLinkTarget target;

  /// How the gesture detector behaves during hit testing; by default the
  /// whole box is the link, its padding included where nothing is drawn
  /// (Chrome hits a link's box, and a box inside a link, anywhere in its
  /// border box).
  final HitTestBehavior? behavior;

  /// The link content.
  final Widget child;

  @override
  State<HtmlLinkBox> createState() => _HtmlLinkBoxState();
}

class _HtmlLinkBoxState extends State<HtmlLinkBox> {
  Rect? _rect([Offset? _]) {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    return MatrixUtils.transformRect(
      box.getTransformTo(null),
      Offset.zero & box.size,
    );
  }

  @override
  Widget build(BuildContext context) {
    final target = widget.target;
    Widget child = RawGestureDetector(
      behavior: widget.behavior ?? HitTestBehavior.opaque,
      excludeFromSemantics: true,
      gestures: {
        HtmlLinkRecognizer:
            GestureRecognizerFactoryWithHandlers<HtmlLinkRecognizer>(
              () => HtmlLinkRecognizer(target, rectAt: _rect),
              (recognizer) => recognizer.configure(target),
            ),
      },
      child: widget.child,
    );
    child = MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: target.hasHover ? (_) => target.enter(_rect()) : null,
      onExit: target.hasHover ? (_) => target.exit() : null,
      child: child,
    );
    return MergeSemantics(
      child: Semantics(
        link: true,
        linkUrl: target.info.uri,
        onTap: target.hasTap ? () => target.tap(_rect()) : null,
        onLongPress: target.hasLongPress
            ? () => target.longPress(_rect())
            : null,
        child: child,
      ),
    );
  }
}
