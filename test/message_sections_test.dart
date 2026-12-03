import 'package:flutter/painting.dart' show TextRange;
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/dom.dart' as dom;

/// A parsed message and its detected sections.
class _Scan {
  _Scan(String html, {bool Function(dom.Element)? isHidden})
    : email = HtmlEmailParser().parse(html) {
    sections = detectHtmlSections(email.root, isHidden: isHidden);
  }

  final ParsedEmail email;
  late final List<HtmlDetectedSection> sections;

  dom.Element byId(String id) => email.root.querySelector('#$id')!;

  HtmlDetectedSection get only {
    expect(sections, hasLength(1), reason: '$sections');
    return sections.single;
  }

  /// Whether the element [id] is inside the only section.
  bool quotes(String id) => only.contains(byId(id));
}

const _reply = '<p id="reply">Thanks, sounds good.</p>';
const _gmailAttribution =
    'On Mon, Mar 3, 2025 at 10:00 AM Ann Example &lt;ann@example.com&gt; wrote:';

void main() {
  group('Gmail', () {
    test('div.gmail_quote with its attribution', () {
      final scan = _Scan(
        '$_reply<div class="gmail_quote">'
        '<div dir="ltr" class="gmail_attr">$_gmailAttribution<br></div>'
        '<blockquote class="gmail_quote"><p id="quoted">Old text</p>'
        '</blockquote></div>',
      );
      final section = scan.only;
      expect(section.kind, HtmlMessageSectionKind.quote);
      expect(section.detector, 'gmail');
      expect(section.attribution, contains('Ann Example <ann@example.com>'));
      expect(scan.quotes('quoted'), isTrue);
      expect(scan.quotes('reply'), isFalse);
    });

    test('gmail_quote_container and a lone blockquote.gmail_quote', () {
      expect(
        _Scan(
          '$_reply<div class="gmail_quote gmail_quote_container">'
          '<blockquote class="gmail_quote"><p id="quoted">x</p></blockquote>'
          '</div>',
        ).quotes('quoted'),
        isTrue,
      );
      final lone = _Scan(
        '$_reply<blockquote class="gmail_quote"><p id="quoted">x</p>'
        '</blockquote>',
      );
      expect(lone.only.detector, 'gmail');
      expect(lone.quotes('quoted'), isTrue);
    });

    test('a forwarded message is a forward', () {
      final section = _Scan(
        '<div class="gmail_quote"><div dir="ltr" class="gmail_attr">'
        '---------- Forwarded message ---------<br>From: Ann Example '
        '&lt;ann@example.com&gt;<br>Date: Mon, Mar 3, 2025<br>'
        'Subject: Plans<br>To: Bob &lt;bob@example.com&gt;<br></div>'
        '<p>Forwarded text</p></div>',
      ).only;
      expect(section.kind, HtmlMessageSectionKind.forward);
    });

    test("Outlook's x_ and Yahoo's yiv prefixes are stripped", () {
      expect(
        _Scan(
          '$_reply<div class="x_gmail_quote"><p id="quoted">x</p></div>',
        ).only.detector,
        'gmail',
      );
      expect(
        _Scan(
          '$_reply<div class="yiv1234567890x_gmail_quote">'
          '<p id="quoted">x</p></div>',
        ).quotes('quoted'),
        isTrue,
      );
    });
  });

  group('Outlook on the web', () {
    test('everything after #appendonsend', () {
      final scan = _Scan(
        '$_reply<div id="appendonsend"></div><hr>'
        '<div id="divRplyFwdMsg"><b>From:</b> Ann</div>'
        '<p id="quoted">Old</p>',
      );
      final section = scan.only;
      expect(section.detector, 'outlookWeb');
      expect(section.extendsToEnd, isTrue);
      expect(scan.quotes('quoted'), isTrue);
      expect(scan.quotes('reply'), isFalse);
      expect(section.contains(scan.byId('appendonsend')), isFalse);
    });

    test('from the hr before div#divRplyFwdMsg', () {
      final scan = _Scan(
        '$_reply<hr id="rule" style="display:inline-block;width:98%">'
        '<div id="divRplyFwdMsg" dir="ltr"><b>From:</b> Ann Example<br>'
        '<b>Sent:</b> Monday, March 3, 2025 10:00 AM<br><b>To:</b> Bob<br>'
        '<b>Subject:</b> FW: Plans</div><p id="quoted">Old</p>',
      );
      final section = scan.only;
      expect(section.contains(scan.byId('rule')), isTrue);
      expect(section.kind, HtmlMessageSectionKind.forward);
      expect(section.attribution, 'From: Ann Example');
    });

    test('legacy Hotmail hr#stopSpelling and the reference container', () {
      expect(
        _Scan(
          '$_reply<hr id="stopSpelling"><p id="quoted">Old</p>',
        ).quotes('quoted'),
        isTrue,
      );
      final scan = _Scan(
        '$_reply<div id="mail-editor-reference-message-container">'
        '<p id="quoted">Old</p></div><p id="after">After</p>',
      );
      expect(scan.quotes('quoted'), isTrue);
      expect(scan.quotes('after'), isFalse);
    });

    test('re-quoted ids keep working (x_ prefix)', () {
      expect(
        _Scan(
          '$_reply<div id="x_divRplyFwdMsg"><b>From:</b> Ann</div>'
          '<p id="quoted">Old</p>',
        ).quotes('quoted'),
        isTrue,
      );
    });
  });

  group('Outlook for Windows', () {
    test('a header block with only a top border', () {
      final scan = _Scan(
        '$_reply<div><div style="border:none;border-top:solid #E1E1E1 1.0pt;'
        'padding:3.0pt 0cm 0cm 0cm"><p class="MsoNormal"><b>From:</b> Ann '
        'Example<br><b>Sent:</b> Monday, March 3, 2025 10:00<br><b>To:</b> '
        'Bob<br><b>Subject:</b> Plans</p></div></div><p id="quoted">Old</p>',
      );
      final section = scan.only;
      expect(section.detector, 'outlookDesktop');
      expect(section.kind, HtmlMessageSectionKind.quote);
      expect(scan.quotes('quoted'), isTrue);
    });

    test('a FW: subject is a forward; a full border is not a header', () {
      expect(
        _Scan(
          '<div style="border:none;border-top:solid #B5C4DF 1.0pt">'
          '<p><b>Von:</b> Ann<br><b>Gesendet:</b> Montag<br><b>An:</b> Bob<br>'
          '<b>Betreff:</b> WG: Pläne</p></div><p>Old</p>',
        ).only.kind,
        HtmlMessageSectionKind.forward,
      );
      expect(
        _Scan(
          '<div style="border:solid #000 1pt"><p><b>From:</b> Ann</p></div>',
        ).sections,
        isEmpty,
      );
    });

    test('the _MailOriginal bookmark and OutlookMessageHeader', () {
      final scan = _Scan(
        '$_reply<p><a name="_MailOriginal"></a><b>From:</b> Ann</p>'
        '<p id="quoted">Old</p>',
      );
      expect(scan.quotes('quoted'), isTrue);
      expect(scan.quotes('reply'), isFalse);
      expect(
        _Scan(
          '$_reply<div class="OutlookMessageHeader"><b>From:</b> Ann</div>'
          '<p id="quoted">Old</p>',
        ).quotes('quoted'),
        isTrue,
      );
    });
  });

  group('Apple Mail', () {
    test('the attribution inside the blockquote', () {
      final scan = _Scan(
        '$_reply<blockquote type="cite"><div>On Mar 3, 2025, at 10:00, Ann '
        'Example &lt;ann@example.com&gt; wrote:</div><br>'
        '<div id="quoted">Old</div></blockquote>',
      );
      expect(scan.only.detector, 'appleMail');
      expect(scan.quotes('quoted'), isTrue);
    });

    test('the attribution before the blockquote belongs to it', () {
      final scan = _Scan(
        '<div id="reply">Thanks!</div><div><br><div id="attribution">On Mar '
        '3, 2025, at 10:00, Ann Example &lt;ann@example.com&gt; wrote:</div>'
        '<br><blockquote type="cite"><div id="quoted">Old</div></blockquote>'
        '</div>',
      );
      final section = scan.only;
      expect(section.detector, 'appleMail');
      expect(section.contains(scan.byId('attribution')), isTrue);
      expect(scan.quotes('quoted'), isTrue);
      expect(scan.quotes('reply'), isFalse);
    });

    test('Begin forwarded message makes a forward', () {
      expect(
        _Scan(
          '<div>Begin forwarded message:</div><br><blockquote type="cite">'
          '<div><b>From: </b>Ann</div><div>Old</div></blockquote>',
        ).only.kind,
        HtmlMessageSectionKind.forward,
      );
    });
  });

  group('Thunderbird, Yahoo, Proton and cite blockquotes', () {
    test('moz-cite-prefix and its blockquote', () {
      final scan = _Scan(
        '$_reply<div class="moz-cite-prefix" id="prefix">On 3/3/25 10:00, Ann '
        'wrote:<br></div>\n<blockquote type="cite"><p id="quoted">Old</p>'
        '</blockquote><p id="after">After</p>',
      );
      final section = scan.only;
      expect(section.detector, 'thunderbird');
      expect(section.contains(scan.byId('prefix')), isTrue);
      expect(scan.quotes('quoted'), isTrue);
      expect(scan.quotes('after'), isFalse);
    });

    test('moz-forward-container is a forward', () {
      expect(
        _Scan(
          '<div class="moz-forward-container">-------- Forwarded Message '
          '--------<p>Old</p></div>',
        ).only.kind,
        HtmlMessageSectionKind.forward,
      );
    });

    test('yahoo_quoted, protonmail_quote and type=cite', () {
      expect(
        _Scan(
          '$_reply<div id="yahoo_quoted_1234" class="yahoo_quoted">'
          '<p id="quoted">Old</p></div>',
        ).only.detector,
        'yahoo',
      );
      expect(
        _Scan(
          '$_reply<div class="protonmail_quote"><p id="quoted">Old</p></div>',
        ).only.detector,
        'proton',
      );
      expect(
        _Scan(
          '$_reply<blockquote type="cite"><p id="quoted">Old</p></blockquote>',
        ).only.detector,
        'citeBlockquote',
      );
    });
  });

  group('plain-text conventions', () {
    test('an attribution and > lines in a pre', () {
      final scan = _Scan(
        '<pre id="body">Sounds good.\n\nOn Mon, Mar 3, 2025, Ann Example '
        '&lt;ann@example.com&gt; wrote:\n&gt; Old line one\n&gt; Old line two'
        '\n\nBob</pre>',
      );
      final section = scan.only;
      expect(section.detector, 'plainText');
      expect(section.attribution, contains('wrote:'));
      expect(section.extendsToEnd, isFalse);
      final analysis = analyzeParsedEmail(scan.email);
      expect(analysis.plainTextWithoutQuotes, 'Sounds good.\n\nBob');
    });

    test('lines in separate blocks and a wrapped Gmail attribution', () {
      final analysis = analyzeHtmlEmail(
        '<div>Yes.</div><div><br></div><div>On Mon, Mar 3, 2025 at 10:00 AM '
        'Ann Example &lt;ann@</div><div>example.com&gt; wrote:</div>'
        '<div>&gt; Old one</div><div>&gt; Old two</div><div>Later</div>',
      );
      expect(analysis.quotedSections, hasLength(1));
      expect(analysis.plainTextWithoutQuotes, 'Yes.\n\nLater');
    });

    test('an attribution followed by a blockquote', () {
      final scan = _Scan(
        '$_reply<div>On Mon, Mar 3, 2025, Ann &lt;ann@example.com&gt; wrote:'
        '</div><blockquote><p id="quoted">Old</p></blockquote>',
      );
      expect(scan.only.detector, 'plainText');
      expect(scan.quotes('quoted'), isTrue);
    });

    test('separators run to the end', () {
      for (final separator in [
        '-----Original Message-----',
        '---------- Forwarded message ---------',
      ]) {
        final scan = _Scan(
          '$_reply<div>$separator<br>From: Ann<br><p id="quoted">Old</p></div>',
        );
        expect(scan.only.extendsToEnd, isTrue, reason: separator);
        expect(scan.quotes('quoted'), isTrue, reason: separator);
      }
      expect(
        _Scan(
          '<div>---------- Forwarded message ---------<br>x</div>',
        ).only.kind,
        HtmlMessageSectionKind.forward,
      );
    });

    test('an underscore rule followed by a header block', () {
      final scan = _Scan(
        '$_reply<pre>________________________________\nFrom: Ann Example\n'
        'Sent: Monday, March 3, 2025 10:00 AM\nTo: Bob\nSubject: Plans\n\n'
        'Old</pre>',
      );
      expect(scan.only.extendsToEnd, isTrue);
      expect(scan.quotes('reply'), isFalse);
      // A rule alone is not a quote.
      expect(
        _Scan('<pre>__________________\nJust a line</pre>').sections,
        isEmpty,
      );
    });
  });

  group('signatures', () {
    test('Gmail with its -- prefix', () {
      final scan = _Scan(
        '$_reply<div><br clear="all"><div><br></div>'
        '<span class="gmail_signature_prefix" id="prefix">-- </span><br>'
        '<div dir="ltr" class="gmail_signature" data-smartmail="gmail_signature">'
        '<p id="sig">Bob Example</p></div></div>',
      );
      final section = scan.only;
      expect(section.kind, HtmlMessageSectionKind.signature);
      expect(section.detector, 'gmailSignature');
      expect(section.contains(scan.byId('prefix')), isTrue);
      expect(section.contains(scan.byId('sig')), isTrue);
    });

    test('Apple Mail, Outlook, Thunderbird and Proton markers', () {
      for (final (markup, detector) in [
        (
          '<div id="AppleMailSignature">Sent from my phone</div>',
          'appleMailSignature',
        ),
        ('<div id="Signature"><p>Bob</p></div>', 'outlookSignature'),
        ('<div id="ms-outlook-mobile-signature">Bob</div>', 'outlookSignature'),
        ('<div class="moz-signature">-- <br>Bob</div>', 'thunderbirdSignature'),
        ('<pre class="moz-signature">-- \nBob</pre>', 'thunderbirdSignature'),
        (
          '<div class="protonmail_signature_block">Bob</div>',
          'protonSignature',
        ),
      ]) {
        final section = _Scan('$_reply$markup').only;
        expect(section.kind, HtmlMessageSectionKind.signature, reason: markup);
        expect(section.detector, detector, reason: markup);
      }
    });

    test('the _MailAutoSig bookmark runs to the next section', () {
      final scan = _Scan(
        '$_reply<p class="MsoNormal"><a name="_MailAutoSig">Bob Example</a></p>'
        '<p id="title">Engineer</p><div id="divRplyFwdMsg"><b>From:</b> Ann</div>'
        '<p id="quoted">Old</p>',
      );
      expect(scan.sections, hasLength(2));
      final signature = scan.sections.first;
      expect(signature.kind, HtmlMessageSectionKind.signature);
      expect(signature.contains(scan.byId('title')), isTrue);
      expect(signature.contains(scan.byId('quoted')), isFalse);
      expect(scan.sections.last.contains(scan.byId('quoted')), isTrue);
    });

    test('the RFC 3676 delimiter in its forms', () {
      for (final delimiter in ['-- ', '--&nbsp;', '--']) {
        final scan = _Scan(
          '$_reply<div>$delimiter<br><span id="sig">Bob</span></div>',
        );
        expect(scan.only.detector, 'sigDash', reason: delimiter);
        expect(scan.only.contains(scan.byId('sig')), isTrue);
        expect(scan.only.contains(scan.byId('reply')), isFalse);
      }
      for (final notDelimiter in ['---', '-- text']) {
        expect(
          _Scan('$_reply<div>$notDelimiter<br>Bob</div>').sections,
          isEmpty,
          reason: notDelimiter,
        );
      }
    });

    test('a delimiter signature is cut where a quote starts', () {
      final scan = _Scan(
        '<pre>Reply\n-- \nBob\n\nOn Mon, Mar 3, 2025, Ann &lt;ann@example.com'
        '&gt; wrote:\n&gt; Old</pre>',
      );
      expect(scan.sections.map((s) => s.kind), [
        HtmlMessageSectionKind.signature,
        HtmlMessageSectionKind.quote,
      ]);
      final analysis = analyzeParsedEmail(scan.email);
      final signature = analysis.signatures.single;
      expect(
        analysis.plainText.substring(
          signature.plainTextRange.start,
          signature.plainTextRange.end,
        ),
        '--\nBob',
      );
    });

    test('signatures inside quotes are not reported', () {
      final scan = _Scan(
        '$_reply<blockquote type="cite"><p>Old</p>'
        '<div class="gmail_signature">Ann</div><div>-- <br>Ann</div>'
        '</blockquote>',
      );
      expect(scan.only.kind, HtmlMessageSectionKind.quote);
    });
  });

  group('forwards, interleaving and nesting', () {
    test('interleaved replies give separate quotes', () {
      final analysis = analyzeHtmlEmail(
        '<blockquote type="cite"><p>Question one?</p></blockquote>'
        '<p>Answer one.</p>'
        '<blockquote type="cite"><p>Question two?</p></blockquote>'
        '<p>Answer two.</p>',
      );
      expect(analysis.quotedSections, hasLength(2));
      final [first, second] = analysis.quotedSections;
      expect(first.hasContentBefore, isFalse);
      expect(first.isTrailing, isFalse);
      expect(second.hasContentBefore, isTrue);
      expect(second.isTrailing, isFalse);
      expect(analysis.plainTextWithoutQuotes, 'Answer one.\n\nAnswer two.');
    });

    test('a quote-only forward is not trailing content after a reply', () {
      final analysis = analyzeHtmlEmail(
        '<div class="gmail_quote"><div class="gmail_attr">---------- '
        'Forwarded message ---------<br>From: Ann</div><p>Body</p></div>',
      );
      final quote = analysis.quotedSections.single;
      expect(quote.isForward, isTrue);
      expect(quote.hasContentBefore, isFalse);
      expect(quote.isTrailing, isTrue);
    });

    test('nested quotes belong to the outer section', () {
      final analysis = analyzeHtmlEmail(
        '$_reply<blockquote type="cite"><p>Middle</p>'
        '<blockquote type="cite"><p>Inner</p>'
        '<blockquote type="cite"><p>Innermost</p></blockquote></blockquote>'
        '</blockquote>',
      );
      final quote = analysis.quotedSections.single;
      expect(quote.nestedQuoteDepth, 2);
      expect(quote.isTrailing, isTrue);
      expect(quote.hasContentBefore, isTrue);
    });
  });

  group('false positives', () {
    test('an attribution sentence without quoted content', () {
      expect(
        _Scan(
          '<p>On Mon, Mar 3, 2025, Ann &lt;ann@example.com&gt; wrote:</p>'
          '<p>A new paragraph, not a quote.</p>',
        ).sections,
        isEmpty,
      );
    });

    test('a blockquote used for indentation', () {
      expect(
        _Scan(
          '<p>Intro</p><blockquote><p>Indented text</p></blockquote>',
        ).sections,
        isEmpty,
      );
    });

    test('quotes inside hidden content', () {
      final html =
          '$_reply<div id="hidden" style="display:none">'
          '<blockquote type="cite"><p>Old</p></blockquote></div>';
      expect(_Scan(html).sections, hasLength(1));
      final email = HtmlEmailParser().parse(html);
      expect(
        detectHtmlSections(
          email.root,
          isHidden: (element) => element.id == 'hidden',
        ),
        isEmpty,
      );
      // The analysis' predicate uses computed styles.
      expect(analyzeParsedEmail(email).quotedSections, isEmpty);
    });
  });

  group('custom detectors', () {
    test('are asked in list order; the first match wins', () {
      final email = HtmlEmailParser().parse(
        '$_reply<div class="custom"><p>Old</p></div>',
      );
      final sections = detectHtmlSections(
        email.root,
        quoteDetectors: const [
          _ClassDetector('first'),
          _ClassDetector('second'),
        ],
      );
      expect(sections.single.detector, 'first');
    });

    test('a throwing detector is reported and not asked again', () {
      final email = HtmlEmailParser().parse(
        '$_reply<blockquote type="cite"><p>Old</p></blockquote>',
      );
      final failures = <String>[];
      final throwing = _ThrowingDetector();
      final sections = detectHtmlSections(
        email.root,
        quoteDetectors: [throwing, ...HtmlQuoteDetector.defaults],
        onDetectorError: (detector, error, _) => failures.add(detector.id),
      );
      expect(failures, ['throwing']);
      expect(throwing.calls, 1);
      expect(sections.single.detector, 'citeBlockquote');
      final analysis = analyzeParsedEmail(
        email,
        options: HtmlAnalysisOptions(
          quoteDetectors: [_ThrowingDetector(), ...HtmlQuoteDetector.defaults],
        ),
      );
      expect(
        analysis.warnings,
        contains(
          const HtmlAnalysisWarning(
            HtmlAnalysisWarningKind.detectorFailed,
            1,
            detail: 'throwing',
          ),
        ),
      );
      expect(analysis.quotedSections, hasLength(1));
    });

    test('line detectors see every line of a block once', () {
      final detector = _LineCounter();
      final email = HtmlEmailParser().parse(
        '<div>one<br>two<div>three</div>four</div><p>five</p>',
      );
      detectHtmlSections(email.root, quoteDetectors: [detector]);
      expect(detector.lines, ['one', 'two', 'four', 'three', 'five']);
    });
  });

  group('section results', () {
    test('plain-text range, trailing and content before', () {
      final analysis = analyzeHtmlEmail(
        '$_reply<div class="gmail_quote"><div class="gmail_attr">'
        '$_gmailAttribution</div><blockquote class="gmail_quote">'
        '<p>Old text</p></blockquote></div>',
      );
      final quote = analysis.quotedSections.single;
      expect(quote.isTrailing, isTrue);
      expect(quote.hasContentBefore, isTrue);
      expect(
        analysis.plainText.substring(
          quote.plainTextRange.start,
          quote.plainTextRange.end,
        ),
        // Chrome's innerText: the <p> asks for a blank line before it.
        'On Mon, Mar 3, 2025 at 10:00 AM Ann Example <ann@example.com> '
        'wrote:\n\nOld text',
      );
      expect(analysis.plainTextWithoutQuotes, 'Thanks, sounds good.');
      // The recommended collapse rule.
      expect(
        quote.isTrailing && quote.hasContentBefore && !quote.isForward,
        isTrue,
      );
    });

    test('a quote with no text has an empty range', () {
      final analysis = analyzeHtmlEmail(
        '$_reply<blockquote type="cite"><img src="cid:x" alt=""></blockquote>',
      );
      expect(analysis.quotedSections.single.plainTextRange, TextRange.empty);
    });

    test('DOM boundaries resolve in a re-parse of the same message', () {
      const html =
          '<div>Hello</div><blockquote type="cite"><p>Old <b>text</b></p>'
          '</blockquote><pre>Reply\n-- \nBob</pre>';
      final first = analyzeHtmlEmail(html);
      final again = HtmlEmailParser().parse(html);
      final live = detectHtmlSections(again.root);
      expect(
        live,
        hasLength(first.quotedSections.length + first.signatures.length),
      );
      final sections = <HtmlMessageSection>[
        ...first.quotedSections,
        ...first.signatures,
      ];
      for (var i = 0; i < sections.length; i++) {
        final range = sections[i].range;
        final (startNode, startOffset) = range.start.resolve(again.root)!;
        final (endNode, endOffset) = range.end.resolve(again.root)!;
        expect(startNode, same(live[i].startContainer));
        expect(startOffset, live[i].startOffset);
        expect(endNode, same(live[i].endContainer));
        expect(endOffset, live[i].endOffset);
      }
      expect(const HtmlDomBoundary([99], 0).resolve(again.root), isNull);
      expect(const HtmlDomBoundary([], 999).resolve(again.root), isNull);
    });

    test('fromDetected converts a build-time section', () {
      final email = HtmlEmailParser().parse(
        '$_reply<blockquote type="cite"><p>Old</p></blockquote>',
      );
      final detected = detectHtmlSections(email.root);
      final quote = HtmlQuotedSection.fromDetected(
        detected.single,
        root: email.root,
        sections: detected,
      );
      final analysed = analyzeParsedEmail(email).quotedSections.single;
      expect(quote.range, analysed.range);
      expect(quote.isTrailing, analysed.isTrailing);
      expect(quote.hasContentBefore, analysed.hasContentBefore);
      expect(quote.plainTextRange, TextRange.empty);
      expect(quote.detector, 'citeBlockquote');
    });

    test('sections compare by value', () {
      const html = '$_reply<blockquote type="cite"><p>Old</p></blockquote>';
      expect(
        analyzeHtmlEmail(html).quotedSections,
        analyzeHtmlEmail(html).quotedSections,
      );
      expect(
        HtmlQuoteDetector.defaults,
        orderedEquals(const [
          HtmlQuoteDetector.gmail,
          HtmlQuoteDetector.outlookWeb,
          HtmlQuoteDetector.outlookDesktop,
          HtmlQuoteDetector.appleMail,
          HtmlQuoteDetector.thunderbird,
          HtmlQuoteDetector.yahoo,
          HtmlQuoteDetector.proton,
          HtmlQuoteDetector.citeBlockquote,
          HtmlQuoteDetector.plainText,
        ]),
      );
      expect(
        HtmlSignatureDetector.defaults,
        orderedEquals(const [
          HtmlSignatureDetector.gmail,
          HtmlSignatureDetector.appleMail,
          HtmlSignatureDetector.outlook,
          HtmlSignatureDetector.thunderbird,
          HtmlSignatureDetector.proton,
          HtmlSignatureDetector.sigDash,
        ]),
      );
    });
  });
}

class _ClassDetector extends HtmlQuoteDetector {
  const _ClassDetector(this.id);

  @override
  final String id;

  @override
  HtmlSectionMatch? matchElement(dom.Element element) =>
      element.classes.contains('custom')
      ? HtmlSectionMatch.nodes(element)
      : null;
}

class _ThrowingDetector extends HtmlQuoteDetector {
  int calls = 0;

  @override
  String get id => 'throwing';

  @override
  HtmlSectionMatch? matchElement(dom.Element element) {
    calls++;
    throw StateError('detector failed');
  }
}

class _LineCounter extends HtmlQuoteDetector {
  final List<String> lines = [];

  @override
  String get id => 'lines';

  @override
  HtmlSectionMatch? matchLines(List<HtmlTextLine> lines, int index) {
    if (!lines[index].isBlank) this.lines.add(lines[index].text);
    return null;
  }
}
