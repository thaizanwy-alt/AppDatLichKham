import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
    final prefs = await SharedPreferences.getInstance();
    for (final key in ['isLoggedIn', 'patientId', 'patientName']) {
      await prefs.remove(key);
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
  kIsWeb ? MemoryTokenStore() : const NativeTokenStore(),
);
