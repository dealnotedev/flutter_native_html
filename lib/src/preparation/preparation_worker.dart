import 'dart:async';
import 'dart:collection';
import 'dart:developer' as developer;
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart' show TextDirection;

import '../analysis/html_analysis_options.dart';
import '../analysis/html_email_analysis.dart';
import '../config/html_media_features.dart';
import '../config/html_render_config.dart';
import '../css/css_media_query.dart' show CssMediaEnvironment;
import '../css/style_resolver.dart' show CascadeSnapshotData;
import '../parsing/html_email_parser.dart';
import '../parsing/html_sanitizer.dart';
import '../rendering/link_detector.dart';
import 'plain_text_fallback.dart';
import 'prewarmed_cascade.dart';
import 'preparation_worker_web.dart'
    if (dart.library.isolate) 'preparation_worker_io.dart';

export 'preparation_worker_web.dart'
    if (dart.library.isolate) 'preparation_worker_io.dart'
    show debugOpenPreparationPorts, debugRunOnPlainIsolate;

/// What a preparation job needs: plain, sendable data only. The host's
/// `HtmlRenderConfig` (its callbacks, builders, handlers, image resolver
/// and attachments) never crosses the isolate boundary; the media
/// environment is resolved on the calling isolate.
@internal
final class PreparationRequest {
  /// Creates a request.
  const PreparationRequest({
    required this.html,
    required this.sanitizer,
    required this.maxHtmlCharacters,
    required this.maxDataUriCharacters,
    required this.maxDomNodes,
    required this.maxDomDepth,
    required this.maxCssCharacters,
    required this.maxCssRules,
    required this.maxCssMatchVisits,
    this.media,
    this.variants = const [],
    this.userStyleSheet,
    this.analyze = false,
    this.analysisOptions = const HtmlAnalysisOptions(),
    this.baseFontSize = 14,
    this.autoLinkify = true,
    this.linkDetector,
    this.mediaFeatures,
    this.documentDirection,
    this.hasFontLoader = false,
    this.baseUri,
  });

  /// The message.
  final String html;

  /// The sanitizer and the parse limits (`HtmlEmailParser`).
  final HtmlSanitizer sanitizer;

  /// See `HtmlEmailParser.maxHtmlCharacters`.
  final int maxHtmlCharacters;

  /// See `HtmlEmailParser.maxDataUriCharacters`.
  final int maxDataUriCharacters;

  /// See `HtmlEmailParser.maxDomNodes`.
  final int maxDomNodes;

  /// See `HtmlEmailParser.maxDomDepth`.
  final int maxDomDepth;

  /// See `HtmlEmailParser.maxCssCharacters`.
  final int maxCssCharacters;

  /// See `HtmlEmailParser.maxCssRules`.
  final int maxCssRules;

  /// The selector budget of each cascade pass.
  final int maxCssMatchVisits;

  /// The host's media environment at the hinted width; null without hints
  /// (no cascade prewarm).
  final CssMediaEnvironment? media;

  /// The cascades to prewarm.
  final List<CascadeVariant> variants;

  /// The host's user style sheet.
  final String? userStyleSheet;

  /// Whether to analyse the message (`analyzeParsedEmail`) in the job.
  final bool analyze;

  /// The analysis options.
  final HtmlAnalysisOptions analysisOptions;

  /// Analysis inputs of the config (see `analyzeHtmlEmail`).
  final double baseFontSize;

  /// See [baseFontSize].
  final bool autoLinkify;

  /// See [baseFontSize].
  final HtmlLinkDetector? linkDetector;

  /// See [baseFontSize].
  final HtmlMediaFeatures? mediaFeatures;

  /// See [baseFontSize].
  final TextDirection? documentDirection;

  /// Whether the host opts into fonts, for analysis warnings only.
  final bool hasFontLoader;

  /// See [baseFontSize].
  final Uri? baseUri;

  /// The parser of this request, as `HtmlEmailParser.fromConfig` makes it.
  HtmlEmailParser get parser => HtmlEmailParser.fromConfig(_parseConfig);

  HtmlRenderConfig get _parseConfig => HtmlRenderConfig(
    sanitizer: sanitizer,
    maxHtmlCharacters: maxHtmlCharacters,
    maxDataUriCharacters: maxDataUriCharacters,
    maxDomNodes: maxDomNodes,
    maxDomDepth: maxDomDepth,
    maxCssCharacters: maxCssCharacters,
    maxCssRules: maxCssRules,
    maxCssMatchVisits: maxCssMatchVisits,
    baseFontSize: baseFontSize,
    autoLinkify: autoLinkify,
    linkDetector: linkDetector,
    mediaFeatures: mediaFeatures,
    documentDirection: documentDirection,
    fontLoader: hasFontLoader ? (_) async => null : null,
    baseUri: baseUri,
  );
}

/// The result of a preparation job, as it crosses the isolate boundary.
@internal
sealed class PreparationOutcome {
  const PreparationOutcome();
}

/// The message was prepared.
@internal
final class PreparationSuccess extends PreparationOutcome {
  /// Creates the outcome.
  const PreparationSuccess({
    required this.email,
    required this.cascades,
    required this.parseMicros,
    required this.cascadeMicros,
    required this.elements,
    this.analysis,
  });

  /// The parsed message, its lazy facts computed.
  final ParsedEmail email;

  /// The complete cascades computed for the hints.
  final List<CascadeSnapshotData> cascades;

  /// Time spent parsing.
  final int parseMicros;

  /// Time spent in the cascade passes.
  final int cascadeMicros;

  /// Elements of the document (the root element and the body's subtree).
  final int elements;

  /// The message analysis, when requested.
  final HtmlEmailAnalysis? analysis;
}

/// A content limit rejected the message.
@internal
final class PreparationLimit extends PreparationOutcome {
  /// Creates the outcome.
  const PreparationLimit(this.exception);

  /// The limit.
  final HtmlContentLimitException exception;
}

/// The job failed.
@internal
final class PreparationFailure extends PreparationOutcome {
  /// Creates the outcome.
  const PreparationFailure(this.error, this.plainText, this.stackTrace);

  /// The error (a `RemoteError` when the original cannot be sent).
  final Object error;

  /// The message's plain text, for the fallback.
  final String plainText;

  /// The error's stack trace.
  final String? stackTrace;
}

/// The job was cancelled.
@internal
final class PreparationCancelled extends PreparationOutcome {
  /// Creates the outcome.
  const PreparationCancelled();
}

/// The worker prepared the message but could not send the result back:
/// the job runs again on the calling isolate.
@internal
final class PreparationUntransferable extends PreparationOutcome {
  /// Creates the outcome.
  const PreparationUntransferable();
}

/// Computes the lazy facts of [email] the build reads, so they arrive
/// computed.
void _computeLazyFacts(ParsedEmail email, CssMediaEnvironment? media) {
  email.usesViewportHeightUnits;
  final stylesheet = email.stylesheet;
  stylesheet.dependsOnPositionOrContent;
  stylesheet.mediaQueries;
  stylesheet.mediaDependencies;
  // Builds the rule index (for the hinted environment, if any).
  stylesheet.declarationsIn(
    email.root,
    media ?? const CssMediaEnvironment(width: 600),
  );
}

int _elementCount(ParsedEmail email) => cascadeElementsOf(email).length;

HtmlEmailAnalysis? _analysisOf(ParsedEmail email, PreparationRequest r) =>
    r.analyze
    ? analyzeParsedEmail(
        email,
        config: r._parseConfig,
        options: r.analysisOptions,
      )
    : null;

CascadePrewarm? _prewarmOf(ParsedEmail email, PreparationRequest r) {
  final media = r.media;
  if (media == null || r.variants.isEmpty) return null;
  return CascadePrewarm(
    email,
    media: media,
    variants: r.variants,
    maxVisits: r.maxCssMatchVisits,
    userStyleSheet: r.userStyleSheet,
    maxCssCharacters: r.maxCssCharacters,
    maxCssRules: r.maxCssRules,
  );
}

/// Runs [request] synchronously: parse (with the limits and the
/// sanitizer), lazy facts, cascade passes and analysis.
@internal
PreparationSuccess runPreparation(PreparationRequest request) {
  final watch = Stopwatch()..start();
  final email = developer.Timeline.timeSync(
    'parse',
    () => request.parser.parse(request.html),
  );
  final parseMicros = watch.elapsedMicroseconds;
  _computeLazyFacts(email, request.media);
  watch
    ..reset()
    ..start();
  final prewarm = _prewarmOf(email, request);
  final cascades = prewarm == null
      ? const <CascadeSnapshotData>[]
      : developer.Timeline.timeSync('cascade', prewarm.run);
  final cascadeMicros = watch.elapsedMicroseconds;
  return PreparationSuccess(
    email: email,
    cascades: cascades,
    parseMicros: parseMicros,
    cascadeMicros: cascadeMicros,
    elements: prewarm?.elements.length ?? _elementCount(email),
    analysis: _analysisOf(email, request),
  );
}

/// [runPreparation] that turns every exception into an outcome.
@internal
PreparationOutcome runPreparationGuarded(PreparationRequest request) {
  try {
    return runPreparation(request);
  } on HtmlContentLimitException catch (exception) {
    return PreparationLimit(exception);
  } catch (error, stack) {
    return PreparationFailure(
      error,
      plainTextOfFailedSource(
        request.html,
        maxCharacters: request.maxHtmlCharacters,
      ),
      stack.toString(),
    );
  }
}

/// Thrown by a checkpoint to stop a job running on the calling isolate.
class _Stop implements Exception {
  const _Stop(this.outcome);
  final PreparationOutcome outcome;
}

/// Runs [request] on the calling isolate in phases separated by
/// [checkpoint], which yields to the event loop and stops the job (by
/// throwing) when it was cancelled or ran out of time: parse (one HTML5
/// parse cannot be interrupted), lazy facts, then each cascade pass in
/// slices of [CascadePrewarm.sliceSize] elements, then the analysis.
@internal
Future<PreparationOutcome> runPreparationPhased(
  PreparationRequest request,
  Future<void> Function() checkpoint,
) async {
  try {
    await checkpoint();
    final watch = Stopwatch()..start();
    final email = developer.Timeline.timeSync(
      'parse',
      () => request.parser.parse(request.html),
    );
    final parseMicros = watch.elapsedMicroseconds;
    await checkpoint();
    _computeLazyFacts(email, request.media);
    await checkpoint();
    final prewarm = _prewarmOf(email, request);
    watch
      ..reset()
      ..start();
    var cascades = const <CascadeSnapshotData>[];
    if (prewarm != null) {
      final task = developer.TimelineTask()..start('cascade');
      try {
        cascades = await prewarm.runSliced(checkpoint);
      } finally {
        task.finish();
      }
    }
    final cascadeMicros = watch.elapsedMicroseconds;
    await checkpoint();
    final analysis = _analysisOf(email, request);
    return PreparationSuccess(
      email: email,
      cascades: cascades,
      parseMicros: parseMicros,
      cascadeMicros: cascadeMicros,
      elements: prewarm?.elements.length ?? _elementCount(email),
      analysis: analysis,
    );
  } on _Stop catch (stop) {
    return stop.outcome;
  } on HtmlContentLimitException catch (exception) {
    return PreparationLimit(exception);
  } catch (error, stack) {
    return PreparationFailure(
      error,
      plainTextOfFailedSource(
        request.html,
        maxCharacters: request.maxHtmlCharacters,
      ),
      stack.toString(),
    );
  }
}

/// The result of a job with its timing, as the scheduler reports it.
@internal
typedef PreparationReport = ({
  PreparationOutcome outcome,
  Duration queued,
  bool backgroundIsolate,
});

/// One job of the [PreparationScheduler].
@internal
final class PreparationJob {
  PreparationJob._(this.request, this.timeout);

  /// The work.
  final PreparationRequest request;

  /// The deadline, counted from the start of the job.
  final Duration? timeout;

  final _queued = Stopwatch()..start();
  final _completer = Completer<PreparationReport>();
  Stopwatch? _running;
  Timer? _timer;
  PreparationIsolate? _worker;
  bool _background = false;
  bool _slotHeld = false;

  /// Whether the job finished (successfully or not).
  bool get isFinished => _completer.isCompleted;

  /// The job's report.
  Future<PreparationReport> get future => _completer.future;

  /// Stops the job: a queued job is dropped, a running one killed.
  void cancel() => _finish(const PreparationCancelled());

  void _expire() {
    final timeout = this.timeout!;
    _finish(
      PreparationLimit(
        HtmlContentLimitException(
          HtmlContentLimit.preparationTime,
          observed: _running?.elapsedMilliseconds ?? timeout.inMilliseconds,
          allowed: timeout.inMilliseconds,
        ),
      ),
    );
  }

  Future<void> _checkpoint() async {
    await Future<void>.delayed(Duration.zero);
    if (isFinished) throw const _Stop(PreparationCancelled());
    final timeout = this.timeout;
    final running = _running;
    if (timeout != null && running != null && running.elapsed >= timeout) {
      _expire();
      throw const _Stop(PreparationCancelled());
    }
  }

  Future<void> _run(PreparationScheduler scheduler) async {
    _queued.stop();
    _running = Stopwatch()..start();
    final timeout = this.timeout;
    if (timeout != null) _timer = Timer(timeout, _expire);
    if (preparationIsolatesSupported && !scheduler.debugForceCallingIsolate) {
      PreparationIsolate? worker;
      try {
        worker = await spawnPreparationIsolate(request);
      } catch (_) {
        // The request cannot be sent (a sanitizer holding a port, say):
        // prepare on this isolate instead.
      }
      if (worker != null) {
        if (isFinished) {
          worker.kill();
          return;
        }
        _worker = worker;
        scheduler._isolates++;
        final outcome = await worker.result;
        scheduler._isolates--;
        _worker = null;
        if (isFinished) return;
        if (outcome is! PreparationUntransferable) {
          _background = true;
          _finish(outcome);
          return;
        }
      }
    }
    if (isFinished) return;
    final outcome = await runPreparationPhased(request, _checkpoint);
    _finish(outcome);
  }

  void _finish(PreparationOutcome outcome) {
    if (isFinished) return;
    _timer?.cancel();
    _worker?.kill();
    _completer.complete((
      outcome: outcome,
      queued: _queued.elapsed,
      backgroundIsolate: _background && outcome is PreparationSuccess,
    ));
    _onFinished?.call(this);
  }

  void Function(PreparationJob job)? _onFinished;
}

/// Runs preparation jobs, at most [maxWorkers] at once in FIFO order.
@internal
final class PreparationScheduler {
  PreparationScheduler._();

  /// The scheduler of this isolate.
  static final PreparationScheduler instance = PreparationScheduler._();

  /// How many jobs run at once: one less than the processors (the UI
  /// isolate keeps one), between one and three.
  int get maxWorkers =>
      debugMaxWorkers ??
      math.max(1, math.min(3, preparationProcessorCount - 1));

  /// Overrides [maxWorkers] in tests.
  @visibleForTesting
  int? debugMaxWorkers;

  /// Runs every job on the calling isolate, as on the web.
  @visibleForTesting
  bool debugForceCallingIsolate = false;

  final _queue = Queue<PreparationJob>();
  int _active = 0;
  int _isolates = 0;
  int _peak = 0;

  /// Jobs running now.
  @visibleForTesting
  int get debugActiveJobs => _active;

  /// The most jobs that ran at once since [debugResetPeak].
  @visibleForTesting
  int get debugPeakActiveJobs => _peak;

  /// Jobs waiting for a worker.
  @visibleForTesting
  int get debugQueuedJobs => _queue.length;

  /// Background isolates alive now.
  @visibleForTesting
  int get debugRunningIsolates => _isolates;

  /// Resets [debugPeakActiveJobs].
  @visibleForTesting
  void debugResetPeak() => _peak = _active;

  /// Queues [request] and returns its job.
  PreparationJob submit(PreparationRequest request, {Duration? timeout}) {
    final job = PreparationJob._(request, timeout).._onFinished = _finished;
    _queue.add(job);
    _pump();
    return job;
  }

  void _finished(PreparationJob job) {
    if (job._slotHeld) {
      job._slotHeld = false;
      _active--;
    } else {
      _queue.remove(job);
    }
    _pump();
  }

  void _pump() {
    while (_active < maxWorkers && _queue.isNotEmpty) {
      final job = _queue.removeFirst();
      if (job.isFinished) continue;
      job._slotHeld = true;
      _active++;
      if (_active > _peak) _peak = _active;
      unawaited(job._run(this));
    }
  }
}
