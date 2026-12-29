import 'dart:async';
import 'package:flutter/material.dart';
import 'coordination_page.dart';

List<Widget> offerSummary(Map c) => [
  tile(
    "Lịch #${c['booking']} · ${labels[c['status']]}",
    "Phòng khám cần đổi lịch do bác sĩ nghỉ ca.\n${c['name']} · ${c['specialty'] ?? '—'}\n${stamp(c['previous'])}",
  ),
  if (c['slot'] != null)
    tile(
      c['status'] == 'SENT' ? 'Phương án thay thế' : 'Phương án gần nhất',
      "${c['replacement']} · ${c['field'] ?? '—'}\n${stamp(c['slot'])}\nHạn phản hồi: ${stamp(c['expires'])}",
    ),
];

class OfferButtons extends StatefulWidget {
  final Map row;
  final VoidCallback refresh;
  final void Function(String, String) respond;
  const OfferButtons(this.row, this.refresh, this.respond, {super.key});
  @override
  State<OfferButtons> createState() => _Buttons();
}

class _Buttons extends State<OfferButtons> {
  Timer? expiry;
  void schedule() {
    expiry?.cancel();
    if (widget.row['status'] == 'SENT') {
      final left = DateTime.parse(
        widget.row['expires'],
      ).difference(DateTime.now());
      if (!left.isNegative) {
        expiry = Timer(left + const Duration(seconds: 1), widget.refresh);
      }
    }
  }

  @override
  void initState() {
    super.initState();
    schedule();
  }

  @override
  void didUpdateWidget(OfferButtons old) {
    super.didUpdateWidget(old);
    schedule();
  }

  @override
  void dispose() {
    expiry?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.row;
    final active =
        r['status'] == 'SENT' &&
        DateTime.parse(r['expires']).isAfter(DateTime.now());
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (active)
          FilledButton(
            onPressed: () => widget.respond(
              'accept',
              'Đồng ý lịch mới và chờ bác sĩ xác nhận?',
            ),
            child: const Text('Đồng ý lịch mới'),
          ),
        if (active || r['status'] == 'EXPIRED')
          OutlinedButton(
            onPressed: () => widget.respond('other', 'Yêu cầu phương án khác?'),
            child: const Text('Yêu cầu lịch khác'),
          ),
        if (r['state'] == 'OPEN')
          TextButton(
            onPressed: () => widget.respond(
              'decline',
              'Hủy lịch do cơ sở khám thay đổi ca?',
            ),
            child: const Text('Hủy lịch do bác sĩ nghỉ'),
          ),
      ],
    );
  }
}

Widget patientOffer(int id) => CoordinationPage(
  'Điều phối lịch',
  '/coordination/$id',
  (p, r) => [
    ...offerSummary(r),
    OfferButtons(
      r,
      p.refresh,
      (action, question) => p.send(
        '/coordination/$id/$action',
        {'version': r['version']},
        question,
        back: true,
      ),
    ),
  ],
);
