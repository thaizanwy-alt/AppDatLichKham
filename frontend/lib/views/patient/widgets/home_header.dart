import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../widgets/patient_avatar.dart';
import '../../../models/booking_time.dart';
import '../../../widgets/notifications_screen.dart';
import '../../../widgets/patient_surface.dart';

class HomeHeader extends StatelessWidget {
  final String patientName, avatarUrl;
  final VoidCallback onNotifications, onProfile;
  final bool notificationsActive;
  const HomeHeader({
    super.key,
    required this.patientName,
    required this.avatarUrl,
    required this.onNotifications,
    required this.onProfile,
    this.notificationsActive = true,
  });
  @override
  Widget build(BuildContext context) {
    final hour = clinicNow().hour;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Container(
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 9),
        decoration: const BoxDecoration(
          color: Color(0xFF102C43),
          borderRadius: BorderRadius.vertical(bottom: Radius.circular(24)),
        ),
        child: SafeArea(
          bottom: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const MedAiMark(size: 28),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'MedAI',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 18,
                      ),
                    ),
                  ),
                  Material(
                    color: patientMint,
                    borderRadius: BorderRadius.circular(12),
                    child: PatientNotificationBell(
                      onPressed: onNotifications,
                      color: patientInk,
                      active: notificationsActive,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  if (avatarUrl.isNotEmpty)
                    Semantics(
                      button: true,
                      label: 'Mở hồ sơ cá nhân',
                      child: InkWell(
                        onTap: onProfile,
                        borderRadius: BorderRadius.circular(30),
                        child: SizedBox(
                          width: 34,
                          height: 34,
                          child: FittedBox(
                            child: PatientAvatar(reference: avatarUrl),
                          ),
                        ),
                      ),
                    ),
                  if (avatarUrl.isNotEmpty) const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          hour < 12
                              ? 'Chào buổi sáng'
                              : hour < 18
                              ? 'Chào buổi chiều'
                              : 'Chào buổi tối',
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 12,
                          ),
                        ),
                        Text(
                          patientName.isEmpty ? 'Xin chào bạn' : patientName,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
