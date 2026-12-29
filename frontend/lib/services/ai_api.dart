import 'dart:typed_data';
import 'api_service.dart';

class AiApi {
  Future<dynamic> get(String path) =>
      ApiService.auth.api.json('GET', '/ai/$path');
  Future<dynamic> post(String path, Map<String, dynamic> body) =>
      ApiService.auth.api.json('POST', '/ai/$path', body: body);
  Future<void> hide(int id) async {
    await ApiService.auth.api.json('DELETE', '/ai/conversations/$id');
  }

  Future<void> discardSummaryResult(int id) async {
    await ApiService.auth.api.json('DELETE', '/ai/symptom-summary/results/$id');
  }

  Future<String> upload(Uint8List bytes) async =>
      (await ApiService.auth.api.json(
            'POST',
            '/ai/images',
            fileBytes: bytes,
            fileField: 'image',
          ))['id']
          as String;
  Future<Uint8List> image(String id) async =>
      (await ApiService.auth.api.request('GET', '/ai/images/$id')).bodyBytes;
  Future<Uint8List> pdf(int id) async => (await ApiService.auth.api.request(
    'GET',
    '/ai/assessments/$id/pdf',
  )).bodyBytes;
}
