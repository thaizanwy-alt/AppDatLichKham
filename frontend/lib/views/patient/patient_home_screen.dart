import 'package:flutter/material.dart';
import '../../widgets/api_error.dart';
import '../../widgets/patient_surface.dart';
import '../../widgets/booking_form.dart';
import '../../widgets/notifications_screen.dart';
import '../../models/patient_model.dart';
import '../../models/appointment_model.dart';
import '../../models/booking_time.dart';
import '../../widgets/visit_detail_screen.dart';
import '../../models/doctor_model.dart';
import '../../services/api_service.dart';
import 'widgets/home_header.dart';
import 'widgets/banner_slider.dart';
import 'widgets/quick_actions_grid.dart';
import 'widgets/featured_doctors.dart';
import 'medical_history_screen.dart';
import 'profile_screen.dart';
import 'appointment_dashboard_screen.dart';
import 'ai_chat_screen.dart';
import 'doctor_detail_screen.dart';

class PatientHomeScreen extends StatefulWidget {
  final bool active;
  final ValueNotifier<Appointment?>? upcoming;
  final Future<void> Function()? onRefreshUpcoming;
  final ValueChanged<int>? onTabSelected;
  final ValueChanged<bool>? onBookingChat;
  const PatientHomeScreen({
    super.key,
    this.active = true,
    this.upcoming,
    this.onRefreshUpcoming,
    this.onTabSelected,
    this.onBookingChat,
  });
  @override
  State<PatientHomeScreen> createState() => _PatientHomeScreenState();
}

class _PatientHomeScreenState extends State<PatientHomeScreen>
    with WidgetsBindingObserver {
  Patient? _patient;

  List<Doctor> _doctors = [];
  String? _profileError, _doctorsError;
  bool _profileLoading = true, _doctorsLoading = true;
  int _request = 0;
  final _bookingDraft = BookingChatDraft();
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed && widget.active) _load();
  }

  @override
  void didUpdateWidget(PatientHomeScreen old) {
    super.didUpdateWidget(old);
    if (!old.active && widget.active) _load();
  }

  Future<void> _load() async {
    final request = ++_request;
    if (!mounted) return;
    setState(() {
      _profileLoading = true;
      _doctorsLoading = true;
      _profileError = null;
      _doctorsError = null;
    });
    await Future.wait([
      if (widget.onRefreshUpcoming case final refreshUpcoming?)
        refreshUpcoming(),
      () async {
        try {
          final p = await ApiService.getPatientProfile();
          if (mounted && request == _request) setState(() => _patient = p);
        } catch (e) {
          if (mounted && request == _request)
            setState(() => _profileError = apiErrorText(e));
        } finally {
          if (mounted && request == _request)
            setState(() => _profileLoading = false);
        }
      }(),
      () async {
        try {
          final doctors = await ApiService.getClinicDoctors();
          if (mounted && request == _request)
            setState(() => _doctors = doctors);
        } catch (e) {
          if (mounted && request == _request)
            setState(() => _doctorsError = apiErrorText(e));
        } finally {
          if (mounted && request == _request)
            setState(() => _doctorsLoading = false);
        }
      }(),
    ]);
  }

  Future<void> _push(Widget screen) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
    if (mounted && widget.active) await _load();
  }

  void _tab(int index) {
    if (widget.onTabSelected != null) {
      widget.onTabSelected!(index);
      return;
    }
    _push(switch (index) {
      1 => const AppointmentScreen(),
      2 => const AIChatScreen(),
      _ => const ProfileScreen(),
    });
  }

  Future<void> _book() async {
    await openBookingForm(context, draft: _bookingDraft);
    if (mounted) await _load();
  }

  // Chuyển đúng nhánh hội thoại theo lối tắt đã chọn ở trang chủ.
  void _chat(bool dermatology) {
    if (widget.onBookingChat case final open?) {
      open(dermatology);
    } else {
      _push(AIChatScreen(dermatology: dermatology));
    }
  }

  void _history() => _push(const MedicalHistoryScreen());
  void _doctor(Doctor d) => _push(DoctorDetailScreen(doctorId: d.id));
  void _allDoctors() => _push(const DoctorDirectoryScreen());
  @override
  Widget build(BuildContext context) => PatientSurface(
    child: Scaffold(
      backgroundColor: patientBackground,
      // Keep the status inset outside the scrolling header on edge-to-edge Android.
      appBar: AppBar(
        toolbarHeight: 0,
        automaticallyImplyLeading: false,
        backgroundColor: const Color(0xFF102C43),
        scrolledUnderElevation: 0,
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: Column(
            children: [
              if (_patient == null && _profileLoading && _doctorsLoading)
                const SafeArea(
                  bottom: false,
                  child: Padding(
                    padding: EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 14,
                      children: [
                        Text(
                          'Trang chủ',
                          style: TextStyle(
                            fontSize: 28,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text('Đang tải nội dung…'),
                        PatientSkeleton(heights: [130, 48, 102, 64, 72]),
                      ],
                    ),
                  ),
                )
              else ...[
                HomeHeader(
                  patientName:
                      _patient?.name ??
                      (_profileLoading ? 'Đang tải hồ sơ…' : ''),
                  avatarUrl: _patient?.avatar ?? '',
                  onProfile: () => _tab(3),
                  onNotifications: () => _push(const NotificationsScreen()),
                  notificationsActive: widget.active,
                ),
                if (_profileError != null)
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: ApiErrorPanel(message: _profileError!, retry: _load),
                  ),
                const SizedBox(height: 12),
                BannerSlider(
                  key: const ValueKey('patient-home-banner'),
                  active: widget.active,
                  onSelected: (index) {
                    if (index == 0)
                      _book();
                    else if (index == 1)
                      _allDoctors();
                    else
                      _history();
                  },
                ),
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 760),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          FilledButton.icon(
                            key: const ValueKey('home-book'),
                            onPressed: _book,
                            icon: const Icon(Icons.calendar_month),
                            label: const Padding(
                              padding: EdgeInsets.symmetric(vertical: 12),
                              child: Text(
                                'Đặt lịch khám',
                                textAlign: TextAlign.center,
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          if (widget.upcoming case final upcoming?)
                            ValueListenableBuilder<Appointment?>(
                              valueListenable: upcoming,
                              builder: (context, a, child) {
                                if (a == null ||
                                    !a.isUpcomingAt(DateTime.now()))
                                  return const SizedBox.shrink();
                                return ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  title: Text(a.displayDoctorName),
                                  subtitle: Text(
                                    '${a.scheduleLabel}\n${appointmentStatus(a.confirmCondition, a.cancelSource, a.care)}${a.coordination == null ? "" : " · Đang điều phối"}',
                                  ),
                                  trailing: const Icon(Icons.chevron_right),
                                  onTap: () async {
                                    await _push(
                                      VisitDetailScreen(appointmentId: a.id),
                                    );
                                    if (mounted)
                                      ApiService.appointmentChanges.value++;
                                  },
                                );
                              },
                            ),
                          _ClinicIntro(
                            onOpen: () => _push(const _ClinicDetail()),
                          ),
                          const SizedBox(height: 10),
                          QuickActionsGrid(
                            onHistory: _history,
                            onAppointments: () => _tab(1),
                            onProfile: () => _tab(3),
                            onAI: () => _chat(false),
                            onDermatology: () => _chat(true),
                          ),
                          const SizedBox(height: 16),
                          if (_doctorsLoading)
                            const PatientSkeleton(heights: [22, 72, 72])
                          else if (_doctorsError != null)
                            ApiErrorPanel(message: _doctorsError!, retry: _load)
                          else
                            FeaturedDoctors(
                              doctors: _doctors,
                              onSelected: _doctor,
                              onViewAll: _allDoctors,
                            ),
                          const SizedBox(height: 16),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    ),
  );
}

const _clinicAddress = '28 đường An Hòa, Đà Nẵng';

class _ClinicIntro extends StatelessWidget {
  final VoidCallback onOpen;
  const _ClinicIntro({required this.onOpen});

  @override
  Widget build(BuildContext context) => PatientPaper(
    padding: const EdgeInsets.all(10),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: const Image(
            image: AssetImage(clinicDemoImage),
            width: 76,
            height: 76,
            fit: BoxFit.cover,
            excludeFromSemantics: true,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'GIỚI THIỆU PHÒNG KHÁM',
                style: TextStyle(
                  fontSize: 9,
                  fontWeight: FontWeight.bold,
                  color: patientTeal,
                ),
              ),
              const Text(
                'Phòng khám MedAI',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const Text(
                '$_clinicAddress · Địa chỉ demo',
                style: TextStyle(fontSize: 11, color: patientMuted),
              ),
              TextButton(
                onPressed: onOpen,
                style: TextButton.styleFrom(
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(0, 32),
                  alignment: Alignment.centerLeft,
                ),
                child: const Text('Xem phòng khám ›'),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _ClinicDetail extends StatelessWidget {
  const _ClinicDetail();

  @override
  Widget build(BuildContext context) => PatientSurface(
    child: Scaffold(
      backgroundColor: patientBackground,
      appBar: AppBar(
        title: const Text('Phòng khám MedAI'),
        backgroundColor: patientBackground,
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            const Text(
              'Thông tin minh họa cho bản demo.',
              style: TextStyle(color: patientMuted),
            ),
            const SizedBox(height: 16),
            ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: const AspectRatio(
                aspectRatio: 1.84,
                child: Image(
                  image: AssetImage(clinicDemoImage),
                  fit: BoxFit.cover,
                  excludeFromSemantics: true,
                ),
              ),
            ),
            const SizedBox(height: 12),
            const PatientPaper(
              child: Text('Địa chỉ minh họa\n$_clinicAddress'),
            ),
            const SizedBox(height: 12),
            const PatientPaper(
              child: Text(
                'Giờ tiếp nhận minh họa\nThứ Hai đến Thứ Bảy · 08:00–17:00',
              ),
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: () => openBookingForm(context),
              child: const Text('Đặt lịch khám'),
            ),
          ],
        ),
      ),
    ),
  );
}
