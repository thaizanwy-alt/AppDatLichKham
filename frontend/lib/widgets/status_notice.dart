import 'package:flutter/material.dart';

enum NoticeTone { success, danger, info, warning }

class NoticeStyle {
  final IconData icon;
  final Color accent;
  final Color tint;
  final String badge;
  const NoticeStyle({
    required this.icon,
    required this.accent,
    required this.tint,
    required this.badge,
  });
}

NoticeStyle noticeStyleFor(String? type, {String? cancelSource}) =>
    switch (type) {
      'CONFIRMED' => const NoticeStyle(
        icon: Icons.check_circle_rounded,
        accent: Color(0xFF0E6E46),
        tint: Color(0xFFEDF9F2),
        badge: 'Đã chấp nhận',
      ),
      'REJECTED' => const NoticeStyle(
        icon: Icons.cancel_rounded,
        accent: Color(0xFFB4332C),
        tint: Color(0xFFFFF3F2),
        badge: 'Bác sĩ từ chối',
      ),
      'CLINIC_CANCEL' => NoticeStyle(
        icon: Icons.event_busy_rounded,
        accent: const Color(0xFFB4332C),
        tint: const Color(0xFFFFF3F2),
        badge: cancelSource == 'DOCTOR' ? 'Bác sĩ đã hủy' : 'Cơ sở đã hủy',
      ),
      'CANCELLED' => const NoticeStyle(
        icon: Icons.event_busy_rounded,
        accent: Color(0xFFB4332C),
        tint: Color(0xFFFFF3F2),
        badge: 'Đã hủy lịch',
      ),
      'BOOKED' => const NoticeStyle(
        icon: Icons.notifications_active_rounded,
        accent: Color(0xFF0D637A),
        tint: Color(0xFFECF7FA),
        badge: 'Lịch hẹn mới',
      ),
      'RESCHEDULED' => const NoticeStyle(
        icon: Icons.update_rounded,
        accent: Color(0xFF9E5A08),
        tint: Color(0xFFFFF7E8),
        badge: 'Đổi giờ',
      ),
      'RESULT_AVAILABLE' || 'RESULT_CORRECTED' => const NoticeStyle(
        icon: Icons.assignment_turned_in_rounded,
        accent: Color(0xFF0E6E46),
        tint: Color(0xFFEDF9F2),
        badge: 'Kết quả khám',
      ),
      'FOLLOWUP_PROPOSED' => const NoticeStyle(
        icon: Icons.event_repeat_rounded,
        accent: Color(0xFF145B84),
        tint: Color(0xFFEEF6FC),
        badge: 'Tái khám',
      ),
      _ => const NoticeStyle(
        icon: Icons.notifications_outlined,
        accent: Color(0xFF00695C),
        tint: Color(0xFFEDF6F5),
        badge: 'Cập nhật',
      ),
    };

(Color background, IconData icon) _toneVisual(NoticeTone tone) => switch (tone) {
  NoticeTone.success => (const Color(0xFF0E6E46), Icons.check_circle_rounded),
  NoticeTone.danger => (const Color(0xFFB4332C), Icons.event_busy_rounded),
  NoticeTone.info => (const Color(0xFF145B84), Icons.notifications_active_rounded),
  NoticeTone.warning => (const Color(0xFF9E5A08), Icons.warning_amber_rounded),
};

(Color accent, Color tint, IconData icon) _bannerColors(NoticeTone tone) =>
    switch (tone) {
      NoticeTone.success => (
        const Color(0xFF0E6E46),
        const Color(0xFFEDF9F2),
        Icons.check_circle_rounded,
      ),
      NoticeTone.danger => (
        const Color(0xFFB4332C),
        const Color(0xFFFFF3F2),
        Icons.event_busy_rounded,
      ),
      NoticeTone.info => (
        const Color(0xFF145B84),
        const Color(0xFFEEF6FC),
        Icons.notifications_active_rounded,
      ),
      NoticeTone.warning => (
        const Color(0xFF9E5A08),
        const Color(0xFFFFF7E8),
        Icons.warning_amber_rounded,
      ),
    };

void showStatusNotice(
  BuildContext context, {
  required String title,
  String? detail,
  required NoticeTone tone,
  String? actionLabel,
  VoidCallback? onAction,
}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  final (bg, icon) = _toneVisual(tone);
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(
    SnackBar(
      behavior: SnackBarBehavior.floating,
      duration: const Duration(seconds: 5),
      backgroundColor: bg,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      content: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: Colors.white, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                  ),
                ),
                if (detail != null && detail.trim().isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    detail,
                    style: const TextStyle(
                      color: Color(0xF2FFFFFF),
                      fontSize: 12.5,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
      action: actionLabel != null && onAction != null
          ? SnackBarAction(
              label: actionLabel,
              textColor: Colors.white,
              onPressed: onAction,
            )
          : null,
    ),
  );
}

class LiveStatusBanner extends StatelessWidget {
  final String title;
  final String? detail;
  final NoticeTone tone;
  final VoidCallback? onOpen;
  final VoidCallback? onDismiss;

  const LiveStatusBanner({
    super.key,
    required this.title,
    this.detail,
    required this.tone,
    this.onOpen,
    this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    final (accent, tint, icon) = _bannerColors(tone);
    return Material(
      color: tint,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: Container(
        decoration: BoxDecoration(
          border: Border(left: BorderSide(color: accent, width: 4)),
          borderRadius: BorderRadius.circular(14),
        ),
        padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.14),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: accent, size: 19),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: accent,
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                    ),
                  ),
                  if (detail != null && detail!.trim().isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      detail!,
                      style: const TextStyle(
                        color: Color(0xFF1F3B45),
                        fontSize: 13,
                      ),
                    ),
                  ],
                  if (onOpen != null) ...[
                    const SizedBox(height: 4),
                    TextButton(
                      style: TextButton.styleFrom(
                        foregroundColor: accent,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 0,
                          vertical: 2,
                        ),
                        minimumSize: const Size(0, 28),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      onPressed: onOpen,
                      child: const Text(
                        'Xem chi tiết',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (onDismiss != null)
              IconButton(
                tooltip: 'Đóng thông báo',
                visualDensity: VisualDensity.compact,
                icon: Icon(Icons.close, size: 18, color: accent),
                onPressed: onDismiss,
              ),
          ],
        ),
      ),
    );
  }
}
