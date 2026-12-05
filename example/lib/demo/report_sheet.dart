import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';

import 'demo_display.dart';
import 'interaction_sheets.dart';

Future<void> showRenderReport(
  BuildContext context,
  ValueNotifier<HtmlRenderReport?> reports,
  ValueNotifier<HtmlImageReport> imageReports,
) => showDemoSheet(
  context,
  'Render report',
  (_) => [
    ValueListenableBuilder(
      valueListenable: reports,
      builder: (context, report, child) {
        if (report == null) return const Text('Waiting for the first layout');
        final timings = report.timings;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Outcome ${report.outcome.name}'),
            Text('Nodes ${report.nodeCount}'),
            if (report.contentSize case final size?)
              Text('Content ${size.width.round()} × ${size.height.round()}'),
            if (report.layoutWidth case final width?)
              Text('Layout width ${width.round()}'),
            if (report.naturalWidth case final width?)
              Text('Natural width ${width.round()}'),
            Text('Fit scale ${report.fitScale.toStringAsFixed(2)}'),
            Text(
              'Parse ${timings.parse.inMilliseconds} ms • Build ${timings.build.inMilliseconds} ms • Layout ${timings.layout.inMilliseconds} ms',
            ),
            if (report.limitsApplied.isNotEmpty)
              Text(
                'Limits ${report.limitsApplied.map((limit) => limit.name).join(', ')}',
              ),
            if (report.limitException case final limit?) Text('$limit'),
            if (report.colorDecision case final decision?) ...[
              Text(
                'Colour ${decision.treatment.name} • ${decision.reason.name}',
              ),
              Text(
                'Author dark styles ${decision.authorSupportsDark ? 'Yes' : 'No'}',
              ),
              Text(
                'Canvas #${decision.canvasColor.toARGB32().toRadixString(16).padLeft(8, '0')}',
              ),
            ],
          ],
        );
      },
    ),
    const Divider(),
    ValueListenableBuilder(
      valueListenable: imageReports,
      builder: (context, images, child) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Loaded images ${images.loadedImages}'),
          Text('Pending images ${images.pendingImages}'),
          Text('Failed images ${images.failedImages}'),
          Text('Blocked images ${images.blockedImages}'),
          Text('Blocked backgrounds ${images.blockedBackgrounds}'),
          Text('Blocked trackers ${images.blockedTrackers}'),
          if (images.blockedHosts.isNotEmpty)
            Text(
              'Blocked hosts ${isolatedText(images.blockedHosts.join(', '))}',
            ),
          Text('Missing attachments ${images.missingAttachments.length}'),
          if (images.missingAttachments.isNotEmpty)
            Text(isolatedText(images.missingAttachments.join(', '))),
          Text('Decoded bytes ${formatBytes(images.decodedBytes)}'),
        ],
      ),
    ),
  ],
);
