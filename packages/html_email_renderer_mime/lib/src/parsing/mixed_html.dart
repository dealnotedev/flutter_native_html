part of 'mime_email.dart';

/// A resource visible inside one selected MIME representation.
final class _InlineReference {
  const _InlineReference(this.part, this.id, this.locationBase);

  final _RawPart part;
  final String? id;
  final Uri? locationBase;
}

/// Resolves each selected HTML body while it still has its MIME context.
final class _MixedHtml {
  _MixedHtml(
    List<_RawPart> parts,
    Map<_RawPart, _InlineReference> resources,
    this.scopesUrls,
  ) {
    if (!scopesUrls) return;
    final used = {
      for (final part in parts)
        if (part.id case final id?) id.toLowerCase(),
      for (final resource in resources.values)
        if (resource.id case final id?) id.toLowerCase(),
    };
    for (final part in resources.keys) {
      final prefix = 'part-${part.path}';
      const domain = '@html-email-renderer-mime.invalid';
      var alias = '$prefix$domain';
      var suffix = 0;
      while (!used.add(alias)) {
        alias = '$prefix-${++suffix}$domain';
      }
      aliases[part] = alias;
    }
  }

  final bool scopesUrls;
  final aliases = <_RawPart, String>{};

  String compose(_Choice body) {
    final output = StringBuffer();
    _write(output, body, null);
    return output.toString();
  }

  void _write(StringBuffer output, _Choice body, _RelatedScope? enclosing) {
    final scope = !scopesUrls || body.inline.isEmpty
        ? enclosing
        : _RelatedScope(body.inline, aliases, enclosing);
    if (body.composed) {
      for (final part in body.composition) {
        _write(output, part, scope);
      }
    } else if (body.html case final source?) {
      output.write(
        scopesUrls
            ? rewriteHtmlPartUrls(
                source,
                documentUri: body.location,
                localImageUrl: scope == null
                    ? null
                    : (url, _) => scope.find(url),
              )
            : source,
      );
    } else if (body.fixedPlain case final text?) {
      output.write('<div style="white-space:pre-wrap">${_escape(text)}</div>');
    }
  }
}

final _thisMessage = Uri.parse('thismessage:/');

String? _locationKey(String raw, Uri? base) {
  final value = HtmlNormalizedUrl.parse(raw);
  if (value.isEmpty || value.isFragment) return null;
  final url = value.resolveAgainst(base ?? _thisMessage).uri;
  return url?.removeFragment().normalizePath().toString();
}

String? _cidKey(String source) {
  var id = source.substring(4);
  try {
    id = Uri.decodeComponent(id);
  } on FormatException {
    // Leave a malformed escape literal.
  } on ArgumentError {
    // Leave a malformed escape literal.
  }
  return _contentId(id)?.toLowerCase();
}

/// Only images in the current or enclosing related groups are available.
/// Each group indexes its own locations before the combined body is built.
final class _RelatedScope {
  _RelatedScope(
    Iterable<_InlineReference> resources,
    Map<_RawPart, String> aliases,
    this.parent,
  ) {
    for (final resource in resources) {
      final alias = aliases[resource.part];
      if (alias == null) continue;
      if (resource.id case final id?) {
        _ids.putIfAbsent(id.toLowerCase(), () => alias);
      }
      if (resource.part.location case final location?) {
        final key = _locationKey(location, resource.locationBase);
        if (key != null) _locations.putIfAbsent(key, () => alias);
      }
    }
  }

  final _RelatedScope? parent;
  final _ids = <String, String>{};
  final _locations = <String, String>{};

  String? find(String source) {
    final url = source.trim();
    if (url.isEmpty) return null;
    final isCid =
        url.length >= 4 && url.substring(0, 4).toLowerCase() == 'cid:';
    final key = isCid ? _cidKey(url) : _locationKey(url, null);
    if (key == null) return null;
    for (
      _RelatedScope? current = this;
      current != null;
      current = current.parent
    ) {
      final alias = (isCid ? current._ids : current._locations)[key];
      if (alias != null) return 'cid:$alias';
    }
    return null;
  }
}
