import 'package:web/web.dart' as web;

import 'token_store.dart';

class WebSessionTokenStore implements TokenStore {
  static const _key = 'smart_healthcare_access_token_v1';
  String? _fallback;

  @override
  Future<String?> read() async {
    try {
      final stored = web.window.sessionStorage.getItem(_key);
      if (stored != null && stored.isNotEmpty) {
        _fallback = stored;
        return stored;
      }
      return _fallback;
    } catch (_) {
      return _fallback;
    }
  }

  @override
  Future<void> write(String token) async {
    _fallback = token;
    try {
      web.window.sessionStorage.setItem(_key, token);
    } catch (_) {
      // Keep in-memory fallback if browser restricts sessionStorage.
    }
  }

  @override
  Future<void> clear() async {
    _fallback = null;
    try {
      web.window.sessionStorage.removeItem(_key);
    } catch (_) {
      // Ignore restricted storage cleanup errors.
    }
  }
}

TokenStore webTokenStore() => WebSessionTokenStore();
