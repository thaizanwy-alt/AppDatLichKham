import 'package:flutter/material.dart';

class DoctorPendingBadge extends StatelessWidget {
  final int? count;
  final bool failed;
  const DoctorPendingBadge({super.key, this.count, this.failed = false});
  @override
  Widget build(BuildContext context) => Tooltip(
    message: failed
        ? 'Chưa tải được số yêu cầu chờ duyệt. Mở lại tab để thử lại.'
        : count == null
        ? 'Đang tải số chờ duyệt'
        : '$count yêu cầu chờ duyệt',
    child: Badge(
      key: const ValueKey('doctor-pending-badge'),
      isLabelVisible: failed || (count != null && count! > 0),
      label: Text(
        failed
            ? '?'
            : count == null
            ? ''
            : count! > 99
            ? '99+'
            : '$count',
      ),
      backgroundColor: failed ? Colors.orange : const Color(0xFFE11D48),
      child: const Icon(Icons.calendar_month_rounded),
    ),
  );
}
