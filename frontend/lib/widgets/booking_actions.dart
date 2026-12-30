import 'booking_form.dart';
import 'visit_detail_screen.dart';

import 'package:flutter/material.dart';
import '../models/appointment_model.dart';

import '../services/api_service.dart';
import 'api_error.dart';
import 'status_notice.dart';

class BookingActions extends StatefulWidget {
  final Appointment appointment;
  final Future<void> Function() onChanged;
  final bool showDetail;
  const BookingActions({
    super.key,
    required this.appointment,
    required this.onChanged,
    this.showDetail = true,
  });
  @override
  State<BookingActions> createState() => _BookingActionsState();
}

class _BookingActionsState extends State<BookingActions> {
  bool _busy = false;
  Future<void> _cancel() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Hủy lịch hẹn?'),
          content: Text(
            'Lịch #${widget.appointment.id} · ${widget.appointment.displayDoctorName}\n${widget.appointment.scheduleLabel}\nLịch sử vẫn được giữ. Chỗ khám sẽ được giải phóng.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Giữ lịch'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Xác nhận hủy'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
      await ApiService.cancelBooking(
        widget.appointment.id,
        revision: widget.appointment.revision,
      );
      if (mounted) {
        showStatusNotice(
          context,
          tone: NoticeTone.danger,
          title: 'Đã hủy lịch hẹn #${widget.appointment.id}',
          detail: 'Bác sĩ và phòng khám đã nhận được thông báo.',
        );
      }
      await widget.onChanged();
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(apiErrorText(error))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _edit() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final changed = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => BookingEditDialog(appointment: widget.appointment),
      );
      if (changed == true) await widget.onChanged();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.appointment;

    return Wrap(
      spacing: 12,
      children: [
        if (a.parentAppointmentId != null)
          Chip(label: Text('Tái khám · lượt trước #${a.parentAppointmentId}')),
        if (widget.showDetail)
          TextButton.icon(
            onPressed: _busy
                ? null
                : () async {
                    await Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => VisitDetailScreen(appointmentId: a.id),
                      ),
                    );
                    if (mounted) await widget.onChanged();
                  },
            icon: const Icon(Icons.assignment_outlined),
            label: const Text('Xem lượt khám'),
          ),
        if (!a.canReschedule || !a.canCancel)
          Text(
            [1, 4].contains(a.confirmCondition)
                ? 'Đã hết thời hạn tự thay đổi hoặc lịch đã có lượt khám. Vui lòng liên hệ phòng khám.'
                : 'Không thể tự đổi hoặc hủy lịch ở thời điểm này.',
          ),
        if (a.canReschedule)
          TextButton.icon(
            onPressed: _busy ? null : _edit,
            icon: const Icon(Icons.edit_calendar),
            label: const Text('Đổi lịch'),
          ),
        if (a.canCancel)
          TextButton.icon(
            onPressed: _busy ? null : _cancel,
            icon: const Icon(Icons.cancel_outlined),
            label: Text(_busy ? 'Đang xử lý…' : 'Hủy lịch'),
          ),
      ],
    );
  }
}

class BookingEditDialog extends StatelessWidget {
  final Appointment appointment;
  const BookingEditDialog({super.key, required this.appointment});
  @override
  Widget build(BuildContext context) => Dialog.fullscreen(
    child: Scaffold(
      appBar: AppBar(title: const Text('Đổi lịch hẹn')),
      body: SafeArea(
        child: BookingForm(
          appointment: appointment,
          onSaved: () async {
            if (context.mounted) Navigator.pop(context, true);
          },
        ),
      ),
    ),
  );
}
