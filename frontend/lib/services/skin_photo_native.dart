import 'dart:typed_data';

Future<Uint8List> decodeAndNormalizeWebImage(
  Uint8List data, {
  required String mimeType,
  required int maxDimension,
  required int maxBytes,
  required bool isHeic,
  required String invalidMessage,
  required String heicMessage,
  required String tooLargeMessage,
}) {
  throw UnsupportedError('Web image normalization is only available on web.');
}
