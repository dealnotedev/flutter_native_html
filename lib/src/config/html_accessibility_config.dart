import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter/painting.dart' show Color;
import 'package:flutter/services.dart' show Clipboard, ClipboardData;

import '../rendering/html_link_info.dart';
import 'html_email_localizations.dart';

/// Whether message text must meet the accessibility contrast floor.
enum HtmlHighContrastMode {
  /// Follow the host's high-contrast preference.
  followPlatform,

  /// Always apply the configured contrast floor.
  always,

  /// Keep the message's normal contrast.
  never,
}

/// When the message may play animated images.
enum HtmlImageAnimation {
  /// Pause when the reader requests reduced motion.
  followPlatform,

  /// Animate regardless of the reader's motion preference.
  always,

  /// Show a still frame.
  never,
}

/// Builds the accessibility actions offered for an activatable link.
typedef HtmlLinkActionsBuilder =
    List<HtmlLinkAction> Function(
      HtmlLinkInfo link,
      HtmlEmailLocalizations strings,
    );

/// A screen reader action attached to a link.
@immutable
class HtmlLinkAction {
  /// Creates an action with a localized [label].
  const HtmlLinkAction({required this.label, required this.onInvoke});

  /// The name spoken by the screen reader.
  final String label;

  /// Invoked with the same link description as the link's other callbacks.
  final void Function(HtmlLinkInfo link) onInvoke;

  @override
  bool operator ==(Object other) =>
      other is HtmlLinkAction &&
      other.label == label &&
      other.onInvoke == onInvoke;

  @override
  int get hashCode => Object.hash(label, onInvoke);
}

/// Controls how the reader uses the message with a keyboard or assistive tools.
@immutable
class HtmlAccessibilityConfig {
  /// Enables keyboard navigation and follows platform preferences by default.
  const HtmlAccessibilityConfig({
    this.keyboardNavigation = true,
    this.focusRingColor,
    this.exposeLinkUrls,
    this.linkActions,
    this.highContrast = HtmlHighContrastMode.followPlatform,
    this.highContrastTextContrast = 7.0,
    this.highContrastLargeTextContrast = 4.5,
    this.imageAnimation = HtmlImageAnimation.followPlatform,
    this.announceQuotes = true,
    this.textScaleLimitsFitToWidth = true,
  }) : assert(highContrastTextContrast >= 1 && highContrastTextContrast <= 21),
       assert(
         highContrastLargeTextContrast >= 1 &&
             highContrastLargeTextContrast <= highContrastTextContrast,
       );

  /// Whether activatable links join keyboard traversal. Author tabindex is ignored.
  final bool keyboardNavigation;

  /// The focus ring colour. Null uses a dark ring and a light halo.
  final Color? focusRingColor;

  /// Whether accessibility exposes absolute link URLs. Null defaults to native only.
  final bool? exposeLinkUrls;

  /// Replaces the default copy actions. Return an empty list to omit them.
  final HtmlLinkActionsBuilder? linkActions;

  /// When to apply extra contrast. Defaults to the platform preference.
  final HtmlHighContrastMode highContrast;

  /// Minimum contrast for normal text in high-contrast mode. Defaults to 7:1.
  final double highContrastTextContrast;

  /// Minimum contrast for large text in high-contrast mode. Defaults to 4.5:1.
  final double highContrastLargeTextContrast;

  /// The image animation policy. Defaults to the platform preference.
  final HtmlImageAnimation imageAnimation;

  /// Whether to announce entry into a blockquote. Defaults to true.
  final bool announceQuotes;

  /// Whether fitting to width respects the reader's text scaling. Defaults to true.
  final bool textScaleLimitsFitToWidth;

  /// Returns the standard copy action, or none for an in-message fragment.
  static List<HtmlLinkAction> defaultLinkActions(
    HtmlLinkInfo link,
    HtmlEmailLocalizations strings,
  ) {
    if (link.fragment != null && link.hasFragmentTarget) return const [];
    final mail = link.mailto;
    final tel = link.tel;
    final extension = tel?.extension;
    final label = switch ((mail, tel)) {
      (Object(), _) => strings.copyEmailAddress,
      (_, Object()) => strings.copyPhoneNumber,
      _ => strings.copyLinkAddress,
    };
    final value = mail != null && mail.to.isNotEmpty
        ? mail.to.join(', ')
        : tel != null
        ? '${tel.number}${extension == null ? '' : ' ext. $extension'}'
        : link.url;
    return [
      HtmlLinkAction(
        label: label,
        onInvoke: (_) => Clipboard.setData(ClipboardData(text: value)),
      ),
    ];
  }

  /// Copies these settings, applying the supplied changes.
  HtmlAccessibilityConfig copyWith({
    bool? keyboardNavigation,
    Color? focusRingColor,
    bool clearFocusRingColor = false,
    bool? exposeLinkUrls,
    bool clearExposeLinkUrls = false,
    HtmlLinkActionsBuilder? linkActions,
    bool clearLinkActions = false,
    HtmlHighContrastMode? highContrast,
    double? highContrastTextContrast,
    double? highContrastLargeTextContrast,
    HtmlImageAnimation? imageAnimation,
    bool? announceQuotes,
    bool? textScaleLimitsFitToWidth,
  }) => HtmlAccessibilityConfig(
    keyboardNavigation: keyboardNavigation ?? this.keyboardNavigation,
    focusRingColor: clearFocusRingColor
        ? null
        : focusRingColor ?? this.focusRingColor,
    exposeLinkUrls: clearExposeLinkUrls
        ? null
        : exposeLinkUrls ?? this.exposeLinkUrls,
    linkActions: clearLinkActions ? null : linkActions ?? this.linkActions,
    highContrast: highContrast ?? this.highContrast,
    highContrastTextContrast:
        highContrastTextContrast ?? this.highContrastTextContrast,
    highContrastLargeTextContrast:
        highContrastLargeTextContrast ?? this.highContrastLargeTextContrast,
    imageAnimation: imageAnimation ?? this.imageAnimation,
    announceQuotes: announceQuotes ?? this.announceQuotes,
    textScaleLimitsFitToWidth:
        textScaleLimitsFitToWidth ?? this.textScaleLimitsFitToWidth,
  );

  @override
  bool operator ==(Object other) =>
      other is HtmlAccessibilityConfig &&
      other.keyboardNavigation == keyboardNavigation &&
      other.focusRingColor == focusRingColor &&
      other.exposeLinkUrls == exposeLinkUrls &&
      other.linkActions == linkActions &&
      other.highContrast == highContrast &&
      other.highContrastTextContrast == highContrastTextContrast &&
      other.highContrastLargeTextContrast == highContrastLargeTextContrast &&
      other.imageAnimation == imageAnimation &&
      other.announceQuotes == announceQuotes &&
      other.textScaleLimitsFitToWidth == textScaleLimitsFitToWidth;

  @override
  int get hashCode => Object.hash(
    keyboardNavigation,
    focusRingColor,
    exposeLinkUrls,
    linkActions,
    highContrast,
    highContrastTextContrast,
    highContrastLargeTextContrast,
    imageAnimation,
    announceQuotes,
    textScaleLimitsFitToWidth,
  );

  @override
  String toString() {
    const defaults = HtmlAccessibilityConfig();
    final changes = [
      if (keyboardNavigation != defaults.keyboardNavigation)
        'keyboardNavigation: $keyboardNavigation',
      if (focusRingColor != defaults.focusRingColor)
        'focusRingColor: $focusRingColor',
      if (exposeLinkUrls != defaults.exposeLinkUrls)
        'exposeLinkUrls: $exposeLinkUrls',
      if (linkActions != defaults.linkActions) 'linkActions: $linkActions',
      if (highContrast != defaults.highContrast) 'highContrast: $highContrast',
      if (highContrastTextContrast != defaults.highContrastTextContrast)
        'highContrastTextContrast: $highContrastTextContrast',
      if (highContrastLargeTextContrast !=
          defaults.highContrastLargeTextContrast)
        'highContrastLargeTextContrast: $highContrastLargeTextContrast',
      if (imageAnimation != defaults.imageAnimation)
        'imageAnimation: $imageAnimation',
      if (announceQuotes != defaults.announceQuotes)
        'announceQuotes: $announceQuotes',
      if (textScaleLimitsFitToWidth != defaults.textScaleLimitsFitToWidth)
        'textScaleLimitsFitToWidth: $textScaleLimitsFitToWidth',
    ];
    return 'HtmlAccessibilityConfig(${changes.join(', ')})';
  }
}
