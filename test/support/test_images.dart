import 'dart:ui' as ui;

const kOnePixelPng =
    'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA'
    '60e6kgAAAABJRU5ErkJggg==';

Future<ui.Image> solidImage(
  ui.Color color, {
  int width = 40,
  int height = 20,
}) async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  canvas.drawRect(
    ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    ui.Paint()..color = color,
  );
  final picture = recorder.endRecording();
  try {
    return await picture.toImage(width, height);
  } finally {
    picture.dispose();
  }
}

const kEncodedPixelPng =
    'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQ'
    'VR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==';

const kEncodedPixelPngbf780 =
    'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQ'
    'VR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==';

const kBlack12By12Png =
    'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAwAAAAMCAYAAABWdVznAAAAAXNSR'
    '0IArs4c6QAAAARnQU1BAACxjwv8YQUAAAAJcEhZcwAADsMAAA7DAcdvqGQAAAAsSURBVChTlcix'
    'DQAgAASh339pHYDEiwUN23Y+EYUoRCEKUYhCFKIQhSjE0wXvUY9xLTP9qwAAAABJRU5ErkJggg='
    '=';

const kEncodedPixelPnged357 =
    'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQ'
    'VR42mNk+M/wHwAF/gL+XQwAAAAASUVORK5CYII=';

const kEncoded4By2Png =
    'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAQAAAACCAYAAABytg0kAAAAEklEQ'
    'VR42mNk+M9Qz0BkYBxVSFQFAJ3rA/2gC1ABAAAAAElFTkSuQmCC';

const kGreenPixelPng =
    'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQ'
    'VR42mNk+M/wHwAF/gL+XwL7WQAAAABJRU5ErkJggg==';

const kEncodedPixelPng623be =
    'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC0lEQVR42mP8/x8'
    'AAusB9Y9Zl1sAAAAASUVORK5CYII=';

const kEncoded2By1Png =
    'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAIAAAABCAYAAAD0In+KAAAAFElEQ'
    'VR42mNk+M/wn4GBgYGJAQoAHgQCAf2h6QAAAABJRU5ErkJggg==';
