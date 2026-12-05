import 'package:flutter/foundation.dart' show SynchronousFuture, internal;
import 'package:flutter/widgets.dart';

/// Strings spoken by the message and its accessibility nodes.
///
/// Extend this class and override the strings you translate. An override on
/// the render config takes priority over an ambient Flutter delegate.
abstract class HtmlEmailLocalizations {
  /// The English strings are available to subclasses as defaults.
  const HtmlEmailLocalizations();

  /// Reveals folded quoted history.
  String get showQuotedText => 'Show quoted text';

  /// Hides expanded quoted history.
  String get hideQuotedText => 'Hide quoted text';

  /// Reveals a folded signature.
  String get showSignature => 'Show signature';

  /// Hides an expanded signature.
  String get hideSignature => 'Hide signature';

  /// Announces entry into a quotation.
  String get quote => 'Quote';

  /// Introduces a message rejected by the content limits.
  String get contentTooLarge => 'Email content is too large to render.';

  /// Describes the reason a remote image is absent.
  String get imageBlocked => 'Image blocked';

  /// Describes an image load failure.
  String get imageNotLoaded => 'Image could not be loaded';

  /// Copies the address of a web link.
  String get copyLinkAddress => 'Copy link address';

  /// Copies the recipients of an email link.
  String get copyEmailAddress => 'Copy email address';

  /// Copies the number of a telephone link.
  String get copyPhoneNumber => 'Copy phone number';

  /// Resolves the nearest message override, then the Flutter delegate, then
  /// the default English strings.
  static HtmlEmailLocalizations of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<HtmlEmailLocalizationsScope>()
          ?.strings ??
      Localizations.of<HtmlEmailLocalizations>(
        context,
        HtmlEmailLocalizations,
      ) ??
      const DefaultHtmlEmailLocalizations();
}

/// The built-in English strings for every locale.
class DefaultHtmlEmailLocalizations extends HtmlEmailLocalizations {
  /// Creates the default English strings.
  const DefaultHtmlEmailLocalizations();

  /// Supplies the default English strings through Flutter's localization API.
  static const LocalizationsDelegate<HtmlEmailLocalizations> delegate =
      _DefaultDelegate();
}

class _DefaultDelegate extends LocalizationsDelegate<HtmlEmailLocalizations> {
  const _DefaultDelegate();

  @override
  bool isSupported(Locale locale) => true;

  @override
  Future<HtmlEmailLocalizations> load(Locale locale) =>
      SynchronousFuture(const DefaultHtmlEmailLocalizations());

  @override
  bool shouldReload(_DefaultDelegate old) => false;
}

@internal
class HtmlEmailLocalizationsScope extends InheritedWidget {
  const HtmlEmailLocalizationsScope({
    super.key,
    required this.strings,
    required super.child,
  });

  final HtmlEmailLocalizations? strings;

  @override
  bool updateShouldNotify(HtmlEmailLocalizationsScope oldWidget) =>
      oldWidget.strings != strings;
}
