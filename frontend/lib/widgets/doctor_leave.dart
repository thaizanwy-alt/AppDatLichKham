import 'package:flutter/material.dart';
import '../models/booking_time.dart';
import 'coordination_page.dart';

String period(Map r) =>
    '${clinicDateLabel(r['day'])} · ${r['start']}–${r['finish']}';
String leaveInfo(Map r) =>
    '${period(r)}\n${labels[r['kind']]} · ${labels[r['state']]} · ${r['state'] == 'APPROVED' ? r['impacted'] : r['affected']} lịch\nGửi ${stamp(r['created'])}';
List<Widget> leaveDetail(Map r) => [
  tile('#${r['id']} · ${r['name']} · ${r['specialty'] ?? '—'}', leaveInfo(r)),
  tile(
    'Lý do nghỉ',
    [r['reason'], if (r['note'] != null) r['note']].join('\n'),
  ),
  if (r['rejection'] != null) tile('Lý do từ chối', r['rejection']),
  if (r['state'] == 'PENDING')
    for (final a in r['bookings'])
      Text(
        'Lịch #${a['id']} · ${a['time']} · ${appointmentStatus(a['phase'])}',
      ),
  ...history(r),
];
Widget myLeave([int page = 1]) => CoordinationPage(
  'Nghỉ ca',
  '/leave?page=$page',
  (p, data) => [
    FilledButton.icon(
      onPressed: () => p.open(const LeaveForm()),
      icon: const Icon(Icons.add),
      label: const Text('Đăng ký nghỉ'),
    ),
    if (data.isEmpty) const Text('Chưa gửi yêu cầu nào'),
    for (final r in data)
      tile(
        "Yêu cầu #${r['id']}",
        leaveInfo(r),
        tap: () => p.open(
          CoordinationPage(
            'Chi tiết nghỉ',
            '/leave/${r['id']}',
            (q, d) => [
              ...leaveDetail(d),
              if (d['state'] == 'PENDING')
                OutlinedButton(
                  onPressed: () => q.send(
                    '/leave/${r['id']}/withdraw',
                    {},
                    'Rút yêu cầu nghỉ?',
                  ),
                  child: const Text('Rút yêu cầu'),
                ),
            ],
          ),
        ),
      ),
    if (data.isNotEmpty && data.first['total'] > page * 15)
      TextButton(
        onPressed: () => p.open(myLeave(page + 1)),
        child: const Text('Trang sau'),
      ),
  ],
);

class LeaveForm extends StatefulWidget {
  const LeaveForm({super.key});
  @override
  State<LeaveForm> createState() => _Form();
}

class _Form extends State<LeaveForm> {
  int? id;
  String kind = 'NORMAL', why = '', note = '';
  @override
  Widget build(BuildContext context) => CoordinationPage(
    'Đăng ký nghỉ',
    '/leave/shifts',
    (p, rows) => [
      if (rows.isEmpty)
        const Text('Không có ca phù hợp')
      else ...[
        const Text('Chọn ngày và ca đã phân công'),
        for (final r in rows)
          Card(
            child: ListTile(
              selected: id == r['assignment'],
              leading: Icon(
                id == r['assignment']
                    ? Icons.check_circle
                    : Icons.circle_outlined,
              ),
              title: Text(period(r)),
              subtitle: Text("${r['affected']} lịch bị ảnh hưởng"),
              onTap: () => setState(() => id = r['assignment']),
            ),
          ),
        Wrap(
          spacing: 8,
          children: [
            for (final k in ['NORMAL', 'URGENT'])
              ChoiceChip(
                label: Text(labels[k]!),
                selected: kind == k,
                onSelected: (_) => setState(() => kind = k),
              ),
          ],
        ),
        Text(
          kind == 'URGENT'
              ? 'Tạm ngừng nhận lịch mới ngay khi gửi.'
              : 'Vẫn nhận lịch mới đến khi được duyệt.',
        ),
        TextField(
          maxLength: 500,
          maxLines: 2,
          decoration: const InputDecoration(labelText: 'Lý do nghỉ'),
          onChanged: (s) => setState(() => why = s.trim()),
        ),
        TextField(
          maxLength: 500,
          decoration: const InputDecoration(labelText: 'Ghi chú (tùy chọn)'),
          onChanged: (s) => note = s,
        ),
        FilledButton(
          onPressed: why.isEmpty || !rows.any((e) => e['assignment'] == id)
              ? null
              : () => p.send(
                  '/leave',
                  {'assignment': id, 'kind': kind, 'reason': why, 'note': note},
                  'Gửi yêu cầu nghỉ?',
                  back: true,
                ),
          child: const Text('Gửi yêu cầu'),
        ),
      ],
    ],
  );
}
