import 'result_versions.dart';
import 'coordination_page.dart' show labels;
import 'package:flutter/material.dart';
import '../models/booking_time.dart';
import '../models/doctor_model.dart';
import '../services/api_service.dart';
import '../services/auth_service.dart';
import '../services/patient_notification_count.dart';
import '../services/api_client.dart';
import 'api_error.dart';
import 'profile_app_bar.dart';
import 'status_notice.dart';
import 'visit_detail_screen.dart';
import 'followup_screens.dart';

String notificationTitle(Map item) => switch (item['type']) {
  'FOLLOWUP_PROPOSED' =>
    (item['recommendationRevision'] as int? ?? 0) > 0
        ? 'Đã cập nhật đề nghị tái khám'
        : 'Bác sĩ đề nghị tái khám',
  'CHECKED_IN' => 'Đã tiếp nhận bạn tại phòng khám',
  'STARTED' => 'Bác sĩ đã bắt đầu khám',
  'MISSED' => 'Bác sĩ đã ghi nhận vắng mặt',
  'CANCELLED' => 'Bạn đã hủy lịch',
  'RESCHEDULED' => 'Lịch đã đổi, đang chờ xác nhận',
  'CONFIRMED' => 'Bác sĩ đã xác nhận lịch',
  'REJECTED' => 'Bác sĩ đã từ chối lịch',
  'CLINIC_CANCEL' =>
    item['cancelSource'] == 'DOCTOR'
        ? 'Bác sĩ đã hủy lịch hẹn'
        : labels['CLINIC_CANCEL'] ?? 'Hủy do cơ sở khám',
  'RESULT_CORRECTED' => 'Kết quả khám đã được đính chính',
  'RESULT_AVAILABLE' => 'Đã có kết quả khám',
  _ => labels[item['type']] ?? 'Thông báo lượt khám',
};
DateTime? _time(Map item) {
  final value = item['createdAt'];
  return value is String ? DateTime.tryParse(value) : null;
}

String notificationTime(Map item) {
  final instant = _time(item);
  if (instant == null) return 'Thời gian chưa cập nhật';
  final d = clinicTime(instant);
  return '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year} · ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
}

String _day(Map item) {
  final instant = _time(item);
  if (instant == null) return 'Thời gian chưa cập nhật';
  final d = clinicTime(instant), n = clinicNow();
  final date = DateTime.utc(d.year, d.month, d.day),
      today = DateTime.utc(n.year, n.month, n.day);
  return date == today
      ? 'Hôm nay'
      : date == today.subtract(const Duration(days: 1))
      ? 'Hôm qua'
      : notificationTime(item).split(' · ').first;
}

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});
  @override
  State<NotificationsScreen> createState() => _NotificationsState();
}

class _NotificationsState extends State<NotificationsScreen>
    with WidgetsBindingObserver {
  late final AuthService _auth;
  late final PatientNotificationCount _count;
  String? _identity, _error;
  List<Map<String, dynamic>> _items = [];
  bool _loading = true,
      _fetching = false,
      _opening = false,
      _unread = false,
      _more = false,
      _visible = true;
  int _request = 0;
  int? _seenCount;
  static const _page = 30;
  @override
  void initState() {
    super.initState();
    _auth = ApiService.auth;
    _count = ApiService.notificationCount;
    _identity = _count.identity;
    _seenCount = _count.count;
    _auth.addListener(_sessionChanged);
    _count.addListener(_countChanged);
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _visible = ModalRoute.isCurrentOf(context) ?? true;
    _count.setVisible(this, _visible);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _count.setForeground(state == AppLifecycleState.resumed);
    if (state == AppLifecycleState.resumed && _visible) _load();
  }

  @override
  void dispose() {
    _count.setVisible(this, false);
    _count.removeListener(_countChanged);
    _auth.removeListener(_sessionChanged);
    WidgetsBinding.instance.removeObserver(this);
    ++_request;
    super.dispose();
  }

  void _sessionChanged() {
    final identity = _count.identity;
    if (identity == _identity) return;
    ++_request;
    setState(() {
      _identity = identity;
      _seenCount = null;
      _items = [];
      _unread = false;
      _more = false;
      _loading = false;
      _fetching = false;
      _opening = false;
      _error = null;
    });
    if (identity != null) _load();
  }

  void _countChanged() {
    final changed = _count.count != _seenCount;
    _seenCount = _count.count;
    if (mounted &&
        changed &&
        _count.count != null &&
        _visible &&
        !_fetching &&
        !_opening &&
        _identity == _count.identity)
      _load(refreshCount: false, silent: true);
  }

  Future<void> _load({
    bool more = false,
    bool refreshCount = true,
    bool silent = false,
  }) async {
    if (!mounted || more && _fetching) return;
    if (_identity == null) {
      setState(() {
        _loading = false;
        _error = 'Cần đăng nhập tài khoản bệnh nhân để xem thông báo.';
      });
      return;
    }
    final request = ++_request, identity = _identity;
    setState(() {
      _fetching = true;
      _loading = !silent && !more;
      _error = null;
    });
    try {
      final data = await ApiService.notifications(
        beforeId: more && _items.isNotEmpty ? _items.last['id'] as int : null,
        limit: _page,
        unread: _unread,
      );
      if (mounted && request == _request && identity == _count.identity) {
        final items = data
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
        setState(() {
          _items = more
              ? [
                  ..._items,
                  ...items.where(
                    (n) => !_items.any((old) => old['id'] == n['id']),
                  ),
                ]
              : items;
          _more = items.length == _page;
        });
        if (refreshCount) await _count.refresh();
      }
    } catch (e) {
      if (mounted && request == _request)
        setState(() => _error = apiErrorText(e));
    } finally {
      if (mounted && request == _request)
        setState(() {
          _fetching = false;
          _loading = false;
        });
    }
  }

  // Đồng bộ danh sách và chuông sau khi đánh dấu toàn bộ đã đọc.
  Future<void> _readAll() async {
    if (_opening) return;
    final identity = _identity;
    setState(() => _opening = true);
    try {
      await ApiService.readAllNotifications();
      if (mounted && identity == _count.identity)
        await _load(refreshCount: false);
    } catch (e) {
      if (mounted && identity == _count.identity)
        setState(() => _error = apiErrorText(e));
    } finally {
      if (mounted && identity == _count.identity)
        setState(() => _opening = false);
    }
  }

  // Mở đích theo loại thông báo và để máy chủ kiểm lại quyền ở lần đọc này.
  Future<void> _open(Map item) async {
    if (_opening) return;
    final identity = _identity;
    final id = item['id'],
        appointment = item['appointmentId'],
        rec = item['recommendationId'];
    if (id is! int ||
        appointment is! int ||
        id < 1 ||
        appointment < 1 ||
        (item['type'] == 'FOLLOWUP_PROPOSED' && (rec is! int || rec < 1))) {
      setState(
        () => _error =
            'Thông báo thiếu tham chiếu hợp lệ. Hãy làm mới danh sách.',
      );
      return;
    }
    setState(() => _opening = true);
    try {
      final read = await ApiService.readNotification(id);
      if (!mounted || identity != _count.identity) return;
      setState(
        () => _items = _items
            .map((n) => n['id'] == id ? {...n, 'readAt': read['readAt']} : n)
            .toList(),
      );
      if (item['type'] == 'FOLLOWUP_PROPOSED') {
        final proposal = await ApiService.getFollowup(rec as int);
        if (!mounted || identity != _count.identity) return;
        if (proposal['sourceAppointmentId'] != appointment) {
          setState(
            () => _error =
                'Đề nghị không còn khớp với lượt khám nguồn. Hãy làm mới thông báo.',
          );
          return;
        }
      }
      if (!mounted || identity != _count.identity) return;
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => item['type'] == 'FOLLOWUP_PROPOSED'
              ? FollowupBookingScreen(recommendationId: rec as int)
              : item['resultVersion'] is int
              ? ResultHistory(appointment, focus: item['resultVersion'])
              : VisitDetailScreen(appointmentId: appointment),
        ),
      );
      if (mounted && identity == _count.identity) await _load();
    } catch (e) {
      if (mounted && identity == _count.identity)
        setState(
          () => _error = e is ApiFailure && [403, 404].contains(e.status)
              ? 'Thông báo hoặc nội dung này không còn truy cập được. Hãy làm mới danh sách.'
              : apiErrorText(e),
        );
    } finally {
      if (mounted && identity == _count.identity)
        setState(() => _opening = false);
    }
  }

  Widget _card(Map item) {
    final unread = item['readAt'] == null;
    final style = noticeStyleFor(
      item['type'] as String?,
      cancelSource: item['cancelSource'] as String?,
    );
    final reasonText = item['reason']?.toString().trim() ?? '';
    return Card(
      key: ValueKey('notification-${item['id']}'),
      margin: const EdgeInsets.only(bottom: 10),
      elevation: unread ? 1.5 : 0.4,
      color: unread ? style.tint : Colors.white,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: unread
              ? style.accent.withValues(alpha: 0.35)
              : const Color(0xFFDDE7E7),
        ),
      ),
      child: InkWell(
        onTap: _opening ? null : () => _open(item),
        borderRadius: BorderRadius.circular(14),
        child: Container(
          decoration: BoxDecoration(
            border: Border(
              left: BorderSide(
                color: unread
                    ? style.accent
                    : style.accent.withValues(alpha: 0.45),
                width: 4,
              ),
            ),
          ),
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: style.accent.withValues(alpha: 0.14),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(style.icon, color: style.accent, size: 19),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: style.accent.withValues(alpha: 0.13),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                style.badge,
                                style: TextStyle(
                                  color: style.accent,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            if (unread)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: style.accent,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: const Text(
                                  'Mới',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 5),
                        Text(
                          notificationTitle(item),
                          style: TextStyle(
                            color: const Color(0xFF142F38),
                            fontSize: 14.5,
                            fontWeight: unread
                                ? FontWeight.w700
                                : FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (item['doctorName'] is String)
                Text(
                  doctorDisplayName(
                    item['doctorName'],
                    item['doctorId'] as int? ?? 0,
                  ),
                ),
              Text(
                '${item['type'] == 'FOLLOWUP_PROPOSED' ? 'Lượt nguồn' : 'Lịch/lượt'} #${item['appointmentId']}${item['recommendationId'] == null ? '' : ' · Đề nghị #${item['recommendationId']}'}',
              ),
              if ((item['type'] == 'REJECTED' ||
                      item['type'] == 'CLINIC_CANCEL') &&
                  reasonText.isNotEmpty)
                Container(
                  margin: const EdgeInsets.only(top: 6, bottom: 2),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.85),
                    borderRadius: BorderRadius.circular(8),
                    border: Border(
                      left: BorderSide(color: style.accent, width: 3),
                    ),
                  ),
                  child: Text(
                    'Lý do: ${item['reason']}',
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: style.accent,
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                  ),
                ),
              const SizedBox(height: 4),
              Text(
                '${notificationTime(item)} · ${unread ? 'Chưa đọc' : 'Đã đọc'}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 4),
              Text(
                item['type'] == 'FOLLOWUP_PROPOSED'
                    ? 'Xem đề nghị tái khám'
                    : item['type'] == 'RESULT_AVAILABLE'
                    ? 'Xem kết quả khám'
                    : 'Xem chi tiết lịch',
                style: TextStyle(
                  color: style.accent,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: profileAppBar(
      context,
      'Thông báo',
      actions: [
        IconButton(
          tooltip: 'Làm mới thông báo',
          onPressed: _opening ? null : () => _load(),
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: SafeArea(
      child: RefreshIndicator(
        onRefresh: () => _load(),
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    ChoiceChip(
                      key: const ValueKey('notifications-all'),
                      label: const Text('Tất cả'),
                      selected: !_unread,
                      onSelected: _opening
                          ? null
                          : (_) {
                              if (_unread) {
                                setState(() => _unread = false);
                                _load();
                              }
                            },
                    ),
                    ChoiceChip(
                      key: const ValueKey('notifications-unread'),
                      label: const Text('Chưa đọc'),
                      selected: _unread,
                      onSelected: _opening
                          ? null
                          : (_) {
                              if (!_unread) {
                                setState(() => _unread = true);
                                _load();
                              }
                            },
                    ),
                    TextButton(
                      key: const ValueKey('notifications-read-all'),
                      onPressed: _opening || (_count.count == 0)
                          ? null
                          : _readAll,
                      child: const Text('Đánh dấu tất cả đã đọc'),
                    ),
                  ],
                ),
              ),
            ),
            if (_error != null)
              SliverToBoxAdapter(
                child: ApiErrorPanel(message: _error!, retry: () => _load()),
              ),
            if (_loading)
              const SliverFillRemaining(
                hasScrollBody: false,
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_items.isEmpty && _error == null)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: Text(
                    _unread
                        ? 'Không có thông báo chưa đọc.'
                        : 'Chưa có thông báo.',
                  ),
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                sliver: SliverList.builder(
                  itemCount: _items.length,
                  itemBuilder: (_, i) => Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (i == 0 || _day(_items[i]) != _day(_items[i - 1]))
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Text(
                            _day(_items[i]),
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                      _card(_items[i]),
                    ],
                  ),
                ),
              ),
            if (_more && !_loading)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: OutlinedButton(
                    onPressed: _fetching ? null : () => _load(more: true),
                    child: Text(_fetching ? 'Đang tải…' : 'Xem thêm thông báo'),
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

/// Shared bell for Home and the Patient role AppBar. No Doctor badge state used.
class PatientNotificationBell extends StatefulWidget {
  final VoidCallback? onPressed;
  final Color? color;
  final bool active;
  const PatientNotificationBell({
    super.key,
    this.onPressed,
    this.color,
    this.active = true,
  });
  @override
  State<PatientNotificationBell> createState() => _BellState();
}

class _BellState extends State<PatientNotificationBell>
    with WidgetsBindingObserver {
  late final PatientNotificationCount _count;
  @override
  void initState() {
    super.initState();
    _count = ApiService.notificationCount;
    WidgetsBinding.instance.addObserver(this);
  }

  void _visibility() {
    _count.setVisible(
      this,
      widget.active && (ModalRoute.isCurrentOf(context) ?? true),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _visibility();
  }

  @override
  void didUpdateWidget(covariant PatientNotificationBell old) {
    super.didUpdateWidget(old);
    _visibility();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _count.setForeground(state == AppLifecycleState.resumed);
  }

  @override
  void dispose() {
    _count.setVisible(this, false);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _count,
    builder: (_, __) => IconButton(
      tooltip: 'Thông báo',
      onPressed:
          widget.onPressed ??
          () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const NotificationsScreen()),
          ),
      icon: Semantics(
        label: _count.failed
            ? 'Chưa xác định số thông báo chưa đọc'
            : _count.count == null
            ? 'Đang tải số thông báo chưa đọc'
            : '${_count.count} thông báo chưa đọc',
        child: Badge(
          key: const ValueKey('patient-notification-badge'),
          isLabelVisible: _count.failed || (_count.count ?? 0) > 0,
          label: Text(
            _count.failed
                ? '?'
                : (_count.count ?? 0) > 99
                ? '99+'
                : '${_count.count ?? 0}',
          ),
          child: Icon(Icons.notifications_outlined, color: widget.color),
        ),
      ),
    ),
  );
}
