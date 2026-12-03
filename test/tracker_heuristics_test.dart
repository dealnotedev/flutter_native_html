import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

Uri _u(String url) => Uri.parse(url);

void main() {
  group('classify', () {
    test('tiny declared sides', () {
      expect(
        HtmlTrackerHeuristics.classify(
          _u('https://example.com/a.gif'),
          declaredWidth: 1,
          declaredHeight: 1,
        ),
        {HtmlTrackerSignal.tinyImage},
      );
      expect(
        HtmlTrackerHeuristics.classify(
          _u('https://example.com/a.gif'),
          declaredWidth: 0,
        ),
        {HtmlTrackerSignal.tinyImage},
      );
      expect(
        HtmlTrackerHeuristics.classify(
          _u('https://example.com/a.gif'),
          declaredWidth: HtmlTrackerHeuristics.maxTrackerSide,
          declaredHeight: HtmlTrackerHeuristics.maxTrackerSide,
        ),
        {HtmlTrackerSignal.tinyImage},
      );
      // The image policy's rule: a spacer or a rule larger along its other
      // side is not a tracking pixel.
      expect(
        HtmlTrackerHeuristics.classify(
          _u('https://example.com/a.gif'),
          declaredWidth: HtmlTrackerHeuristics.maxTrackerSide,
          declaredHeight: 40,
        ),
        isEmpty,
      );
      expect(
        HtmlTrackerHeuristics.classify(
          _u('https://example.com/a.gif'),
          declaredWidth: 600,
          declaredHeight: 1,
        ),
        isEmpty,
      );
      expect(
        HtmlTrackerHeuristics.classify(
          _u('https://example.com/a.gif'),
          declaredWidth: 3,
          declaredHeight: 3,
        ),
        isEmpty,
      );
    });

    test('hidden images', () {
      expect(
        HtmlTrackerHeuristics.classify(
          _u('https://example.com/a.png'),
          hidden: true,
        ),
        {HtmlTrackerSignal.hiddenImage},
      );
    });

    test('tracking URLs', () {
      expect(
        HtmlTrackerHeuristics.classify(
          _u('https://mail.example.com/wf/open?upn=abc'),
          declaredWidth: 1,
          declaredHeight: 1,
        ),
        {HtmlTrackerSignal.tinyImage, HtmlTrackerSignal.trackingUrl},
      );
    });

    test('tracker hosts come from the host', () {
      expect(
        HtmlTrackerHeuristics.classify(
          _u('https://pixel.tracker.example/x.png'),
          trackerHosts: const {'tracker.example'},
        ),
        {HtmlTrackerSignal.trackerHost},
      );
      expect(
        HtmlTrackerHeuristics.classify(
          _u('https://pixel.tracker.example/x.png'),
        ),
        isEmpty,
      );
    });

    test('only http(s) URLs get signals', () {
      for (final url in [
        'cid:logo@example.com',
        'data:image/gif;base64,R0lGOD',
        'relative/open.gif',
      ]) {
        expect(
          HtmlTrackerHeuristics.classify(
            _u(url),
            declaredWidth: 1,
            declaredHeight: 1,
            hidden: true,
          ),
          isEmpty,
          reason: url,
        );
      }
      expect(HtmlTrackerHeuristics.classify(null, declaredWidth: 1), isEmpty);
    });

    test('the result is unmodifiable', () {
      final signals = HtmlTrackerHeuristics.classify(
        _u('https://example.com/open'),
      );
      expect(
        () => signals.add(HtmlTrackerSignal.hiddenImage),
        throwsUnsupportedError,
      );
    });
  });

  group('isTrackingUrl', () {
    test('open-tracking endpoints match', () {
      for (final url in [
        'https://example.com/open',
        'https://example.com/e/OPEN.GIF',
        'https://example.com/t/open.png',
        'https://example.com/open.php?id=1',
        'https://example.com/open.aspx',
        'https://example.com/o.gif',
        'https://example.com/pixel',
        'https://example.com/a/pixel.gif',
        'https://example.com/pixel.png',
        'https://example.com/beacon',
        'https://example.com/beacon.gif',
        'https://example.com/track.gif',
        'https://example.com/track/open/abc123',
        'https://example.com/wf/open?upn=1',
        'https://example.com/trk/open/1',
        'https://example.com/e/o/abc',
        'https://example.com/open/',
      ]) {
        expect(
          HtmlTrackerHeuristics.isTrackingUrl(_u(url)),
          isTrue,
          reason: url,
        );
      }
    });

    test('logo-like URLs never match', () {
      for (final url in [
        'https://example.com/images/open-logo.png',
        'https://example.com/pixel-art.jpg',
        'https://example.com/track-and-field.png',
        'https://example.com/opening.gif',
        'https://example.com/openhouse/banner.png',
        'https://example.com/e/other.png',
        'https://example.com/',
        'https://example.com',
      ]) {
        expect(
          HtmlTrackerHeuristics.isTrackingUrl(_u(url)),
          isFalse,
          reason: url,
        );
      }
    });
  });

  group('matchesHost', () {
    test('exact, subdomain and www', () {
      const hosts = {'tracker.example'};
      expect(
        HtmlTrackerHeuristics.matchesHost('tracker.example', hosts),
        isTrue,
      );
      expect(
        HtmlTrackerHeuristics.matchesHost('a.b.tracker.example', hosts),
        isTrue,
      );
      expect(
        HtmlTrackerHeuristics.matchesHost('www.tracker.example', hosts),
        isTrue,
      );
      expect(
        HtmlTrackerHeuristics.matchesHost('TRACKER.EXAMPLE.', hosts),
        isTrue,
      );
      expect(
        HtmlTrackerHeuristics.matchesHost('nottracker.example', hosts),
        isFalse,
      );
      expect(HtmlTrackerHeuristics.matchesHost('example', hosts), isFalse);
      expect(HtmlTrackerHeuristics.matchesHost('', hosts), isFalse);
      expect(HtmlTrackerHeuristics.matchesHost('tracker.example', {}), isFalse);
    });

    test('Unicode and punycode forms match each other', () {
      expect(
        HtmlTrackerHeuristics.matchesHost('xn--mnchen-3ya.example', {
          'münchen.example',
        }),
        isTrue,
      );
      expect(
        HtmlTrackerHeuristics.matchesHost('mail.münchen.example', {
          'xn--mnchen-3ya.example',
        }),
        isTrue,
      );
    });
  });
}
