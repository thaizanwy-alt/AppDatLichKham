import 'package:flutter/material.dart';

class QuickActionsGrid extends StatelessWidget {
  final VoidCallback onHistory, onProfile, onAppointments, onAI, onDermatology;
  const QuickActionsGrid({
    super.key,
    required this.onHistory,
    required this.onProfile,
    required this.onAppointments,
    required this.onAI,
    required this.onDermatology,
  });
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) {
      final scale = MediaQuery.textScalerOf(context).scale(12) / 12;
      final columns = (bounds.maxWidth / (62 * scale)).floor().clamp(1, 5);
      final width = (bounds.maxWidth - 5 * (columns - 1)) / columns;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 10,
        children: [
          const Text(
            'Lối tắt',
            style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
          ),
          Wrap(
            spacing: 5,
            runSpacing: 12,
            children: [
              for (final (icon, label, color, action) in [
                (
                  Icons.assignment_outlined,
                  'Kết quả khám',
                  const Color(0xFFE7EDFF),
                  onHistory,
                ),
                (
                  Icons.event_outlined,
                  'Lịch của tôi',
                  const Color(0xFFD7EFE8),
                  onAppointments,
                ),
                (
                  Icons.person_outline,
                  'Hồ sơ cá nhân',
                  const Color(0xFFE7EDFF),
                  onProfile,
                ),
                (
                  Icons.chat_bubble_outline,
                  'Đặt lịch qua chat',
                  const Color(0xFFFFEFD6),
                  onAI,
                ),
                (
                  Icons.photo_outlined,
                  'Bệnh da liễu',
                  const Color(0xFFF9E8EF),
                  onDermatology,
                ),
              ])
                SizedBox(
                  width: width,
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: action,
                      borderRadius: BorderRadius.circular(12),
                      child: Column(
                        children: [
                          Container(
                            constraints: const BoxConstraints(minHeight: 44),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: color,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Icon(
                              icon,
                              size: 21,
                              color: const Color(0xFF22232B),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 3,
                              vertical: 4,
                            ),
                            child: Text(
                              label,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      );
    },
  );
}
