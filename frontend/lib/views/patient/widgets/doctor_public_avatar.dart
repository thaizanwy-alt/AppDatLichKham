import 'package:flutter/material.dart';
import '../../../models/doctor_model.dart';
import '../../../services/api_config.dart';

/// Shared public photo presentation; never attaches a session token to a URL.
class DoctorPublicAvatar extends StatelessWidget {
  final Doctor doctor;
  final double size;
  const DoctorPublicAvatar({super.key, required this.doctor, this.size = 44});
  @override
  Widget build(BuildContext context) {
    final reference = doctor.avatar.trim();
    final uri = Uri.tryParse(reference.startsWith('/doctor/')
        ? ApiConfig.baseUrl + reference
        : reference);
    final valid =
        uri != null &&
        (uri.scheme == 'https' || uri.scheme == 'http') &&
        uri.host.isNotEmpty &&
        !uri.authority.contains('@');
    final fallback = ColoredBox(
      color: const Color(0xFFE1F2ED),
      child: Center(
        child: Icon(Icons.person_outline, color: Colors.teal, size: size * .55),
      ),
    );
    return Semantics(
      label: 'Ảnh đại diện ${doctor.displayName}',
      image: true,
      child: ClipOval(
        child: SizedBox.square(
          dimension: size,
          child: valid
              ? Image.network(
                  uri.toString(),
                  fit: BoxFit.cover,
                  errorBuilder: (_, error, stack) => fallback,
                )
              : fallback,
        ),
      ),
    );
  }
}
