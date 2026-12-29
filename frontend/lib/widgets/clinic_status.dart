import 'package:flutter/material.dart';

import '../models/booking_time.dart';

enum ClinicStatusTone { neutral, positive, warning, info, danger }

class ClinicStatus extends StatelessWidget {
  final String label;
  final ClinicStatusTone tone;

  const ClinicStatus(
    this.label, {
    super.key,
    this.tone = ClinicStatusTone.neutral,
  });

  ClinicStatus.appointment(int status, {Key? key, String? source, String? care})
    : this(
        appointmentStatus(status, source, care),
        key: key,
        tone: switch (status) {
          0 => ClinicStatusTone.warning,
          1 || 2 => ClinicStatusTone.positive,
          4 || 5 || 6 => ClinicStatusTone.info,
          -1 || -2 => ClinicStatusTone.danger,
          _ => ClinicStatusTone.neutral,
        },
      );

  @override
  Widget build(BuildContext context) {
    final (ink, fill) = switch (tone) {
      ClinicStatusTone.neutral => (
        const Color(0xFF4B6470),
        const Color(0xFFE9EFF2),
      ),
      ClinicStatusTone.positive => (
        const Color(0xFF00695F),
        const Color(0xFFE3F2EF),
      ),
      ClinicStatusTone.warning => (
        const Color(0xFF884414),
        const Color(0xFFFFEFDA),
      ),
      ClinicStatusTone.info => (
        const Color(0xFF254C76),
        const Color(0xFFE5EFFA),
      ),
      ClinicStatusTone.danger => (
        const Color(0xFF9A3232),
        const Color(0xFFFBE8E8),
      ),
    };
    return DecoratedBox(
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Text(
          label,
          style: Theme.of(context).textTheme.labelMedium?.copyWith(
            color: ink,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}
