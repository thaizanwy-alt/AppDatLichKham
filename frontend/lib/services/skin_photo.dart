import 'dart:ui' as ui;
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'camera_cache_web.dart' if (dart.library.io) 'camera_cache.dart';
import 'skin_photo_native.dart'
    if (dart.library.js_interop) 'skin_photo_web.dart';

const photoLimit = 5 * 1024 * 1024;
const webPreNormalizeLimit = 15 * 1024 * 1024;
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
      final ceiling = kIsWeb ? webPreNormalizeLimit : photoLimit;
      if (await photo.length() > ceiling) {
        throw FormatException(
          kIsWeb
              ? 'Ảnh gốc vượt 15 MB. Chọn ảnh nhỏ hơn nhé.'
              : 'Ảnh vượt 5 MB. Chọn ảnh nhỏ hơn nhé.',
        );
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

String? detectImageMimeType(Uint8List data) {
  if (data.length < 12) return null;
  if (data[0] == 255 && data[1] == 216 && data[2] == 255) return 'image/jpeg';
  final header = String.fromCharCodes(data.take(32));
  if (header.startsWith('\x89PNG\r\n\x1a\n')) return 'image/png';
  if (header.startsWith('RIFF') && header.substring(8, 12) == 'WEBP') {
    return 'image/webp';
  }
  if (header.substring(4, 8) == 'ftyp' &&
      RegExp('heic|heix|hevc|hevx|mif1|msf1').hasMatch(header)) {
    return 'image/heic';
  }
  return null;
}

/// Validates framing/termination and rejects animated PNG/WebP before browser
/// Canvas 2D decoding (browsers silently render truncated images).
bool hasValidStaticImageStructure(Uint8List data, String mimeType) {
  if (mimeType == 'image/png') {
    if (data.length < 33) return false;
    final view = ByteData.sublistView(data);
    var offset = 8;
    var hasIhdr = false;
    var hasIdat = false;
    while (offset + 12 <= data.length) {
      final len = view.getUint32(offset);
      final next = offset + 12 + len;
      if (len > data.length || next <= offset || next > data.length) {
        return false;
      }
      final type = String.fromCharCodes(data.sublist(offset + 4, offset + 8));
      if (type == 'acTL') return false;
      if (type == 'IHDR') {
        if (len != 13) return false;
        hasIhdr = true;
      } else if (type == 'IDAT') {
        hasIdat = true;
      } else if (type == 'IEND') {
        return len == 0 && hasIhdr && hasIdat;
      }
      offset = next;
    }
    return false;
  }
  if (mimeType == 'image/webp') {
    if (data.length < 16) return false;
    final view = ByteData.sublistView(data);
    final riffSize = view.getUint32(4, Endian.little);
    if (riffSize < 8 || data.length < 8 + riffSize) return false;
    final chunk = String.fromCharCodes(data.sublist(12, 16));
    if (chunk == 'VP8X') {
      if (data.length < 21 || (data[20] & 0x02) != 0) return false;
    }
    return true;
  }
  if (mimeType == 'image/jpeg') {
    if (data.length < 4 || data[0] != 0xff || data[1] != 0xd8) return false;
    var i = 2;
    while (i + 1 < data.length) {
      while (i < data.length && data[i] != 0xff) {
        i++;
      }
      while (i < data.length && data[i] == 0xff) {
        i++;
      }
      if (i >= data.length) return false;
      final marker = data[i++];
      if (marker == 0xd9) return false; // EOI before any scan
      if (marker == 0x00 ||
          marker == 0x01 ||
          (marker >= 0xd0 && marker <= 0xd8)) {
        continue;
      }
      if (i + 1 >= data.length) return false;
      final segLen = (data[i] << 8) | data[i + 1];
      if (segLen < 2 || i + segLen > data.length) return false;
      i += segLen;
      if (marker == 0xda) {
        // Start of Scan: verify EOI (FF D9) appears after scan header.
        for (var j = data.length - 2; j >= i; j--) {
          if (data[j] == 0xff && data[j + 1] == 0xd9) return true;
        }
        return false;
      }
    }
    return false;
  }
  return true;
}

Future<Uint8List> privatePixels(
  Uint8List data, {
  int maxDimension = 1440,
  int maxBytes = photoLimit,
  String tooLargeMessage =
      'Ảnh sau chuyển đổi vượt 5 MB. Vui lòng chọn ảnh nhỏ hơn.',
}) async {
  final ceiling = kIsWeb ? math.max(maxBytes, webPreNormalizeLimit) : maxBytes;
  if (data.length < 12 || data.length > ceiling) {
    throw const FormatException(invalidPhoto);
  }
  final mime = detectImageMimeType(data);
  if (mime == null) {
    throw const FormatException(invalidPhoto);
  }
  final heic = mime == 'image/heic';
  if (kIsWeb) {
    return decodeAndNormalizeWebImage(
      data,
      mimeType: mime,
      maxDimension: maxDimension,
      maxBytes: maxBytes,
      isHeic: heic,
      invalidMessage: invalidPhoto,
      heicMessage: heicHint,
      tooLargeMessage: tooLargeMessage,
    );
  }
  ui.ImmutableBuffer? buffer;
  ui.ImageDescriptor? desc;
  try {
    buffer = await ui.ImmutableBuffer.fromUint8List(data);
    desc = await ui.ImageDescriptor.encoded(buffer);
    if (desc.width * desc.height > 16000000) {
      throw const FormatException(
        'Ảnh vượt 16 triệu điểm ảnh. Chọn ảnh nhỏ hơn nhé.',
      );
    }
    for (final cap in [
      maxDimension,
      if (maxDimension > 1024) 1024,
      if (maxDimension > 768) 768,
    ]) {
      ui.Codec? codec;
      ui.Image? pixels;
      try {
        final ratio = math.min(1.0, cap / math.max(desc.width, desc.height));
        codec = await desc.instantiateCodec(
          targetWidth: math.max(1, (ratio * desc.width).round()),
        );
        if (codec.frameCount != 1) throw const FormatException(invalidPhoto);
        pixels = (await codec.getNextFrame()).image;
        final bytes = await pixels.toByteData(format: ui.ImageByteFormat.png);
        if (bytes != null && bytes.lengthInBytes <= maxBytes) {
          return bytes.buffer.asUint8List(
            bytes.offsetInBytes,
            bytes.lengthInBytes,
          );
        }
      } finally {
        pixels?.dispose();
        codec?.dispose();
      }
    }
    throw FormatException(tooLargeMessage);
  } on FormatException {
    rethrow;
  } catch (_) {
    throw FormatException(heic ? heicHint : invalidPhoto);
  } finally {
    desc?.dispose();
    buffer?.dispose();
  }
}
