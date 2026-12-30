import 'dart:async';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import '../../models/appointment_model.dart';
import '../../models/booking_time.dart';
import '../../services/api_service.dart';
import '../../services/auth_service.dart';
import '../../widgets/api_error.dart';
import '../../widgets/booking_form.dart';
import '../../widgets/appointment_filter_sheet.dart';
import '../../widgets/patient_surface.dart';
import '../../widgets/notifications_screen.dart';
import '../../widgets/status_notice.dart';
import '../../widgets/visit_detail_screen.dart';
import 'medical_history_screen.dart';

class AppointmentScreen extends StatefulWidget {
  final int?
  patientId; // Compatibility only: API identity always comes from session.
  final int? initialBookingId;
  final ValueChanged<Appointment?>? onUpcoming;
  final ValueListenable<bool>? activeListenable;
  final String? aiDiagnosisResult;
  const AppointmentScreen({
    super.key,
    this.patientId,
    this.aiDiagnosisResult,
    this.initialBookingId,
    this.onUpcoming,
    this.activeListenable,
  });
  @override
  State<AppointmentScreen> createState() => _AppointmentScreenState();
}

class _AppointmentScreenState extends State<AppointmentScreen>
    with WidgetsBindingObserver {
  BookingChatDraft _draft = BookingChatDraft();
  late final AuthService _auth;
  List<Appointment> _appointments = [];
  AppointmentGroup _group = AppointmentGroup.upcoming;
  AppointmentFilter _filter = const AppointmentFilter();
  bool _loading = true;
  bool _foreground = true;
  bool _polling = false;
  String? _error;
  int _request = 0;
  int? _patient, _pinned;
  Timer? _clock;
  Timer? _pollTimer;
  Map<int, int?> _knownStatuses = {};
  bool _hasLoadedOnce = false;
  ({String title, String detail, NoticeTone tone, int appointmentId})?
  _liveBanner;
  bool get _isTabActive => widget.activeListenable?.value ?? true;
  @override
  void initState() {
    super.initState();
    _pinned = widget.initialBookingId;
    _auth = ApiService.auth;
    _patient = _auth.account?.patientId;
    _auth.addListener(_sessionChanged);
    widget.activeListenable?.addListener(_onTabVisibilityChanged);
    WidgetsBinding.instance.addObserver(this);
    ApiService.appointmentChanges.addListener(_loadAppointments);
    ApiService.showNewBooking.addListener(_showUpcoming);
    _schedulePoll();
    _loadAppointments();
  }

  @override
  void didUpdateWidget(AppointmentScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.activeListenable != widget.activeListenable) {
      oldWidget.activeListenable?.removeListener(_onTabVisibilityChanged);
      widget.activeListenable?.addListener(_onTabVisibilityChanged);
      _schedulePoll();
    }
  }

  void _onTabVisibilityChanged() {
    _schedulePoll();
    if (_isTabActive && _foreground && mounted) {
      unawaited(_loadAppointments(silent: true));
    }
  }

  void _schedulePoll() {
    _pollTimer?.cancel();
    _pollTimer = null;
    if (!mounted || !_foreground || !_isTabActive || _patient == null) return;
    _pollTimer = Timer.periodic(const Duration(seconds: 8), (_) {
      if (mounted &&
          _foreground &&
          _isTabActive &&
          ModalRoute.of(context)?.isCurrent != false) {
        unawaited(_loadAppointments(silent: true));
      }
    });
  }

  void _showUpcoming() {
    // The patient shell remounts this tab, but a standalone list has no shell.
    if (widget.onUpcoming != null || !mounted || _patient == null) return;
    setState(() {
      _pinned = ApiService.showNewBooking.value;
      _group = AppointmentGroup.upcoming;
      _filter = const AppointmentFilter();
    });
    _loadAppointments();
  }

  void _sessionChanged() {
    final id = _auth.account?.patientId;
    if (id == _patient) return;
    ++_request;
    _clock?.cancel();
    setState(() {
      _pinned = null;
      _patient = id;
      _draft = BookingChatDraft();
      _appointments = [];
      _filter = const AppointmentFilter();
      _group = AppointmentGroup.upcoming;
      _error = null;
      _knownStatuses = {};
      _hasLoadedOnce = false;
      _liveBanner = null;
    });
    widget.onUpcoming?.call(null);
    _schedulePoll();
    if (id != null) _loadAppointments();
  }

  @override
  void dispose() {
    _clock?.cancel();
    _pollTimer?.cancel();
    widget.activeListenable?.removeListener(_onTabVisibilityChanged);
    _auth.removeListener(_sessionChanged);
    WidgetsBinding.instance.removeObserver(this);
    ApiService.appointmentChanges.removeListener(_loadAppointments);
    ApiService.showNewBooking.removeListener(_showUpcoming);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _schedulePoll();
    if (_foreground && _isTabActive) _loadAppointments();
  }

  void _publishPreview() {
    // Only share the list already loaded by this tab with its own home.
    final now = DateTime.now();
    final rows = _appointments.where((a) => a.isUpcomingAt(now)).toList()
      ..sort((a, b) => a.apTime.compareTo(b.apTime));
    widget.onUpcoming?.call(
      rows.where((a) => a.coordination != null).firstOrNull ?? rows.firstOrNull,
    );
  }

  // Cập nhật phân nhóm khi đi qua mốc thời gian dù không có thay đổi trạng thái.
  void _scheduleTick() {
    _publishPreview();
    _clock?.cancel();
    final now = DateTime.now();
    DateTime? next;
    for (final a in _appointments.where(
      (a) => [0, 1, 4, 5, 6].contains(a.confirmCondition),
    )) {
      for (final instant in [a.apTime, a.endsAt]) {
        if (instant.isAfter(now) && (next == null || instant.isBefore(next)))
          next = instant;
      }
    }
    if (next != null)
      _clock = Timer(
        next.difference(now) + const Duration(milliseconds: 1),
        () {
          if (mounted) {
            setState(() {});
            _scheduleTick();
          }
        },
      );
  }

  // Giữ phạm vi bệnh nhân hiện tại khi làm mới danh sách sau khi xem chi tiết.
  Future<void> _loadAppointments({bool silent = false}) async {
    if (!mounted) return;
    if (silent && (_loading || _polling)) return;
    final request = ++_request, patient = _auth.account?.patientId;
    if (patient == null) return;
    if (silent) {
      _polling = true;
    } else {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final rows = await ApiService.getAppointments();
      if (mounted &&
          request == _request &&
          patient == _auth.account?.patientId) {
        ({String title, String detail, NoticeTone tone, int appointmentId})?
        detected;
        if (_hasLoadedOnce) {
          for (final a in rows) {
            final prev = _knownStatuses[a.id];
            if (prev == 0 &&
                (a.confirmCondition == 1 || a.confirmCondition == 4)) {
              detected = (
                title: 'Bác sĩ đã chấp nhận lịch #${a.id}',
                detail: '${a.displayDoctorName} · ${a.scheduleLabel}',
                tone: NoticeTone.success,
                appointmentId: a.id,
              );
              break;
            }
            if (prev == 0 && a.confirmCondition == -1) {
              detected = (
                title: 'Bác sĩ đã từ chối lịch #${a.id}',
                detail: '${a.displayDoctorName} · ${a.scheduleLabel}',
                tone: NoticeTone.danger,
                appointmentId: a.id,
              );
              break;
            }
            if (prev != null &&
                prev != -2 &&
                a.confirmCondition == -2 &&
                a.cancelSource != 'SELF') {
              detected = (
                title: a.cancelSource == 'DOCTOR'
                    ? 'Bác sĩ đã hủy lịch #${a.id}'
                    : 'Cơ sở khám đã hủy lịch #${a.id}',
                detail: '${a.displayDoctorName} · ${a.scheduleLabel}',
                tone: NoticeTone.danger,
                appointmentId: a.id,
              );
              break;
            }
          }
        }
        _knownStatuses = {for (final a in rows) a.id: a.confirmCondition};
        _hasLoadedOnce = true;
        setState(() {
          _appointments = rows;
          if (silent) _error = null;
          if (detected != null) _liveBanner = detected;
        });
        if (detected != null) {
          final alert = detected;
          unawaited(ApiService.notificationCount.refresh());
          showStatusNotice(
            context,
            title: alert.title,
            detail: alert.detail,
            tone: alert.tone,
            actionLabel: 'Xem',
            onAction: () => _openVisit(alert.appointmentId),
          );
        }
        _scheduleTick();
      }
    } catch (e) {
      if (mounted && request == _request && !silent) {
        _clock?.cancel();
        widget.onUpcoming?.call(null);
        setState(() => _error = apiErrorText(e));
      }
    } finally {
      if (silent) {
        _polling = false;
      } else if (mounted && request == _request) {
        setState(() => _loading = false);
      }
    }
  }

  Map<int, String> get _doctors => {
    for (final a in _appointments) a.doctorId: a.displayDoctorName,
  };
  Future<void> _openVisit(int appointmentId) async {
    if (!mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => VisitDetailScreen(appointmentId: appointmentId),
      ),
    );
    if (mounted) await _loadAppointments();
  }
  Future<void> _filters() async {
    final patient = _patient;
    final result = await showModalBottomSheet<AppointmentFilter>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => FractionallySizedBox(
        heightFactor: .9,
        child: AppointmentFilterSheet(initial: _filter, doctors: _doctors),
      ),
    );
    if (mounted && patient == _patient && result != null)
      setState(() => _filter = result);
  }

  Future<void> _detail(Appointment a) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => VisitDetailScreen(appointmentId: a.id)),
    );
    if (mounted) await _loadAppointments();
  }

  String get _filterLabel => [
    if (_filter.status != null) appointmentStatus(_filter.status!),
    if (_filter.kind != AppointmentKind.all)
      _filter.kind == AppointmentKind.followup ? 'Tái khám' : 'Khám lần đầu',
    if (_filter.doctorId != null)
      '${_doctors[_filter.doctorId] ?? 'Bác sĩ'} · BS-${_filter.doctorId}',
    if (_filter.from != null) 'Từ ${_filter.from}',
    if (_filter.to != null) 'Đến ${_filter.to}',
  ].join(' · ');
  Color _statusColor(int status) => switch (status) {
    0 => Colors.orange.shade900,
    1 => Colors.teal.shade800,
    2 => Colors.blue.shade800,
    -1 => Colors.red.shade800,
    -2 => Colors.grey.shade700,
    _ => Colors.deepPurple.shade700,
  };
  Widget _card(Appointment a, DateTime now) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
    child: PatientPaper(
      padding: EdgeInsets.zero,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          key: ValueKey('appointment-${a.id}'),
          borderRadius: BorderRadius.circular(15),
          onTap: () => _detail(a),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 5,
              children: [
                Text(
                  a.scheduleLabel,
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                Text(
                  '${a.displayDoctorName} · Lịch #${a.id}',
                  style: const TextStyle(color: patientMuted),
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    _badge(
                      appointmentStatus(
                        a.confirmCondition,
                        a.cancelSource,
                        a.care,
                      ),
                      _statusColor(a.confirmCondition),
                      a.confirmCondition == 0 ? patientMint : null,
                    ),
                    if (a.coordination != null)
                      _badge(
                        'Đang điều phối · Xem phương án',
                        Colors.deepOrange,
                      ),
                    if (a.isFollowup) _badge('Tái khám', patientTeal),
                  ],
                ),
                if (a.timeLabel(now) case final time?)
                  Text(
                    time,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                if (a.note?.trim().isNotEmpty == true)
                  Text(
                    'Ghi chú: ${a.note!.trim()}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Widget _badge(String title, Color color, [Color? fill]) => DecoratedBox(
    decoration: BoxDecoration(
      color: fill ?? color.withValues(alpha: .09),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Text(
        title,
        style: TextStyle(
          color: fill != null ? patientTeal : color,
          fontWeight: FontWeight.bold,
        ),
      ),
    ),
  );

  Future<void> _book() async {
    if (await openBookingForm(
          context,
          draft: _draft,
          aiDraft: widget.aiDiagnosisResult,
        ) &&
        mounted) {
      await _loadAppointments();
    }
  }

  Widget _controls() {
    final style = OutlinedButton.styleFrom(
      backgroundColor: Colors.white,
      side: const BorderSide(color: patientBorder),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
    );
    return Wrap(
      spacing: 7,
      runSpacing: 4,
      children: [
        for (final g in AppointmentGroup.values)
          OutlinedButton(
            key: ValueKey('group-${g.name}'),
            style: style.copyWith(
              backgroundColor: WidgetStatePropertyAll(
                g == _group ? patientMint : Colors.white,
              ),
              foregroundColor: WidgetStatePropertyAll(
                g == _group ? patientTeal : patientMuted,
              ),
            ),
            onPressed: () => setState(() {
              _pinned = null;
              _group = g;
            }),
            child: Semantics(
              selected: g == _group,
              child: Text(switch (g) {
                AppointmentGroup.upcoming => 'Sắp tới',
                AppointmentGroup.history => 'Lịch sử',
                AppointmentGroup.all => 'Tất cả',
              }),
            ),
          ),
        OutlinedButton(
          key: const ValueKey('open-filters'),
          style: style,
          onPressed: _filters,
          child: const Text('Lọc'),
        ),
      ],
    );
  }

  Widget _empty() {
    final (title, subtitle) = !_filter.isEmpty
        ? ('Không có lịch khớp bộ lọc', 'Thay đổi bộ lọc để xem các lịch khác.')
        : _group == AppointmentGroup.upcoming
        ? (
            'Chưa có lịch sắp tới',
            'Lịch khám mới sẽ xuất hiện tại đây sau khi bạn gửi yêu cầu.',
          )
        : _appointments.isEmpty
        ? ('Bạn chưa có lịch hẹn nào.', 'Chọn Đặt lịch mới để gửi yêu cầu.')
        : (
            'Không có lịch trong nhóm đang chọn.',
            'Chọn phạm vi khác để xem thêm.',
          );
    return PatientPaper(
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 10,
        children: [
          const Icon(Icons.event_outlined, size: 26),
          Text(
            title,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          Text(subtitle, style: const TextStyle(color: patientMuted)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final rows = _filter.apply(_appointments, _group, now).toList();
    if (_group == AppointmentGroup.upcoming &&
        _filter.isEmpty &&
        _pinned != null) {
      final i = rows.indexWhere((a) => a.id == _pinned);
      if (i > 0) rows.insert(0, rows.removeAt(i));
    }
    return PatientSurface(
      child: Scaffold(
        backgroundColor: patientBackground,
        body: SafeArea(
          bottom: false,
          child: RefreshIndicator(
            onRefresh: _loadAppointments,
            child: CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 8,
                      children: [
                        Row(
                          children: [
                            const Expanded(
                              child: Text(
                                'Lịch hẹn',
                                style: TextStyle(
                                  fontSize: 28,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            PatientNotificationBell(active: _isTabActive),
                            IconButton(
                              tooltip: 'Làm mới lịch hẹn',
                              onPressed: _loading
                                  ? null
                                  : () => unawaited(_loadAppointments()),
                              icon: const Icon(Icons.refresh),
                            ),
                          ],
                        ),
                        const Text(
                          'Theo dõi và quản lý các lượt khám.',
                          style: TextStyle(color: patientMuted),
                        ),
                        const SizedBox(height: 4),
                        FilledButton.icon(
                          onPressed: _book,
                          icon: const Icon(Icons.add, size: 18),
                          label: const Text('Đặt lịch mới'),
                        ),
                        _controls(),
                        if (_liveBanner case final banner?)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: LiveStatusBanner(
                              title: banner.title,
                              detail: banner.detail,
                              tone: banner.tone,
                              onOpen: () => _openVisit(banner.appointmentId),
                              onDismiss: () =>
                                  setState(() => _liveBanner = null),
                            ),
                          ),
                        if (!_filter.isEmpty)
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(child: Text('Đang lọc: $_filterLabel')),
                              IconButton(
                                tooltip: 'Xóa bộ lọc',
                                onPressed: () => setState(
                                  () => _filter = const AppointmentFilter(),
                                ),
                                icon: const Icon(Icons.filter_alt_off),
                              ),
                            ],
                          ),
                        if (_group == AppointmentGroup.history)
                          const Text(
                            'Lịch sử lịch hẹn gồm cả lịch đã hủy, từ chối và quá giờ; không đồng nghĩa đã được khám.',
                          ),
                      ],
                    ),
                  ),
                ),
                if (_loading || _error != null || rows.isEmpty)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
                      child: _loading
                          ? const PatientSkeleton(heights: [110, 110, 110])
                          : _error != null
                          ? PatientPaper(
                              child: ApiErrorPanel(
                                message: _error!,
                                retry: _loadAppointments,
                              ),
                            )
                          : _empty(),
                    ),
                  )
                else
                  SliverList.builder(
                    itemCount: rows.length,
                    itemBuilder: (_, i) => rows[i].id == _pinned
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              const Text(
                                'Lịch vừa chọn',
                                textAlign: TextAlign.center,
                                style: TextStyle(fontWeight: FontWeight.bold),
                              ),
                              _card(rows[i], now),
                            ],
                          )
                        : _card(rows[i], now),
                  ),
                if (_group != AppointmentGroup.upcoming)
                  SliverToBoxAdapter(
                    child: TextButton(
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const MedicalHistoryScreen(),
                        ),
                      ),
                      child: const Text('Kết quả khám'),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
