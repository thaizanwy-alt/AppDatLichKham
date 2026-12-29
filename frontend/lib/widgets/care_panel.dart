import 'package:flutter/material.dart';
import '../services/api_service.dart';

import 'coordination_page.dart';
import 'visit_detail_screen.dart';
import 'doctor_leave.dart';
import 'admin_coordination.dart';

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

class _Bell extends State<StaffBell> {
  int count = 0;
  @override
  void initState() {
    super.initState();
    refresh();
  }

  Future<void> refresh() async {
    try {
      final r = await ApiService.auth.api.json('GET', '/care/alerts');
      if (mounted) setState(() => count = r['count']);
    } catch (_) {
      if (mounted) setState(() => count = 0);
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
        tile(
          "${r['seen'] == null ? 'Chưa đọc · ' : ''}${labels[r['action']] ?? 'Cập nhật lịch'}",
          [
            if (r['booking'] != null) 'Lịch #${r['booking']}',
            if (r['leave_id'] != null) 'Đơn #${r['leave_id']}',
            if (r['action'] != 'BOOKED') stamp(r['created']),
          ].join(' · '),
          tap: () async {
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
                  careDetail(id, admin: widget.admin, doctor: !widget.admin),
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
                    content: Text('Không thể mở thông báo. Vui lòng tải lại.'),
                  ),
                );
              }
            }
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
