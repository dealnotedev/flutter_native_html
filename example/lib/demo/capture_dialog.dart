import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';

Future<void> captureMessage(
  BuildContext context,
  HtmlEmailController controller,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final ratio = MediaQuery.devicePixelRatioOf(context);
  final tiles = await controller.captureImages(pixelRatio: ratio);
  if (!context.mounted) {
    for (final tile in tiles) {
      tile.dispose();
    }
    return;
  }
  if (tiles.isEmpty) {
    messenger.showSnackBar(
      const SnackBar(content: Text('No image tiles to show')),
    );
    return;
  }
  await showDialog<void>(
    context: context,
    builder: (context) => _CaptureDialog(tiles: tiles),
  );
}

class _CaptureDialog extends StatefulWidget {
  const _CaptureDialog({required this.tiles});
  final List<ui.Image> tiles;

  @override
  State<_CaptureDialog> createState() => _CaptureDialogState();
}

class _CaptureDialogState extends State<_CaptureDialog> {
  @override
  void dispose() {
    for (final tile in widget.tiles) {
      tile.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Captured images'),
    content: SizedBox(
      width: 480,
      child: ListView.builder(
        shrinkWrap: true,
        itemCount: widget.tiles.length,
        itemBuilder: (context, index) {
          final tile = widget.tiles[index];
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Tile ${index + 1} • ${tile.width} × ${tile.height} px'),
              RawImage(image: tile, fit: BoxFit.contain),
            ],
          );
        },
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Close'),
      ),
    ],
  );
}
