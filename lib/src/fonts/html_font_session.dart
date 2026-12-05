import 'dart:async';

import 'package:flutter/foundation.dart';

import '../config/html_image_providers.dart';
import '../config/html_image_resolver.dart';
import '../config/html_render_config.dart';
import '../css/css_stylesheet.dart';
import '../images/image_fetcher.dart';
import '../parsing/html_email_parser.dart';
import 'font_faces.dart';
import 'font_registry.dart';
import 'html_font_loader.dart';

/// Owns the active font work and aliases for one mounted document.
class HtmlFontSession {
  HtmlFontSession({required this.onChanged, required this.onError});

  final VoidCallback onChanged;
  final void Function(Object error, StackTrace stack) onError;
  HtmlFontLoader? _loader;
  List<_FontGroupKey> _keys = const [];
  Map<String, List<String>> _families = const {};
  _FontBatch? _batch;
  ({
    ParsedEmail document,
    CssMediaEnvironment media,
    CssStylesheet? userSheet,
    Uri? documentBase,
  })?
  _last;

  Map<String, List<String>> aliases({
    required ParsedEmail document,
    required HtmlRenderConfig config,
    required CssMediaEnvironment media,
    CssStylesheet? userSheet,
    Uri? documentBase,
  }) {
    final loader = config.fontLoader;
    if (loader == null ||
        (document.stylesheet.fontFaces.isEmpty &&
            (userSheet?.fontFaces.isEmpty ?? true))) {
      reset();
      return const {};
    }
    final resolver = switch (config.imageResolver) {
      final DefaultHtmlImageResolver value => value,
      _ => null,
    };
    final base = documentBase ?? resolver?.baseUri;
    final faces = HtmlFontFaces.of(
      document,
    ).matching(userSheet, media).take(HtmlFontRequest.maxFacesPerMessage);
    final groups = <(String, String?), List<_FacePlan>>{};
    for (final face in faces) {
      final sources = [
        for (final source in face.sources)
          ?_SourcePlan.resolve(source, resolver, base),
      ];
      if (sources.isEmpty) continue;
      final family = face.family.toLowerCase();
      final range = face.unicodeRange?.trim().toLowerCase();
      groups
          .putIfAbsent((family, range), () => [])
          .add(_FacePlan(face, sources));
    }
    final plans = [
      for (final MapEntry(key: (family, _), :value) in groups.entries)
        _GroupPlan(family, value),
    ];
    final keys = [for (final plan in plans) plan.key];
    final inputs = (
      document: document,
      media: media,
      userSheet: userSheet,
      documentBase: documentBase,
    );
    if (identical(_loader, loader) && listEquals(_keys, keys)) {
      _last = inputs;
      return _families;
    }
    reset();
    _last = inputs;
    _loader = loader;
    _keys = keys;
    final cached = [
      for (final plan in plans) HtmlFontRegistry.knownGroup(loader, plan.key),
    ];
    _families = _aliases(plans, cached);
    if (cached.contains(null)) {
      final batch = _batch = _FontBatch();
      scheduleMicrotask(() => _loadGroups(loader, batch, plans, cached));
    }
    return _families;
  }

  /// Allows reevaluating consent without a speculative rebuild. Returns
  /// whether previously registered faces already change the current tree.
  bool refreshPolicy(HtmlRenderConfig config) {
    final last = _last;
    if (last == null) return false;
    final previous = _families;
    final next = aliases(
      document: last.document,
      config: config,
      media: last.media,
      userSheet: last.userSheet,
      documentBase: last.documentBase,
    );
    return previous.length != next.length ||
        previous.entries.any(
          (entry) => !listEquals(entry.value, next[entry.key]),
        );
  }

  Future<void> _loadGroups(
    HtmlFontLoader loader,
    _FontBatch batch,
    List<_GroupPlan> plans,
    List<String?> cached,
  ) async {
    if (!batch.active) return;
    final aliases = await Future.wait([
      for (var index = 0; index < plans.length; index++)
        if (cached[index] case final alias?)
          Future<String?>.value(alias)
        else
          _loadGroup(loader, batch, plans[index]),
    ]);
    if (!batch.active || !identical(batch, _batch)) return;
    batch.cancel();
    _batch = null;
    final result = _aliases(plans, aliases);
    if (!listEquals(cached, aliases)) {
      _families = result;
      onChanged();
    }
  }

  Future<String?> _loadGroup(
    HtmlFontLoader loader,
    _FontBatch batch,
    _GroupPlan plan,
  ) async {
    final files = [
      for (final result in await Future.wait([
        for (final face in plan.faces) _loadFace(loader, batch, face),
      ]))
        ?result,
    ];
    if (!batch.active || files.isEmpty) return null;
    try {
      final alias = await HtmlFontRegistry.register(files);
      if (batch.active && files.length == plan.faces.length) {
        HtmlFontRegistry.remember(loader, plan.key, alias);
      }
      return alias;
    } catch (error, stack) {
      if (batch.active) onError(error, stack);
      return null;
    }
  }

  Future<Uint8List?> _loadFace(
    HtmlFontLoader loader,
    _FontBatch batch,
    _FacePlan plan,
  ) async {
    for (final source in plan.sources) {
      if (!batch.active) return null;
      try {
        final request = source.request(plan.face, batch);
        if (request == null) continue;
        final data = await batch.call(loader, request);
        if (batch.active &&
            data != null &&
            data.length <= HtmlFontRequest.maxFaceBytes &&
            _fontMagic(data)) {
          return data;
        }
      } catch (error, stack) {
        if (batch.active) onError(error, stack);
      }
    }
    return null;
  }

  static Map<String, List<String>> _aliases(
    List<_GroupPlan> plans,
    List<String?> aliases,
  ) {
    final result = <String, List<String>>{};
    for (var i = 0; i < plans.length; i++) {
      if (aliases[i] case final alias?) {
        result.putIfAbsent(plans[i].family, () => []).add(alias);
      }
    }
    return result;
  }

  /// Drops previous aliases and cancels pending callbacks and network work.
  void reset() {
    _batch?.cancel();
    _batch = null;
    _keys = const [];
    _families = const {};
    _loader = null;
    _last = null;
  }
}

class _FontBatch {
  bool active = true;
  final _cancelCalls = <VoidCallback>{};

  Future<Uint8List?> call(HtmlFontLoader loader, HtmlFontRequest request) {
    final result = Completer<Uint8List?>();
    const duration = Duration(seconds: 10);
    final timer = Timer(duration, () {
      result.completeError(
        TimeoutException('Email font source timed out', duration),
      );
    });
    void cancelCall() {
      timer.cancel();
      if (!result.isCompleted) result.complete(null);
    }

    _cancelCalls.add(cancelCall);
    Future<Uint8List?>.sync(() => loader(request)).then(
      (bytes) {
        if (!result.isCompleted) result.complete(bytes);
      },
      onError: (Object error, StackTrace stack) {
        if (!result.isCompleted) result.completeError(error, stack);
      },
    );
    return result.future.whenComplete(() {
      timer.cancel();
      _cancelCalls.remove(cancelCall);
    });
  }

  void cancel() {
    if (!active) return;
    active = false;
    for (final cancel in _cancelCalls) {
      cancel();
    }
    _cancelCalls.clear();
    htmlReleaseImageScope(this);
  }
}

class _GroupPlan {
  _GroupPlan(this.family, this.faces);

  final String family;
  final List<_FacePlan> faces;

  late final key = _FontGroupKey([
    _compressedFonts,
    for (final plan in faces) ...[
      plan.face.family,
      plan.face.style,
      plan.face.weight,
      plan.face.unicodeRange,
      plan.sources.length,
      for (final source in plan.sources) source.key,
    ],
  ]);
}

@immutable
class _FontGroupKey {
  const _FontGroupKey(this.parts);

  final List<Object?> parts;

  @override
  bool operator ==(Object other) =>
      other is _FontGroupKey && listEquals(other.parts, parts);

  @override
  int get hashCode => Object.hashAll(parts);
}

class _FacePlan {
  const _FacePlan(this.face, this.sources);

  final HtmlFontFace face;
  final List<_SourcePlan> sources;
}

class _SourcePlan {
  const _SourcePlan(this.raw, this.kind, {this.remote, this.resolver});

  final HtmlFontFaceSource raw;
  final HtmlFontSourceKind kind;
  final HtmlRemoteSourceDecision? remote;
  final DefaultHtmlImageResolver? resolver;

  static _SourcePlan? resolve(
    HtmlFontFaceSource raw,
    DefaultHtmlImageResolver? resolver,
    Uri? base,
  ) {
    if (!_fontFormat(raw.format)) return null;
    final source = raw.source;
    final uri = Uri.tryParse(source);
    if (uri == null) return null;
    switch (uri.scheme.toLowerCase()) {
      case 'data':
        return htmlDataUriFits(source, HtmlFontRequest.maxFaceBytes)
            ? _SourcePlan(raw, HtmlFontSourceKind.inline)
            : null;
      case 'cid':
        return htmlFontAttachmentId(source) == null
            ? null
            : _SourcePlan(
                raw,
                HtmlFontSourceKind.attachment,
                resolver: resolver,
              );
      case '' || 'http' || 'https':
        if (resolver == null) return null;
        final resolved = uri.hasScheme
            ? uri
            : uri.hasAuthority
            ? uri.replace(scheme: 'https')
            : base?.resolveUri(uri);
        if (resolved == null) return null;
        final decision = htmlDecideRemoteSource(
          resolver.effectiveRemoteImages,
          resolved,
        );
        return decision?.fetch == null
            ? null
            : _SourcePlan(raw, HtmlFontSourceKind.remote, remote: decision);
      default:
        return null;
    }
  }

  Object get key {
    final rawKey = kind == HtmlFontSourceKind.inline
        ? (FontDigest()..addString(raw.source)).hex
        : raw.source;
    Object? attachment;
    if (kind == HtmlFontSourceKind.attachment && resolver != null) {
      final id = htmlFontAttachmentId(raw.source);
      final bytes = resolver!.inlineAttachments[id];
      attachment = bytes != null && bytes.length <= HtmlFontRequest.maxFaceBytes
          ? (FontDigest()..add(bytes)).hex
          : (resolver!.attachmentLoader, bytes?.length);
    }
    return (
      kind,
      rawKey,
      raw.format,
      remote?.fetch,
      remote?.transport,
      attachment,
    );
  }

  HtmlFontRequest? request(HtmlFontFace face, _FontBatch batch) {
    final data = kind == HtmlFontSourceKind.inline
        ? decodeHtmlDataUri(raw.source, HtmlFontRequest.maxFaceBytes)
        : null;
    if (kind == HtmlFontSourceKind.inline && data == null) return null;
    return HtmlFontRequest.forDocument(
      family: face.family,
      source: remote?.fetch.toString() ?? raw.source,
      originalSource: raw.source,
      kind: kind,
      format: raw.format,
      weight: face.weight,
      style: face.style,
      unicodeRange: face.unicodeRange,
      inlineBytes: data,
      remote: remote,
      attachments: resolver,
      fetchScope: batch,
      isActive: () => batch.active,
    );
  }
}

bool get _compressedFonts =>
    kIsWeb ||
    defaultTargetPlatform == TargetPlatform.android ||
    defaultTargetPlatform == TargetPlatform.iOS;

bool _fontFormat(String? hint) {
  if (hint == null) return true;
  final format = hint.endsWith('-variations')
      ? hint.substring(0, hint.length - '-variations'.length)
      : hint;
  return switch (format) {
    'truetype' || 'opentype' || 'collection' => true,
    'woff' || 'woff2' => _compressedFonts,
    _ => false,
  };
}

bool _fontMagic(Uint8List bytes) {
  if (bytes.length < 4) return false;
  return switch (ByteData.sublistView(bytes, 0, 4).getUint32(0)) {
    0x00010000 || 0x74727565 || 0x4f54544f || 0x74746366 => true,
    0x774f4646 || 0x774f4632 => _compressedFonts,
    _ => false,
  };
}
