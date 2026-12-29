import 'package:flutter/foundation.dart';
import '../models/auth_model.dart';
import 'auth_service.dart';

class DoctorPendingCount extends ChangeNotifier {
  final AuthService auth;
  final Future<int> Function() load;
  int? count;
  bool failed = false, _busy = false, _disposed = false;
  bool _refreshAgain = false;
  int _generation = 0;
  String? _identity;
  DoctorPendingCount(this.auth, this.load) {
    auth.addListener(_authChanged);
    _authChanged();
  }
  String? get _current =>
      auth.hasSession && auth.account?.role == AccountRole.doctor
      ? '${auth.navigationEpoch}:${auth.account!.id}:${auth.account!.doctorId}'
      : null;
  void _authChanged() {
    final next = _current;
    if (next == _identity) return;
    _identity = next;
    _generation++;
    _busy = false;
    _refreshAgain = false;
    count = null;
    failed = false;
    if (!_disposed) notifyListeners();
    if (next != null) refresh();
  }

  // Chỉ cập nhật huy hiệu nếu kết quả còn thuộc bác sĩ đang đăng nhập.
  Future<void> refresh() async {
    if (_disposed || _identity == null) return;
    if (_busy) {
      _refreshAgain = true;
      return;
    }
    final generation = _generation, identity = _identity;
    _busy = true;
    try {
      final value = await load();
      if (!_disposed && generation == _generation && identity == _current) {
        count = value;
        failed = false;
        notifyListeners();
      }
    } catch (_) {
      if (!_disposed && generation == _generation && identity == _current) {
        count = null;
        failed = true;
        notifyListeners();
      }
    } finally {
      if (generation == _generation) {
        _busy = false;
        if (_refreshAgain) {
          _refreshAgain = false;
          await refresh();
        }
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    auth.removeListener(_authChanged);
    super.dispose();
  }
}
