import 'dart:async';
import 'package:flutter/material.dart';
import '../../services/api_service.dart';
import '../../models/appointment_model.dart';
import '../../widgets/booking_form.dart';
import '../../widgets/patient_surface.dart';
import '../../widgets/status_notice.dart';
import '../../widgets/visit_detail_screen.dart';
import 'patient_home_screen.dart';
import 'ai_chat_screen.dart';
import 'appointment_dashboard_screen.dart';
import 'profile_screen.dart'; // Import mới

class MainScreen extends StatefulWidget {
  final ValueChanged<bool>? onOwnHeaderChanged;
  const MainScreen({super.key, this.onOwnHeaderChanged});

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> with WidgetsBindingObserver {
  int _selectedIndex = 0;
  bool _dermatology = false;
  bool _foreground = true;
  bool _syncingUpcoming = false;
  Timer? _upcomingPoll;
  int? _knownPatientId;
  int? _knownEpoch;
  Map<int, int?> _knownStatuses = {};
  bool _hasSyncedOnce = false;
  final _bookingDraft = BookingChatDraft();
  final _nextVisit = ValueNotifier<Appointment?>(null);
  final _appointmentsActive = ValueNotifier<bool>(false);
  void _preview(Appointment? value) {
    if (mounted) _nextVisit.value = value;
  }

  // Mount a tab on its first visit. Keep drafts and scroll positions thereafter.
  final List<Widget> _screens = [
    const SizedBox.shrink(),
    const SizedBox.shrink(),
    const SizedBox.shrink(),
    const SizedBox.shrink(),
  ];
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ApiService.showNewBooking.addListener(_revealBooking);
    ApiService.appointmentChanges.addListener(_onAppointmentChanges);
    _scheduleUpcomingPoll();
    unawaited(_syncUpcoming());
  }

  @override
  void dispose() {
    _upcomingPoll?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    ApiService.showNewBooking.removeListener(_revealBooking);
    ApiService.appointmentChanges.removeListener(_onAppointmentChanges);
    _appointmentsActive.dispose();
    _nextVisit.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _scheduleUpcomingPoll();
    if (_foreground && _selectedIndex == 0) unawaited(_syncUpcoming());
  }

  void _onAppointmentChanges() {
    if (_selectedIndex == 0 || _screens[1] is! AppointmentScreen) {
      unawaited(_syncUpcoming());
    }
  }

  void _scheduleUpcomingPoll() {
    _upcomingPoll?.cancel();
    _upcomingPoll = null;
    if (!mounted || !_foreground || _selectedIndex != 0) return;
    _upcomingPoll = Timer.periodic(const Duration(seconds: 8), (_) {
      if (mounted &&
          _foreground &&
          _selectedIndex == 0 &&
          ModalRoute.of(context)?.isCurrent != false) {
        unawaited(_syncUpcoming());
      }
    });
  }

  Future<void> _syncUpcoming() async {
    if (!mounted || _syncingUpcoming) return;
    final auth = ApiService.auth;
    final patientId = auth.account?.patientId;
    if (!auth.hasSession || patientId == null) return;
    final epoch = auth.navigationEpoch;
    _syncingUpcoming = true;
    try {
      final appointments = await ApiService.getAppointments();
      if (!mounted ||
          !auth.hasSession ||
          auth.navigationEpoch != epoch ||
          auth.account?.patientId != patientId) {
        return;
      }
      if (_knownPatientId != patientId || _knownEpoch != epoch) {
        _knownPatientId = patientId;
        _knownEpoch = epoch;
        _knownStatuses = {};
        _hasSyncedOnce = false;
      }
      if (_hasSyncedOnce && _selectedIndex == 0) {
        for (final a in appointments) {
          final prev = _knownStatuses[a.id];
          if (prev == 0 &&
              (a.confirmCondition == 1 || a.confirmCondition == 4)) {
            showStatusNotice(
              context,
              title: 'Bác sĩ đã chấp nhận lịch #${a.id}',
              detail: '${a.displayDoctorName} · ${a.scheduleLabel}',
              tone: NoticeTone.success,
              actionLabel: 'Xem',
              onAction: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => VisitDetailScreen(appointmentId: a.id),
                ),
              ),
            );
            break;
          }
          if (prev == 0 && a.confirmCondition == -1) {
            showStatusNotice(
              context,
              title: 'Bác sĩ đã từ chối lịch #${a.id}',
              detail: '${a.displayDoctorName} · ${a.scheduleLabel}',
              tone: NoticeTone.danger,
              actionLabel: 'Xem',
              onAction: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => VisitDetailScreen(appointmentId: a.id),
                ),
              ),
            );
            break;
          }
          if (prev != null &&
              prev != -2 &&
              a.confirmCondition == -2 &&
              a.cancelSource != 'SELF') {
            showStatusNotice(
              context,
              title: a.cancelSource == 'DOCTOR'
                  ? 'Bác sĩ đã hủy lịch #${a.id}'
                  : 'Cơ sở khám đã hủy lịch #${a.id}',
              detail: '${a.displayDoctorName} · ${a.scheduleLabel}',
              tone: NoticeTone.danger,
              actionLabel: 'Xem',
              onAction: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => VisitDetailScreen(appointmentId: a.id),
                ),
              ),
            );
            break;
          }
        }
      }
      _knownStatuses = {for (final a in appointments) a.id: a.confirmCondition};
      _hasSyncedOnce = true;
      final now = DateTime.now();
      final rows = appointments.where((a) => a.isUpcomingAt(now)).toList()
        ..sort((a, b) => a.apTime.compareTo(b.apTime));
      _nextVisit.value =
          rows.where((a) => a.coordination != null).firstOrNull ??
          rows.firstOrNull;
    } catch (_) {
      // Keep last known preview on transient background refresh failure.
    } finally {
      _syncingUpcoming = false;
    }
  }

  // Đưa người dùng về luồng đặt lịch chung khi có yêu cầu từ tab khác.
  void _revealBooking() {
    final id = ApiService.showNewBooking.value;
    if (!mounted || id <= 0) return;
    Navigator.of(context).popUntil((r) => r.isFirst);
    _appointmentsActive.value = true;
    setState(() {
      _selectedIndex = 1;
      _screens[1] = AppointmentScreen(
        key: ValueKey(id),
        initialBookingId: id,
        onUpcoming: _preview,
        activeListenable: _appointmentsActive,
      );
    });
    _scheduleUpcomingPoll();
  }

  void _selectTab(int index) {
    FocusScope.of(context).unfocus();
    if (index == 1 && _screens[1] is AppointmentScreen) {
      ApiService.appointmentChanges.value++;
    }
    _appointmentsActive.value = index == 1;
    widget.onOwnHeaderChanged?.call(true);
    setState(() {
      if (index == 1 && _screens[1] is! AppointmentScreen)
        _screens[1] = AppointmentScreen(
          onUpcoming: _preview,
          activeListenable: _appointmentsActive,
        );
      if (index == 2) _screens[2] = AIChatScreen(dermatology: _dermatology);
      if (index == 3 && _selectedIndex != 3) {
        _screens[3] = ProfileScreen(key: UniqueKey());
      }
      _selectedIndex = index;
    });
    _scheduleUpcomingPoll();
    if (index == 0) unawaited(_syncUpcoming());
  }

  @override
  Widget build(BuildContext context) {
    _screens[0] = PatientHomeScreen(
      active: _selectedIndex == 0,
      upcoming: _nextVisit,
      onRefreshUpcoming: _syncUpcoming,
      onTabSelected: _selectTab,
      onBookingChat: (dermatology) {
        _dermatology = dermatology;
        _selectTab(2);
      },
    );
    return PatientBookingNavigation(
      onTab: _selectTab,
      draft: _bookingDraft,
      child: Scaffold(
        // Chat owns its composer and keyboard avoidance. Resize exactly once.
        resizeToAvoidBottomInset: _selectedIndex != 2,
        body: IndexedStack(index: _selectedIndex, children: _screens),
        bottomNavigationBar: MediaQuery.viewInsetsOf(context).bottom > 0
            ? null
            : PatientSurface(
                child: NavigationBar(
                  height: 64,
                  backgroundColor: Colors.white,
                  indicatorColor: patientMint,
                  selectedIndex: _selectedIndex,
                  onDestinationSelected: _selectTab,
                  destinations: const [
                    NavigationDestination(
                      icon: Icon(Icons.home_outlined),
                      label: "Trang chủ",
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.event_outlined),
                      label: "Lịch hẹn",
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.chat_bubble_outline),
                      label: "Trợ lý AI",
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.person_outline),
                      label: "Tôi",
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}
