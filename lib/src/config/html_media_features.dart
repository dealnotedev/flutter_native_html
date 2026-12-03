import 'package:flutter/foundation.dart';

/// The accuracy of a pointing device, as the `pointer` and `any-pointer`
/// media features report it.
enum HtmlPointerAccuracy {
  /// No pointing device (`pointer: none`).
  none,

  /// A pointing device of limited accuracy, such as a finger
  /// (`pointer: coarse`).
  coarse,

  /// An accurate pointing device, such as a mouse (`pointer: fine`).
  fine,
}

/// Overrides for the media features the message's `@media` queries see (see
/// [HtmlRenderConfig.mediaFeatures]).
///
/// Every field is optional; a null field follows the host. By default:
///
/// * `width` is the width the message is laid out at, and `height` the height
///   of the host's [MediaQuery] (the window, usually).
/// * `device-width` and `device-height` are the same as `width` and
///   `height`, as in a mail client whose message frame spans the device.
/// * `resolution` and `-webkit-device-pixel-ratio` follow
///   [MediaQueryData.devicePixelRatio].
/// * `prefers-reduced-motion` follows [MediaQueryData.disableAnimations] and
///   `prefers-contrast: more` follows [MediaQueryData.highContrast].
/// * `pointer`, `any-pointer`, `hover` and `any-hover` follow the platform:
///   coarse without hover on Android, iOS and Fuchsia, fine with hover on
///   desktop platforms.
/// * `prefers-color-scheme` follows the message's colour mode (see
///   [HtmlRenderConfig.colorMode]); it cannot be overridden here.
///
/// Media features that do not depend on the host have fixed values: the
/// media type is `screen` (`print` never matches), `color` is 8,
/// `color-index`, `monochrome` and `grid` are 0, `update` is `fast` and
/// `scripting` is `none`, as in a mail client that runs no scripts.
///
/// Configs compare these by value, so changing a field rebuilds the message
/// only when the result of one of its media queries changes.
@immutable
class HtmlMediaFeatures {
  /// Creates media feature overrides; null fields follow the host.
  const HtmlMediaFeatures({
    this.viewportHeight,
    this.deviceWidth,
    this.deviceHeight,
    this.devicePixelRatio,
    this.prefersReducedMotion,
    this.prefersHighContrast,
    this.pointer,
    this.hover,
  }) : assert(viewportHeight == null || viewportHeight >= 0),
       assert(deviceWidth == null || deviceWidth >= 0),
       assert(deviceHeight == null || deviceHeight >= 0),
       assert(devicePixelRatio == null || devicePixelRatio > 0);

  /// The `height` media feature, in logical pixels. Null uses the host's
  /// [MediaQuery] height.
  final double? viewportHeight;

  /// The `device-width` media feature, in logical pixels. Null uses the width
  /// the message is laid out at.
  final double? deviceWidth;

  /// The `device-height` media feature, in logical pixels. Null uses the
  /// `height` media feature.
  final double? deviceHeight;

  /// The `resolution` media feature, in device pixels per logical pixel
  /// (`dppx`). Null uses the host's [MediaQueryData.devicePixelRatio].
  final double? devicePixelRatio;

  /// Whether `prefers-reduced-motion: reduce` matches. Null follows
  /// [MediaQueryData.disableAnimations].
  final bool? prefersReducedMotion;

  /// Whether `prefers-contrast: more` matches. Null follows
  /// [MediaQueryData.highContrast].
  final bool? prefersHighContrast;

  /// The `pointer` and `any-pointer` media features. Null follows the
  /// platform.
  final HtmlPointerAccuracy? pointer;

  /// Whether `hover: hover` and `any-hover: hover` match. Null follows the
  /// platform.
  final bool? hover;

  /// Returns a copy with the given fields replaced.
  ///
  /// A field keeps its value when its argument is omitted or null; set the
  /// matching `clear…` flag to reset it to null (follow the host).
  HtmlMediaFeatures copyWith({
    double? viewportHeight,
    bool clearViewportHeight = false,
    double? deviceWidth,
    bool clearDeviceWidth = false,
    double? deviceHeight,
    bool clearDeviceHeight = false,
    double? devicePixelRatio,
    bool clearDevicePixelRatio = false,
    bool? prefersReducedMotion,
    bool clearPrefersReducedMotion = false,
    bool? prefersHighContrast,
    bool clearPrefersHighContrast = false,
    HtmlPointerAccuracy? pointer,
    bool clearPointer = false,
    bool? hover,
    bool clearHover = false,
  }) {
    T? pick<T>(T? value, T? current, bool clear) =>
        clear ? null : (value ?? current);
    return HtmlMediaFeatures(
      viewportHeight: pick(
        viewportHeight,
        this.viewportHeight,
        clearViewportHeight,
      ),
      deviceWidth: pick(deviceWidth, this.deviceWidth, clearDeviceWidth),
      deviceHeight: pick(deviceHeight, this.deviceHeight, clearDeviceHeight),
      devicePixelRatio: pick(
        devicePixelRatio,
        this.devicePixelRatio,
        clearDevicePixelRatio,
      ),
      prefersReducedMotion: pick(
        prefersReducedMotion,
        this.prefersReducedMotion,
        clearPrefersReducedMotion,
      ),
      prefersHighContrast: pick(
        prefersHighContrast,
        this.prefersHighContrast,
        clearPrefersHighContrast,
      ),
      pointer: pick(pointer, this.pointer, clearPointer),
      hover: pick(hover, this.hover, clearHover),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is HtmlMediaFeatures &&
      other.viewportHeight == viewportHeight &&
      other.deviceWidth == deviceWidth &&
      other.deviceHeight == deviceHeight &&
      other.devicePixelRatio == devicePixelRatio &&
      other.prefersReducedMotion == prefersReducedMotion &&
      other.prefersHighContrast == prefersHighContrast &&
      other.pointer == pointer &&
      other.hover == hover;

  @override
  int get hashCode => Object.hash(
    viewportHeight,
    deviceWidth,
    deviceHeight,
    devicePixelRatio,
    prefersReducedMotion,
    prefersHighContrast,
    pointer,
    hover,
  );

  @override
  String toString() {
    final fields = [
      if (viewportHeight != null) 'viewportHeight: $viewportHeight',
      if (deviceWidth != null) 'deviceWidth: $deviceWidth',
      if (deviceHeight != null) 'deviceHeight: $deviceHeight',
      if (devicePixelRatio != null) 'devicePixelRatio: $devicePixelRatio',
      if (prefersReducedMotion != null)
        'prefersReducedMotion: $prefersReducedMotion',
      if (prefersHighContrast != null)
        'prefersHighContrast: $prefersHighContrast',
      if (pointer != null) 'pointer: ${pointer!.name}',
      if (hover != null) 'hover: $hover',
    ];
    return 'HtmlMediaFeatures(${fields.join(', ')})';
  }
}
