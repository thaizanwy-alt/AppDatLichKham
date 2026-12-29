import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:frontend/services/api_client.dart';
import 'package:frontend/services/auth_service.dart';
import 'package:frontend/services/token_store.dart';

Map<String, dynamic> accountJson(
  String role, {
  String id = 'synthetic-account',
}) => {
  'id': id,
  'role': role,
  'patientId': role == 'PATIENT' ? 731 : null,
  'doctorId': role == 'DOCTOR' ? 829 : null,
};
String syntheticToken(DateTime expiry, {int nonce = 0}) =>
    '${base64Url.encode(utf8.encode('{"alg":"HS256"}'))}.'
    '${base64Url.encode(utf8.encode(jsonEncode({'sub': 'synthetic-account', 'exp': expiry.millisecondsSinceEpoch ~/ 1000, 'nonce': nonce})))}.synthetic-signature';
http.Response jsonResponse(Object value, [int status = 200]) => http.Response(
  jsonEncode(value),
  status,
  headers: {'content-type': 'application/json'},
);
AuthService mockAuth({
  String role = 'PATIENT',
  MemoryTokenStore? store,
  Future<http.Response> Function(http.Request)? handler,
  DateTime Function()? now,
}) {
  final clock = now ?? DateTime.now;
  final token = syntheticToken(clock().add(const Duration(minutes: 15)));
  return AuthService(
    api: ApiClient(
      client: MockClient(
        handler ??
            (request) async {
              if (request.url.path == '/auth/login')
                return jsonResponse({
                  'accessToken': token,
                  'tokenType': 'Bearer',
                  'expiresIn': 900,
                  'account': accountJson(role),
                });
              if (request.url.path == '/auth/me')
                return jsonResponse({'account': accountJson(role)});
              return jsonResponse([]);
            },
      ),
    ),
    store: store ?? MemoryTokenStore(),
    now: clock,
  );
}
