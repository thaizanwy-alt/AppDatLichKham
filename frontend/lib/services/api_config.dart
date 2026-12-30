import 'dart:async';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class ServerProbeResult {
  final bool ok;
  final String message;
  final String? resolvedUrl;
  const ServerProbeResult({
    required this.ok,
    required this.message,
    this.resolvedUrl,
  });
}

class ApiConfig {
  static const _overrideKey = 'medai_api_base_url_override_v1';
  static String? _overrideBaseUrl;

  static String get defaultBaseUrl => const bool.fromEnvironment('SAME_ORIGIN_API')
      ? Uri.base.resolve('/api').toString()
      : const String.fromEnvironment(
          'API_BASE_URL',
          defaultValue: 'http://127.0.0.1:3000',
        );

  static String get baseUrl =>
      (!kIsWeb && _overrideBaseUrl != null) ? _overrideBaseUrl! : defaultBaseUrl;

  static bool get hasCustomBaseUrl => !kIsWeb && _overrideBaseUrl != null;

  static String? normalizeServerUrl(String raw) {
    final trimmed = raw.trim().replaceFirst(RegExp(r'/+$'), '');
    final uri = webAddress(trimmed);
    if (uri == null) return null;
    return uri.toString().replaceFirst(RegExp(r'/+$'), '');
  }

  static Future<void> loadOverride() async {
    if (kIsWeb) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_overrideKey);
      _overrideBaseUrl = saved == null ? null : normalizeServerUrl(saved);
    } catch (_) {
      _overrideBaseUrl = null;
    }
  }

  static Future<void> setOverride(String? value) async {
    if (kIsWeb) return;
    final normalized = value == null || value.trim().isEmpty
        ? null
        : normalizeServerUrl(value);
    if (value != null && value.trim().isNotEmpty && normalized == null) {
      throw const FormatException('Địa chỉ máy chủ không hợp lệ.');
    }
    _overrideBaseUrl = normalized;
    final prefs = await SharedPreferences.getInstance();
    if (normalized == null) {
      await prefs.remove(_overrideKey);
    } else {
      await prefs.setString(_overrideKey, normalized);
    }
  }

  static void resetOverrideForTest() {
    _overrideBaseUrl = null;
  }

  static Future<http.Response> _sendProbe(http.Client client, Uri uri) async {
    final req = http.Request('GET', uri)..followRedirects = false;
    final streamed = await client
        .send(req)
        .timeout(const Duration(seconds: 6));
    return http.Response.fromStream(streamed)
        .timeout(const Duration(seconds: 6));
  }

  /// Verifies that the server responds with MedAI's `/hello` API greeting,
  /// rejecting HTML SPA fallbacks and auto-detecting a missing `/api` suffix.
  static Future<ServerProbeResult> probeServer(
    String raw, {
    http.Client? client,
  }) async {
    final normalized = normalizeServerUrl(raw);
    if (normalized == null) {
      return const ServerProbeResult(
        ok: false,
        message:
            'Nhập địa chỉ bắt đầu bằng http:// hoặc https:// (ví dụ http://192.168.1.10:3396 hoặc https://ten-tunnel.trycloudflare.com/api).',
      );
    }
    final ownClient = client == null;
    final httpClient = client ?? http.Client();
    try {
      final first = await _sendProbe(httpClient, Uri.parse('$normalized/hello'));
      if (first.statusCode == 200 && first.body.contains('Hello World')) {
        return ServerProbeResult(
          ok: true,
          resolvedUrl: normalized,
          message: 'Kết nối máy chủ thành công ($normalized).',
        );
      }
      if (!normalized.endsWith('/api')) {
        try {
          final withApi = '$normalized/api';
          final second = await _sendProbe(
            httpClient,
            Uri.parse('$withApi/hello'),
          );
          if (second.statusCode == 200 && second.body.contains('Hello World')) {
            return ServerProbeResult(
              ok: true,
              resolvedUrl: withApi,
              message:
                  'Đã tự động bổ sung /api ($withApi). Bấm Lưu để áp dụng.',
            );
          }
        } catch (_) {
          // Fall through to report primary probe result.
        }
      }
      if (first.statusCode == 200) {
        return const ServerProbeResult(
          ok: false,
          message:
              'Địa chỉ này không phải API MedAI (có thể thiếu /api ở cuối hoặc sai cổng).',
        );
      }
      return ServerProbeResult(
        ok: false,
        message:
            'Máy chủ phản hồi mã ${first.statusCode}. Kiểm tra lại đường dẫn API (cổng 3396 hoặc hậu tố /api).',
      );
    } catch (_) {
      return ServerProbeResult(
        ok: false,
        message:
            'Không kết nối được tới $normalized. Kiểm tra Wi-Fi cùng mạng LAN hoặc đường dẫn HTTPS Tunnel.',
      );
    } finally {
      if (ownClient) httpClient.close();
    }
  }

  static const timeout = Duration(seconds: 12);
  static const adminWebUrl = String.fromEnvironment('ADMIN_WEB_URL');
  static const adminWebLaptopUrl = String.fromEnvironment(
    'ADMIN_WEB_LAPTOP_URL',
    defaultValue: adminWebUrl,
  );

  static Uri? webAddress(String value) {
    final url = Uri.tryParse(value.trim());
    if (url == null ||
        !{'http', 'https'}.contains(url.scheme) ||
        url.host.isEmpty ||
        url.authority.contains('@') ||
        url.hasQuery ||
        url.hasFragment) {
      return null;
    }
    return url;
  }

  // Ghép đường dẫn tương đối để bản Web giữ tiền tố proxy và Android dùng cổng qua ADB.
  static Uri endpoint(String path, [Map<String, String>? query]) {
    final base = Uri.parse(baseUrl);
    if (!['http', 'https'].contains(base.scheme) ||
        base.host.isEmpty ||
        base.userInfo.isNotEmpty ||
        base.hasQuery ||
        base.hasFragment ||
        !path.startsWith('/') ||
        path.startsWith('//')) {
      throw const FormatException('Invalid API configuration');
    }
    return base.replace(
      path: '${base.path.replaceFirst(RegExp(r'/$'), '')}$path',
      queryParameters: query,
    );
  }
}
