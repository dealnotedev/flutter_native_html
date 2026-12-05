// Flutter side of the browser-parity harness. Generated shard tests call
// [runShard] with a JSON spec written by run_flutter.mjs. Each job renders one
// email at one width and writes a layout dump (words, images, errors) and a
// PNG next to the Chrome capture of the same job.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

import 'flutter_layout.dart';

typedef PrepareCorpusMime =
    CorpusMimeCapture Function(
      Uint8List bytes,
      HtmlRenderConfig config,
      double width,
    );

void runShard(String specPath, {PrepareCorpusMime? prepareMime}) {
  final spec =
      jsonDecode(File(specPath).readAsStringSync()) as Map<String, dynamic>;
  final outDir = spec['outDir'] as String;
  final assetsDir = spec['assetsDir'] as String;
  final assetFile = File('$assetsDir/index.json');
  final assetIndex = assetFile.existsSync()
      ? (jsonDecode(assetFile.readAsStringSync()) as Map)
            .cast<String, dynamic>()
      : <String, dynamic>{};
  final jobs = (spec['jobs'] as List).cast<Map<String, dynamic>>();
  final cfg = (spec['config'] as Map).cast<String, dynamic>();
  final writePng = spec['png'] as bool? ?? true;

  setUpAll(() async {
    for (final font in (spec['fonts'] as List).cast<Map<String, dynamic>>()) {
      final loader = FontLoader(font['name'] as String);
      for (final file in (font['files'] as List).cast<String>()) {
        loader.addFont(
          Future.value(ByteData.sublistView(File(file).readAsBytesSync())),
        );
      }
      await loader.load();
    }
  });

  for (final job in jobs) {
    testWidgets(
      job['key'] as String,
      (tester) => _captureJob(
        tester,
        job,
        cfg,
        outDir,
        assetsDir,
        assetIndex,
        writePng: writePng,
        prepareMime: prepareMime,
      ),
      timeout: const Timeout(Duration(seconds: 120)),
      variant: TargetPlatformVariant.only(TargetPlatform.windows),
    );
  }
}

class _HarnessImages extends HtmlImageResolver {
  _HarnessImages(this.assetsDir, this.index);

  final String assetsDir;
  final Map<String, dynamic> index;
  final providers = <String, MemoryImage>{};
  final missing = <String>{};
  final backgrounds = <HtmlImageRequest>{};
  static const _inline = DefaultHtmlImageResolver();

  @override
  HtmlImageResolution resolveRequest(HtmlImageRequest request) {
    final resolution = resolve(request.src, request.attributes);
    if (request.kind == HtmlImageKind.background && resolution.hasImage) {
      backgrounds.add(request);
    }
    return resolution;
  }

  @override
  HtmlImageResolution resolve(String src, Map<String, String> attributes) {
    var url = src.trim();
    if (url.startsWith('//')) url = 'https:$url';
    if (!url.startsWith('http://') && !url.startsWith('https://')) {
      return _inline.resolve(src, attributes);
    }
    final provider = providerFor(url);
    if (provider == null) {
      missing.add(url);
      return const HtmlImageResolution.unavailable();
    }
    return HtmlImageResolution.image(provider);
  }

  MemoryImage? providerFor(String url) {
    final existing = providers[url];
    if (existing != null) return existing;
    final entry = index[url] as Map<String, dynamic>?;
    final file = entry?['file'] as String?;
    if (file == null) return null;
    final provider = MemoryImage(File('$assetsDir/$file').readAsBytesSync());
    providers[url] = provider;
    return provider;
  }
}

/// Decodes [providers] for real (outside fake async) so widgets resolve them
/// synchronously from the image cache. Returns the decoded images by url; the
/// completers stay alive (see [handles]) so the cache cannot evict them.
Future<Map<String, ui.Image>> _decode(
  Map<String, MemoryImage> providers,
  List<ImageStreamCompleterHandle> handles,
) async {
  final decoded = <String, ui.Image>{};
  await Future.wait([
    for (final MapEntry(key: url, value: provider) in providers.entries)
      () async {
        final completer = Completer<void>();
        final stream = provider.resolve(ImageConfiguration.empty);
        late final ImageStreamListener listener;
        listener = ImageStreamListener(
          (info, _) {
            decoded[url] = info.image.clone();
            info.dispose();
            if (!completer.isCompleted) completer.complete();
          },
          onError: (_, _) {
            if (!completer.isCompleted) completer.complete();
          },
        );
        stream.addListener(listener);
        final handle = stream.completer?.keepAlive();
        if (handle != null) handles.add(handle);
        await completer.future.timeout(
          const Duration(seconds: 10),
          onTimeout: () {},
        );
        stream.removeListener(listener);
      }(),
  ]);
  return decoded;
}

Future<void> _captureJob(
  WidgetTester tester,
  Map<String, dynamic> job,
  Map<String, dynamic> cfg,
  String outDir,
  String assetsDir,
  Map<String, dynamic> assetIndex, {
  required bool writePng,
  required PrepareCorpusMime? prepareMime,
}) async {
  final width = (job['width'] as num).toDouble();
  final key = job['key'] as String;
  final emlPath = job['eml'] as String?;
  final images = _HarnessImages(assetsDir, assetIndex);
  if (emlPath == null) {
    for (final url in (job['images'] as List).cast<String>()) {
      images.providerFor(url);
    }
  }
  final errors = <String>[];
  final previousOnError = FlutterError.onError;
  FlutterError.onError = (details) {
    final text = details.exceptionAsString().split('\n').first;
    if (errors.length < 50) errors.add(text);
  };
  tester.view.physicalSize = Size(width, 1200);
  tester.view.devicePixelRatio = 1;
  final result = <String, dynamic>{'id': job['id'], 'width': width};
  final capture = <String, dynamic>{
    'key': job['cacheKey'],
    'settingsKey': job['settingsKey'],
    'sourceHash': job['sourceHash'],
    'complete': false,
    'png': false,
    if (job['eml'] != null) 'mime': true,
  };
  result['capture'] = capture;
  final handles = <ImageStreamCompleterHandle>[];
  var decoded = <String, ui.Image>{};
  try {
    PaintingBinding.instance.imageCache
      ..maximumSize = 100000
      ..maximumSizeBytes = 4 << 30;
    decoded =
        await tester.runAsync(() => _decode(images.providers, handles)) ?? {};
    final boundary = GlobalKey();
    final config = HtmlRenderConfig(
      imageResolver: images,
      // Layout runs compare the light presentation; dark runs pass
      // `--color-mode auto|dark --brightness dark` (an app in dark theme).
      colorMode: HtmlEmailColorMode.values.byName(
        cfg['colorMode'] as String? ?? 'original',
      ),
      brightness: cfg['brightness'] == 'dark'
          ? Brightness.dark
          : Brightness.light,
      enableTextSelection: cfg['packageDefaults'] == true,
      fitToWidth: cfg['fitToWidth'] == true,
      baseFontSize: (cfg['baseFontSize'] as num).toDouble(),
      defaultTableCellSpacing: (cfg['defaultTableCellSpacing'] as num)
          .toDouble(),
      defaultFontFamily: cfg['defaultFontFamily'] as String?,
    );
    final textScale = (cfg['textScale'] as num?)?.toDouble() ?? 1.0;
    final Widget view;
    if (emlPath == null) {
      view = HtmlEmailView(
        html: File(job['file'] as String).readAsStringSync(),
        config: config,
      );
    } else {
      if (prepareMime == null) {
        throw StateError('A MIME capture requires a MIME adapter');
      }
      final message = prepareMime(
        File(emlPath).readAsBytesSync(),
        config,
        width,
      );
      view = message.view;
      result['links'] = message.links;
      result['attachments'] = message.attachments;
    }
    final watch = Stopwatch()..start();
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        // `--text-scale 1.5`: the phone's accessibility font size.
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Material(
          color: const Color(0xffffffff),
          child: SingleChildScrollView(
            child: RepaintBoundary(
              key: boundary,
              child: SizedBox(width: width, child: view),
            ),
          ),
        ),
      ),
    );
    result['ms'] = watch.elapsedMilliseconds;
    // Images the resolver met only during build (URL spelling differences).
    final late = Map.of(images.providers)
      ..removeWhere((url, _) => decoded.containsKey(url));
    if (late.isNotEmpty) {
      decoded = {
        ...decoded,
        ...?await tester.runAsync(() => _decode(late, handles)),
      };
      await tester.pump();
    }
    await tester.pump();
    final root =
        boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    // Wait until every <img> has pixels (data: URIs decode only now; a
    // decoded image may also need a frame to reach its RenderImage).
    for (var i = 0; i < 40 && pendingFlutterImages(root) > 0; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
    }
    result['pendingImages'] = pendingFlutterImages(root);
    result.addAll(
      dumpFlutterLayout(
        root,
        backgrounds: images.backgrounds,
        decoded: decoded,
      ),
    );
    result['missingImages'] = images.missing.toList();
    final size = root.size;
    if (writePng && size.height <= 16000 && size.height > 0) {
      final saved = await tester.runAsync(() async {
        final image = await root.toImage();
        try {
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          File(
            '$outDir/$key.png',
          ).writeAsBytesSync(bytes!.buffer.asUint8List());
          return true;
        } finally {
          image.dispose();
        }
      });
      if (saved != true) throw StateError('PNG capture did not complete');
      capture['png'] = true;
    }
    capture['complete'] = true;
  } catch (error, stack) {
    errors.add(
      'harness: $error ${stack.toString().split('\n').take(3).join(' | ')}',
    );
  } finally {
    for (final image in decoded.values) {
      image.dispose();
    }
    for (final handle in handles) {
      handle.dispose();
    }
    FlutterError.onError = previousOnError;
    result['errors'] = errors;
    var nonFinite = 0;
    Object? finite(Object? value) => switch (value) {
      double v when !v.isFinite => () {
        nonFinite++;
        return null;
      }(),
      Map m => m.map((k, v) => MapEntry(k, finite(v))),
      List l => l.map(finite).toList(),
      _ => value,
    };
    final encodable = finite(result) as Map;
    if (nonFinite > 0) {
      (encodable['errors'] as List).add(
        'non-finite geometry: $nonFinite values',
      );
      // Words without a usable position cannot be compared.
      encodable['words'] = [
        for (final w in (encodable['words'] as List? ?? const []))
          if ((w as Map).values.every((v) => v != null)) w,
      ];
    }
    File('$outDir/$key.json').writeAsStringSync(jsonEncode(encodable));
    await tester.pumpWidget(const SizedBox());
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  }
}
