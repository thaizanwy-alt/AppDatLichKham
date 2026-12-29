import 'package:flutter/material.dart';
import '../../services/api_service.dart';
import '../../models/appointment_model.dart';
import '../../widgets/booking_form.dart';
import '../../widgets/patient_surface.dart';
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

class _MainScreenState extends State<MainScreen> {
  int _selectedIndex = 0;
  bool _dermatology = false;
  final _bookingDraft = BookingChatDraft();
  final _nextVisit = ValueNotifier<Appointment?>(null);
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
    ApiService.showNewBooking.addListener(_revealBooking);
  }

  @override
  void dispose() {
    ApiService.showNewBooking.removeListener(_revealBooking);
    _nextVisit.dispose();
    super.dispose();
  }

  // Đưa người dùng về luồng đặt lịch chung khi có yêu cầu từ tab khác.
  void _revealBooking() {
    final id = ApiService.showNewBooking.value;
    if (!mounted || id <= 0) return;
    Navigator.of(context).popUntil((r) => r.isFirst);
    setState(() {
      _selectedIndex = 1;
      _screens[1] = AppointmentScreen(
        key: ValueKey(id),
        initialBookingId: id,
        onUpcoming: _preview,
      );
    });
  }

  void _selectTab(int index) {
    FocusScope.of(context).unfocus();
    if (index == 1 && _screens[1] is AppointmentScreen) {
      ApiService.appointmentChanges.value++;
    }
    widget.onOwnHeaderChanged?.call(true);
    setState(() {
      if (index == 1 && _screens[1] is! AppointmentScreen)
        _screens[1] = AppointmentScreen(onUpcoming: _preview);
      if (index == 2) _screens[2] = AIChatScreen(dermatology: _dermatology);
      if (index == 3 && _selectedIndex != 3) {
        _screens[3] = ProfileScreen(key: UniqueKey());
      }
      _selectedIndex = index;
    });
  }

  @override
  Widget build(BuildContext context) {
    _screens[0] = PatientHomeScreen(
      active: _selectedIndex == 0,
      upcoming: _nextVisit,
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
