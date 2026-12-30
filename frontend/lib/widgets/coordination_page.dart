import 'dart:async';
import 'package:flutter/material.dart';
import '../models/booking_time.dart';
import '../services/api_service.dart';
import '../services/api_client.dart';

const labels = {
  'BOOKED': 'Lịch hẹn mới',
  'LOCK': 'Khóa khẩn cấp',
  'OVERDUE': 'Lượt còn tồn sau ca',
  'RESCHEDULED': 'Đã đổi lịch',
  'UPDATED': 'Cập nhật lịch',
  'PAUSE': 'Tạm gián đoạn khám',
  'RESUME': 'Tiếp tục khám',
  'HAND_REQUEST': 'Đề nghị chuyển giao',
  'HAND_OFFER': 'Phòng khám đề xuất đổi bác sĩ',
  'HAND_CONSENT': 'Bệnh nhân đồng ý chuyển giao',
  'HAND_ACCEPT': 'Bác sĩ đã tiếp nhận chuyển giao',
  'HAND_DECLINE': 'Bác sĩ từ chối tiếp nhận',
  'HAND_OTHER': 'Yêu cầu bác sĩ khác',
  'HAND_SUPPORT': 'Yêu cầu hỗ trợ',
  'HAND_CLOSE': 'Kết thúc chưa hoàn thành',
  'HAND_WITHDRAW': 'Thu hồi chuyển giao',
  'HAND_LOCK': 'Lượt khám cần hỗ trợ',
  'NORMAL': 'Thông thường',
  'URGENT': 'Đột xuất',
  'APPROVED': 'Đã duyệt',
  'PENDING': 'Chờ duyệt',
  'WITHDRAWN': 'Đã rút yêu cầu',
  'REJECTED': 'Từ chối',
  'SUBMITTED': 'Đã gửi yêu cầu',
  'OPEN': 'Chờ điều phối',
  'SPECIAL': 'Cần xử lý đặc biệt',
  'DONE': 'Đã hoàn tất điều phối',
  'CANCELLED': 'Đã hủy',
  'SENT': 'Đã gửi đề xuất',
  'OTHER': 'Yêu cầu lịch khác',
  'EXPIRED': 'Đề xuất hết hạn',
  'REVOKED': 'Đã thu hồi',
  'ACCEPTED': 'Đồng ý lịch mới',
  'LEAVE_IMPACT': 'Phòng khám cần đổi lịch',
  'NEW_OFFER': 'Có lịch thay thế',
  'OFFER_REVOKED': 'Đã thu hồi đề xuất',
  'OTHER_REQUEST': 'Đã yêu cầu lịch khác',
  'REASSIGNED': 'Đã đồng ý lịch mới',
  'CLINIC_CANCEL': 'Hủy do cơ sở khám',
};
String stamp(dynamic raw) {
  final instant = DateTime.tryParse('$raw');
  if (instant == null) return '—';
  final t = clinicTime(instant).toIso8601String();
  return '${clinicDateLabel(t.substring(0, 10))} · ${t.substring(11, 16)}';
}

typedef JsonMap = Map<String, dynamic>;
typedef ShowData = List<Widget> Function(CoordinationState page, dynamic data);

class CoordinationPage extends StatefulWidget {
  final String title, path;
  final ShowData show;
  final Widget? header;
  const CoordinationPage(
    this.title,
    this.path,
    this.show, {
    this.header,
    super.key,
  });
  @override
  State<CoordinationPage> createState() => CoordinationState();
}

class CoordinationState extends State<CoordinationPage>
    with WidgetsBindingObserver {
  late Future<dynamic> data;
  bool busy = false;
  bool _foreground = true;
  bool _polling = false;
  Timer? _pollTimer;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    reload();
    _schedulePoll();
  }

  @override
  void didUpdateWidget(CoordinationPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path) reload();
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _schedulePoll();
    if (_foreground) unawaited(_silentPoll());
  }

  void _schedulePoll() {
    _pollTimer?.cancel();
    _pollTimer = null;
    if (!mounted || !_foreground) return;
    _pollTimer = Timer.periodic(const Duration(seconds: 8), (_) {
      if (mounted &&
          _foreground &&
          !busy &&
          ModalRoute.of(context)?.isCurrent != false) {
        unawaited(_silentPoll());
      }
    });
  }

  Future<dynamic> _fetchPath(String path) {
    final uri = Uri.parse(path);
    return ApiService.auth.api.json(
      'GET',
      uri.path,
      query: uri.queryParameters,
    );
  }

  void reload() {
    data = _fetchPath(widget.path);
  }

  Future<void> _silentPoll() async {
    if (!mounted || busy || _polling || !ApiService.auth.hasSession) return;
    final epoch = ApiService.auth.navigationEpoch;
    final path = widget.path;
    _polling = true;
    try {
      final fresh = await _fetchPath(path);
      if (!mounted ||
          !ApiService.auth.hasSession ||
          ApiService.auth.navigationEpoch != epoch ||
          path != widget.path) {
        return;
      }
      setState(() {
        data = Future<dynamic>.value(fresh);
      });
    } catch (_) {
      // Keep current content on transient background refresh error.
    } finally {
      _polling = false;
    }
  }

  void refresh() {
    if (mounted) setState(reload);
  }

  Future<void> _pullRefresh() async {
    final next = _fetchPath(widget.path);
    setState(() {
      data = next..ignore();
    });
    try {
      await next;
    } catch (_) {
      // Handled by FutureBuilder.
    }
  }

  Future<void> open(Widget child) async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => child));
    refresh();
  }

  // Dùng chung bước xác nhận và làm mới khi các vai trò xử lý cùng đề nghị.
  Future<void> send(
    String path,
    JsonMap body,
    String message, {
    bool reason = false,
    bool back = false,
  }) async {
    if (busy) return;
    String why = '';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, change) => AlertDialog(
          scrollable: true,
          title: Text(message),
          content: reason
              ? TextField(
                  maxLength: 500,
                  maxLines: 3,
                  onChanged: (s) => change(() => why = s.trim()),
                  decoration: const InputDecoration(
                    labelText: 'Lý do bắt buộc',
                  ),
                )
              : null,
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Quay lại'),
            ),
            FilledButton(
              onPressed: reason && why.isEmpty
                  ? null
                  : () => Navigator.pop(ctx, true),
              child: Text(
                body['action'] == 'consent' ? 'Đồng ý chuyển' : 'Xác nhận',
              ),
            ),
          ],
        ),
      ),
    );
    if (!mounted || busy || ok != true) return;
    setState(() => busy = true);
    try {
      await ApiService.auth.api.json(
        'POST',
        path,
        body: {...body, if (reason) 'reason': why},
      );
      if (path != '/care/read') ApiService.appointmentChanges.value++;
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Đã cập nhật')));
      if (back) {
        Navigator.pop(context);
      } else {
        refresh();
      }
    } catch (e) {
      if (!mounted) return;
      final stale = e is ApiFailure && e.status == 409;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            stale
                ? 'Dữ liệu đã thay đổi. Hãy kiểm tra lại.'
                : 'Không thể cập nhật. $e',
          ),
        ),
      );
      if (stale) refresh();
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.title),
      actions: [
        IconButton(
          onPressed: busy ? null : refresh,
          tooltip: 'Tải lại',
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: SafeArea(
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 900),
          child: AbsorbPointer(
            absorbing: busy,
            child: RefreshIndicator(
              onRefresh: _pullRefresh,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(16),
                children: [
                if (widget.header != null) widget.header!,
                if (busy) const LinearProgressIndicator(),
                FutureBuilder<dynamic>(
                  future: data,
                  builder: (context, s) {
                    if (s.connectionState != ConnectionState.done) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    if (s.hasError) {
                      return Column(
                        children: [
                          Text('Không tải được dữ liệu. ${s.error}'),
                          OutlinedButton(
                            onPressed: refresh,
                            child: const Text('Thử lại'),
                          ),
                        ],
                      );
                    }
                    final items = widget.show(this, s.data);
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: items.isEmpty
                          ? [const Text('Chưa có dữ liệu phù hợp')]
                          : items,
                    );
                  },
                ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

Widget tile(String title, String info, {VoidCallback? tap}) => Card(
  child: ListTile(
    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
    title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
    subtitle: Text(info),
    trailing: tap == null ? null : const Icon(Icons.chevron_right),
    onTap: tap,
  ),
);
List<Widget> history(Map row) => [
  for (final e in row['history'] ?? [])
    ListTile(
      title: Text(labels[e['action']] ?? e['action']),
      subtitle: Text(
        [stamp(e['created']), if (e['detail'] != null) e['detail']].join(' · '),
      ),
    ),
];
