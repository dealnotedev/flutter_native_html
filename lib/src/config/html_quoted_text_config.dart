import 'package:flutter/foundation.dart' show immutable, listEquals;
import 'package:flutter/widgets.dart' show BuildContext, Widget;

import '../analysis/html_message_sections.dart';
import '../widget/html_quote_toggle.dart';

/// Which quoted sections of a message [HtmlQuotedTextConfig] folds behind
/// a toggle.
enum HtmlQuoteCollapse {
  /// No section is folded and no toggle is drawn.
  none,

  /// Gmail's "trimmed content": only quoted history with nothing visible
  /// after it is folded. A bottom-posted reply, or new text written
  /// between quotes, stays expanded.
  trailing,

  /// Every outermost quoted section is folded, as Thunderbird and Apple
  /// Mail allow.
  all,
}

/// Builds the toggle of a folded section from its [HtmlQuoteToggleInfo].
///
/// [HtmlQuoteToggle] is the default and may be reused by a custom builder.
typedef HtmlQuoteToggleBuilder =
    Widget Function(BuildContext context, HtmlQuoteToggleInfo info);

/// Folds the quoted history, forwarded messages and signatures of a
/// message behind toggles ([HtmlRenderConfig.quotedText]).
///
/// The sections come from the message analysis' detectors
/// ([quoteDetectors] and [signatureDetectors], see `detectHtmlSections`),
/// run once per message and set of detectors; plain-text bodies
/// (`HtmlEmailView.plainText`, `parsePlainTextEmail`) bring their exact
/// sections instead. Only outermost sections fold, and only when they
/// start with a block in normal flow (not floated, positioned, or a flex
/// or grid item). A message whose visible content would all be folded (a
/// pure forward, a quote-only message) is shown whole.
///
/// "collapseQuotes" is [collapse] and "quoteToggleBuilder" is
/// [toggleBuilder].
///
/// Value equality: the detector lists by [listEquals], [toggleBuilder] by
/// presence like every builder of the config. A new [toggleBuilder]
/// closure (same presence) rebuilds only the toggles; any other change
/// rebuilds the message but keeps which sections are expanded
/// ([HtmlQuotedTextController]).
@immutable
class HtmlQuotedTextConfig {
  /// Folds trailing quoted history (Gmail's "trimmed content") by default.
  const HtmlQuotedTextConfig({
    this.collapse = HtmlQuoteCollapse.trailing,
    this.quoteDetectors = HtmlQuoteDetector.defaults,
    this.signatureDetectors = HtmlSignatureDetector.defaults,
    this.collapseForwarded = false,
    this.collapseSignatures = false,
    this.toggleBuilder,
    this.showLabel = defaultShowLabel,
    this.hideLabel = defaultHideLabel,
    this.showSignatureLabel = defaultShowSignatureLabel,
    this.hideSignatureLabel = defaultHideSignatureLabel,
  });

  /// Which quoted sections fold: [HtmlQuoteCollapse.trailing] (the
  /// default) folds quoted history with nothing visible after it.
  final HtmlQuoteCollapse collapse;

  /// The detectors that find quoted history and forwarded messages, in the
  /// order they are asked ([HtmlQuoteDetector.defaults]: Gmail, Outlook on
  /// the web and for Windows, Apple Mail, Thunderbird, Yahoo, Proton, any
  /// `blockquote[type=cite]` and plain-text conventions).
  final List<HtmlQuoteDetector> quoteDetectors;

  /// The detectors that find signatures ([HtmlSignatureDetector.defaults]).
  /// They count as part of the message for the trailing rule, and fold
  /// only with [collapseSignatures].
  final List<HtmlSignatureDetector> signatureDetectors;

  /// Whether forwarded messages fold too. False by default: Gmail leaves
  /// the content under `---------- Forwarded message ---------` visible.
  final bool collapseForwarded;

  /// Whether signatures fold too (under [collapse]'s rule). False by
  /// default.
  final bool collapseSignatures;

  /// Builds each toggle; null draws [HtmlQuoteToggle], Gmail's "•••" pill.
  ///
  /// It is called inside the toggle's own build, so a new closure rebuilds
  /// only the toggles. A builder that throws is reported to
  /// [FlutterError.reportError] and `HtmlRenderConfig.onError`, and the
  /// default toggle is shown. The toggle never takes part in text
  /// selection or copy.
  final HtmlQuoteToggleBuilder? toggleBuilder;

  /// The English default for revealing quoted text.
  static const defaultShowLabel = 'Show quoted text';

  /// The English default for hiding quoted text.
  static const defaultHideLabel = 'Hide quoted text';

  /// The English default for revealing a signature.
  static const defaultShowSignatureLabel = 'Show signature';

  /// The English default for hiding a signature.
  static const defaultHideSignatureLabel = 'Hide signature';

  /// The toggle's label (and its screen reader name) while quoted text or
  /// a forwarded message is folded.
  /// If left at the English default, follows the message's localizations.
  final String showLabel;

  /// The toggle's label while quoted text or a forwarded message is shown.
  /// If left at the English default, follows the message's localizations.
  final String hideLabel;

  /// The toggle's label while a signature is folded.
  /// If left at the English default, follows the message's localizations.
  final String showSignatureLabel;

  /// The toggle's label while a signature is shown.
  /// If left at the English default, follows the message's localizations.
  final String hideSignatureLabel;

  /// The label of a toggle for a section of [kind] that is [expanded].
  String labelFor(HtmlMessageSectionKind kind, {required bool expanded}) =>
      kind == HtmlMessageSectionKind.signature
      ? (expanded ? hideSignatureLabel : showSignatureLabel)
      : (expanded ? hideLabel : showLabel);

  /// Returns a copy with the given fields replaced. Set
  /// [clearToggleBuilder] to reset [toggleBuilder] to null.
  HtmlQuotedTextConfig copyWith({
    HtmlQuoteCollapse? collapse,
    List<HtmlQuoteDetector>? quoteDetectors,
    List<HtmlSignatureDetector>? signatureDetectors,
    bool? collapseForwarded,
    bool? collapseSignatures,
    HtmlQuoteToggleBuilder? toggleBuilder,
    bool clearToggleBuilder = false,
    String? showLabel,
    String? hideLabel,
    String? showSignatureLabel,
    String? hideSignatureLabel,
  }) => HtmlQuotedTextConfig(
    collapse: collapse ?? this.collapse,
    quoteDetectors: quoteDetectors ?? this.quoteDetectors,
    signatureDetectors: signatureDetectors ?? this.signatureDetectors,
    collapseForwarded: collapseForwarded ?? this.collapseForwarded,
    collapseSignatures: collapseSignatures ?? this.collapseSignatures,
    toggleBuilder: clearToggleBuilder
        ? null
        : toggleBuilder ?? this.toggleBuilder,
    showLabel: showLabel ?? this.showLabel,
    hideLabel: hideLabel ?? this.hideLabel,
    showSignatureLabel: showSignatureLabel ?? this.showSignatureLabel,
    hideSignatureLabel: hideSignatureLabel ?? this.hideSignatureLabel,
  );

  /// Whether [other] finds the same sections ([quoteDetectors] and
  /// [signatureDetectors] equal).
  bool detectsLike(HtmlQuotedTextConfig other) =>
      listEquals(other.quoteDetectors, quoteDetectors) &&
      listEquals(other.signatureDetectors, signatureDetectors);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is HtmlQuotedTextConfig &&
          other.collapse == collapse &&
          listEquals(other.quoteDetectors, quoteDetectors) &&
          listEquals(other.signatureDetectors, signatureDetectors) &&
          other.collapseForwarded == collapseForwarded &&
          other.collapseSignatures == collapseSignatures &&
          (other.toggleBuilder == null) == (toggleBuilder == null) &&
          other.showLabel == showLabel &&
          other.hideLabel == hideLabel &&
          other.showSignatureLabel == showSignatureLabel &&
          other.hideSignatureLabel == hideSignatureLabel;

  @override
  int get hashCode => Object.hash(
    collapse,
    Object.hashAll(quoteDetectors),
    Object.hashAll(signatureDetectors),
    collapseForwarded,
    collapseSignatures,
    toggleBuilder == null,
    showLabel,
    hideLabel,
    showSignatureLabel,
    hideSignatureLabel,
  );

  @override
  String toString() =>
      'HtmlQuotedTextConfig(${collapse.name}'
      '${collapseForwarded ? ', forwards' : ''}'
      '${collapseSignatures ? ', signatures' : ''})';
}
