/// Synthetic ASCII EML fixtures for the example mailbox.
final List<String> demoMessages = [
  _welcome,
  _newsletter,
  _gmail,
  _outlook,
  _apple,
  _mixed,
  _flowed,
  _russian,
  _japanese,
  _hebrew,
  _attachments,
  _workshop1,
  _workshop2,
  _workshop3,
  _workshop4,
  _legacyTheme,
  _legacyStyled,
  _legacyLists,
  _legacyTable,
  _legacyUnsafe,
  _digest(),
];

const _welcome = r'''
From: Ada Example <ada@example.com>
To: Alex Example <alex@example.com>
Date: Fri, 04 Dec 2026 18:00:00 +0000
Message-ID: <welcome@example.com>
Subject: Welcome aboard
MIME-Version: 1.0
Content-Type: multipart/alternative; boundary="welcome"

--welcome
Content-Type: text/plain; charset=UTF-8
Content-Transfer-Encoding: quoted-printable

Welcome aboard =F0=9F=8E=89
Explore our documentation and reply if you need a hand.
--welcome
Content-Type: text/html; charset=UTF-8
Content-Transfer-Encoding: quoted-printable

<h1>Welcome aboard =F0=9F=8E=89</h1>
<p>Hi Alex, read our <a href=3D"https://example.com/docs">documentation</a> or
<a href=3D"mailto:support@example.com?subject=3DGetting%20started">email support</a>.</p>
<p>Cheers,<br>Ada</p>
--welcome--
''';

const _newsletter = r'''
From: Bo Sample <bo@example.com>
To: Alex Example <alex@example.com>
Date: Fri, 04 Dec 2026 17:00:00 +0000
Message-ID: <newsletter@example.com>
Subject: December newsletter
MIME-Version: 1.0
List-Unsubscribe: <https://example.com/news/unsubscribe>, <mailto:unsubscribe@example.com>
List-Unsubscribe-Post: List-Unsubscribe=One-Click
Content-Type: text/html; charset=UTF-8

<div style="display:none">A preview of this month's garden projects.</div>
<h1>December newsletter</h1>
<p><a href="#section">Go to the garden section</a></p>
<img alt="Garden illustration" src="https://img.demo.example/garden.png" width="180" height="80">
<img src="https://track.demo.example/open.gif" width="1" height="1" alt="">
<p>Check our <a href="https://login.phish.test/confirm">https://accounts.example.com</a> link example.</p>
<h2 id="section">The garden</h2>
<p>Our team planted four rows of bulbs this week.</p>
<img src="https://img.demo.example/seedlings.png" width="120" height="60" alt="Seedlings">
<p>Missing attachment demo: <img src="cid:missing@example.com" alt="Unavailable">.</p>
''';

const _gmail = r'''
From: Ada Example <ada@example.com>
To: Alex Example <alex@example.com>
Date: Fri, 04 Dec 2026 16:00:00 +0000
Message-ID: <gmail@example.com>
Subject: Gmail-style reply
MIME-Version: 1.0
Content-Type: text/html; charset=UTF-8

<p>Yes, we can meet by the library.</p>
<div class="gmail_signature">Ada Example</div>
<div class="gmail_quote"><div class="gmail_attr">On Thursday Bo Sample wrote:</div>
<blockquote><p>Shall we meet near the library? The quoted lantern is ready.</p></blockquote></div>
''';

const _outlook = r'''
From: Bo Sample <bo@example.com>
To: Alex Example <alex@example.com>
Date: Fri, 04 Dec 2026 15:00:00 +0000
Message-ID: <outlook@example.com>
Subject: Outlook-style reply
MIME-Version: 1.0
Content-Type: multipart/related; boundary="outlook"

--outlook
Content-Type: text/html; charset=UTF-8

<p>The sign will be ready at noon.</p><img src="cid:logo@example.com" width="70" height="28" alt="Logo">
<hr><div id="divRplyFwdMsg">From: Ada<br>Subject: Sign</div>
<div style="border-top:1px solid #aaa"><p>The quoted delivery is tomorrow.</p>
<img src="https://img.demo.example/quoted.png" width="80" height="48" alt="Quoted sign"></div>
--outlook
Content-Type: image/png
Content-ID: <logo@example.com>
Content-Disposition: attachment; filename="logo.png"
Content-Transfer-Encoding: base64

iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==
--outlook--
''';

const _apple = r'''
From: Ada Example <ada@example.com>
To: Alex Example <alex@example.com>
Date: Fri, 04 Dec 2026 14:00:00 +0000
Message-ID: <apple@example.com>
Subject: Apple Mail-style reply
MIME-Version: 1.0
Content-Type: multipart/related; boundary="apple"

--apple
Content-Type: text/html; charset=UTF-8
Content-Location: https://example.com/design/index.html

<p>Here are the two variants.</p>
<img src="logo.png" width="60" height="40" alt="Local logo">
<img src="https://example.com/design/banner.png" width="90" height="40" alt="Local banner">
<blockquote type="cite"><p>Could you send the proposed shapes?</p></blockquote>
--apple
Content-Type: image/png
Content-Location: logo.png
Content-Disposition: inline; filename="logo.png"
Content-Transfer-Encoding: base64

iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==
--apple
Content-Type: image/png
Content-Location: https://example.com/design/banner.png
Content-Disposition: inline; filename="banner.png"
Content-Transfer-Encoding: base64

iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==
--apple--
''';

const _mixed = r'''
From: Bo Sample <bo@example.com>
To: Alex Example <alex@example.com>
Date: Fri, 04 Dec 2026 13:00:00 +0000
Message-ID: <mixed@example.com>
Subject: iOS-style inline attachment
MIME-Version: 1.0
Content-Type: multipart/mixed; boundary="ios"

--ios
Content-Type: text/html; charset=UTF-8

<p>Here is the mock-up between two paragraphs.</p>
--ios
Content-Type: image/png
Content-Disposition: inline; filename="mock-up.png"
Content-Transfer-Encoding: base64

iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==
--ios
Content-Type: text/html; charset=UTF-8

<p>Tell me which label you prefer.</p>
--ios--
''';

const _flowed = r'''
From: Ada Example <ada@example.com>
To: Alex Example <alex@example.com>
Date: Fri, 04 Dec 2026 12:00:00 +0000
Message-ID: <flowed@example.com>
Subject: Flowed plain-text reply
MIME-Version: 1.0
Content-Type: text/plain; charset=UTF-8; format=flowed; delsp=yes
Content-Transfer-Encoding: quoted-printable

A message built from plain text that should wrap to the avail=20
able width.
 From the library, bring your notebook.
https://example.com/readers/a/very/long/path/for/the/plain-text/wrapping/demo
> An earlier reply stays together on a smaller screen.
>> An earlier note
>>> The first message
--=20
Bo Sample
''';

const _russian = r'''
From: Bo Sample <bo@example.com>
To: Alex Example <alex@example.com>
Date: Fri, 04 Dec 2026 11:00:00 +0000
Message-ID: <russian@example.com>
Subject: =?KOI8-R?B?8NLJ18XU?=
MIME-Version: 1.0
Content-Type: text/plain; charset=KOI8-R; format=fixed
Content-Transfer-Encoding: base64

8NLJ18XU
''';

const _japanese =
    r'''
From: Ada Example <ada@example.com>
To: Alex Example <alex@example.com>
Date: Fri, 04 Dec 2026 10:00:00 +0000
Message-ID: <japanese@example.com>
Subject: =?ISO-2022-JP?B?GyRCJUYlOSVIGyhC?=
MIME-Version: 1.0
Content-Type: text/html; charset=ISO-2022-JP
Content-Transfer-Encoding: 7bit

<h2>'''
    '\x1b\x24\x42\x25\x46\x25\x39\x25\x48\x1b\x28\x42'
    r'''</h2><p>ISO-2022-JP HTML part.</p>
''';

const _hebrew = r'''
From: Bo Sample <bo@example.com>
To: Alex Example <alex@example.com>
Date: Fri, 04 Dec 2026 9:00:00 +0000
Message-ID: <hebrew@example.com>
Subject: =?windows-1255?Q?=F9=EC=E5=ED?=
MIME-Version: 1.0
Content-Type: text/html; charset=windows-1255
Content-Transfer-Encoding: quoted-printable

<body dir=3D"rtl"><h2>=F9=EC=E5=ED</h2><p>=F9=EC=E5=ED</p>
<blockquote type=3D"cite" dir=3D"ltr"><p>An earlier English note.</p></blockquote></body>
''';

const _attachments = r'''
From: Ada Example <ada@example.com>
To: Alex Example <alex@example.com>
Date: Fri, 04 Dec 2026 8:00:00 +0000
Message-ID: <attachments@example.com>
Subject: An invitation and attachments
MIME-Version: 1.0
Content-Type: multipart/mixed; boundary="files"

--files
Content-Type: text/html; charset=UTF-8

<p>The attachments are synthetic and stay inside the demo.</p>
--files
Content-Type: application/pdf
Content-Disposition: attachment; filename*0*=utf-8''meeting%20;
 filename*1*=notes.pdf

%PDF-1.4
1 0 obj
<< /Type /Catalog >>
endobj
%%EOF
--files
Content-Type: text/calendar; method=REQUEST
Content-Disposition: attachment; filename=invite.ics

BEGIN:VCALENDAR
VERSION:2.0
BEGIN:VEVENT
UID:demo@example.com
DTSTART:20261205T100000Z
DTEND:20261205T110000Z
SUMMARY:Demonstration
END:VEVENT
END:VCALENDAR
--files
Content-Type: message/rfc822
Content-Disposition: attachment; filename=forwarded.eml

From: Bo Sample <bo@example.com>
Subject: Forwarded demo
Content-Type: text/plain; charset=UTF-8

This is a forwarded example.
--files
Content-Type: text/plain
Content-Disposition: attachment; filename*=utf-8''sample%E2%80%AEtxt.exe

Safe file name example.
--files--
''';

const _workshop1 = r'''
From: Ada Example <ada@example.com>
To: Alex Example <alex@example.com>
Date: 01 Dec 2026 01:00:00 +0000
Message-ID: <workshop-1@example.com>
Subject: Workshop plan
Content-Type: text/html; charset=UTF-8

<p>We have booked the east room for the workshop.</p><img src="https://img.demo.example/workshop-room.png" alt="East room" width="100" height="60">
''';

const _workshop2 = r'''
From: Bo Sample <bo@example.com>
To: Alex Example <alex@example.com>
Date: 02 Dec 2026 01:00:00 +0000
Message-ID: <workshop-2@example.com>
In-Reply-To: <workshop-1@example.com>
References: <workshop-1@example.com>
Subject: Re: Workshop plan
Content-Type: text/html; charset=UTF-8

<p>I will bring the slides.</p>
''';

const _workshop3 = r'''
From: Ada Example <ada@example.com>
To: Alex Example <alex@example.com>
Date: 03 Dec 2026 01:00:00 +0000
Message-ID: <workshop-3@example.com>
In-Reply-To: <workshop-2@example.com>
References: <workshop-1@example.com> <workshop-2@example.com>
Subject: Re: Workshop plan
Content-Type: text/plain; charset=UTF-8; format=flowed; delsp=yes

I can bring the projector adapter.
> I will bring the slides.
''';

const _workshop4 = r'''
From: Bo Sample <bo@example.com>
To: Alex Example <alex@example.com>
Date: 04 Dec 2026 01:00:00 +0000
Message-ID: <workshop-4@example.com>
In-Reply-To: <workshop-3@example.com>
References: <workshop-1@example.com> <workshop-2@example.com> <workshop-3@example.com>
Subject: Re: Workshop plan
Content-Type: text/html; charset=UTF-8

<p>Thanks. See you in the east room at 10:00.</p><img src="https://img.demo.example/workshop-layout.png" alt="Room layout" width="100" height="60"><blockquote type="cite">I can bring the projector adapter.</blockquote>
''';

String _digest() {
  final body = StringBuffer(r'''
From: Bo Sample <bo@example.com>
To: Alex Example <alex@example.com>
Date: Fri, 04 Dec 2026 00:00:00 +0000
Message-ID: <digest@example.com>
Subject: Long reading digest
Content-Type: text/html; charset=UTF-8

<h1>Long reading digest</h1>
''');
  for (var index = 0; index < 300; index++) {
    body.write(
      '<h2>Section ${index + 1}</h2><p>A synthetic digest entry.</p>'
      '<img alt="Digest illustration" width="150" height="70" '
      'src="https://img.demo.example/digest-$index.png">',
    );
  }
  return body.toString();
}

const _legacyTheme = r'''
From: Ada Example <ada@example.com>
Date: Thu, 03 Dec 2026 18:00:00 +0000
Message-ID: <Theme@example.com>
Subject: Author light and dark theme
Content-Type: text/html; charset=UTF-8

<html><head>
<meta name="color-scheme" content="light dark">
<style>
  :root { color-scheme: light dark; --surface: #ffffff; --text: #222222; --link: #1565c0; }
  @media (prefers-color-scheme: dark) {
    :root { --surface: #18202a; --text: #e5edf5; --link: #92c5ff; }
    .day { display: none !important; }
    .night { display: block !important; }
  }
  body { background: var(--surface); color: var(--text); padding: 20px; }
  a { color: var(--link); }
  .night { display: none; }
</style></head><body>
  <h2>Your monthly update</h2>
  <p class="day">The author's light theme is active.</p>
  <p class="night">The author's dark theme is active.</p>
  <p>This message supplies its own colors using CSS variables.</p>
  <p><a href="https://example.com/report">Read the report</a></p>
</body></html>
''';

const _legacyStyled = r'''
From: Ada Example <ada@example.com>
Date: Thu, 03 Dec 2026 18:00:00 +0000
Message-ID: <Styled@example.com>
Subject: Styled weekly summary
Content-Type: text/html; charset=UTF-8

<html><head><style>
  body { font-family: Georgia, serif; color: #2b2b2b; }
  .card { background: #f4f6fb; padding: 16px; border: 1px solid #d6dcea; }
  .badge { background: #1565c0; color: #ffffff; padding: 2px 8px; font-size: 12px; }
  h2 { color: #1565c0; }
  .muted { color: #8a8a8a; font-size: 13px; }
  a { color: #c62828; }
</style></head><body>
  <div class="card">
    <span class="badge">NEW</span>
    <h2>Your weekly summary</h2>
    <p>You completed <b style="color:#2e7d32">12 tasks</b> this week &#8212; a personal best!</p>
    <p style="text-align:center; background:#fff; padding:10px;">
      <a href="https://example.com/report">View full report &rarr;</a>
    </p>
    <p class="muted">Stats are computed every Monday at 09:00 UTC.</p>
  </div>
</body></html>
''';

const _legacyLists = r'''
From: Ada Example <ada@example.com>
Date: Thu, 03 Dec 2026 18:00:00 +0000
Message-ID: <Lists@example.com>
Subject: Lists and structure
Content-Type: text/html; charset=UTF-8

<h3>Shopping list</h3>
<ul>
  <li>Milk</li>
  <li>Eggs
    <ul>
      <li>Free-range</li>
      <li>Size: large</li>
    </ul>
  </li>
  <li>Bread</li>
</ul>
<h3>Steps</h3>
<ol type="1">
  <li>Preheat the oven to 200&deg;C.</li>
  <li>Mix the dry ingredients.</li>
  <li>Bake for 25 minutes.</li>
</ol>
''';

const _legacyTable = r'''
From: Ada Example <ada@example.com>
Date: Thu, 03 Dec 2026 18:00:00 +0000
Message-ID: <Table@example.com>
Subject: Table layout sample
Content-Type: text/html; charset=UTF-8

<table width="100%" cellpadding="12" bgcolor="#0d47a1">
  <tr>
    <td align="center">
      <font color="#ffffff" size="5"><b>ACME Weekly</b></font>
    </td>
  </tr>
</table>
<table width="100%" cellpadding="12">
  <tr>
    <td width="60%" valign="top">
      <h3 style="margin-top:0">Headline story</h3>
      <p>A short teaser paragraph describing the most important update of the
      week, with a <a href="https://example.com/story">read more</a> link.</p>
    </td>
    <td width="40%" valign="top" bgcolor="#f0f4ff">
      <b>In brief</b>
      <p style="font-size:13px;margin:4px 0">&#8226; Release 2.1 is out<br>
      &#8226; New dashboard<br>
      &#8226; Bug fixes</p>
    </td>
  </tr>
</table>
<table width="100%" border="1" cellpadding="8">
  <tr bgcolor="#eeeeee"><th>Plan</th><th>Price</th><th>Seats</th></tr>
  <tr><td>Starter</td><td>\$9</td><td>1</td></tr>
  <tr><td>Team</td><td>\$29</td><td>5</td></tr>
  <tr><td>Business</td><td>\$99</td><td>25</td></tr>
</table>
''';

const _legacyUnsafe = r'''
From: Ada Example <ada@example.com>
Date: Thu, 03 Dec 2026 18:00:00 +0000
Message-ID: <Unsafe@example.com>
Subject: Sanitization example
Content-Type: text/html; charset=UTF-8

<h3>This email tries to be sneaky</h3>
<p onclick="alert('xss')">Tapping this paragraph does nothing &#8212; the handler was stripped.</p>
<script>window.location='https://evil.example';</script>
<p>A link with a javascript: URL is neutralized:
<a href="javascript:alert(1)">click me</a></p>
<p>But normal content renders fine: <b>bold</b>, <i>italic</i>, and a safe
<a href="https://example.com">link</a>.</p>
''';
