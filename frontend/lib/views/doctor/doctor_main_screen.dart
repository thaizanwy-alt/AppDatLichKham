import '../../widgets/doctor_pending_badge.dart';
import 'dart:async';
import '../../services/api_service.dart';
import '../../services/doctor_pending_count.dart';
import 'package:flutter/material.dart';

import 'clinic_shift_screen.dart';
import 'doctor_home_screen.dart';
import 'doctor_schedule_screen.dart';
import 'doctor_patient_list_screen.dart';
import 'doctor_profile_screen.dart';
import '../../widgets/doctor_surface.dart';

class DoctorMainScreen extends StatefulWidget {
  const DoctorMainScreen({super.key});

  @override
  State<DoctorMainScreen> createState() => _DoctorMainScreenState();
}

class _DoctorMainScreenState extends State<DoctorMainScreen>
    with WidgetsBindingObserver {
  int _selectedIndex = 0;
  int _pendingRequest = 0;

  final Color accentBlue = doctorTeal;
  final Color unselectedGrey = const Color(
    0xFF94A3B8,
  ); // Xám tinh tế hơn xám mặc định

  late final DoctorPendingCount _pending;
  Timer? _timer;
  @override
  void initState() {
    super.initState();
    _pending = DoctorPendingCount(ApiService.auth, ApiService.pendingCount);
    _pending.addListener(_changed);
    ApiService.appointmentChanges.addListener(_refresh);
    WidgetsBinding.instance.addObserver(this);
    _startPolling();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  void _refresh() {
    _pending.refresh();
  }

  // Theo dõi số lịch chờ duyệt trong thời gian ứng dụng hoạt động.
  void _startPolling() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 8), (_) => _refresh());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _startPolling();
      _refresh();
    } else {
      _timer?.cancel();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    ApiService.appointmentChanges.removeListener(_refresh);
    _pending.removeListener(_changed);
    _pending.dispose();
    super.dispose();
  }

  Widget _badge() =>
      DoctorPendingBadge(count: _pending.count, failed: _pending.failed);
  void _openTab(int index, {bool pending = false}) {
    setState(() {
      _selectedIndex = index;
      if (pending) _pendingRequest++;
    });
    if (index == 2) {
      ApiService.appointmentChanges.value++;
    } else {
      _refresh();
    }
  }

  @override
  Widget build(BuildContext context) {
    return DoctorSurface(
      child: Scaffold(
        body: IndexedStack(
          index: _selectedIndex,
          children: [
            DoctorHomeScreen(
              active: _selectedIndex == 0,
              pendingCount: _pending.count,
              pendingFailed: _pending.failed,
              refreshPending: _pending.refresh,
              openPending: () => _openTab(2, pending: true),
              openShifts: () => _openTab(1),
              openPatients: () => _openTab(3),
              openAppointments: () => _openTab(2),
            ),
            const ClinicShiftScreen(),
            DoctorScheduleScreen(
              active: _selectedIndex == 2,
              pendingRequest: _pendingRequest,
              refreshPending: _pending.refresh,
            ),
            DoctorPatientListScreen(active: _selectedIndex == 3),
            DoctorProfileScreen(active: _selectedIndex == 4),
          ],
        ),
        bottomNavigationBar: Container(
          // Thêm đổ bóng (shadow) nhẹ phía trên thanh điều hướng để giao diện có chiều sâu, cao cấp hơn
          decoration: BoxDecoration(
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.04),
                blurRadius: 10,
                offset: const Offset(0, -2),
              ),
            ],
          ),
          child: BottomNavigationBar(
            type: BottomNavigationBarType.fixed,
            backgroundColor: Colors.white,
            selectedItemColor:
                accentBlue, // Đổi sang màu xanh accent đồng bộ với các trang trước
            unselectedItemColor: unselectedGrey,
            selectedLabelStyle: const TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 12,
            ),
            unselectedLabelStyle: const TextStyle(
              fontWeight: FontWeight.w500,
              fontSize: 12,
            ),
            currentIndex: _selectedIndex,
            onTap: _openTab,
            items: [
              const BottomNavigationBarItem(
                icon: DoctorIcon('home'),
                label: 'Trang chủ',
              ),
              const BottomNavigationBarItem(
                icon: DoctorIcon('calendar'),
                label: "Ca làm",
              ),
              BottomNavigationBarItem(icon: _badge(), label: "Lịch hẹn"),
              const BottomNavigationBarItem(
                icon: DoctorIcon('users'),
                label: "Bệnh nhân",
              ),
              const BottomNavigationBarItem(
                icon: DoctorIcon('user'),
                label: "Tôi",
              ),
            ],
          ),
        ),
      ),
    );
  }
}
