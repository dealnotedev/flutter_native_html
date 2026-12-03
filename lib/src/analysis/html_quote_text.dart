import 'package:flutter/foundation.dart' show internal;

/// Line helpers for quoted mail text: quote markers, attributions,
/// separators, header blocks and signature delimiters.
///
/// They work on one rendered line of text (or a list of them) and are
/// shared by the HTML quote detectors and plain-text (`text/plain`) bodies.
/// Every check is linear in the line's length: plain scanning, no
/// backtracking regular expressions. Lines longer than [maxLineLength] are
/// never attributions, separators or headers.
abstract final class HtmlQuoteText {
  /// The longest line the attribution, separator and header checks look
  /// at.
  static const int maxLineLength = 1000;

  /// The number of leading `>` quote markers of [line], with spaces allowed
  /// before and between them: `'> > a'` and `'>> a'` both give 2.
  static int quoteDepth(String line) {
    var depth = 0;
    for (var i = 0; i < line.length; i++) {
      final c = line.codeUnitAt(i);
      if (c == 0x3e) {
        depth++;
      } else if (c != 0x20 && c != 0x09 && c != 0xa0) {
        break;
      }
    }
    return depth;
  }

  /// [line] without its leading quote markers (see [quoteDepth]) and the
  /// one space that follows the last of them.
  static String stripQuoteMarkers(String line) {
    var end = -1;
    for (var i = 0; i < line.length; i++) {
      final c = line.codeUnitAt(i);
      if (c == 0x3e) {
        end = i;
      } else if (c != 0x20 && c != 0x09 && c != 0xa0) {
        break;
      }
    }
    if (end < 0) return line;
    var start = end + 1;
    if (start < line.length && line.codeUnitAt(start) == 0x20) start++;
    return line.substring(start);
  }

  /// Whether [line] is the RFC 3676 signature delimiter: exactly `--`
  /// followed by a space, a no-break space or nothing. `---` and `-- text`
  /// are not.
  static bool isSignatureDelimiter(String line) {
    var value = line;
    if (value.endsWith('\r')) value = value.substring(0, value.length - 1);
    return value == '--' || value == '-- ' || value == '-- ';
  }

  /// Whether [line] introduces quoted text: an attribution such as
  /// `On Mon, 3 Mar 2025 at 10:00, Ann <ann@example.com> wrote:`.
  ///
  /// Recognised forms: English `On … wrote:`, German `Am … schrieb …:`,
  /// French `Le … a écrit :`, Spanish `El … escribió:`, Italian
  /// `Il … ha scritto:`, Portuguese `Em … escreveu:`, Dutch
  /// `Op … schreef …:`, Scandinavian `… skrev …:`, Polish
  /// `W dniu … napisał(a):`, Russian `… написал(а):` and `… пишет:`, Czech
  /// `… napsal(a):`, Japanese `…のメッセージ:`, Chinese `…写道：`, and in any
  /// language a line ending in `:` (or `：`) that contains an e-mail address
  /// and a date or time (a 4-digit year or `hh:mm`), the form Gmail uses
  /// in every locale.
  static bool isAttribution(String line) {
    final text = _trim(line);
    if (text.isEmpty || text.length > maxLineLength) return false;
    final last = text.codeUnitAt(text.length - 1);
    if (last != 0x3a && last != 0xff1a) return false;
    // Language-specific forms.
    if (text.startsWith('On ') && _endsWithWord(text, 'wrote')) return true;
    if (text.startsWith('Am ') && text.contains(' schrieb')) return true;
    if (text.startsWith('Le ') && _endsWithWord(text, 'a écrit')) return true;
    if (text.startsWith('El ') && _endsWithWord(text, 'escribió')) {
      return true;
    }
    if (text.startsWith('Il ') && _endsWithWord(text, 'ha scritto')) {
      return true;
    }
    if (text.startsWith('Em ') && _endsWithWord(text, 'escreveu')) {
      return true;
    }
    if (text.startsWith('Op ') && text.contains(' schreef')) return true;
    if (text.contains(' skrev ') || _endsWithWord(text, 'skrev')) return true;
    if (text.startsWith('W dniu ') &&
        (_endsWithWord(text, 'napisał(a)') ||
            _endsWithWord(text, 'napisał') ||
            _endsWithWord(text, 'napisała'))) {
      return true;
    }
    for (final verb in const [
      'написал(а)',
      'написал',
      'написала',
      'пишет',
      'napsal(a)',
      'napsal',
      'napsala',
      'のメッセージ',
      '写道',
      '寫道',
    ]) {
      if (_endsWithWord(text, verb)) return true;
    }
    // Gmail's language-independent form: an address and a date or time.
    return _hasEmailAddress(text) && _hasDateOrTime(text);
  }

  /// How many lines, starting at [index], form an attribution: 1 for a
  /// one-line attribution, 2 when it was wrapped onto two lines (Gmail
  /// wraps `On … <ann@` / `example.com> wrote:`), otherwise 0.
  static int attributionLength(List<String> lines, int index) {
    if (index < 0 || index >= lines.length) return 0;
    if (isAttribution(lines[index])) return 1;
    if (index + 1 >= lines.length) return 0;
    final first = _trim(lines[index]);
    final second = _trim(lines[index + 1]);
    if (first.isEmpty || second.isEmpty) return 0;
    if (first.length + second.length > maxLineLength) return 0;
    if (isAttribution(second)) return 0;
    return isAttribution('$first $second') ? 2 : 0;
  }

  /// Whether [line] separates a forwarded message:
  /// `---------- Forwarded message ---------` (Gmail),
  /// `-------- Forwarded Message --------` (Thunderbird) and their common
  /// translations, or `Begin forwarded message:` (Apple Mail).
  static bool isForwardSeparator(String line) {
    final text = _trim(line);
    if (text.isEmpty || text.length > maxLineLength) return false;
    final lower = text.toLowerCase();
    for (final phrase in _forwardIntroductions) {
      if (lower == phrase || lower == '$phrase:' || lower == '$phrase :') {
        return true;
      }
    }
    final phrase = _betweenDashes(lower);
    if (phrase == null) return false;
    for (final word in _forwardWords) {
      if (phrase.contains(word)) return true;
    }
    return false;
  }

  /// Whether [line] separates an original message:
  /// `-----Original Message-----` (Outlook),
  /// `-------- Original Message --------` (Thunderbird) and their common
  /// translations.
  static bool isOriginalMessageSeparator(String line) {
    final text = _trim(line);
    if (text.isEmpty || text.length > maxLineLength) return false;
    final phrase = _betweenDashes(text.toLowerCase());
    return phrase != null && _originalMessagePhrases.contains(phrase);
  }

  /// Whether [line] starts with a "From" header label of a quoted message
  /// header: `From:`, `Von:`, `De :`, `Da:`, `Van:`, `Od:`, `От:`,
  /// `Från:`, `Fra:`, `Lähettäjä:`, `发件人:`, `寄件者:`, `差出人:` or
  /// `보낸 사람:` (a full-width colon and a `*bold*` label are allowed).
  static bool isHeaderLabel(String line) {
    final label = _labelOf(line);
    return label != null && _fromLabels.contains(label);
  }

  /// Whether a quoted message header block starts at [index]: a "From"
  /// line ([isHeaderLabel]) followed, within the next six lines, by at
  /// least two of the date (`Sent:`/`Date:`), recipient (`To:`) and
  /// `Subject:` lines (in the same languages).
  static bool isHeaderBlock(List<String> lines, int index) {
    if (index < 0 || index >= lines.length) return false;
    if (!isHeaderLabel(lines[index])) return false;
    var date = false;
    var to = false;
    var subject = false;
    final end = index + 7 < lines.length ? index + 7 : lines.length;
    for (var i = index + 1; i < end; i++) {
      final label = _labelOf(lines[i]);
      if (label == null) continue;
      if (_dateLabels.contains(label)) date = true;
      if (_toLabels.contains(label)) to = true;
      if (_subjectLabels.contains(label)) subject = true;
    }
    return (date ? 1 : 0) + (to ? 1 : 0) + (subject ? 1 : 0) >= 2;
  }

  /// The value of a `Subject:` header line (in the languages of
  /// [isHeaderBlock]), or null when [line] is not one. Internal to the
  /// package.
  @internal
  static String? subjectOf(String line) {
    final label = _labelOf(line);
    if (label == null || !_subjectLabels.contains(label)) return null;
    final text = _trim(line);
    var colon = text.indexOf(':');
    final wide = text.indexOf('：');
    if (colon < 0 || (wide >= 0 && wide < colon)) colon = wide;
    var value = _trim(text.substring(colon + 1));
    if (value.startsWith('*')) value = _trim(value.substring(1));
    return value;
  }

  /// Whether a subject [value] marks a forwarded message: it starts with
  /// `FW:`, `Fwd:`, `WG:`, `TR:`, `RV:`, `I:`, `VS:` or `Doorst:` (any
  /// case). Internal to the package.
  @internal
  static bool isForwardSubject(String value) {
    final text = _trim(value).toLowerCase();
    for (final prefix in const [
      'fw:',
      'fwd:',
      'wg:',
      'tr:',
      'rv:',
      'i:',
      'vs:',
      'doorst:',
    ]) {
      if (text.startsWith(prefix)) return true;
    }
    return false;
  }

  /// Whether [line] is a rule of at least ten underscores, the separator
  /// Outlook puts above a quoted message header. Internal to the package.
  @internal
  static bool isUnderscoreRule(String line) {
    final text = _trim(line);
    if (text.length < 10 || text.length > maxLineLength) return false;
    for (var i = 0; i < text.length; i++) {
      if (text.codeUnitAt(i) != 0x5f) return false;
    }
    return true;
  }

  // --- Helpers ---

  static bool _isSpace(int c) =>
      c == 0x20 || c == 0x09 || c == 0x0a || c == 0x0d || c == 0xa0;

  /// [line] without leading and trailing white space (no-break spaces
  /// included).
  static String _trim(String line) {
    var start = 0;
    var end = line.length;
    while (start < end && _isSpace(line.codeUnitAt(start))) {
      start++;
    }
    while (end > start && _isSpace(line.codeUnitAt(end - 1))) {
      end--;
    }
    return start == 0 && end == line.length ? line : line.substring(start, end);
  }

  /// Whether [text] (ending in a colon) ends with [word] and that colon,
  /// with optional space before the colon.
  static bool _endsWithWord(String text, String word) {
    var end = text.length - 1; // the colon
    while (end > 0 && _isSpace(text.codeUnitAt(end - 1))) {
      end--;
    }
    if (end < word.length) return false;
    return text.startsWith(word, end - word.length);
  }

  /// The text between at least two leading and two trailing dashes, trimmed;
  /// null when [text] is not framed like that.
  static String? _betweenDashes(String text) {
    var start = 0;
    while (start < text.length && text.codeUnitAt(start) == 0x2d) {
      start++;
    }
    var end = text.length;
    while (end > start && text.codeUnitAt(end - 1) == 0x2d) {
      end--;
    }
    if (start < 2 || text.length - end < 2) return null;
    final phrase = _trim(text.substring(start, end));
    return phrase.isEmpty ? null : phrase;
  }

  static const List<String> _forwardIntroductions = [
    'begin forwarded message',
    'anfang der weitergeleiteten nachricht',
    'début du message réexpédié',
    'inicio del mensaje reenviado',
    'inizio messaggio inoltrato',
    'início da mensagem reencaminhada',
    'begin doorgestuurd bericht',
  ];

  static const List<String> _forwardWords = [
    'forwarded',
    'weitergeleitete',
    'transféré',
    'reenviado',
    'inoltrato',
    'encaminhada',
    'reencaminhada',
    'doorgestuurd',
    'videresendt',
    'vidarebefordrat',
    'przekazana',
    'пересылаемое',
    'пересланное',
    '転送',
    '转发',
    '轉寄',
  ];

  static const Set<String> _originalMessagePhrases = {
    'original message',
    'ursprüngliche nachricht',
    "message d'origine",
    'mensaje original',
    'messaggio originale',
    'mensagem original',
    'oorspronkelijk bericht',
    'opprinnelig melding',
    'oprindelig meddelelse',
    'ursprungligt meddelande',
    'alkuperäinen viesti',
    'wiadomość oryginalna',
    'původní zpráva',
    'исходное сообщение',
    '原始邮件',
    '原始郵件',
    '元のメッセージ',
  };

  static const Set<String> _fromLabels = {
    'from',
    'von',
    'de',
    'da',
    'van',
    'od',
    'от',
    'från',
    'fra',
    'lähettäjä',
    '发件人',
    '寄件者',
    '差出人',
    '보낸 사람',
  };

  static const Set<String> _dateLabels = {
    'sent',
    'date',
    'gesendet',
    'datum',
    'envoyé',
    'date d’envoi',
    'enviado',
    'fecha',
    'inviato',
    'data',
    'verzonden',
    'skickat',
    'sendt',
    'lähetetty',
    'wysłano',
    'odesláno',
    'отправлено',
    'дата',
    '发送时间',
    '日期',
    '寄件日期',
    '送信日時',
    '日付',
    '보낸 날짜',
  };

  static const Set<String> _toLabels = {
    'to',
    'an',
    'à',
    'a',
    'para',
    'aan',
    'till',
    'til',
    'vastaanottaja',
    'do',
    'komu',
    'кому',
    '收件人',
    '宛先',
    '받는 사람',
  };

  static const Set<String> _subjectLabels = {
    'subject',
    'betreff',
    'objet',
    'asunto',
    'oggetto',
    'assunto',
    'onderwerp',
    'ämne',
    'emne',
    'aihe',
    'temat',
    'předmět',
    'тема',
    '主题',
    '主旨',
    '件名',
    '제목',
  };

  /// The lower-case label of a `Label: value` header line (`*Label:*`
  /// allowed), or null when [line] does not start with a short label and a
  /// colon.
  static String? _labelOf(String line) {
    var text = _trim(line);
    if (text.isEmpty || text.length > maxLineLength) return null;
    if (text.startsWith('*')) text = text.substring(1);
    var colon = -1;
    final limit = text.length < 24 ? text.length : 24;
    for (var i = 0; i < limit; i++) {
      final c = text.codeUnitAt(i);
      if (c == 0x3a || c == 0xff1a) {
        colon = i;
        break;
      }
    }
    if (colon <= 0) return null;
    var label = _trim(text.substring(0, colon));
    if (label.endsWith('*')) label = label.substring(0, label.length - 1);
    return label.isEmpty ? null : label.toLowerCase();
  }

  static bool _isLocalPart(int c) =>
      (c >= 0x30 && c <= 0x39) ||
      (c >= 0x41 && c <= 0x5a) ||
      (c >= 0x61 && c <= 0x7a) ||
      c == 0x2e ||
      c == 0x5f ||
      c == 0x25 ||
      c == 0x2b ||
      c == 0x2d;

  static bool _isDomainPart(int c) =>
      (c >= 0x30 && c <= 0x39) ||
      (c >= 0x41 && c <= 0x5a) ||
      (c >= 0x61 && c <= 0x7a) ||
      c == 0x2d ||
      c > 0x7f;

  /// Whether [text] contains something shaped like `local@domain.tld`.
  static bool _hasEmailAddress(String text) {
    var at = text.indexOf('@');
    while (at >= 0) {
      if (at > 0 && _isLocalPart(text.codeUnitAt(at - 1))) {
        var i = at + 1;
        var labels = 0;
        var labelLength = 0;
        while (i < text.length) {
          final c = text.codeUnitAt(i);
          if (_isDomainPart(c)) {
            labelLength++;
          } else if (c == 0x2e && labelLength > 0) {
            labels++;
            labelLength = 0;
          } else {
            break;
          }
          i++;
        }
        if (labels >= 1 && labelLength >= 2) return true;
        at = text.indexOf('@', i > at + 1 ? i : at + 1);
        continue;
      }
      at = text.indexOf('@', at + 1);
    }
    return false;
  }

  static bool _isDigit(int c) => c >= 0x30 && c <= 0x39;

  /// Whether [text] contains a 4-digit year (19xx or 20xx, not part of a
  /// longer number) or a time `h:mm` / `hh:mm`.
  static bool _hasDateOrTime(String text) {
    var run = 0;
    for (var i = 0; i <= text.length; i++) {
      final c = i < text.length ? text.codeUnitAt(i) : 0;
      if (_isDigit(c)) {
        run++;
        continue;
      }
      if (run == 4) {
        final century = text.substring(i - 4, i - 2);
        if (century == '19' || century == '20') return true;
      }
      if ((run == 1 || run == 2) &&
          c == 0x3a &&
          i + 2 < text.length &&
          _isDigit(text.codeUnitAt(i + 1)) &&
          _isDigit(text.codeUnitAt(i + 2)) &&
          (i + 3 >= text.length || !_isDigit(text.codeUnitAt(i + 3)))) {
        return true;
      }
      run = 0;
    }
    return false;
  }
}
