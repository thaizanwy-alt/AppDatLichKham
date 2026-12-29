import 'dart:async';
import 'package:flutter/foundation.dart';
import '../models/auth_model.dart';
import 'auth_service.dart';

/// Shared Patient unread count, separate from Doctor pending appointments.
class PatientNotificationCount extends ChangeNotifier {
  final AuthService auth;
  final Future<int> Function() load;
  int? count;
  bool failed = false, _disposed = false, _busy = false, _foreground = true;
  int _generation = 0;
  String? _identity;
  final Set<Object> _visible = {};
  Timer? _timer;
  PatientNotificationCount(this.auth, this.load) {
    auth.addListener(_authChanged);
    _authChanged();
  }
  String? get identity =>
      auth.hasSession && auth.account?.role == AccountRole.patient
      ? '${auth.navigationEpoch}:${auth.account!.id}:${auth.account!.patientId}'
      : null;
  void _authChanged() {
    final next = identity;
    if (next == _identity) return;
    _identity = next;
    ++_generation;
    _busy = false;
    count = null;
    failed = false;
    if (!_disposed) notifyListeners();
    _schedule();
    if (next != null && _foreground && _visible.isNotEmpty) refresh();
  }

  void setVisible(Object key, bool visible) {
    if (_disposed) return;
    final was = _visible.isNotEmpty;
    if (visible) {
      _visible.add(key);
    } else {
      _visible.remove(key);
    }
    _schedule();
    if (!was && _visible.isNotEmpty && _foreground) refresh();
  }

  void setForeground(bool value) {
    if (_disposed || _foreground == value) return;
    _foreground = value;
    _schedule();
    if (value && _visible.isNotEmpty) refresh();
  }

  void _schedule() {
    _timer?.cancel();
    _timer = null;
    if (!_disposed && _identity != null && _foreground && _visible.isNotEmpty) {
      _timer = Timer.periodic(const Duration(seconds: 30), (_) => refresh());
    }
  }

  // Đồng bộ số chưa đọc theo phiên, không dùng số lịch chờ duyệt.
  Future<void> refresh({bool invalidate = false}) async {
    if (_disposed || _identity == null) return;
    if (invalidate) {
      ++_generation;
      _busy = false;
    }
    if (_busy) return;
    final generation = _generation, current = _identity;
    _busy = true;
    try {
      final value = await load();
      if (value < 0) throw const FormatException('Invalid unread count');
      if (!_disposed && generation == _generation && current == identity) {
        count = value;
        failed = false;
        notifyListeners();
      }
    } catch (_) {
      if (!_disposed && generation == _generation && current == identity) {
        count = null;
        failed = true;
        notifyListeners();
      }
    } finally {
      if (generation == _generation) _busy = false;
    }
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    ++_generation;
    _timer?.cancel();
    _visible.clear();
    auth.removeListener(_authChanged);
    super.dispose();
  }
}
