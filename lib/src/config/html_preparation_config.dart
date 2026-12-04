import 'package:flutter/widgets.dart';

/// Background preparation of the messages an `HtmlEmailView(html:)` shows
/// (see `HtmlRenderConfig.preparation`).
///
/// With it, a message of at least [minCharacters] characters is parsed,
/// sanitized and given its CSS cascade on a background isolate
/// (`prepareHtmlEmail`) instead of in the frame that first shows it. Until
/// the result arrives the view shows [placeholderBuilder] (nothing by
/// default); then it renders exactly what it would have rendered
/// synchronously. Shorter messages, and messages over the
/// `HtmlRenderConfig.maxHtmlCharacters` limit, are handled synchronously
/// as without this config, with no placeholder frame.
///
/// A new message, or a change of a configuration field that changes the
/// parse (the sanitizer and the parse limits), cancels the job and starts a
/// new one; disposing the view cancels it. A job that runs longer than
/// [timeout] fails with an `HtmlContentLimitException` of
/// `HtmlContentLimit.preparationTime`, which the view shows like any other
/// content limit.
///
/// ```dart
/// HtmlEmailView(
///   html: body,
///   config: HtmlRenderConfig(
///     preparation: HtmlPreparationConfig(
///       placeholderBuilder: (context) => const LinearProgressIndicator(),
///     ),
///   ),
/// )
/// ```
@immutable
class HtmlPreparationConfig {
  /// Prepares messages of at least [minCharacters] characters in the
  /// background, failing those that take longer than [timeout] (null: no
  /// deadline).
  const HtmlPreparationConfig({
    this.timeout = defaultTimeout,
    this.minCharacters = 32 * 1024,
    this.placeholderBuilder,
  }) : assert(minCharacters >= 0);

  /// The default [timeout]: ten seconds.
  static const Duration defaultTimeout = Duration(seconds: 10);

  /// How long one preparation may run, counted from the moment a worker
  /// starts it (not while it waits for a free worker). Null disables the
  /// deadline.
  final Duration? timeout;

  /// The shortest message (in characters of HTML) prepared in the
  /// background. Shorter messages are parsed in the frame that shows them,
  /// where a background job would cost more than it saves.
  final int minCharacters;

  /// Builds what the view shows while the message is being prepared. Null
  /// shows nothing (`SizedBox.shrink`). Compared by presence.
  final WidgetBuilder? placeholderBuilder;

  @override
  bool operator ==(Object other) =>
      other is HtmlPreparationConfig &&
      other.timeout == timeout &&
      other.minCharacters == minCharacters &&
      (other.placeholderBuilder == null) == (placeholderBuilder == null);

  @override
  int get hashCode =>
      Object.hash(timeout, minCharacters, placeholderBuilder == null);

  @override
  String toString() =>
      'HtmlPreparationConfig(timeout: $timeout, '
      'minCharacters: $minCharacters'
      '${placeholderBuilder == null ? '' : ', placeholderBuilder'})';
}
