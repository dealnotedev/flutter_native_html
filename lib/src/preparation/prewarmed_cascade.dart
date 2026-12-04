import 'dart:ui' show Brightness;

import 'package:flutter/foundation.dart' show internal;
import 'package:html/dom.dart' as dom;

import '../config/html_render_config.dart';
import '../css/css_media_query.dart' show CssMediaEnvironment;
import '../css/css_user_styles.dart';
import '../css/email_color_transform.dart';
import '../css/style_resolver.dart';
import '../parsing/html_email_parser.dart';

/// One cascade a view may build a message in: its colour scheme and
/// whether the client dark-mode markers are emulated (an adapted dark
/// build). Plain data, sent to the preparation worker.
@internal
typedef CascadeVariant = ({Brightness brightness, bool emulated});

/// The cascades a view showing a message in [appearance] may build,
/// non-emulated ones first (an emulated variant shares their map when the
/// stylesheet never tests the markers).
///
/// A light appearance builds the light cascade only. A dark one builds the
/// dark scheme (author dark styles, `@media` dark rules only) or the
/// adapted variant; in auto mode ([followsAppearance]) the colour policy
/// may also decline to adapt and keep the light cascade.
@internal
List<CascadeVariant> cascadeVariantsFor(
  Brightness appearance, {
  required bool followsAppearance,
}) => appearance == Brightness.light
    ? const [(brightness: Brightness.light, emulated: false)]
    : [
        (brightness: Brightness.dark, emulated: false),
        (brightness: Brightness.dark, emulated: true),
        if (followsAppearance) (brightness: Brightness.light, emulated: false),
      ];

/// The elements a build resolves the stylesheet declarations of, in
/// document order: the root element (`html`, whose background is the
/// canvas's) and the body's subtree.
@internal
List<dom.Element> cascadeElementsOf(ParsedEmail email) {
  final elements = <dom.Element>[];
  final html = email.root.parent;
  if (html != null) elements.add(html);
  final pending = <dom.Element>[email.root];
  while (pending.isNotEmpty) {
    final element = pending.removeLast();
    elements.add(element);
    final children = element.children;
    for (var i = children.length - 1; i >= 0; i--) {
      pending.add(children[i]);
    }
  }
  return elements;
}

/// Computes the complete author cascades of [email] in [variants], each
/// pass within its own budget of [maxVisits] selector-match steps. A pass
/// that exhausts its budget is dropped. [yieldEvery] is called with the
/// elements matched so far between slices of [sliceSize] elements; it may
/// throw to stop the work (a cancel or a deadline).
@internal
class CascadePrewarm {
  /// A prewarm of [email] at the width of [media].
  CascadePrewarm(
    this.email, {
    required this.media,
    required this.variants,
    required this.maxVisits,
    this.userStyleSheet,
    this.maxCssCharacters = 512 * 1024,
    this.maxCssRules = 10000,
  });

  /// The parsed message.
  final ParsedEmail email;

  /// The host's media environment at the hinted width.
  final CssMediaEnvironment media;

  /// The cascades to compute.
  final List<CascadeVariant> variants;

  /// The selector budget of each pass.
  final int maxVisits;

  /// The host's user style sheet, if any: it decides which siblings share
  /// their declarations, never the author declarations themselves.
  final String? userStyleSheet;

  /// The limits the user style sheet is parsed with.
  final int maxCssCharacters;

  /// See [maxCssCharacters].
  final int maxCssRules;

  /// The elements a pass matches, in document order.
  late final List<dom.Element> elements = cascadeElementsOf(email);

  /// The number of elements per slice of the work on the calling isolate.
  static const int sliceSize = 2000;

  // A config made here, from plain data: the host's config never crosses
  // the isolate boundary.
  CssUserStyles get _userStyles => userStyleSheet == null
      ? CssUserStyles.none
      : CssUserStyles.of(
          HtmlRenderConfig(
            userStyleSheet: userStyleSheet,
            maxCssCharacters: maxCssCharacters,
            maxCssRules: maxCssRules,
          ),
        );

  bool get _testsMarkers => email.stylesheet.rules.any(
    (rule) =>
        rule.selector.testsAttribute(EmailColorTransform.clientDarkMarkers),
  );

  /// The passes, run in order; each yields between its slices.
  Iterable<_Pass> _passes() sync* {
    if (email.stylesheet.isEmpty || !media.width.isFinite) return;
    final markers = _testsMarkers;
    final userStyles = _userStyles;
    for (final variant in variants) {
      yield _Pass(
        variant,
        sharesWithPlain: variant.emulated && !markers,
        create: () => CascadeSnapshotPass(
          stylesheet: email.stylesheet,
          media: media.copyWith(colorScheme: variant.brightness),
          brightness: variant.brightness,
          emulated: variant.emulated,
          maxVisits: maxVisits,
          userStyles: userStyles,
          documentColorScheme: email.colorScheme,
          emulatedAttributes: EmailColorTransform.clientDarkMarkers,
        ),
      );
    }
  }

  /// Runs every pass synchronously.
  List<CascadeSnapshotData> run() {
    final out = <CascadeSnapshotData>[];
    for (final pass in _passes()) {
      final shared = _shared(pass, out);
      if (shared != null) {
        out.add(shared);
        continue;
      }
      if (pass.sharesWithPlain) continue;
      final snapshot = pass.create();
      for (final element in elements) {
        if (!snapshot.add(element)) break;
      }
      final data = snapshot.finish();
      if (data != null) out.add(data);
    }
    return out;
  }

  /// Runs every pass in slices of [sliceSize] elements, awaiting
  /// [checkpoint] between them.
  Future<List<CascadeSnapshotData>> runSliced(
    Future<void> Function() checkpoint,
  ) async {
    final out = <CascadeSnapshotData>[];
    for (final pass in _passes()) {
      final shared = _shared(pass, out);
      if (shared != null) {
        out.add(shared);
        continue;
      }
      if (pass.sharesWithPlain) continue;
      final snapshot = pass.create();
      var done = 0;
      for (final element in elements) {
        if (!snapshot.add(element)) break;
        if (++done % sliceSize == 0) await checkpoint();
      }
      final data = snapshot.finish();
      if (data != null) out.add(data);
      await checkpoint();
    }
    return out;
  }

  /// The plain cascade of [pass]'s scheme under [pass]'s emulation flag,
  /// when the markers change nothing.
  static CascadeSnapshotData? _shared(
    _Pass pass,
    List<CascadeSnapshotData> done,
  ) {
    if (!pass.sharesWithPlain) return null;
    for (final data in done) {
      if (data.brightness == pass.variant.brightness && !data.emulated) {
        return data.withEmulated(true);
      }
    }
    return null;
  }
}

class _Pass {
  _Pass(this.variant, {required this.sharesWithPlain, required this.create});

  final CascadeVariant variant;
  final bool sharesWithPlain;
  final CascadeSnapshotPass Function() create;
}
