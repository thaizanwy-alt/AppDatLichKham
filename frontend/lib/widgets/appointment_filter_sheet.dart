import 'package:flutter/material.dart';
import '../models/appointment_model.dart';
import '../models/booking_availability.dart';
import '../models/booking_time.dart';

/// Draft filters remain local to the sheet until Apply (or explicit Clear).
class AppointmentFilterSheet extends StatefulWidget {
  final AppointmentFilter initial;
  final Map<int, String> doctors;
  const AppointmentFilterSheet({
    super.key,
    required this.initial,
    required this.doctors,
  });
  @override
  State<AppointmentFilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<AppointmentFilterSheet> {
  late int? _status, _doctor;
  late AppointmentKind _kind;
  late String? _from, _to;
  String? _error;
  @override
  void initState() {
    super.initState();
    _status = widget.initial.status;
    _doctor = widget.initial.doctorId;
    if (_doctor != null && !widget.doctors.containsKey(_doctor)) _doctor = null;
    _kind = widget.initial.kind;
    _from = widget.initial.from;
    _to = widget.initial.to;
  }

  Future<void> _date(bool from) async {
    final value = from ? _from : _to;
    final vn = clinicNow();
    final day = await showDatePicker(
      context: context,
      initialDate: value == null
          ? DateTime(vn.year, vn.month, vn.day)
          : DateTime.parse(value),
      firstDate: DateTime(1900),
      lastDate: DateTime(2100, 12, 31),
    );
    if (day != null && mounted)
      setState(() {
        if (from) {
          _from = bookingDate(day);
        } else {
          _to = bookingDate(day);
        }
        _error = null;
      });
  }

  String label(String? day) => day == null
      ? 'Chưa giới hạn'
      : '${day.substring(8, 10)}/${day.substring(5, 7)}/${day.substring(0, 4)}';
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Expanded(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Lọc lịch hẹn',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<int>(
                key: const ValueKey('filter-status'),
                initialValue: _status,
                isExpanded: true,
                itemHeight: MediaQuery.textScalerOf(context).scale(48),
                isDense: false,
                decoration: const InputDecoration(
                  labelText: 'Trạng thái',
                  border: OutlineInputBorder(),
                ),
                items: [
                  const DropdownMenuItem<int>(
                    value: null,
                    child: Text('Tất cả trạng thái'),
                  ),
                  for (final s in [0, 1, 2, 3, 4, 5, 6, -1, -2])
                    DropdownMenuItem(
                      value: s,
                      child: Text(appointmentStatus(s)),
                    ),
                ],
                onChanged: (v) => setState(() => _status = v),
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<AppointmentKind>(
                key: const ValueKey('filter-kind'),
                initialValue: _kind,
                isExpanded: true,
                itemHeight: MediaQuery.textScalerOf(context).scale(48),
                isDense: false,
                decoration: const InputDecoration(
                  labelText: 'Loại lịch',
                  border: OutlineInputBorder(),
                ),
                items: const [
                  DropdownMenuItem(
                    value: AppointmentKind.all,
                    child: Text('Tất cả loại lịch'),
                  ),
                  DropdownMenuItem(
                    value: AppointmentKind.first,
                    child: Text('Khám lần đầu'),
                  ),
                  DropdownMenuItem(
                    value: AppointmentKind.followup,
                    child: Text('Tái khám'),
                  ),
                ],
                onChanged: (v) => setState(() => _kind = v!),
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<int>(
                key: const ValueKey('filter-doctor'),
                initialValue: _doctor,
                isExpanded: true,
                itemHeight: MediaQuery.textScalerOf(context).scale(48),
                isDense: false,
                decoration: const InputDecoration(
                  labelText: 'Bác sĩ',
                  border: OutlineInputBorder(),
                ),
                items: [
                  const DropdownMenuItem<int>(
                    value: null,
                    child: Text('Tất cả bác sĩ'),
                  ),
                  for (final d in widget.doctors.entries)
                    DropdownMenuItem(
                      value: d.key,
                      child: Text('${d.value} · BS-${d.key}'),
                    ),
                ],
                onChanged: (v) => setState(() => _doctor = v),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                key: const ValueKey('filter-from'),
                onPressed: () => _date(true),
                icon: const Icon(Icons.date_range),
                label: Text('Từ ngày: ${label(_from)}'),
              ),
              OutlinedButton.icon(
                key: const ValueKey('filter-to'),
                onPressed: () => _date(false),
                icon: const Icon(Icons.date_range),
                label: Text('Đến ngày: ${label(_to)}'),
              ),
              if (_from != null || _to != null)
                TextButton(
                  onPressed: () => setState(() {
                    _from = null;
                    _to = null;
                    _error = null;
                  }),
                  child: const Text('Bỏ giới hạn ngày'),
                ),
              const Text(
                'Theo ngày khám tại Việt Nam, gồm cả ngày bắt đầu và kết thúc. Tái khám xác định bằng liên kết lượt nguồn.',
              ),
              if (_error != null)
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
            ],
          ),
        ),
      ),
      SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Wrap(
            alignment: WrapAlignment.end,
            spacing: 12,
            runSpacing: 8,
            children: [
              TextButton(
                onPressed: () =>
                    Navigator.pop(context, const AppointmentFilter()),
                child: const Text('Xóa bộ lọc'),
              ),
              FilledButton(
                key: const ValueKey('apply-filter'),
                onPressed: () {
                  if (_from != null &&
                      _to != null &&
                      _from!.compareTo(_to!) > 0) {
                    setState(
                      () => _error =
                          'Ngày bắt đầu phải trước hoặc bằng ngày kết thúc.',
                    );
                    return;
                  }
                  Navigator.pop(
                    context,
                    AppointmentFilter(
                      status: _status,
                      doctorId: _doctor,
                      kind: _kind,
                      from: _from,
                      to: _to,
                    ),
                  );
                },
                child: const Text('Áp dụng'),
              ),
            ],
          ),
        ),
      ),
    ],
  );
}
