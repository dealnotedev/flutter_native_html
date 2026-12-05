import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';

import 'test_images.dart';

enum HtmlFuzzProfile {
  tables,
  inline,
  css,
  malformed,
  international,
  textPreserving,
  mixed,
}

@immutable
class HtmlFuzzCase {
  const HtmlFuzzCase({
    required this.seed,
    required this.index,
    required this.profile,
    required this.html,
    required this.markers,
    required this.preservesText,
    required this.fitsWidth,
  });

  final int seed;
  final int index;
  final HtmlFuzzProfile profile;
  final String html;
  final Set<String> markers;
  final bool preservesText;
  final bool fitsWidth;
}

class HtmlFuzzGenerator {
  HtmlFuzzGenerator(
    this.seed, {
    this.profile = HtmlFuzzProfile.mixed,
    this.maxBytes = 24576,
    this.maxDepth = 40,
  }) : _random = Random(seed) {
    if (seed < 0 || maxBytes < 256 || maxDepth < 3) {
      throw ArgumentError(
        'Expected a positive byte/depth budget and a non-negative seed',
      );
    }
  }

  final int seed;
  final HtmlFuzzProfile profile;
  final int maxBytes;
  final int maxDepth;
  final Random _random;
  var _index = 0;

  T _pick<T>(List<T> values) => values[_random.nextInt(values.length)];

  HtmlFuzzCase next() {
    final index = _index++;
    final effective = profile == HtmlFuzzProfile.mixed
        ? _pick(
            HtmlFuzzProfile.values
                .where((entry) => entry != HtmlFuzzProfile.mixed)
                .toList(),
          )
        : profile;
    final markers = <String>{};
    const head = '<!doctype html><html><body>';
    const tail = '</body></html>';
    final output = StringBuffer(head);
    var remaining = maxBytes - head.length - tail.length;
    final count = 1 + _random.nextInt(6);
    for (var item = 0; item < count; item++) {
      final marker = 'zq${seed}x${index}x$item';
      final part = _piece(effective, marker);
      final bytes = utf8.encode(part).length;
      if (bytes > remaining) continue;
      output.write(part);
      markers.add(marker);
      remaining -= bytes;
    }
    if (markers.isEmpty) {
      final marker = 'zq${seed}x${index}x0';
      output.write('<p>$marker</p>');
      markers.add(marker);
    }
    output.write(tail);
    return HtmlFuzzCase(
      seed: seed,
      index: index,
      profile: effective,
      html: output.toString(),
      markers: Set.unmodifiable(markers),
      preservesText: effective == HtmlFuzzProfile.textPreserving,
      fitsWidth:
          effective == HtmlFuzzProfile.textPreserving ||
          effective == HtmlFuzzProfile.international,
    );
  }

  String _piece(HtmlFuzzProfile mode, String marker) {
    switch (mode) {
      case HtmlFuzzProfile.tables:
        final depth = min((maxDepth - 3) ~/ 3, 1 + _random.nextInt(10));
        final span = _pick([
          '0',
          '1',
          '2',
          '3',
          '1000',
          '99999',
          '-1',
          'x',
          '',
        ]);
        final width = _pick(['95%', '120', '320', '980']);
        return '${'<table width="$width" cellpadding="4" cellspacing="2"><tr><td valign="bottom" bgcolor="#eef4fb" colspan="$span">' * depth}'
            '<p>$marker</p>${'</td></tr></table>' * depth}';
      case HtmlFuzzProfile.inline:
        final depth = min(maxDepth - 3, 1 + _random.nextInt(maxDepth));
        final word = 'g' * (1 + _random.nextInt(4000));
        final open = _pick(['<span>', '<b>', '<i>', '<font color="#235589">']);
        final close = '</${open.substring(1).split(RegExp(r'[ >]')).first}>';
        final whiteSpace = _pick(['normal', 'pre', 'pre-wrap', 'nowrap']);
        return '<p style="white-space:$whiteSpace">${open * depth}$marker '
            '$word &nbsp;&zwnj;&#847;&shy;${close * depth}</p>';
      case HtmlFuzzProfile.css:
        final length = _pick([
          '2px',
          '3em',
          '1ex',
          '48%',
          '20vw',
          '2cm',
          'NaN',
          '1e309',
          '-0',
          'xzz',
        ]);
        final shape = _pick([
          'flex',
          'inline-block',
          'table',
          'contents',
          'none',
          'block',
        ]);
        final position = _pick(['static', 'relative', 'absolute']);
        final cutoff = 200 + _random.nextInt(700);
        return '<style>@media (max-width:${cutoff}px){#probe{--a:$length;--b:var(--a);padding:calc(var(--b) + 2px)!important}}'
            '.anchor{display:$shape;position:$position;float:left}</style>'
            '<div id="probe" class="anchor">$marker <img src="https://img.fuzz.test/sample.png"></div>';
      case HtmlFuzzProfile.malformed:
        return _pick([
          '<b><div>$marker</b></td><hr>',
          '<p>$marker</table><br><ul><li>Item<li>Another',
          '<table><tr><td>$marker</div><!--[if mso]><i>Conditional</i><![endif]-->',
          '<pre>$marker<br><br><a href="#missing"><b>Fragment</pre>',
        ]);
      case HtmlFuzzProfile.international:
        return '<p dir="${_pick(['rtl', 'ltr'])}">$marker שלום مرحبا 東京 👩‍💻 e&#x301;</p>';
      case HtmlFuzzProfile.textPreserving:
        final link = _pick([
          'https://example.test/topic',
          'mailto:note@example.test',
          '#choice',
          'javascript:void(0)',
        ]);
        final img = _pick([
          kOnePixelPng,
          'https://img.fuzz.test/blocked.png',
          'cid:fixture@example.test',
        ]);
        return '<p><b id="choice">$marker</b> <a href="$link">Named topic</a> '
            '<img src="$img" width="16" height="12"> &nbsp; words</p>';
      case HtmlFuzzProfile.mixed:
        throw StateError('Choose a concrete profile before generating');
    }
  }
}

String mutateHtml(String html, Random random, {int operations = 6}) {
  var source = html;
  for (var i = 0; i < operations && source.isNotEmpty; i++) {
    final from = random.nextInt(source.length);
    final to = min(source.length, from + 1 + random.nextInt(60));
    final replacement = switch (random.nextInt(6)) {
      0 => '',
      1 => source.substring(from, to) * 2,
      2 => '</td>',
      3 => '<span style="float:left;wid',
      4 => '&nbsp;&#847;',
      _ => '😀',
    };
    source = source.replaceRange(from, to, replacement);
  }
  return source;
}

String minimizeHtml(
  String html,
  bool Function(String) stillFails, {
  int maxSteps = 200,
}) {
  var source = html;
  var steps = 0;
  final passes = [
    RegExp(r'<[a-z][^>]*>[^<]*</[a-z][^>]*>', caseSensitive: false),
    RegExp(r'''\s+[a-z-]+=(?:"[^"]*"|'[^']*'|[^\s>]+)''', caseSensitive: false),
    RegExp(r'[-a-z]+:[^;}]+;?', caseSensitive: false),
  ];
  for (final pattern in passes) {
    var changed = true;
    while (changed && steps < maxSteps) {
      changed = false;
      for (final match in pattern.allMatches(source)) {
        if (steps++ >= maxSteps) break;
        final candidate = source.replaceRange(match.start, match.end, '');
        if (stillFails(candidate)) {
          source = candidate;
          changed = true;
          break;
        }
      }
    }
  }
  return source;
}
