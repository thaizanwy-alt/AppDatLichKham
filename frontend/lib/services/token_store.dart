import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'web_token_store_stub.dart'
    if (dart.library.js_interop) 'web_token_store.dart';

abstract class TokenStore {
  Future<String?> read();
  Future<void> write(String token);
  Future<void> clear();
}

class MemoryTokenStore implements TokenStore {
  String? _token;
  @override
  Future<String?> read() async => _token;
  @override
  Future<void> write(String token) async {
    _token = token;
  }

  @override
  Future<void> clear() async {
    _token = null;
  }
}

class NativeTokenStore implements TokenStore {
  static const _key = 'smart_healthcare_access_token_v1';
  final FlutterSecureStorage storage;
  const NativeTokenStore({
    this.storage = const FlutterSecureStorage(
      mOptions: MacOsOptions(usesDataProtectionKeychain: false),
    ),
  });
  @override
  Future<String?> read() => storage.read(key: _key);
  @override
  Future<void> write(String token) => storage.write(key: _key, value: token);
  @override
  Future<void> clear() => storage.delete(key: _key);
}

class LegacyAwareTokenStore implements TokenStore {
  final TokenStore delegate;
  LegacyAwareTokenStore(this.delegate);
  Future<void> _removeLegacyFlags() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      for (final key in ['isLoggedIn', 'patientId', 'patientName']) {
        await prefs.remove(key);
      }
    } catch (_) {
      // Do not block session restore if legacy preference cleanup is unavailable.
    }
  }

  @override
  Future<String?> read() async {
    await _removeLegacyFlags();
    return delegate.read();
  }

  @override
  Future<void> write(String token) => delegate.write(token);
  @override
  Future<void> clear() async {
    await delegate.clear();
    await _removeLegacyFlags();
  }
}

TokenStore platformTokenStore() => LegacyAwareTokenStore(
  kIsWeb ? webTokenStore() : const NativeTokenStore(),
);
