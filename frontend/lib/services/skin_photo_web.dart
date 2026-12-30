import 'dart:async';
import 'dart:js_interop';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import 'skin_photo.dart' show hasValidStaticImageStructure;

Future<Uint8List?> _canvasToJpeg(
  web.HTMLCanvasElement canvas,
  double quality,
) {
  final done = Completer<Uint8List?>();
  canvas.toBlob(
    ((web.Blob? blob) {
      if (blob == null) {
        if (!done.isCompleted) done.complete(null);
        return;
      }
      blob.arrayBuffer().toDart.then(
        (buf) {
          if (!done.isCompleted) done.complete(buf.toDart.asUint8List());
        },
        onError: (_) {
          if (!done.isCompleted) done.complete(null);
        },
      );
    }).toJS,
    'image/jpeg',
    quality.toJS,
  );
  return done.future;
}

Future<Uint8List> decodeAndNormalizeWebImage(
  Uint8List data, {
  required String mimeType,
  required int maxDimension,
  required int maxBytes,
  required bool isHeic,
  required String invalidMessage,
  required String heicMessage,
  required String tooLargeMessage,
}) async {
  if (!hasValidStaticImageStructure(data, mimeType)) {
    throw FormatException(invalidMessage);
  }
  final blob = web.Blob(
    [data.toJS].toJS,
    web.BlobPropertyBag(type: mimeType),
  );
  final url = web.URL.createObjectURL(blob);
  final canvas = web.HTMLCanvasElement();
  try {
    final img = web.HTMLImageElement();
    final loaded = Completer<void>();
    img.onload = ((web.Event _) {
      if (!loaded.isCompleted) loaded.complete();
    }).toJS;
    img.onerror = ((web.Event _) {
      if (!loaded.isCompleted) {
        loaded.completeError(
          FormatException(isHeic ? heicMessage : invalidMessage),
        );
      }
    }).toJS;
    img.src = url;
    await loaded.future;
    final w = img.naturalWidth;
    final h = img.naturalHeight;
    if (w <= 0 || h <= 0) {
      throw FormatException(isHeic ? heicMessage : invalidMessage);
    }
    if (w * h > 16000000) {
      throw const FormatException(
        'Ảnh vượt 16 triệu điểm ảnh. Chọn ảnh nhỏ hơn nhé.',
      );
    }
    final ratio = math.min(1.0, maxDimension / math.max(w, h));
    final tw = math.max(1, (w * ratio).round());
    final th = math.max(1, (h * ratio).round());
    canvas.width = tw;
    canvas.height = th;
    final ctx = canvas.getContext('2d') as web.CanvasRenderingContext2D?;
    if (ctx == null) {
      throw FormatException(invalidMessage);
    }
    ctx.fillStyle = '#ffffff'.toJS;
    ctx.fillRect(0, 0, tw, th);
    ctx.drawImage(img, 0, 0, tw, th);

    for (final quality in const [0.90, 0.80, 0.68]) {
      final encoded = await _canvasToJpeg(canvas, quality);
      if (encoded != null && encoded.isNotEmpty && encoded.length <= maxBytes) {
        return encoded;
      }
    }
    throw FormatException(tooLargeMessage);
  } on FormatException {
    rethrow;
  } catch (_) {
    throw FormatException(isHeic ? heicMessage : invalidMessage);
  } finally {
    canvas.width = 0;
    canvas.height = 0;
    web.URL.revokeObjectURL(url);
  }
}
