import 'dart:async';

import 'package:flutter/foundation.dart' show internal, kIsWeb;
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../accessibility/aria.dart';
import '../accessibility/document_order.dart';
import '../accessibility/link_focus.dart';
import '../accessibility/paragraph_semantics.dart';
import '../config/html_accessibility_config.dart';
import '../config/html_email_localizations.dart';
import '../config/html_render_config.dart';
import 'html_link_info.dart';
import 'text_wrapping.dart';

/// A rendered link: the description handed to the host and the gestures that
/// report it. Internal to the renderer.
///
/// Callbacks are read from the configuration when a gesture fires.
class HtmlLinkTarget {
  HtmlLinkTarget._(
    this._config,
    this._describe,
    this.order,
    this._semantics, {
    this._withoutTap = false,
  });

  /// A target for a link described by [describe], or null when [config] has
  /// no link handler at all (the link then renders as plain styled text).
  ///
  /// Under [HtmlFragmentLinkCallbacks] (the host handles no taps; the view
  /// follows links into the message), only a link into the message with a
  /// target is tappable; other links get a target only for the host's
  /// other callbacks.
  static HtmlLinkTarget? maybeCreate(
    HtmlRenderConfig config,
    HtmlLinkInfo Function() describe, {
    HtmlDocumentPosition? order,
    HtmlLinkSemantics? semantics,
  }) {
    if (!hasHandlers(config)) return null;
    final links = config.links;
    if (links is! HtmlFragmentLinkCallbacks) {
      return HtmlLinkTarget._(config, describe, order, semantics);
    }
    final info = describe();
    final inMessage = info.fragment != null && info.hasFragmentTarget;
    if (!inMessage &&
        links.onLongPress == null &&
        links.onSecondaryTap == null &&
        links.onHover == null) {
      return null;
    }
    return HtmlLinkTarget._(
      config,
      () => info,
      order,
      semantics,
      withoutTap: !inMessage,
    );
  }

  /// Whether taps are not handled although [_config] has an activation
  /// (see [HtmlFragmentLinkCallbacks]).
  final bool _withoutTap;

  /// Whether [config] has any link handler.
  static bool hasHandlers(HtmlRenderConfig config) {
    final links = config.links;
    return config.onLinkTap != null || (links != null && !links.isEmpty);
  }

  final HtmlRenderConfig _config;
  final HtmlLinkInfo Function() _describe;

  /// The link, without a [HtmlLinkInfo.globalRect].
  late final HtmlLinkInfo info = _describe();

  /// Position in the parsed message used to identify its focus stop.
  final HtmlDocumentPosition? order;
  final HtmlLinkSemantics? _semantics;
  late final HtmlLinkSemantics semantics = _semantics ?? htmlLinkName(info);

  Uri? get semanticsUrl {
    final uri = info.uri;
    return (_config.accessibility.exposeLinkUrls ?? !kIsWeb) &&
            !(info.fragment != null && info.hasFragmentTarget) &&
            uri != null &&
            uri.isAbsolute
        ? uri
        : null;
  }

  Color? get focusRingColor => _config.accessibility.focusRingColor;

  Map<CustomSemanticsAction, VoidCallback>? semanticsActions(
    HtmlEmailLocalizations strings,
    Rect? Function() rect,
  ) {
    if (!hasTap && !hasSecondaryTap) return null;
    final actions =
        (_config.accessibility.linkActions ??
        HtmlAccessibilityConfig.defaultLinkActions)(info, strings);
    if (actions.isEmpty) return null;
    return {
      for (final action in actions)
        CustomSemanticsAction(label: action.label): () =>
            action.onInvoke(info.withGlobalRect(rect())),
    };
  }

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
  bool get hasTap =>
      !_withoutTap &&
      (_config.links?.onTap != null ||
          _config.links?.onActivate != null ||
          _config.onLinkTap != null);

  /// Whether a touch long press is handled.
  bool get hasLongPress => _config.links?.onLongPress != null;

  /// Whether a secondary click is handled.
  bool get hasSecondaryTap => _config.links?.onSecondaryTap != null;

  /// Whether hovering is reported.
  bool get hasHover => _onHover != null;

  /// Reports an activation (a tap, a click or a screen reader's tap). This
  /// is the one place every link activation goes through: anchors,
  /// auto-detected links, button cells, semantics taps and the links of
  /// custom handlers. It calls `HtmlLinkCallbacks.onActivate` when it is
  /// set (the view installs its activation routing there, which calls the
  /// host's `onActivate` or `onTap` and runs the in-message default
  /// action), otherwise `onTap` or the deprecated `onLinkTap`.
  void tap(Rect? rect) {
    final link = info.withGlobalRect(rect);
    final activate = _config.links?.onActivate;
    if (activate != null) {
      activate(link);
      return;
    }
    _onTap?.call(link);
  }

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

/// The link callbacks the view hands the builder when the host handles no
/// taps but the view follows the message's links into itself
/// (`HtmlRenderConfig.followFragmentLinks`): [onActivate] scrolls, and only
/// links into the message with a target get a tap target (with a click
/// cursor). The host's other callbacks are kept. Internal.
@internal
class HtmlFragmentLinkCallbacks extends HtmlLinkCallbacks {
  /// Callbacks that activate only links into the message.
  const HtmlFragmentLinkCallbacks({
    required super.onActivate,
    super.onLongPress,
    super.onSecondaryTap,
    super.onHover,
  });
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

  /// The link this recognizer currently represents.
  HtmlLinkTarget get target => _target;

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
    final attributes = <StringAttribute>[];
    var first = true;
    var trailingSpace = false;
    void flush() {
      if (text.isEmpty) return;
      final override = first ? label : null;
      final value = spoken.toString();
      final leading = value.length - value.trimLeft().length;
      final trimmed = value.trim();
      final end = leading + trimmed.length;
      collector.add(
        InlineSpanSemanticsInformation(
          text.toString(),
          semanticsLabel: override ?? trimmed,
          recognizer: linkRecognizer,
          stringAttributes: override != null
              ? const []
              : [
                  for (final attribute in attributes)
                    if (attribute.range.end > leading &&
                        attribute.range.start < end)
                      attribute.copy(
                        range: TextRange(
                          start:
                              attribute.range.start.clamp(leading, end) -
                              leading,
                          end:
                              attribute.range.end.clamp(leading, end) - leading,
                        ),
                      ),
                ],
        ),
      );
      first = false;
      trailingSpace = false;
      text.clear();
      spoken.clear();
      attributes.clear();
    }

    void visit(InlineSpan span, Locale? locale, bool spellOut) {
      if (span is HtmlSemanticsGroupSpan) {
        flush();
        span.computeSemanticsInformation(
          collector,
          inheritedLocale: locale,
          inheritedSpellOut: spellOut,
        );
      } else if (span is TextSpan) {
        final effectiveLocale = span.locale ?? locale;
        final effectiveSpellOut = span.spellOut ?? spellOut;
        final value = span.text;
        if (value != null) {
          text.write(value);
          final skip = span is CopyAsTextSpan && span.silent;
          var run = skip
              ? ''
              : (span.semanticsLabel ?? value)
                    .replaceAll(_invisible, '')
                    .replaceAll(_whitespace, ' ');
          if (trailingSpace && run.startsWith(' ')) run = run.substring(1);
          if (run.isNotEmpty) {
            final range = TextRange(
              start: spoken.length,
              end: spoken.length + run.length,
            );
            if (effectiveLocale != null) {
              attributes.add(
                LocaleStringAttribute(range: range, locale: effectiveLocale),
              );
            }
            if (effectiveSpellOut) {
              attributes.add(SpellOutStringAttribute(range: range));
            }
            spoken.write(run);
            trailingSpace = run.endsWith(' ');
          }
        }
        for (final child in span.children ?? const <InlineSpan>[]) {
          visit(child, effectiveLocale, effectiveSpellOut);
        }
      } else {
        flush();
        span.computeSemanticsInformation(collector);
      }
    }

    visit(this, inheritedLocale, inheritedSpellOut);
    flush();
  }

  static final RegExp _invisible = RegExp('[​⁠­]');
  static final RegExp _whitespace = RegExp(r'\s+');
}

/// Makes [child] (a block, an inline box or an inline image) a link: a click
/// cursor, the gestures of [target] and one link semantics node with the
/// child's merged label.
///
/// With [ownBox] (the link's own box, built by the link while it marks its
/// border box, see [CssBorderBox]), only the link's border box and
/// whatever its content draws are the link, as in Chrome: its margins and
/// the alignment space beside a narrower box are not. Otherwise (an inline
/// image, `HtmlRenderContext.linkBox`) the whole child is.
class HtmlLinkBox extends StatefulWidget {
  /// Creates a link box around [child].
  const HtmlLinkBox({
    super.key,
    required this.target,
    required this.child,
    this.behavior,
    this.ownBox = false,
  });

  /// The link.
  final HtmlLinkTarget target;

  /// How the gesture detector behaves during hit testing. When set, it
  /// overrides the hit area ([HitTestBehavior.opaque]: the whole box is the
  /// link). By default the link's border box (with [ownBox]) or the whole
  /// child is the link, and so is wherever its content is hit.
  final HitTestBehavior? behavior;

  /// Whether [child] is the link's own box, whose outermost [CssBorderBox]
  /// bounds the hit area.
  final bool ownBox;

  /// The link content.
  final Widget child;

  @override
  State<HtmlLinkBox> createState() => _HtmlLinkBoxState();
}

class _HtmlLinkBoxState extends State<HtmlLinkBox> {
  HtmlLinkFocusRegistry? _registry;
  HtmlLinkFocusNode? _focus;
  HtmlLinkTarget? _registeredTarget;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addHighlightModeListener(_highlightChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncFocus(HtmlLinkFocusScope.of(context));
  }

  @override
  void didUpdateWidget(HtmlLinkBox oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncFocus(_registry);
  }

  void _syncFocus(HtmlLinkFocusRegistry? registry) {
    if (registry == _registry && widget.target == _registeredTarget) return;
    _unregister();
    _registry = registry;
    _registeredTarget = widget.target;
    _focus = registry?.register(
      widget.target,
      context,
      rect: _rect,
      reveal: _reveal,
      onChanged: _focusChanged,
    );
  }

  void _focusChanged() {
    if (mounted) setState(() {});
  }

  void _highlightChanged(FocusHighlightMode _) {
    if (_focus?.hasFocus == true) _focusChanged();
  }

  void _reveal() {
    final area = _hitArea();
    if (area != null && area.hasSize) {
      area.showOnScreen(rect: area.linkRect ?? (Offset.zero & area.size));
    }
  }

  void _unregister() {
    final focus = _focus;
    if (focus != null) _registry?.unregister(focus, _focusChanged);
    _focus = null;
  }

  @override
  void dispose() {
    FocusManager.instance.removeHighlightModeListener(_highlightChanged);
    _unregister();
    super.dispose();
  }

  RenderHtmlLinkHitArea? _hitArea() {
    RenderObject? node = context.findRenderObject();
    for (var depth = 0; node != null && depth < 8; depth++) {
      if (node is RenderHtmlLinkHitArea) return node;
      node = _soleChild(node);
    }
    return null;
  }

  Rect? _rect([Offset? _]) {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    // The hit area sits a few single-child levels below (semantics, mouse
    // region, gesture listener).
    RenderObject? node = box;
    for (var depth = 0; node != null && depth < 8; depth++) {
      if (node is RenderHtmlLinkHitArea) return node.globalLinkRect;
      node = _soleChild(node);
    }
    return MatrixUtils.transformRect(
      box.getTransformTo(null),
      Offset.zero & box.size,
    );
  }

  @override
  Widget build(BuildContext context) {
    final target = widget.target;
    final behavior = widget.behavior;
    final focus = _focus;
    final hasRing =
        focus?.hasFocus == true &&
        FocusManager.instance.highlightMode == FocusHighlightMode.traditional;
    Widget child = _LinkHitArea(
      ownBox: widget.ownBox && behavior == null,
      ring: hasRing,
      ringColor: target.focusRingColor,
      child: DefaultSelectionStyle.merge(
        mouseCursor: SystemMouseCursors.click,
        child: widget.child,
      ),
    );
    child = RawGestureDetector(
      behavior: behavior ?? HitTestBehavior.deferToChild,
      excludeFromSemantics: true,
      gestures: {
        HtmlLinkRecognizer:
            GestureRecognizerFactoryWithHandlers<HtmlLinkRecognizer>(
              () => HtmlLinkRecognizer(target, rectAt: _rect),
              (recognizer) => recognizer.configure(target),
            ),
      },
      child: child,
    );
    child = MouseRegion(
      cursor: SystemMouseCursors.click,
      hitTestBehavior: behavior == null ? HitTestBehavior.deferToChild : null,
      onEnter: target.hasHover ? (_) => target.enter(_rect()) : null,
      onExit: target.hasHover ? (_) => target.exit() : null,
      child: child,
    );
    final semantics = target.semantics;
    final strings = HtmlEmailLocalizations.of(context);
    return MergeSemantics(
      child: Semantics(
        link: true,
        linkUrl: target.semanticsUrl,
        label: semantics.replacesContent ? semantics.name : null,
        tooltip: semantics.tooltip,
        excludeSemantics: semantics.replacesContent,
        focusable: focus != null,
        focused: focus?.hasFocus,
        onFocus: focus?.requestFocus,
        customSemanticsActions: target.semanticsActions(strings, _rect),
        onTap: target.hasTap ? () => target.tap(_rect()) : null,
        onLongPress: target.hasLongPress
            ? () => target.longPress(_rect())
            : null,
        child: child,
      ),
    );
  }
}

/// The only child of [node], or null when it has none or several.
RenderObject? _soleChild(RenderObject node) {
  RenderObject? only;
  var count = 0;
  node.visitChildren((child) {
    count++;
    only = child;
  });
  return count == 1 ? only : null;
}

/// Marks the border box of a CSS box (content, padding and border; not its
/// margins or the alignment space around it). Internal: the box decoration
/// puts it around the box of a link, and around every box inside a link,
/// only while a link with host callbacks is built, so an [HtmlLinkBox]
/// can limit its hit area to the link's own border box. It has no layout
/// or paint effect.
@internal
class CssBorderBox extends SingleChildRenderObjectWidget {
  /// Marks [child] as a border box.
  const CssBorderBox({super.key, super.child});

  @override
  RenderCssBorderBox createRenderObject(BuildContext context) =>
      RenderCssBorderBox();
}

/// The render object of [CssBorderBox]: a plain proxy.
@internal
class RenderCssBorderBox extends RenderProxyBox {}

/// The hit area of an [HtmlLinkBox].
class _LinkHitArea extends SingleChildRenderObjectWidget {
  const _LinkHitArea({
    required this.ownBox,
    required this.ring,
    this.ringColor,
    super.child,
  });

  final bool ownBox;
  final bool ring;
  final Color? ringColor;

  @override
  RenderHtmlLinkHitArea createRenderObject(BuildContext context) =>
      RenderHtmlLinkHitArea(ownBox: ownBox)..setFocusRing(ring, ringColor);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderHtmlLinkHitArea renderObject,
  ) {
    renderObject
      ..ownBox = ownBox
      ..setFocusRing(ring, ringColor);
  }
}

/// Limits a link box's hit area to the link's border box. Internal.
///
/// A position hits when a descendant is hit (content overflowing the box
/// included: Chrome follows a link from any of its descendants), or when it
/// lies in the outermost [RenderCssBorderBox] on the single-child chain
/// below. Without [ownBox], or when no marker is found, the whole box hits.
@internal
class RenderHtmlLinkHitArea extends RenderProxyBox {
  /// Creates a hit area.
  RenderHtmlLinkHitArea({bool ownBox = false}) {
    _ownBox = ownBox;
  }

  /// The deepest single-child level searched for the border box.
  static const int maxSearchDepth = 32;

  /// Whether the child is the link's own box (see [HtmlLinkBox.ownBox]).
  bool get ownBox => _ownBox;
  late bool _ownBox;
  set ownBox(bool value) {
    if (value == _ownBox) return;
    _ownBox = value;
    _searched = false;
  }

  bool _ring = false;
  Color? _ringColor;

  void setFocusRing(bool ring, Color? color) {
    if (_ring == ring && _ringColor == color) return;
    _ring = ring;
    _ringColor = color;
    markNeedsPaint();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    super.paint(context, offset);
    if (_ring) {
      final rect = (linkRect ?? (Offset.zero & size)).shift(offset).inflate(2);
      paintHtmlFocusRing(context.canvas, rect, _ringColor);
    }
  }

  RenderCssBorderBox? _marker;
  bool _searched = false;

  @override
  void performLayout() {
    super.performLayout();
    _searched = false;
  }

  /// The outermost border box below, searched once per layout.
  RenderCssBorderBox? get _borderBox {
    if (!_ownBox) return null;
    final cached = _marker;
    if (_searched && (cached == null || cached.attached)) return cached;
    _searched = true;
    _marker = null;
    RenderObject? node = child;
    for (var depth = 0; node != null && depth < maxSearchDepth; depth++) {
      if (node is RenderCssBorderBox) {
        _marker = node;
        break;
      }
      node = _soleChild(node);
    }
    return _marker;
  }

  /// The link's border box in this box's coordinates, or null when the
  /// whole box is the link.
  Rect? get linkRect {
    final marker = _borderBox;
    if (marker == null || !marker.attached || !marker.hasSize) return null;
    return MatrixUtils.transformRect(
      marker.getTransformTo(this),
      Offset.zero & marker.size,
    );
  }

  /// The link's area in global coordinates: its border box, or the whole
  /// box.
  Rect? get globalLinkRect {
    if (!attached || !hasSize) return null;
    final marker = _borderBox;
    if (marker != null && marker.attached && marker.hasSize) {
      return MatrixUtils.transformRect(
        marker.getTransformTo(null),
        Offset.zero & marker.size,
      );
    }
    return MatrixUtils.transformRect(getTransformTo(null), Offset.zero & size);
  }

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (!size.contains(position)) return false;
    final hitChild = hitTestChildren(result, position: position);
    final area = hitChild ? null : linkRect;
    if (hitChild || area == null || area.contains(position)) {
      result.add(BoxHitTestEntry(this, position));
      return true;
    }
    return false;
  }
}
