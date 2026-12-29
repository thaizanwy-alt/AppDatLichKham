import 'care_panel.dart';
import 'package:flutter/material.dart';
import '../models/booking_time.dart';
import 'coordination_page.dart';
import 'doctor_leave.dart';
import 'patient_offer.dart';

class LeaveQueue extends StatefulWidget {
  const LeaveQueue({super.key});
  @override
  State<LeaveQueue> createState() => _Queue();
}

String dayKey(DateTime d) => d.toIso8601String().substring(0, 10);

class _Queue extends State<LeaveQueue> {
  int page = 1;
  final filters = <String, String>{};
  void filter(String field, String? value) => setState(() {
    page = 1;
    if (value == null || value.isEmpty) {
      filters.remove(field);
    } else {
      filters[field] = value;
    }
  });
  Widget dropdown(String field, String title, List<String> values) =>
      DropdownButton<String>(
        value: filters[field] ?? '',
        items: [
          DropdownMenuItem(value: '', child: Text(title)),
          for (final k in values)
            DropdownMenuItem(value: k, child: Text(labels[k]!)),
        ],
        onChanged: (s) => filter(field, s),
      );
  @override
  Widget build(BuildContext context) => CoordinationPage(
    'Yêu cầu nghỉ',
    Uri(
      path: '/leave',
      queryParameters: {...filters, 'page': '$page'},
    ).toString(),
    (p, list) => [
      if (list.isEmpty) const Text('Không tìm thấy yêu cầu'),
      for (final r in list)
        tile(
          "#${r['id']} · ${r['name']} · ${r['specialty'] ?? '—'}",
          leaveInfo(r),
          tap: () => p.open(review(r['id'])),
        ),
      Wrap(
        alignment: WrapAlignment.center,
        children: [
          TextButton(
            onPressed: page > 1 ? () => setState(() => page--) : null,
            child: const Text('Trang trước'),
          ),
          TextButton(
            onPressed: list.isNotEmpty && page * 15 < list.first['total']
                ? () => setState(() => page++)
                : null,
            child: const Text('Trang sau'),
          ),
        ],
      ),
    ],
    header: Wrap(
      spacing: 16,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        SizedBox(
          width: 230,
          child: TextField(
            decoration: const InputDecoration(
              labelText: 'Tên bác sĩ · Enter để tìm',
            ),
            onSubmitted: (s) => filter('search', s),
          ),
        ),
        dropdown('kind', 'Loại nghỉ', ['NORMAL', 'URGENT']),
        dropdown('state', 'Trạng thái', [
          'PENDING',
          'APPROVED',
          'REJECTED',
          'WITHDRAWN',
        ]),
        TextButton(
          onPressed: () async {
            final d = await showDatePicker(
              context: context,
              firstDate: DateTime(2020),
              lastDate: DateTime(2100),
            );
            if (mounted && d != null) filter('day', dayKey(d));
          },
          child: Text(
            filters.containsKey('day')
                ? clinicDateLabel(filters['day'])
                : 'Ngày nghỉ',
          ),
        ),
        if (filters.containsKey('day'))
          IconButton(
            onPressed: () => filter('day', null),
            icon: const Icon(Icons.clear),
          ),
      ],
    ),
  );
}

Widget review(int id) => CoordinationPage(
  'Yêu cầu #$id',
  '/leave/$id',
  (p, r) => [
    ...leaveDetail(r),
    if (r['state'] == 'PENDING')
      Wrap(
        spacing: 16,
        children: [
          if (r['valid'])
            FilledButton(
              onPressed: () => p.send(
                '/leave/$id/approve',
                {},
                'Duyệt nghỉ và điều phối các lịch còn hiệu lực?',
              ),
              child: const Text('Duyệt nghỉ'),
            ),
          OutlinedButton(
            onPressed: () => p.send(
              '/leave/$id/reject',
              {},
              'Từ chối yêu cầu?',
              reason: true,
            ),
            child: const Text('Từ chối'),
          ),
        ],
      ),
    if (r['state'] == 'APPROVED')
      FilledButton(
        onPressed: () => p.open(queue(id)),
        child: const Text('Mở điều phối'),
      ),
  ],
);
Widget queue([int? leave]) => CoordinationPage(
  'Điều phối lịch',
  leave == null ? '/coordination' : '/coordination?leave=$leave',
  (p, list) => [
    FilledButton.icon(
      onPressed: () => p.open(const CareQueue(admin: true)),
      icon: const Icon(Icons.medical_services),
      label: const Text('Lượt đã tiếp nhận và chuyển giao'),
    ),
    for (final r in list)
      tile(
        "Lịch #${r['booking']} · ${r['patientName']} · ${labels[r['status']]}",
        "${r['name']} · ${r['specialty'] ?? '—'} · ${stamp(r['previous'])}\n${r['leave_id'] == null ? 'Khóa khẩn cấp' : 'Nghỉ ca #${r['leave_id']}'} · Cập nhật ${stamp(r['updated'])}${r['slot'] == null ? '' : "\nChuyển đến ${r['replacement']} · ${stamp(r['slot'])}"}",
        tap: () => p.open(manage(r['id'])),
      ),
  ],
);
Widget manage(
  int id,
) => CoordinationPage('Chi tiết điều phối', '/coordination/$id', (p, r) {
  final body = {'version': r['version']};
  return [
    ...offerSummary(r),
    if (r['state'] == 'SPECIAL')
      const Text(
        'Lượt đã tiếp nhận hoặc có hồ sơ khám. Giữ nguyên bác sĩ và bản nháp. Liên hệ bác sĩ phụ trách.',
      ),
    if (r['state'] == 'OPEN')
      Wrap(
        spacing: 16,
        children: [
          if (r['status'] == 'SENT')
            OutlinedButton(
              onPressed: () =>
                  p.send('/coordination/$id/revoke', body, 'Thu hồi đề xuất?'),
              child: const Text('Thu hồi đề xuất'),
            )
          else
            FilledButton(
              onPressed: () => p.open(Options(id, r['version'])),
              child: const Text('Tìm lịch thay thế'),
            ),
          TextButton(
            onPressed: () => p.send(
              '/coordination/$id/cancel',
              body,
              'Hủy lịch do cơ sở khám?',
              reason: true,
            ),
            child: const Text('Hủy do cơ sở khám'),
          ),
        ],
      ),
    const Divider(),
    const Text('Lịch sử điều phối'),
    for (final o in r['offers'])
      tile(o['name'], "${o['time']} · ${labels[o['state']]}"),
    ...history(r),
  ];
});

class Options extends StatefulWidget {
  final int id, version;
  const Options(this.id, this.version, {super.key});
  @override
  State<Options> createState() => _Options();
}

class _Options extends State<Options> {
  final today = clinicNow();
  late String day = dayKey(today);
  @override
  Widget build(BuildContext context) => CoordinationPage(
    'Tìm lịch thay thế',
    '/coordination/${widget.id}/options?day=$day',
    (p, rows) => [
      if (rows.isEmpty) const Text('Không có giờ phù hợp. Hãy chọn ngày khác.'),
      for (final d in rows)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                Text(d['name']),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final t in d['times'])
                      OutlinedButton(
                        onPressed: () => p.send(
                          '/coordination/${widget.id}/offer',
                          {
                            'version': widget.version,
                            'doctorId': d['id'],
                            'apTime': '${day}T$t:00+07:00',
                          },
                          'Gửi đề xuất ${d['name']} · ${clinicDateLabel(day)} $t?',
                          back: true,
                        ),
                        child: Text(t),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
    ],
    header: Wrap(
      spacing: 8,
      children: [
        for (final date in List.generate(
          7,
          (i) => dayKey(today.add(Duration(days: i))),
        ))
          ChoiceChip(
            selected: date == day,
            label: Text(clinicDateLabel(date)),
            onSelected: (_) => setState(() => day = date),
          ),
      ],
    ),
  );
}
