import 'package:flutter/painting.dart' show Color;
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/plain_text/plain_text_decoder.dart';
import 'package:flutter_native_html/src/plain_text/plain_text_sections.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/perf_budget.dart';

/// The decoded lines of [text] as `depth:text` strings.
List<String> _decode(
  String text, {
  bool flowed = false,
  bool delSp = false,
  int maxDepth = 10,
}) => [
  for (final line in decodePlainText(
    text,
    flowed: flowed,
    delSp: delSp,
    maxDepth: maxDepth,
  ))
    '${line.depth}:${line.text}',
];

PlainTextStructure _structure(String text, {bool flowed = false}) =>
    findPlainTextStructure(
      decodePlainText(text, flowed: flowed),
      flowed: flowed,
    );

void main() {
  group('normalization', () {
    test('CRLF, CR and LF all end lines', () {
      expect(_decode('a\r\nb\rc\nd'), ['0:a', '0:b', '0:c', '0:d']);
      expect(_decode('a\r\n\r\nb'), ['0:a', '0:', '0:b']);
    });

    test('a leading byte order mark is removed', () {
      expect(_decode('﻿Hello'), ['0:Hello']);
      expect(_decode('a﻿b'), ['0:a﻿b']);
    });

    test('control characters are dropped, tabs kept, a form feed breaks '
        'the line', () {
      expect(_decode('a\u0000b\u0007c\u001bd\te\ff'), ['0:abcd\te', '0:f']);
    });

    test('the final line break is removed', () {
      expect(_decode('a\nb\n'), ['0:a', '0:b']);
      expect(_decode('a\n\n'), ['0:a', '0:']);
      expect(normalizePlainTextBody('a\r\n'), 'a');
    });

    test('empty and white-space-only bodies', () {
      expect(_decode(''), isEmpty);
      expect(_decode('\n'), isEmpty);
      expect(_decode('   '), ['0:   ']);
      expect(_decode(' \n\t'), ['0: ', '0:\t']);
    });
  });

  group('format=fixed', () {
    test('lenient quote markers: each > may be followed by one space', () {
      expect(_decode('>>> a'), ['3:a']);
      expect(_decode('> > > a'), ['3:a']);
      expect(_decode('>> > a'), ['3:a']);
      expect(_decode('>  two spaces'), ['1: two spaces']);
      expect(_decode('>'), ['1:']);
    });

    test('lines are kept as sent: no reflow, no unstuffing', () {
      expect(_decode('soft \nbreak'), ['0:soft ', '0:break']);
      expect(_decode(' From here'), ['0: From here']);
      expect(_decode('  indented'), ['0:  indented']);
    });

    test('delSp is ignored', () {
      expect(_decode('a \nb', delSp: true), ['0:a ', '0:b']);
    });
  });

  group('format=flowed (RFC 3676)', () {
    test('a line ending in a space joins the next one', () {
      expect(_decode('This is a \nflowed paragraph.\nNext.', flowed: true), [
        '0:This is a flowed paragraph.',
        '0:Next.',
      ]);
      final lines = decodePlainText('a \nb \nc', flowed: true);
      expect(lines.single.physicalLines, 3);
    });

    test('a change of depth ends a paragraph', () {
      expect(_decode('> quoted \nnew text', flowed: true), [
        '1:quoted ',
        '0:new text',
      ]);
      expect(_decode('one \n> two', flowed: true), ['0:one ', '1:two']);
    });

    test('a flowed line at the end of the body is fixed', () {
      expect(_decode('last ', flowed: true), ['0:last ']);
    });

    test('a flowed line followed by an empty line ends its paragraph '
        'there', () {
      expect(_decode('para \n\nnext', flowed: true), ['0:para ', '0:next']);
    });

    test('the signature separator is never flowed', () {
      expect(_decode('-- \nBob', flowed: true), ['0:-- ', '0:Bob']);
      expect(_decode('Thanks \n-- \nBob', flowed: true), [
        '0:Thanks ',
        '0:-- ',
        '0:Bob',
      ]);
    });

    test('a quoted signature separator', () {
      expect(_decode('> text\n> -- \n> Ann', flowed: true), [
        '1:text',
        '1:-- ',
        '1:Ann',
      ]);
      final structure = _structure('> text\n> -- \n> Ann', flowed: true);
      final signature = structure.sections.firstWhere(
        (section) => section.kind == HtmlMessageSectionKind.signature,
      );
      expect((signature.depth, signature.first, signature.last), (1, 1, 2));
    });

    test('space stuffing is removed at every depth', () {
      expect(_decode(' From the start', flowed: true), ['0:From the start']);
      expect(_decode(' >not a quote', flowed: true), ['0:>not a quote']);
      expect(_decode('> From x', flowed: true), ['1:From x']);
      expect(_decode('>From x', flowed: true), ['1:From x']);
      // Strict depth: a space between markers is content.
      expect(_decode('> > a', flowed: true), ['1:> a']);
    });

    test('DelSp=yes deletes one space of each soft break, DelSp=no keeps '
        'it', () {
      expect(_decode('abc \ndef', flowed: true, delSp: true), ['0:abcdef']);
      expect(_decode('abc \ndef', flowed: true), ['0:abc def']);
      expect(_decode('two  \nspaces', flowed: true, delSp: true), [
        '0:two spaces',
      ]);
    });

    test('CJK text and a split URL rejoin without a space under DelSp', () {
      expect(_decode('日本語の \nテキスト', flowed: true, delSp: true), ['0:日本語のテキスト']);
      expect(
        _decode(
          'See https://example.com/a/very/ \nlong/path?q=1 for details',
          flowed: true,
          delSp: true,
        ),
        ['0:See https://example.com/a/very/long/path?q=1 for details'],
      );
    });
  });

  test('depths above the maximum join the deepest level', () {
    expect(_decode('>>>>> deep\n>> two', maxDepth: 3), ['3:deep', '2:two']);
  });

  group('structure', () {
    test('attributions in four languages introduce their quote', () {
      for (final attribution in [
        'On Mon, 3 Mar 2025 at 10:00, Ann <ann@example.com> wrote:',
        'Am 03.03.2025 um 10:00 schrieb Ann:',
        'Le lun. 3 mars 2025 à 10:00, Ann a écrit :',
        'Анна пишет:',
      ]) {
        final structure = _structure('Thanks!\n\n$attribution\n> Quoted');
        expect(structure.roles, [
          PlainTextLineRole.text,
          PlainTextLineRole.text,
          PlainTextLineRole.attribution,
          PlainTextLineRole.text,
        ], reason: attribution);
        final section = structure.sections.single;
        expect(section.kind, HtmlMessageSectionKind.quote);
        expect((section.first, section.last, section.blockStart), (2, 3, 3));
        expect(section.attribution, attribution);
      }
    });

    test('an attribution may be wrapped and separated by one empty line', () {
      final structure = _structure(
        'Hi\n\nOn Mon, 3 Mar 2025, Ann\n<ann@example.com> wrote:\n\n> Q',
      );
      expect(structure.sections.single.first, 2);
      // Two empty lines are too many, and so is a long paragraph.
      expect(
        _structure('Hi\nOn Mon, Ann wrote:\n\n\n> Q').sections.single.first,
        4,
      );
      expect(
        _structure('a\nb\nc\nOn Mon, Ann wrote:\n> Q').sections.single.first,
        4,
      );
    });

    test('each depth-1 block is a quote section', () {
      final structure = _structure('> one\nreply\n> two\n>> deeper\n> two');
      expect(
        [
          for (final section in structure.sections)
            (section.first, section.last),
        ],
        [(0, 0), (2, 4)],
      );
    });

    test('separators start a section to the end of their depth', () {
      for (final (separator, kind) in [
        ('-----Original Message-----', HtmlMessageSectionKind.quote),
        ('-----Ursprüngliche Nachricht-----', HtmlMessageSectionKind.quote),
        ('-------- Original Message --------', HtmlMessageSectionKind.quote),
        (
          '---------- Forwarded message ---------',
          HtmlMessageSectionKind.forward,
        ),
        ('-------- Forwarded Message --------', HtmlMessageSectionKind.forward),
        ('Begin forwarded message:', HtmlMessageSectionKind.forward),
      ]) {
        final structure = _structure('Reply\n$separator\nFrom: Ann\nText');
        final section = structure.sections.single;
        expect(section.kind, kind, reason: separator);
        expect((section.first, section.last), (1, 3), reason: separator);
        expect(structure.roles[1], PlainTextLineRole.separator);
      }
      // Inside a quote the section ends with the quote.
      final quoted = _structure(
        'Reply\n> a\n> -----Original Message-----\n> b\nAfter',
      );
      final inner = quoted.sections.firstWhere((section) => section.depth == 1);
      expect((inner.first, inner.last), (2, 3));
    });

    test('an underscore rule starts a reply only before a From: line', () {
      final reply = _structure(
        'Reply\n________________________________\nFrom: Ann\nSent: Monday\n'
        'Text',
      );
      expect(reply.sections.single.kind, HtmlMessageSectionKind.quote);
      expect(reply.sections.single.first, 1);
      expect(
        _structure('Reply\n________________________________\nText').sections,
        isEmpty,
      );
    });

    test('a signature runs to the end, or to the next section', () {
      final structure = _structure(
        'Thanks\n-- \nBob\nExample Inc.\n\nOn Mon, Ann wrote:\n> Q',
      );
      expect(
        [
          for (final section in structure.sections)
            (section.kind, section.first, section.last),
        ],
        [
          (HtmlMessageSectionKind.signature, 1, 4),
          (HtmlMessageSectionKind.quote, 5, 6),
        ],
      );
      expect(structure.roles.sublist(1, 5), [
        for (var i = 0; i < 4; i++) PlainTextLineRole.signature,
      ]);
    });

    test('a bare -- starts a signature in fixed format when at most 15 '
        'lines follow', () {
      final short = _structure('Thanks\n--\nBob\nExample Inc.');
      expect(short.sections.single.kind, HtmlMessageSectionKind.signature);
      final long = _structure(
        'Thanks\n--\n${[for (var i = 0; i < 16; i++) 'line $i'].join('\n')}',
      );
      expect(long.sections, isEmpty);
      expect(_structure('Thanks\n--\nBob', flowed: true).sections, isEmpty);
    });
  });

  test('50,000 lines decode in linear time', () {
    final text = StringBuffer();
    for (var i = 0; i < 10000; i++) {
      text
        ..write('Line $i of the reply with some words \n')
        ..write('continued here.\n')
        ..write('On Mon, Ann wrote:\n')
        ..write('> > a quoted line $i\n')
        ..write('> -- \n');
    }
    final body = text.toString();
    final watch = Stopwatch()..start();
    final lines = decodePlainText(body, flowed: true);
    findPlainTextStructure(lines, flowed: true);
    watch.stop();
    expect(lines, hasLength(40000));
    // A quadratic decoder takes minutes here; linear takes milliseconds.
    expect(
      watch.elapsedMilliseconds,
      lessThan(perfBudget(const Duration(milliseconds: 300)).inMilliseconds),
    );
  }, tags: [perfTag]);

  test('50,000 fixed lines with loose -- separators stay linear', () {
    // Every `--` line has more than 15 non-empty lines after it, so none
    // is a separator; each used to scan to the end of the body.
    final body = [
      for (var i = 0; i < 25000; i++) ...['--', 'line $i'],
    ].join('\n');
    final lines = decodePlainText(body, flowed: false);
    final watch = Stopwatch()..start();
    final structure = findPlainTextStructure(lines, flowed: false);
    watch.stop();
    // Only the last `--` lines have a short enough signature.
    expect(structure.sections.single.first, 49984);
    expect(
      watch.elapsedMilliseconds,
      lessThan(perfBudget(const Duration(milliseconds: 300)).inMilliseconds),
    );
    // The first `--` with at most 15 lines after it starts a signature.
    final tail = findPlainTextStructure(
      decodePlainText('${'--\nx\n' * 100}--\nBob', flowed: false),
      flowed: false,
    );
    expect(tail.sections.single.kind, HtmlMessageSectionKind.signature);
    expect(tail.sections.single.first, 186);
  }, tags: [perfTag]);

  group('HtmlPlainTextFormat.fromContentType', () {
    test('reads format and delsp of text/plain', () {
      expect(
        HtmlPlainTextFormat.fromContentType(
          'text/plain; charset="utf-8"; format=flowed; delsp=yes',
        ),
        (format: HtmlPlainTextFormat.flowed, delSp: true),
      );
      expect(
        HtmlPlainTextFormat.fromContentType(
          'TEXT/PLAIN; Format="Flowed"; DelSp="Yes"',
        ),
        (format: HtmlPlainTextFormat.flowed, delSp: true),
      );
      expect(HtmlPlainTextFormat.fromContentType('text/plain; format=flowed'), (
        format: HtmlPlainTextFormat.flowed,
        delSp: false,
      ));
      expect(HtmlPlainTextFormat.fromContentType('format=flowed; delsp=no'), (
        format: HtmlPlainTextFormat.flowed,
        delSp: false,
      ));
      expect(
        HtmlPlainTextFormat.fromContentType(
          'text/plain; name="a;format=flowed"; format=fixed',
        ),
        (format: HtmlPlainTextFormat.fixed, delSp: false),
      );
    });

    test('anything else is fixed without DelSp', () {
      for (final value in [
        null,
        '',
        'text/plain',
        'text/plain; delsp=yes',
        'text/plain; format=fixed; delsp=yes',
        'text/html; format=flowed',
        'garbage;;;===',
      ]) {
        expect(HtmlPlainTextFormat.fromContentType(value), (
          format: HtmlPlainTextFormat.fixed,
          delSp: false,
        ), reason: '$value');
      }
    });
  });

  group('HtmlPlainTextStyle', () {
    test('has value equality and a hash code', () {
      expect(const HtmlPlainTextStyle(), const HtmlPlainTextStyle());
      expect(
        const HtmlPlainTextStyle().hashCode,
        const HtmlPlainTextStyle().hashCode,
      );
      // Colour lists compare by their elements.
      expect(
        HtmlPlainTextStyle(quoteBarColors: [const Color(0xff112233)]),
        HtmlPlainTextStyle(quoteBarColors: [const Color(0xff112233)]),
      );
      for (final changed in [
        const HtmlPlainTextStyle(monospace: true),
        const HtmlPlainTextStyle(monospaceFontFamily: 'Mono'),
        const HtmlPlainTextStyle(softWrap: false),
        const HtmlPlainTextStyle(quoteBarColors: [Color(0xff000000)]),
        const HtmlPlainTextStyle(darkQuoteBarColors: [Color(0xffffffff)]),
        const HtmlPlainTextStyle(quoteBarWidth: 3),
        const HtmlPlainTextStyle(quoteIndent: 12),
        const HtmlPlainTextStyle(maxQuoteDepth: 4),
        const HtmlPlainTextStyle(signatureOpacity: 1),
        const HtmlPlainTextStyle(tabSize: 4),
      ]) {
        expect(changed, isNot(const HtmlPlainTextStyle()));
      }
    });

    test('copyWith replaces fields and clears the font family', () {
      const base = HtmlPlainTextStyle();
      final copy = base.copyWith(
        monospace: true,
        monospaceFontFamily: 'Mono',
        softWrap: false,
        quoteBarColors: const [Color(0xff000001)],
        darkQuoteBarColors: const [Color(0xff000002)],
        quoteBarWidth: 3,
        quoteIndent: 10,
        maxQuoteDepth: 5,
        signatureOpacity: 0.5,
        tabSize: 4,
      );
      expect(
        copy,
        const HtmlPlainTextStyle(
          monospace: true,
          monospaceFontFamily: 'Mono',
          softWrap: false,
          quoteBarColors: [Color(0xff000001)],
          darkQuoteBarColors: [Color(0xff000002)],
          quoteBarWidth: 3,
          quoteIndent: 10,
          maxQuoteDepth: 5,
          signatureOpacity: 0.5,
          tabSize: 4,
        ),
      );
      expect(copy.copyWith().monospaceFontFamily, 'Mono');
      expect(
        copy.copyWith(clearMonospaceFontFamily: true).monospaceFontFamily,
        isNull,
      );
      expect(base.copyWith(), base);
    });

    test('asserts its ranges', () {
      expect(() => HtmlPlainTextStyle(maxQuoteDepth: 0), throwsAssertionError);
      expect(() => HtmlPlainTextStyle(maxQuoteDepth: 33), throwsAssertionError);
      expect(
        () => HtmlPlainTextStyle(signatureOpacity: 1.5),
        throwsAssertionError,
      );
      expect(() => HtmlPlainTextStyle(tabSize: 0), throwsAssertionError);
      expect(() => HtmlPlainTextStyle(quoteBarWidth: -1), throwsAssertionError);
      expect(() => HtmlPlainTextStyle(quoteIndent: -1), throwsAssertionError);
    });
  });
}
