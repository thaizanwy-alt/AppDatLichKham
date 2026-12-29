import 'package:flutter/material.dart';
import '../models/profile_policy.dart';
import '../services/api_service.dart';
import '../views/patient/widgets/edit_profile_screen.dart';

Future<bool> ensureBookingProfile(BuildContext context) async {
  final patient = await ApiService.getPatientProfile();
  if (!context.mounted) return false;
  if (patient.readyToBook == true) return true;
  if (patient.readyToBook == null) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Chưa thể kiểm tra hồ sơ. Vui lòng thử lại hoặc liên hệ phòng khám.',
        ),
      ),
    );
    return false;
  }
  final fields = patient.missingProfileFields
      .map((f) => profileLabels[f] ?? f)
      .join(', ');
  final edit = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Cần bổ sung hồ sơ'),
      content: Text(
        'Cần bổ sung hoặc kiểm tra: $fields.\nDữ liệu đặt lịch đang nhập được giữ nguyên.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Quay lại'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Bổ sung hồ sơ'),
        ),
      ],
    ),
  );
  if (edit == true && context.mounted) {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => EditProfileScreen(patient: patient)),
    );
    if (context.mounted && saved == true)
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Đã lưu hồ sơ. Kiểm tra lịch đang nhập và bấm xác nhận đặt lịch lần nữa.',
          ),
        ),
      );
  }
  // Saving a profile must never automatically create an appointment.
  return false;
}
