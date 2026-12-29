import 'dart:async';
import 'package:flutter/foundation.dart';
import '../models/auth_model.dart';
import 'api_client.dart';
import 'token_store.dart';

enum AuthStatus { loading, anonymous, authenticated, unavailable }

class LoginRoleMismatch implements Exception {
  final AccountRole actualRole;
  const LoginRoleMismatch(this.actualRole);
}

class AuthService extends ChangeNotifier {
  final ApiClient api;
  final TokenStore store;
  final DateTime Function() now;
  AuthStatus status = AuthStatus.loading;
  AuthSession? _session;
  String? _pendingToken;
  String? message;
  Timer? _expiry;
  int navigationEpoch = 0;
  int _operation = 0;
  bool _disposed = false;
  Future<void> _storeTask = Future<void>.value();
  AuthService({
    required this.api,
    required this.store,
    DateTime Function()? now,
  }) : now = now ?? DateTime.now {
    api.token = () => _session?.accessToken ?? _pendingToken;
    api.onUnauthorized = (token) async {
      if (token == (_session?.accessToken ?? _pendingToken))
        await logout(expired: true);
    };
  }
  AccountIdentity? get account =>
      status == AuthStatus.authenticated ? _session?.account : null;
  bool get hasSession => account != null;

  // Kiểm lại phiên với máy chủ trước khi cho phép truy cập dữ liệu đã lưu.
  Future<void> restore({Set<AccountRole>? allowedRoles}) async {
    final operation = ++_operation;
    _expiry?.cancel();
    _session = null;
    status = AuthStatus.loading;
    message = null;
    _notify();
    try {
      await _storeTask.catchError((_) {});
      final token = await store.read();
      if (operation != _operation) return;
      if (token == null) {
        status = AuthStatus.anonymous;
        _notify();
        return;
      }
      DateTime expiresAt;
      try {
        expiresAt = AuthSession.tokenExpiry(token);
      } catch (_) {
        await logout(expired: true);
        return;
      }
      if (!expiresAt.isAfter(now().toUtc())) {
        await logout(expired: true);
        return;
      }
      _pendingToken = token;
      final response =
          await api.json('GET', '/auth/me') as Map<String, dynamic>;
      if (operation != _operation) return;
      if (!expiresAt.isAfter(now().toUtc())) {
        await logout(expired: true);
        return;
      }
      final account = AccountIdentity.fromJson(
        response['account'] as Map<String, dynamic>,
      );
      if (allowedRoles != null && !allowedRoles.contains(account.role)) {
        await logout();
        return;
      }
      _activate(
        AuthSession(accessToken: token, account: account, expiresAt: expiresAt),
      );
    } on ApiFailure catch (error) {
      if (operation != _operation) return;
      status = AuthStatus.unavailable;
      message = error.message;
      _pendingToken = null;
      _notify();
    } catch (_) {
      if (operation != _operation) return;
      status = AuthStatus.unavailable;
      _pendingToken = null;
      message = 'Không thể khôi phục phiên. Vui lòng thử lại hoặc đăng xuất.';
      _notify();
    }
  }

  // Đối chiếu vai trò đúng cổng trước khi ghi token và chuyển màn.
  Future<void> login(
    String login,
    String password, {
    AccountRole? expectedRole,
  }) async {
    final operation = ++_operation;
    _pendingToken = null;
    final response =
        await api.json(
              'POST',
              '/auth/login',
              authorized: false,
              body: {'login': login.trim(), 'password': password},
            )
            as Map<String, dynamic>;
    final candidate = AuthSession.fromJson(response, now());
    if (!candidate.expiresAt.isAfter(now().toUtc()))
      throw const ApiFailure(
        ApiFailureKind.unauthorized,
        'Token nhận được đã hết hạn.',
      );
    if (operation != _operation) return;
    _pendingToken = candidate.accessToken;
    try {
      final verified =
          await api.json('GET', '/auth/me') as Map<String, dynamic>;
      if (operation != _operation) return;
      final account = AccountIdentity.fromJson(
        verified['account'] as Map<String, dynamic>,
      );
      if (account.id != candidate.account.id)
        throw const FormatException('Identity mismatch');
      if (expectedRole != null && account.role != expectedRole) {
        throw LoginRoleMismatch(account.role);
      }
      try {
        await (_storeTask = _storeTask.catchError((_) {}).then((_) async {
          if (operation == _operation) await store.write(candidate.accessToken);
        }));
      } catch (_) {
        throw const ApiFailure(
          ApiFailureKind.storage,
          'Không lưu được phiên an toàn trên thiết bị. Vui lòng thử lại.',
        );
      }
      if (operation != _operation) return;
      if (!candidate.expiresAt.isAfter(now().toUtc())) {
        await logout(expired: true);
        return;
      }
      _activate(
        AuthSession(
          accessToken: candidate.accessToken,
          account: account,
          expiresAt: candidate.expiresAt,
        ),
      );
    } finally {
      if (operation == _operation) _pendingToken = null;
    }
  }

  Future<AccountIdentity> register(
    String name,
    String phone,
    String password,
  ) async {
    final response =
        await api.json(
              'POST',
              '/auth/register',
              authorized: false,
              body: {
                'name': name.trim(),
                'phone': phone.trim(),
                'password': password,
              },
            )
            as Map<String, dynamic>;
    final account = AccountIdentity.fromJson(
      response['account'] as Map<String, dynamic>,
    );
    if (account.role != AccountRole.patient)
      throw const FormatException('Unexpected registration role');
    return account;
  }

  // Thu hồi trạng thái phiên trên thiết bị để tài khoản tiếp theo không thấy dữ liệu cũ.
  Future<void> logout({bool expired = false}) async {
    ++_operation;
    _expiry?.cancel();
    _session = null;
    _pendingToken = null;
    status = AuthStatus.anonymous;
    message = expired ? 'Phiên đã hết hạn. Vui lòng đăng nhập lại.' : null;
    navigationEpoch++;
    _notify(); // Remove sensitive UI even if platform deletion fails.
    try {
      await (_storeTask = _storeTask
          .catchError((_) {})
          .then((_) => store.clear()));
    } catch (_) {
      message =
          'Đã đăng xuất khỏi ứng dụng nhưng chưa xóa được token lưu trên thiết bị. Vui lòng thử lại.';
      _notify();
    }
  }

  void _activate(AuthSession session) {
    _session = session;
    _pendingToken = null;
    status = AuthStatus.authenticated;
    message = null;
    navigationEpoch++;
    _expiry?.cancel();
    _expiry = Timer(
      session.expiresAt.difference(now().toUtc()),
      () => unawaited(logout(expired: true)),
    );
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _expiry?.cancel();
    api.close();
    super.dispose();
  }
}
