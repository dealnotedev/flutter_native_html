/// Collects what `HtmlRenderConfig.onRenderReport` reports, and delivers
/// the report after the frame. Internal to the package.
///
/// The view creates a [RenderReportRecorder] only while a callback is set,
/// so a view without one records and allocates nothing.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart' show Size;
import 'package:flutter/scheduler.dart';

import '../../analysis/html_render_report.dart';
import '../../config/html_color_transform.dart';
import '../../config/html_image_report.dart';
import '../../parsing/html_content_limit.dart';
import '../../parsing/html_document_facts.dart';

/// What one message build found out. Internal to the package.
@internal
final class RenderDiagnostics {
  /// Diagnostics of a build whose message took [parse] to parse.
  RenderDiagnostics({this.parse = Duration.zero});

  /// The parse time of the message.
  final Duration parse;

  /// The build time (cascade and tree, retry included).
  Duration build = Duration.zero;

  /// The first layout of the build; null until it ran.
  Duration? layout;

  /// The outcome.
  HtmlRenderOutcome outcome = HtmlRenderOutcome.rendered;

  /// The limits that changed the build.
  final Set<HtmlContentLimit> limits = {};

  /// The rejection or the selector-budget exception.
  HtmlContentLimitException? limitException;

  /// The exception of a failed build.
  Object? error;

  /// The colour decision of the build.
  HtmlEmailColorDecision? colorDecision;

  /// The stylesheet facts of the message.
  List<HtmlUnsupportedFeature> unsupportedFeatures = const [];

  /// The node count of the message.
  int nodeCount = 0;

  /// The number of planned chunks for a sliver.
  int? chunkCount;

  /// The reason the sliver renders the entire message at once.
  HtmlSingleChunkReason? singleChunkReason;

  /// The fit-to-width scale of the last layout.
  double fitScale = 1;

  /// The width the content needs, under fit-to-width or horizontal scroll.
  double? naturalWidth;

  /// Records a layout of the fit-to-width box.
  void fit(double scale, double natural) {
    fitScale = scale;
    naturalWidth = natural;
  }

  /// The report of this build, laid out at [contentSize] and
  /// [layoutWidth], with the view's current [images].
  HtmlRenderReport report({
    Size? contentSize,
    double? layoutWidth,
    HtmlImageReport? images,
  }) {
    final rendered = outcome == HtmlRenderOutcome.rendered;
    return HtmlRenderReport(
      outcome: outcome,
      contentSize: rendered ? contentSize : null,
      layoutWidth: rendered ? layoutWidth : null,
      fitScale: rendered ? fitScale : 1,
      naturalWidth: rendered ? naturalWidth : null,
      limitsApplied: Set.unmodifiable(limits),
      limitException: limitException,
      error: error,
      unsupportedFeatures: unsupportedFeatures,
      nodeCount: nodeCount,
      colorDecision: rendered ? colorDecision : null,
      images: rendered ? images : null,
      chunkCount: rendered ? chunkCount : null,
      singleChunkReason: rendered ? singleChunkReason : null,
      timings: HtmlRenderTimings(
        parse: parse,
        build: build,
        layout: layout ?? Duration.zero,
      ),
    );
  }
}

/// Turns builds and layouts into deduplicated, post-frame reports.
/// Internal to the package.
@internal
final class RenderReportRecorder {
  /// A recorder that hands each report to [deliver]. [images] reads the
  /// view's current image report when a report is made.
  RenderReportRecorder(this.deliver, {this.images});

  /// Delivers a report (the view calls the host's current callback).
  final void Function(HtmlRenderReport report) deliver;

  /// The view's current image report (`HtmlRenderReport.images`).
  final HtmlImageReport Function()? images;

  /// The parse time of the current message.
  Duration parseTime = Duration.zero;

  RenderDiagnostics? _build;
  bool _buildLaidOut = true;
  Size? _size;
  double? _width;
  HtmlRenderReport? _last;
  bool _force = true;
  bool _scheduled = false;
  bool _disposed = false;

  /// A new message: its first report is delivered even when it equals the
  /// last one.
  void newMessage() {
    _force = true;
    parseTime = Duration.zero;
  }

  /// Starts recording a build.
  RenderDiagnostics startBuild() => RenderDiagnostics(parse: parseTime);

  /// The build [diagnostics] produced the message on screen; it is reported
  /// after its first layout.
  void finishBuild(RenderDiagnostics diagnostics) {
    _build = diagnostics;
    _buildLaidOut = false;
  }

  /// A message that could not be built (rejected or failed before any
  /// layout): reported after this frame.
  void failed(RenderDiagnostics diagnostics) {
    _build = diagnostics;
    _buildLaidOut = true;
    _size = null;
    _width = null;
    _schedule();
  }

  /// The message was laid out at [contentSize] for [width] in [elapsed].
  void laidOut(Size contentSize, double width, Duration elapsed) {
    final build = _build;
    if (build == null) return;
    if (!_buildLaidOut) {
      _buildLaidOut = true;
      build.layout ??= elapsed;
      _size = contentSize;
      _width = width;
      _schedule();
      return;
    }
    final size = _size;
    if (size == null ||
        (size.width - contentSize.width).abs() >= 0.5 ||
        (size.height - contentSize.height).abs() >= 0.5 ||
        width != _width) {
      _size = contentSize;
      _width = width;
      _schedule();
    }
  }

  /// Stops delivering.
  void dispose() => _disposed = true;

  void _schedule() {
    if (_scheduled || _disposed) return;
    _scheduled = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (_disposed) return;
      final build = _build;
      if (build == null) return;
      final report = build.report(
        contentSize: _size,
        layoutWidth: _width,
        images: images?.call(),
      );
      if (!_force && report == _last) return;
      _force = false;
      _last = report;
      deliver(report);
    });
  }
}
