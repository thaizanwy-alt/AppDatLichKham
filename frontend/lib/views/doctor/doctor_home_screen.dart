import 'dart:async';
import '../../widgets/care_panel.dart';
import 'package:flutter/material.dart';

import '../../models/appointment_model.dart';
import '../../models/doctor_model.dart';
import '../../widgets/doctor_surface.dart';
import '../../widgets/clinic_status.dart';
import '../patient/widgets/doctor_public_avatar.dart';
import '../../models/booking_time.dart';
import '../../services/api_service.dart';
import '../../widgets/api_error.dart';
import '../../widgets/visit_detail_screen.dart';

class DoctorHomeScreen extends StatefulWidget {
  final bool active;
  final int? pendingCount;
  final bool pendingFailed;
  final Future<void> Function() refreshPending;
  final VoidCallback openPending;
  final VoidCallback openShifts;
  final VoidCallback? openPatients, openAppointments;
  final DateTime Function() now;

  const DoctorHomeScreen({
    super.key,
    required this.active,
    required this.pendingCount,
    required this.pendingFailed,
    required this.refreshPending,
    required this.openPending,
    required this.openShifts,
    this.openPatients,
    this.openAppointments,
    this.now = DateTime.now,
  });

  @override
  State<DoctorHomeScreen> createState() => _DoctorHomeScreenState();
}

class _DoctorHomeScreenState extends State<DoctorHomeScreen>
    with WidgetsBindingObserver {
  List<({Appointment appointment, String patient})> _appointments = [];
  Doctor? _doctor;
  bool _loading = true;
  bool _foreground = true;
  bool _polling = false;
  String? _error;
  int _request = 0;
  Timer? _pollTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ApiService.appointmentChanges.addListener(_onAppointmentChanges);
    _schedulePoll();
    if (widget.active) _load();
  }

  @override
  void didUpdateWidget(DoctorHomeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active != oldWidget.active) {
      _schedulePoll();
      if (widget.active) _load();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _schedulePoll();
    if (_foreground && widget.active) _load();
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    ApiService.appointmentChanges.removeListener(_onAppointmentChanges);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _onAppointmentChanges() {
    if (mounted && widget.active) unawaited(_load(silent: true));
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

  // Tính lại danh sách cần chú ý từ lịch thuộc bác sĩ đang đăng nhập.
  Future<void> _load({bool silent = false}) async {
    if (silent && (_loading || _polling)) return;
    final auth = ApiService.auth;
    final epoch = auth.navigationEpoch;
    final doctorId = auth.account?.doctorId;
    if (!auth.hasSession || doctorId == null) return;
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
      final profileRequest = silent && _doctor != null
          ? Future<Doctor?>.value(_doctor)
          : ApiService.getDoctorProfile().then<Doctor?>(
              (value) => value,
              onError: (_) => null,
            );
      final data = await ApiService.getDoctorAppointments();
      final profile = await profileRequest;
      if (!current()) return;
      final appointments =
          [
            for (final row in data)
              if (row['doctorId'] == doctorId)
                (
                  appointment: Appointment.fromJson(
                    row as Map<String, dynamic>,
                  ),
                  patient: (row['patient']?['name'] as String?)?.trim() ?? '',
                ),
          ]..sort((a, b) {
            final time = a.appointment.apTime.compareTo(b.appointment.apTime);
            return time == 0
                ? a.appointment.id.compareTo(b.appointment.id)
                : time;
          });
      setState(() {
        _doctor = profile;
        _appointments = appointments;
        _loading = false;
        if (silent) _error = null;
      });
    } catch (error) {
      if (current() && !silent) {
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
    await Future.wait([_load(), widget.refreshPending()]);
  }

  Future<void> _openVisit(int id) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => VisitDetailScreen(appointmentId: id, isDoctor: true),
      ),
    );
    if (mounted) await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final now = widget.now();
    final date = clinicTime(now);
    final today = _appointments.where((row) {
      final appointment = row.appointment;
      final time = clinicTime(appointment.apTime);
      return [0, 1, 2, 3, 4, 5, 6].contains(appointment.confirmCondition) &&
          time.year == date.year &&
          time.month == date.month &&
          time.day == date.day;
    }).length;
    final next = _appointments
        .where((row) => row.appointment.isUpcomingAt(now))
        .firstOrNull;
    final timeLabel = next?.appointment.timeLabel(now);

    final shortName = _doctor?.displayName.split(' ').last;
    final dateLabel =
        date.day.toString().padLeft(2, '0') +
        '/' +
        date.month.toString().padLeft(2, '0') +
        '/' +
        date.year.toString();
    return Scaffold(
      appBar: AppBar(
        title: Text(
          shortName == null ? 'Chào bác sĩ' : 'Chào bác sĩ $shortName',
        ),
        actions: [
          const StaffBell(),
          IconButton(
            tooltip: "Lượt cần xử lý",
            icon: const Icon(Icons.pending_actions),
            onPressed: () async {
              await Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => const CareQueue(admin: false),
                ),
              );
              if (mounted) await _refresh();
            },
          ),
          IconButton(
            onPressed: _refresh,
            tooltip: 'Làm mới tổng quan',
            icon: const DoctorIcon('refresh'),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          children: [
            Text(
              'Tổng quan · $dateLabel · Giờ Việt Nam',
              style: const TextStyle(color: doctorMuted, fontSize: 13),
            ),
            const SizedBox(height: 16),
            if (_doctor case final Doctor doctor)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Row(
                  children: [
                    DoctorPublicAvatar(doctor: doctor, size: 52),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            doctor.displayName,
                            style: const TextStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            doctor.displaySpecialty +
                                ' · BS-' +
                                doctor.id.toString(),
                            style: const TextStyle(color: doctorMuted),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            if (_loading)
              const Center(
                child: CircularProgressIndicator(
                  semanticsLabel: 'Đang tải lịch',
                ),
              )
            else if (_error case final String message)
              ApiErrorPanel(message: message, retry: _refresh)
            else
              Card(
                color: const Color(0xFF123B46),
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Lịch khám hôm nay',
                        style: TextStyle(color: Colors.white),
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 12,
                        children: [
                          Text(
                            '$today',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 42,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const Text(
                            'lượt khám',
                            style: TextStyle(color: Colors.white),
                          ),
                        ],
                      ),
                      Text(
                        today == 0
                            ? 'Chưa có lịch hôm nay.'
                            : '$today lịch hôm nay',
                        style: const TextStyle(color: Colors.white),
                      ),
                    ],
                  ),
                ),
              ),
            Card(
              color: const Color(0xFFFFF0DA),
              child: ListTile(
                contentPadding: const EdgeInsets.all(14),
                leading: const DoctorIcon('clock'),
                title: const Text('Danh sách chờ duyệt'),
                subtitle: Text(
                  widget.pendingFailed
                      ? 'Chưa tải được số chờ duyệt'
                      : widget.pendingCount == null
                      ? 'Đang tải số chờ duyệt…'
                      : widget.pendingCount.toString() + ' lịch chờ duyệt',
                ),
                trailing: widget.pendingFailed
                    ? IconButton(
                        tooltip: 'Thử lại số chờ duyệt',
                        onPressed: widget.refreshPending,
                        icon: const DoctorIcon('refresh'),
                      )
                    : const DoctorIcon('arrow'),
                onTap: widget.openPending,
              ),
            ),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const Text(
                  'Lượt khám gần nhất',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                ),
                if (widget.openAppointments != null)
                  TextButton(
                    onPressed: widget.openAppointments,
                    child: const Text('Xem tất cả'),
                  ),
              ],
            ),
            if (!_loading && _error == null)
              if (next == null)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Text('Chưa có lượt khám sắp tới.'),
                )
              else
                Card(
                  child: ListTile(
                    contentPadding: const EdgeInsets.all(16),
                    title: Text(
                      next.patient.isEmpty
                          ? 'Lượt khám #' + next.appointment.id.toString()
                          : next.patient,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '#' +
                              next.appointment.id.toString() +
                              ' · ' +
                              next.appointment.scheduleLabel,
                        ),
                        const SizedBox(height: 8),
                        ClinicStatus.appointment(
                          next.appointment.confirmCondition,
                        ),
                        if (timeLabel != null) Text(timeLabel),
                      ],
                    ),
                    trailing: const DoctorIcon('arrow'),
                    onTap: () => _openVisit(next.appointment.id),
                  ),
                ),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                FilledButton.tonal(
                  onPressed: widget.openShifts,
                  child: const Text('Ca làm'),
                ),
                if (widget.openPatients != null)
                  TextButton(
                    onPressed: widget.openPatients,
                    child: const Text('Bệnh nhân'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
