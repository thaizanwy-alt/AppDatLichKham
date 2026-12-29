import 'dart:ui' as ui;
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'camera_cache_web.dart' if (dart.library.io) 'camera_cache.dart';

const photoLimit = 5 * 1024 * 1024;
const heicHint =
    'Thiết bị chưa đọc được HEIC/HEIF này. Hãy chọn bản JPEG hoặc chụp lại ở chế độ Tương thích nhất.';
const invalidPhoto =
    'Không đọc được ảnh. Chọn một ảnh tĩnh JPEG, PNG hoặc WebP khác nhé.';

class SkinPhotos {
  SkinPhotos([ImagePicker? source]) : picker = source ?? ImagePicker();
  final ImagePicker picker;
  Future<Uint8List?> choose(ImageSource source) async {
    final photo = await picker.pickImage(
      source: source,
      preferredCameraDevice: CameraDevice.rear,
      requestFullMetadata: false,
    );
    if (photo == null) return null;
    try {
      if (await photo.length() > photoLimit) {
        throw const FormatException('Ảnh vượt 5 MB. Chọn ảnh nhỏ hơn nhé.');
      }
      return await privatePixels(await photo.readAsBytes());
    } finally {
      if (!kIsWeb && source == ImageSource.camera) {
        await releaseCapture(photo.path);
      }
    }
  }

  // No automatic use of a lost picker response after process death.
  // A different login may now own this screen.
  Future<bool> orphaned() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return false;
    try {
      final data = await picker.retrieveLostData();
      return !data.isEmpty;
    } catch (_) {
      return false;
    }
  }
}

Future<Uint8List> privatePixels(Uint8List data) async {
  if (data.length < 12 || data.length > photoLimit) {
    throw const FormatException(invalidPhoto);
  }
  final header = String.fromCharCodes(data.take(32));
  final heic =
      header.substring(4, 8) == 'ftyp' &&
      RegExp('heic|heix|hevc|hevx|mif1|msf1').hasMatch(header);
  if (!heic &&
      !(data[0] == 255 && data[1] == 216 && data[2] == 255) &&
      !header.startsWith('\x89PNG\r\n\x1a\n') &&
      !(header.startsWith('RIFF') && header.substring(8, 12) == 'WEBP')) {
    throw const FormatException(invalidPhoto);
  }
  ui.ImmutableBuffer? buffer;
  ui.ImageDescriptor? desc;
  ui.Codec? codec;
  ui.Image? pixels;
  try {
    buffer = await ui.ImmutableBuffer.fromUint8List(data);
    desc = await ui.ImageDescriptor.encoded(buffer);
    if (desc.width * desc.height > 16000000) {
      throw const FormatException(
        'Ảnh vượt 16 triệu điểm ảnh. Chọn ảnh nhỏ hơn nhé.',
      );
    }
    final ratio = math.min(1.0, 1440 / math.max(desc.width, desc.height));
    codec = await desc.instantiateCodec(
      targetWidth: math.max(1, (ratio * desc.width).round()),
    );
    if (codec.frameCount != 1) throw const FormatException(invalidPhoto);
    pixels = (await codec.getNextFrame()).image;
    final bytes = await pixels.toByteData(format: ui.ImageByteFormat.png);
    if (bytes == null || bytes.lengthInBytes > photoLimit) {
      throw const FormatException(
        'Ảnh sau chuyển đổi vượt 5 MB. Vui lòng chọn ảnh nhỏ hơn.',
      );
    }
    return bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes);
  } on FormatException {
    rethrow;
  } catch (_) {
    throw FormatException(heic ? heicHint : invalidPhoto);
  } finally {
    pixels?.dispose();
    codec?.dispose();
    desc?.dispose();
    buffer?.dispose();
  }
}
