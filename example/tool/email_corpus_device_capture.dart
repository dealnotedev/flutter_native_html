import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_native_html/flutter_native_html.dart';

import '../../tool/email_corpus/flutter_layout.dart';
import '../test/support/email_corpus_mime.dart';

void main() {
  try {
    const embeddedJobs = String.fromEnvironment('FNH_CORPUS_JOBS');
    final spec =
        jsonDecode(
              embeddedJobs.isNotEmpty
                  ? embeddedJobs
                  : File(
                      '${Directory.systemTemp.path}/fnh-device-jobs.json',
                    ).readAsStringSync(),
            )
            as Map<String, dynamic>;
    runApp(
      _DeviceCapture(
        jobs: (spec['jobs'] as List).cast<Map<String, dynamic>>(),
        messages: (spec['messages'] as Map).cast<String, String>(),
      ),
    );
  } catch (error) {
    debugPrint('FNH_CORPUS_ERROR=$error');
  }
}

class _DeviceCapture extends StatefulWidget {
  const _DeviceCapture({required this.jobs, required this.messages});

  final List<Map<String, dynamic>> jobs;
  final Map<String, String> messages;

  @override
  State<_DeviceCapture> createState() => _DeviceCaptureState();
}

class _DeviceCaptureState extends State<_DeviceCapture> {
  ({double width, GlobalKey boundary, Widget view})? _current;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_captureAll());
    });
  }

  Future<void> _captureAll() async {
    try {
      final pixelRatio = View.of(context).devicePixelRatio;
      final results = <Map<String, dynamic>>[];
      for (final job in widget.jobs) {
        results.add(await _captureJob(job, pixelRatio));
      }
      final output = File(
        '${Directory.systemTemp.path}/fnh-device-corpus.json',
      );
      final pending = File('${output.path}.tmp');
      await pending.writeAsString(jsonEncode(results), flush: true);
      await pending.rename(output.path);
      debugPrint('FNH_CORPUS_DUMP=${output.path}');
    } catch (error) {
      debugPrint('FNH_CORPUS_ERROR=$error');
    }
  }

  Future<Map<String, dynamic>> _captureJob(
    Map<String, dynamic> job,
    double pixelRatio,
  ) async {
    final id = job['id'] as String;
    final width = (job['width'] as num).toDouble();
    final errors = <String>[];
    final capture = {'mime': true, 'complete': false, 'png': false};
    final result = <String, dynamic>{
      'id': id,
      'key': job['key'],
      'width': width,
      'platform': Platform.operatingSystem,
      'platformVersion': Platform.operatingSystemVersion,
      'devicePixelRatio': pixelRatio,
      'capture': capture,
      'errors': errors,
    };
    final previousOnError = FlutterError.onError;
    FlutterError.onError = (details) {
      if (errors.length < 50) {
        errors.add(details.exceptionAsString().split('\n').first);
      }
    };
    try {
      var imageReport = HtmlImageReport.empty;
      final message = prepareCorpusMime(
        base64Decode(widget.messages[id]!),
        HtmlRenderConfig(
          brightness: Brightness.light,
          colorMode: HtmlEmailColorMode.original,
          baseFontSize: 16,
          defaultFontFamily: 'Times New Roman',
          defaultTableCellSpacing: 2,
          enableTextSelection: false,
          mediaFeatures: const HtmlMediaFeatures(viewportHeight: 900),
          onImageReport: (report) => imageReport = report,
        ),
        width,
      );
      final boundary = GlobalKey();
      setState(() {
        _current = (width: width, boundary: boundary, view: message.view);
      });
      await WidgetsBinding.instance.endOfFrame;
      final root = boundary.currentContext?.findRenderObject();
      if (root is! RenderRepaintBoundary || !root.hasSize) {
        throw StateError('Capture view did not lay out');
      }
      if (root.size.width != width) {
        throw StateError('Expected width $width, measured ${root.size.width}');
      }
      final timeout = Stopwatch()..start();
      int pending() => imageReport.pendingImages + pendingFlutterImages(root);
      while (pending() > 0 && timeout.elapsed < const Duration(seconds: 5)) {
        await Future<void>.delayed(const Duration(milliseconds: 40));
        await WidgetsBinding.instance.endOfFrame;
      }
      result
        ..addAll(dumpFlutterLayout(root))
        ..['links'] = message.links
        ..['attachments'] = message.attachments
        ..['pendingImages'] = pending()
        ..['failedImages'] = imageReport.failedImages;
      capture['complete'] = pending() == 0 && errors.isEmpty;
    } catch (error) {
      errors.add(error.toString());
    } finally {
      FlutterError.onError = previousOnError;
    }
    return result;
  }

  @override
  Widget build(BuildContext context) {
    final current = _current;
    return MaterialApp(
      theme: ThemeData.light(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.noScaling,
          boldText: false,
          highContrast: false,
        ),
        child: child!,
      ),
      home: ColoredBox(
        color: Colors.white,
        child: current == null
            ? const SizedBox.expand()
            : OverflowBox(
                alignment: Alignment.topLeft,
                minWidth: current.width,
                maxWidth: current.width,
                child: SingleChildScrollView(
                  clipBehavior: Clip.none,
                  child: RepaintBoundary(
                    key: current.boundary,
                    child: current.view,
                  ),
                ),
              ),
      ),
    );
  }
}
