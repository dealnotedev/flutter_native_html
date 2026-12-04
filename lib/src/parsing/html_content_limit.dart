/// A resource limit that protects the renderer from hostile or runaway
/// email markup. See [HtmlContentLimitException].
enum HtmlContentLimit {
  /// Characters of HTML source (`HtmlRenderConfig.maxHtmlCharacters`).
  /// `data:` URI payloads in `src`/`href`/`background`/`poster` attributes
  /// first use their own allowance (`HtmlRenderConfig.maxDataUriCharacters`);
  /// only the excess counts here.
  htmlCharacters,

  /// Nodes in the parsed DOM (`HtmlRenderConfig.maxDomNodes`).
  domNodes,

  /// Element nesting depth (`HtmlRenderConfig.maxDomDepth`). The parser
  /// enforces it by flattening the excess nesting, as browsers do, rather
  /// than by rejecting the message; see [ParsedEmailLimits].
  domDepth,

  /// Characters of `<style>` CSS (`HtmlRenderConfig.maxCssCharacters`).
  cssCharacters,

  /// Author CSS rules (`HtmlRenderConfig.maxCssRules`).
  cssRules,

  /// Selector matching work while resolving styles for one layout.
  selectorBudget,

  /// Nesting of widget-producing boxes (`HtmlRenderConfig.maxBoxNesting`).
  /// Never thrown: deeper boxes are rendered flat, without their own
  /// decoration, and the limit is reported as applied
  /// (`HtmlRenderReport.limitsApplied`).
  boxNesting,

  /// Nesting of layout containers (`HtmlRenderConfig.maxLayoutNesting`).
  /// Never thrown: deeper tables and flex containers are rendered as plain
  /// block flow, and the limit is reported as applied
  /// (`HtmlRenderReport.limitsApplied`).
  layoutNesting,

  /// Time a background preparation may take (`prepareHtmlEmail`'s
  /// `timeout`, `HtmlPreparationConfig.timeout`), in milliseconds, counted
  /// from the moment a worker starts the job.
  preparationTime,
}

/// Thrown when an email exceeds one of the configured content limits.
///
/// [limit] says which limit was hit, [observed] how much of it the message
/// needed (as far as counted before giving up) and [allowed] the configured
/// maximum, so a host can explain the rejection or offer to render the
/// message with a larger limit.
class HtmlContentLimitException implements Exception {
  /// Creates an exception for [limit] with the [observed] and [allowed]
  /// amounts.
  const HtmlContentLimitException(
    this.limit, {
    required this.observed,
    required this.allowed,
  });

  /// The limit that was exceeded.
  final HtmlContentLimit limit;

  /// The amount the message needed. Counting may stop early, so this is a
  /// lower bound that already exceeds [allowed].
  final int observed;

  /// The configured maximum for [limit].
  final int allowed;

  /// A short human-readable description, such as
  /// `HTML size limit exceeded (2100000 > 2097152)`.
  String get message {
    final what = switch (limit) {
      HtmlContentLimit.htmlCharacters => 'HTML size limit exceeded',
      HtmlContentLimit.domNodes => 'DOM node limit exceeded',
      HtmlContentLimit.domDepth => 'DOM depth limit exceeded',
      HtmlContentLimit.cssCharacters => 'CSS size limit exceeded',
      HtmlContentLimit.cssRules => 'CSS rule limit exceeded',
      HtmlContentLimit.selectorBudget => 'CSS selector matching limit exceeded',
      HtmlContentLimit.boxNesting =>
        'Box nesting limit reached; boxes rendered flat',
      HtmlContentLimit.layoutNesting =>
        'Layout nesting limit reached; containers rendered as block flow',
      HtmlContentLimit.preparationTime => 'Preparation time limit exceeded',
    };
    return '$what ($observed > $allowed)';
  }

  @override
  String toString() => 'HtmlContentLimitException: $message';
}

/// Limits that [HtmlEmailParser] enforced by simplifying a message instead of
/// rejecting it.
///
/// Exposed as `ParsedEmail.limits` so a host can tell the reader that the
/// message is shown simplified.
class ParsedEmailLimits {
  /// Creates a report; [flattenedTags] is the number of start tags whose
  /// nesting was flattened.
  const ParsedEmailLimits({this.flattenedTags = 0});

  /// No limit was applied.
  static const ParsedEmailLimits none = ParsedEmailLimits();

  /// The number of elements nested deeper than `maxDomDepth` whose nesting
  /// was flattened (their text and void elements such as images are kept).
  final int flattenedTags;

  /// Whether any nesting was flattened to stay within `maxDomDepth`.
  bool get flattenedDepth => flattenedTags > 0;

  /// The limits that were applied, for a host message such as "this email
  /// was simplified".
  Set<HtmlContentLimit> get applied => {
    if (flattenedDepth) HtmlContentLimit.domDepth,
  };

  @override
  bool operator ==(Object other) =>
      other is ParsedEmailLimits && other.flattenedTags == flattenedTags;

  @override
  int get hashCode => flattenedTags.hashCode;
}
