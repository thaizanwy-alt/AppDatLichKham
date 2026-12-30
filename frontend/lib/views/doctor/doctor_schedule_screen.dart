import 'dart:async';
import '../../widgets/doctor_surface.dart';
import 'package:flutter/material.dart';

import '../../models/appointment_model.dart';
import '../../models/booking_availability.dart';
import '../../models/booking_time.dart';
import '../../services/api_service.dart';
import '../../widgets/api_error.dart';
import '../../widgets/care_panel.dart';
import '../../widgets/clinic_status.dart';
import '../../widgets/status_notice.dart';
import '../../widgets/visit_detail_screen.dart';

enum _StatusFilter {
  all('Tất cả trạng thái'),
  pending('Chờ duyệt'),
  confirmed('Đã xác nhận'),
  received('Đã tiếp nhận'),
  examining('Đang khám'),
  completed('Đã khám'),
  cancelled('Đã hủy'),
  rejected('Từ chối'),
  missed('Vắng mặt');

  const _StatusFilter(this.label);
  final String label;

  bool includes(int status) => switch (this) {
    all => true,
    pending => status == 0,
    confirmed => status == 1 || status == 4,
    received => status == 5,
    examining => status == 6,
    completed => status == 2,
    cancelled => status == -2,
    rejected => status == -1,
    missed => status == 3,
  };
}

class DoctorScheduleScreen extends StatefulWidget {
  final bool active;
  final int pendingRequest;
  final Future<void> Function()? refreshPending;
  final DateTime Function() now;
  const DoctorScheduleScreen({
    super.key,
    this.active = true,
    this.pendingRequest = 0,
    this.refreshPending,
    this.now = DateTime.now,
  });

  @override
  State<DoctorScheduleScreen> createState() => _DoctorScheduleScreenState();
}

class _DoctorScheduleScreenState extends State<DoctorScheduleScreen>
    with WidgetsBindingObserver {
  static const _navy = Color(0xFF14333A);
  _StatusFilter _status = _StatusFilter.all;
  bool _todayOnly = false;
  DateTime? _pickedDate;
  final _scroll = ScrollController();
  int _request = 0;
  List<({Appointment appointment, String patient})> _schedules = [];
  bool _loading = true;
  bool _foreground = true;
  bool _polling = false;
  String? _error;
  Timer? _pollTimer;
  Map<int, int?> _knownStatuses = {};
  bool _hasLoadedOnce = false;
  ({String title, String detail, NoticeTone tone, int appointmentId})?
  _liveBanner;

  @override
  void initState() {
    super.initState();
    if (widget.pendingRequest > 0) _status = _StatusFilter.pending;
    WidgetsBinding.instance.addObserver(this);
    ApiService.appointmentChanges.addListener(_load);
    _schedulePoll();
    _load();
  }

  @override
  void didUpdateWidget(DoctorScheduleScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.pendingRequest != oldWidget.pendingRequest) {
      _status = _StatusFilter.pending;
      _todayOnly = false;
      _pickedDate = null;
    }
    if (widget.active != oldWidget.active) {
      _schedulePoll();
      if (widget.active) unawaited(_load(silent: true));
    }
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _scroll.dispose();
    WidgetsBinding.instance.removeObserver(this);
    ApiService.appointmentChanges.removeListener(_load);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _schedulePoll();
    if (_foreground && widget.active) _load();
  }

  void _schedulePoll() {
    _pollTimer?.cancel();
    _pollTimer = null;
    if (!mounted || !_foreground || !widget.active) return;
    _pollTimer = Timer.periodic(const Duration(seconds: 8), (_) {
      if (mounted &&
          _foreground &&
          widget.active &&
          ModalRoute.of(context)?.isCurrent != false) {
        unawaited(_load(silent: true));
      }
    });
  }

  // Nạp lại lịch mà không làm mất lựa chọn ngày và trạng thái đang xem.
  Future<void> _load({bool silent = false}) async {
    if (silent && (_loading || _polling)) return;
    final auth = ApiService.auth;
    final doctorId = auth.account?.doctorId;
    if (!mounted || !auth.hasSession || doctorId == null) return;
    final epoch = auth.navigationEpoch;
    final request = ++_request;
    bool current() =>
        mounted &&
        request == _request &&
        auth.hasSession &&
        auth.navigationEpoch == epoch &&
        auth.account?.doctorId == doctorId;

    if (silent) {
      _polling = true;
    } else {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final rows = await ApiService.getDoctorAppointments();
      if (!current()) return;
      final schedules =
          [
            for (final row in rows)
              if (row['doctorId'] == doctorId)
                (
                  appointment: Appointment.fromJson(
                    row as Map<String, dynamic>,
                  ),
                  patient:
                      (row['patient']?['name'] as String?)?.trim() ??
                      (row['patientName'] as String?)?.trim() ??
                      '',
                ),
          ]..sort((a, b) {
            final date = a.appointment.apTime.compareTo(b.appointment.apTime);
            return date == 0
                ? a.appointment.id.compareTo(b.appointment.id)
                : date;
          });
      ({String title, String detail, NoticeTone tone, int appointmentId})?
      detected;
      if (_hasLoadedOnce && silent) {
        for (final row in schedules) {
          final a = row.appointment;
          final prev = _knownStatuses[a.id];
          final patientLabel = row.patient.isEmpty
              ? 'Bệnh nhân'
              : row.patient;
          if (prev != null &&
              const [0, 1, 4].contains(prev) &&
              a.confirmCondition == -2 &&
              a.cancelSource == 'SELF') {
            detected = (
              title: 'Bệnh nhân đã hủy lịch #${a.id}',
              detail: '$patientLabel · ${a.scheduleLabel}',
              tone: NoticeTone.danger,
              appointmentId: a.id,
            );
            break;
          }
          if (prev == null && a.confirmCondition == 0) {
            detected = (
              title: 'Có lịch hẹn mới #${a.id} chờ duyệt',
              detail: '$patientLabel · ${a.scheduleLabel}',
              tone: NoticeTone.info,
              appointmentId: a.id,
            );
            break;
          }
        }
      }
      _knownStatuses = {
        for (final row in schedules)
          row.appointment.id: row.appointment.confirmCondition,
      };
      _hasLoadedOnce = true;
      setState(() {
        _schedules = schedules;
        _loading = false;
        if (silent) _error = null;
        if (detected != null) _liveBanner = detected;
      });
      if (detected != null) {
        final alert = detected;
        showStatusNotice(
          context,
          title: alert.title,
          detail: alert.detail,
          tone: alert.tone,
          actionLabel: 'Xem',
          onAction: () => _openVisit(alert.appointmentId),
        );
      }
    } catch (error) {
      if (!current()) return;
      if (!silent) {
        setState(() {
          _error = apiErrorText(error);
          _loading = false;
        });
      }
    } finally {
      if (silent) _polling = false;
    }
  }

  Future<void> _refresh() async {
    final refreshPending = widget.refreshPending;
    await Future.wait([_load(), if (refreshPending != null) refreshPending()]);
  }

  Future<void> _openVisit(int appointmentId) async {
    if (!mounted) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) =>
            VisitDetailScreen(appointmentId: appointmentId, isDoctor: true),
      ),
    );
    if (mounted) await _refresh();
  }

  Future<void> _pickDay(DateTime today) async {
    final date = await showDatePicker(
      context: context,
      initialDate: _pickedDate ?? DateTime(today.year, today.month, today.day),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (!mounted || date == null) return;
    setState(() {
      _todayOnly = false;
      _pickedDate = date;
    });
  }

  @override
  Widget build(BuildContext context) {
    final today = clinicTime(widget.now());
    final day = _todayOnly ? today : _pickedDate;
    final date = day == null ? null : bookingDate(day);
    final pending = _schedules
        .where(
          (row) =>
              _StatusFilter.pending.includes(row.appointment.confirmCondition),
        )
        .length;
    final visible = _schedules.where((row) {
      final appointment = row.appointment;
      return _status.includes(appointment.confirmCondition) &&
          (date == null || appointment.calendarDay == date);
    }).toList();

    return Scaffold(
      backgroundColor: const Color(0xFFF3F7F7),
      appBar: AppBar(
        title: const Text('Lịch hẹn của tôi'),
        backgroundColor: doctorBackground,
        foregroundColor: doctorInk,
        centerTitle: false,
        actions: [
          const StaffBell(),
          IconButton(
            tooltip: 'Làm mới lịch',
            onPressed: _refresh,
            icon: const DoctorIcon('refresh'),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Giờ Việt Nam (UTC+7)'),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    ChoiceChip(
                      key: const ValueKey('doctor-schedule-today'),
                      label: const Text('Hôm nay'),
                      selected: _todayOnly,
                      onSelected: (_) => setState(() {
                        _todayOnly = true;
                        _pickedDate = null;
                      }),
                    ),
                    ChoiceChip(
                      label: const Text('Tất cả ngày'),
                      selected: day == null,
                      onSelected: (_) => setState(() {
                        _todayOnly = false;
                        _pickedDate = null;
                      }),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => _pickDay(today),
                      icon: const Icon(Icons.calendar_month_outlined),
                      label: Text(
                        _pickedDate == null
                            ? 'Chọn ngày'
                            : '${_pickedDate!.day}/${_pickedDate!.month}/${_pickedDate!.year}',
                      ),
                    ),
                  ],
                ),
                InputDecorator(
                  decoration: const InputDecoration(labelText: 'Trạng thái'),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<_StatusFilter>(
                      key: const ValueKey('doctor-schedule-status'),
                      isExpanded: true,
                      isDense: true,
                      value: _status,
                      onChanged: (value) {
                        if (value != null) setState(() => _status = value);
                      },
                      items: [
                        for (final status in _StatusFilter.values)
                          DropdownMenuItem(
                            value: status,
                            child: Text(
                              status == _StatusFilter.pending &&
                                      !_loading &&
                                      _error == null
                                  ? '${status.label} ($pending)'
                                  : status.label,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: Column(
              children: [
                if (_liveBanner case final banner?)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: LiveStatusBanner(
                      title: banner.title,
                      detail: banner.detail,
                      tone: banner.tone,
                      onOpen: () => _openVisit(banner.appointmentId),
                      onDismiss: () => setState(() => _liveBanner = null),
                    ),
                  ),
                Expanded(
                  child: _loading
                      ? const Center(child: CircularProgressIndicator())
                      : _error != null
                      ? ApiErrorPanel(message: _error!, retry: _refresh)
                      : visible.isEmpty
                      ? RefreshIndicator(
                          onRefresh: _refresh,
                          child: ListView(
                            physics: const AlwaysScrollableScrollPhysics(),
                            children: const [
                              SizedBox(height: 120),
                              Center(
                                child: Text(
                                  'Không có lịch hẹn phù hợp.',
                                  textAlign: TextAlign.center,
                                ),
                              ),
                            ],
                          ),
                        )
                      : RefreshIndicator(
                          onRefresh: _refresh,
                          child: ListView.builder(
                            key: const PageStorageKey('doctor-appointments'),
                            controller: _scroll,
                            physics: const AlwaysScrollableScrollPhysics(),
                            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                            itemCount: visible.length,
                            itemBuilder: (context, index) {
                              final row = visible[index];
                              final appointment = row.appointment;
                              final followup =
                                  appointment.isFollowup ||
                                  appointment.confirmCondition == 4;
                              final note = appointment.note?.trim();
                              return Card(
                                color: Colors.white,
                                elevation: 0,
                                child: ListTile(
                                  key: ValueKey(
                                    'doctor-appointment-${appointment.id}',
                                  ),
                                  title: Text(
                                    row.patient.isEmpty
                                        ? 'Bệnh nhân chưa rõ'
                                        : row.patient,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium
                                        ?.copyWith(
                                          color: _navy,
                                          fontWeight: FontWeight.w700,
                                        ),
                                  ),
                                  subtitle: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '#${appointment.id} · ${appointment.scheduleLabel}',
                                      ),
                                      const SizedBox(height: 6),
                                      Wrap(
                                        spacing: 8,
                                        runSpacing: 6,
                                        children: [
                                          ClinicStatus.appointment(
                                            appointment.confirmCondition,
                                            source: appointment.cancelSource,
                                            care: appointment.care,
                                          ),
                                          if (followup)
                                            const ClinicStatus(
                                              'Tái khám',
                                              tone: ClinicStatusTone.info,
                                            ),
                                        ],
                                      ),
                                      if (note != null && note.isNotEmpty)
                                        Padding(
                                          padding: const EdgeInsets.only(
                                            top: 6,
                                          ),
                                          child: Text(
                                            note,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                    ],
                                  ),
                                  trailing: const DoctorIcon('arrow'),
                                  onTap: () => _openVisit(appointment.id),
                                ),
                              );
                            },
                          ),
                        ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
