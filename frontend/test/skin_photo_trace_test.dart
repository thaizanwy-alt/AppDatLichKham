// Optional local audit. Only the four public research fixtures and eight
// asymmetric synthetic orientation charts, never gallery or patient storage.
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/services/skin_photo.dart';
import 'package:http/http.dart' as http;

void main() {
  final home = Platform.environment['MEDAI_QA55_HOME'];
  if (home == null) return;
  test('QA55 photo pipeline and multipart payloads', () async {
    final trace = Directory('$home/trace');
    expect(trace.existsSync(), isTrue);
    for (final id in [
      'TC1',
      'TC2',
      'PS1',
      'PS2',
      for (int i = 1; i <= 8; i++) 'exif$i',
    ]) {
      final source = File(
        id.startsWith('exif')
            ? '$home/trace/$id.jpg'
            : '$home/../skin53/LD/$id.jpg',
      );
      final bytes = await privatePixels(await source.readAsBytes());
      final part = http.MultipartFile.fromBytes(
        'image',
        bytes,
        filename: 'image',
      );
      final recovered = await part.finalize().toBytes();
      expect(recovered, orderedEquals(bytes));
      await File('$home/trace/$id.png').writeAsBytes(recovered);
    }
  });
}
