import 'dart:async';
import 'package:flutter/material.dart';
import '../services/api_service.dart';
import '../views/admin/admin_records_screen.dart';

import 'coordination_page.dart';
import 'visit_detail_screen.dart';
import 'doctor_leave.dart';
import 'admin_coordination.dart';
import 'status_notice.dart';

const careNames = {
  'PAUSED': 'Tạm gián đoạn',
  'REQUEST': 'Cần chuyển giao',
  'PATIENT': 'Chờ bệnh nhân đồng ý',
  'DOCTOR': 'Chờ bác sĩ nhận',
  'SUPPORT': 'Cần hỗ trợ',
  'CLOSED': 'Kết thúc chưa hoàn thành',
  'ACTIVE': 'Đang khám',
  'PENDING': 'Chờ duyệt',
  'CONFIRMED': 'Đã xác nhận',
  'CHECKED': 'Đã tiếp nhận',
  'HOLD': 'Đề xuất giữ chỗ',
  'INCOMING': 'Đang được đề xuất',
};
String careTitle(Map r) =>
    careNames[r['care']] ??
    (r['confirmCondition'] == 2
        ? 'Đã hoàn thành'
        : r['startedAt'] != null
        ? 'Đang khám'
        : r['checkedInAt'] != null
        ? 'Đã tiếp nhận'
        : 'Chưa tiếp nhận');
Widget careDetail(
  int id, {
  bool admin = false,
  bool doctor = false,
}) => CoordinationPage('Hỗ trợ lượt #$id', '/care/$id', (p, r) {
  final s = r['care'];
  Widget button(
    String action,
    String label, {
    bool reason = false,
  }) => OutlinedButton(
    onPressed: () => p.send(
      '/care/$id',
      {'revision': r['revision'], 'action': action},
      action == 'consent'
          ? 'Đồng ý chuyển lượt #$id sang ${r['replacement'] ?? 'bác sĩ được đề xuất'}? Cần chờ bác sĩ tiếp nhận trước khi chuyển.'
          : '$label · lượt #$id?',
      reason: reason,
      back: true,
    ),
    child: Text(label),
  );
  if (r['incoming'] == true) {
    return [
      const Text(
        'Bạn được đề nghị nhận lượt khám. Chỉ mở hồ sơ sau khi đồng ý.',
      ),
      button('accept', 'Đồng ý tiếp nhận'),
      button('decline', 'Từ chối tiếp nhận'),
    ];
  }
  return [
    tile(
      careTitle(r),
      [
        "Bác sĩ phụ trách: ${r['doctorName']} · ${r['specialty'] ?? '—'}",
        if (r['replacement'] != null) "Bác sĩ đề xuất: ${r['replacement']}",
        if (r['overdue'] == true) 'Đã hết ca',
        if (r['startedAt'] != null) "Bắt đầu: ${stamp(r['startedAt'])}",
        if (r['pausedAt'] != null) "Gián đoạn: ${stamp(r['pausedAt'])}",
      ].join('\n'),
    ),
    if (!admin && !doctor && s != null && s != 'CLOSED') ...[
      const Text(
        'Phòng khám cần hỗ trợ để tiếp tục lượt khám. Bạn có thể yêu cầu hỗ trợ mà không công bố kết quả.',
      ),
      if (s == 'PATIENT') ...[
        button('consent', 'Đồng ý chuyển giao'),
        button('other', 'Yêu cầu bác sĩ khác'),
      ],
      if (s == 'DOCTOR') const Text('Vui lòng chờ bác sĩ mới xác nhận.'),
      if (s != 'SUPPORT') button('support', 'Yêu cầu hỗ trợ hoặc kết thúc'),
    ],
    if (doctor)
      FilledButton(
        onPressed: () =>
            p.open(VisitDetailScreen(appointmentId: id, isDoctor: true)),
        child: const Text('Mở lượt khám'),
      ),
    if (admin &&
        [1, 4].contains(r['confirmCondition']) &&
        r['checkedInAt'] != null &&
        s != 'CLOSED') ...[
      if (s == 'SUPPORT')
        button(
          'close',
          'Kết thúc theo yêu cầu hỗ trợ, không cấp phiếu kết quả',
          reason: true,
        ),
      if (['PATIENT', 'DOCTOR', 'REQUEST', 'SUPPORT'].contains(s))
        button('withdraw', 'Thu hồi và trả về bác sĩ phụ trách'),
      if (['PAUSED', 'REQUEST', 'SUPPORT'].contains(s) ||
          (s == null && r['startedAt'] == null))
        FilledButton(
          onPressed: () async {
            await p.open(
              CoordinationPage(
                'Chọn bác sĩ tiếp nhận',
                '/care/$id/options',
                (q, rows) => [
                  if (rows.isEmpty)
                    const Text(
                      'Không có bác sĩ cùng chuyên khoa đủ điều kiện tại thời điểm này.',
                    ),
                  for (final d in rows)
                    tile(
                      d['name'],
                      d['specialty'],
                      tap: () => q.send(
                        '/care/$id',
                        {
                          'revision': r['revision'],
                          'action': 'offer',
                          'target': d['id'],
                        },
                        "Đề xuất ${d['name']}?",
                        back: true,
                      ),
                    ),
                ],
              ),
            );
          },
          child: const Text('Đề xuất bác sĩ thay thế'),
        ),
      if (s == null && r['startedAt'] != null)
        const Text('Bác sĩ cần lưu và tạm gián đoạn trước khi chuyển giao.'),
    ],
  ];
});

class CareQueue extends StatefulWidget {
  final bool admin;
  const CareQueue({required this.admin, super.key});
  @override
  State<CareQueue> createState() => _CareQueueState();
}

class _CareQueueState extends State<CareQueue> {
  String filter = 'Tất cả';
  bool include(Map r) => switch (filter) {
    'Tất cả' => true,
    'Chưa tiếp nhận' => r['checkedInAt'] == null,
    'Đã chuyển giao' => r['transferred'] == true,
    'Hết ca' =>
      r['overdue'] == true &&
          r['care'] != 'CLOSED' &&
          r['confirmCondition'] != 2,
    'Đã tiếp nhận' => r['checkedInAt'] != null && r['startedAt'] == null,
    _ => careTitle(r) == filter,
  };
  @override
  Widget build(BuildContext context) => CoordinationPage(
    'Lượt cần xử lý',
    '/care',
    (p, data) {
      final rows = data.where((r) => include(r)).toList();
      return [
        if (rows.isEmpty) const Text('Không có lượt phù hợp'),
        for (final r in rows)
          tile(
            [
              '#${r['id']}',
              if (r['patientName']?.toString().trim().isNotEmpty == true)
                r['patientName'],
              careTitle(r),
            ].join(' · '),
            [
              if (r['doctorName'] != null) r['doctorName'],
              if (r['replacement'] != null) "Chuyển đến ${r['replacement']}",
              if (r['startedAt'] != null) 'Bắt đầu ${stamp(r['startedAt'])}',
              if (r['pausedAt'] != null) 'Gián đoạn ${stamp(r['pausedAt'])}',
              if (r['careUpdated'] != null)
                'Cập nhật ${stamp(r['careUpdated'])}',
              if (r['overdue'] == true) 'Đã hết ca',
            ].join(' · '),
            tap: () => p.open(
              careDetail(r['id'], admin: widget.admin, doctor: !widget.admin),
            ),
          ),
      ];
    },
    header: Wrap(
      spacing: 8,
      children: [
        for (final f in [
          'Tất cả',
          'Chưa tiếp nhận',
          'Cần hỗ trợ',
          'Đã tiếp nhận',
          'Tạm gián đoạn',
          'Cần chuyển giao',
          'Chờ bệnh nhân đồng ý',
          'Chờ bác sĩ nhận',
          'Đã chuyển giao',
          'Hết ca',
        ])
          ChoiceChip(
            label: Text(f),
            selected: filter == f,
            onSelected: (_) => setState(() => filter = f),
          ),
      ],
    ),
  );
}

Widget lockReview(int id) => CoordinationPage(
  'Kiểm tra trước khi khóa',
  '/care/locks/$id',
  (p, data) => [
    for (final k in careNames.keys)
      if (data.any((r) => r['kind'] == k))
        Text('${careNames[k]} · ${data.where((r) => r['kind'] == k).length}'),
    if (data.isEmpty)
      const Text(
        'Không còn lịch cần xử lý. Có thể quay lại khóa thông thường.',
      ),
    for (final r in data)
      tile(
        "Lịch #${r['id']}",
        careNames[r['kind']] ?? 'Cần xử lý',
        tap: () => p.open(
          r['kind'] == 'HOLD' ? queue() : careDetail(r['id'], admin: true),
        ),
      ),
    FilledButton(
      onPressed: () => p.send(
        '/care/locks/$id',
        {'confirmed': true},
        'Khóa khẩn cấp BS-$id và dừng truy cập ngay?',
        reason: true,
        back: true,
      ),
      child: const Text('Khóa khẩn cấp'),
    ),
  ],
);

class StaffBell extends StatefulWidget {
  final bool admin;
  const StaffBell({this.admin = false, super.key});
  @override
  State<StaffBell> createState() => _Bell();
}

class _Bell extends State<StaffBell> with WidgetsBindingObserver {
  int count = 0;
  bool _foreground = true;
  bool _fetching = false;
  Timer? _pollTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ApiService.appointmentChanges.addListener(_onChanged);
    _schedulePoll();
    unawaited(refresh());
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    ApiService.appointmentChanges.removeListener(_onChanged);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _schedulePoll();
    if (_foreground) unawaited(refresh());
  }

  void _onChanged() {
    if (mounted) unawaited(refresh());
  }

  void _schedulePoll() {
    _pollTimer?.cancel();
    _pollTimer = null;
    if (!mounted || !_foreground) return;
    _pollTimer = Timer.periodic(const Duration(seconds: 8), (_) {
      if (mounted &&
          _foreground &&
          ModalRoute.of(context)?.isCurrent != false) {
        unawaited(refresh());
      }
    });
  }

  Future<void> refresh() async {
    if (!mounted || _fetching || !ApiService.auth.hasSession) return;
    final epoch = ApiService.auth.navigationEpoch;
    _fetching = true;
    try {
      final r = await ApiService.auth.api.json('GET', '/care/alerts');
      if (mounted &&
          ApiService.auth.hasSession &&
          ApiService.auth.navigationEpoch == epoch &&
          r is Map &&
          r['count'] is int) {
        final next = r['count'] as int;
        if (next != count) setState(() => count = next);
      }
    } catch (_) {
      // Keep last known count on transient network error.
    } finally {
      _fetching = false;
    }
  }

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'Thông báo nội bộ',
    icon: Badge.count(
      count: count,
      isLabelVisible: count > 0,
      child: const Icon(Icons.notifications_outlined),
    ),
    onPressed: () async {
      await Navigator.push(
        context,
        MaterialPageRoute<void>(builder: (_) => Alerts(widget.admin)),
      );
      await refresh();
    },
  );
}

class Alerts extends StatefulWidget {
  final bool admin;
  const Alerts(this.admin, {super.key});
  @override
  State<Alerts> createState() => _Alerts();
}

class _Alerts extends State<Alerts> {
  bool unread = false;
  int page = 1;
  Future<void> read(CoordinationState p, String key) async {
    await ApiService.auth.api.json('POST', '/care/read', body: {'key': key});
    p.refresh();
  }

  @override
  Widget build(BuildContext context) => CoordinationPage(
    'Thông báo nội bộ',
    '/care/alerts?unread=$unread&page=$page',
    (p, data) => [
      Wrap(
        spacing: 10,
        children: [
          FilterChip(
            label: Text(unread ? 'Chưa đọc' : 'Tất cả'),
            selected: unread,
            onSelected: (v) => setState(() {
              page = 1;
              unread = v;
            }),
          ),
          TextButton(
            onPressed: () =>
                p.send('/care/read', {'key': 'all'}, 'Đánh dấu tất cả đã đọc?'),
            child: const Text('Đánh dấu tất cả đã đọc'),
          ),
        ],
      ),
      if (data['rows'].isEmpty) const Text('Không còn thông báo'),
      for (final r in data['rows'])
        Builder(
          builder: (_) {
            final isUnread = r['seen'] == null;
            final isDoctorCancel =
                r['action'] == 'CLINIC_CANCEL' &&
                r['leave_id'] == null &&
                '${r['key']}'.startsWith('e');
            final style = noticeStyleFor(
              r['action'] as String?,
              cancelSource: isDoctorCancel ? 'DOCTOR' : null,
            );
            final title =
                "${isUnread ? 'Chưa đọc · ' : ''}${isDoctorCancel ? 'Bác sĩ đã hủy lịch hẹn' : (labels[r['action']] ?? 'Cập nhật lịch')}";
            final subtitle = [
              if (r['booking'] != null) 'Lịch #${r['booking']}',
              if (r['leave_id'] != null) 'Đơn #${r['leave_id']}',
              if (r['action'] != 'BOOKED') stamp(r['created']),
            ].join(' · ');
            return Card(
              margin: const EdgeInsets.only(bottom: 10),
              elevation: isUnread ? 1.5 : 0.4,
              color: isUnread ? style.tint : Colors.white,
              clipBehavior: Clip.antiAlias,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(
                  color: isUnread
                      ? style.accent.withValues(alpha: 0.35)
                      : const Color(0xFFDDE7E7),
                ),
              ),
              child: InkWell(
                onTap: () async {
                  try {
                    await read(p, r['key']);
                    if (!p.mounted) return;
                    final id = r['booking'], l = r['leave_id'];
                    if (id == null) {
                      await p.open(
                        l == null
                            ? CareQueue(admin: widget.admin)
                            : widget.admin
                            ? review(l)
                            : myLeave(),
                      );
                    } else if (widget.admin &&
                        r['action'] == 'CLINIC_CANCEL' &&
                        l == null &&
                        '${r['key']}'.startsWith('e')) {
                      await p.open(adminAppointmentRecordScreen(id));
                    } else if (widget.admin &&
                        [
                          'LEAVE_IMPACT',
                          'NEW_OFFER',
                          'OTHER_REQUEST',
                          'EXPIRED',
                          'OFFER_REVOKED',
                          'CLINIC_CANCEL',
                          'REASSIGNED',
                        ].contains(r['action'])) {
                      await p.open(queue(l));
                    } else if (widget.admin || r['action'] == 'HAND_CONSENT') {
                      await p.open(
                        careDetail(
                          id,
                          admin: widget.admin,
                          doctor: !widget.admin,
                        ),
                      );
                    } else {
                      await p.open(
                        VisitDetailScreen(appointmentId: id, isDoctor: true),
                      );
                    }
                  } catch (_) {
                    if (p.mounted) {
                      ScaffoldMessenger.of(p.context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Không thể mở thông báo. Vui lòng tải lại.',
                          ),
                        ),
                      );
                    }
                  }
                },
                child: Container(
                  decoration: BoxDecoration(
                    border: Border(
                      left: BorderSide(
                        color: isUnread
                            ? style.accent
                            : style.accent.withValues(alpha: 0.45),
                        width: 4,
                      ),
                    ),
                  ),
                  padding: const EdgeInsets.all(12),
                  child: Row(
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
                                if (isUnread)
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
                              title,
                              style: TextStyle(
                                color: const Color(0xFF142F38),
                                fontWeight: isUnread
                                    ? FontWeight.w700
                                    : FontWeight.w600,
                                fontSize: 14,
                              ),
                            ),
                            if (subtitle.isNotEmpty) ...[
                              const SizedBox(height: 3),
                              Text(
                                subtitle,
                                style: const TextStyle(
                                  color: Color(0xFF476066),
                                  fontSize: 12.5,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const Icon(Icons.chevron_right, color: Color(0xFF5D767D)),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      Wrap(
        children: [
          if (page > 1)
            TextButton(
              onPressed: () => setState(() => page--),
              child: const Text('Trang trước'),
            ),
          if (data['rows'].length == 25)
            TextButton(
              onPressed: () => setState(() => page++),
              child: const Text('Trang sau'),
            ),
        ],
      ),
    ],
  );
}
