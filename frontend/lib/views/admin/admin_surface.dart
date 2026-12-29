import 'package:flutter/material.dart';

import '../../models/booking_time.dart';
import '../../models/profile_policy.dart';

const adminBackground = Color(0xFFF1F5F7);
const adminInk = Color(0xFF142E3D);
const adminMuted = Color(0xFF4B6470);
const adminTeal = Color(0xFF00695F);
const adminBorder = Color(0xFFD8E3E8);
const adminPagePadding = EdgeInsets.fromLTRB(16, 16, 16, 20);

class AdminContentWidth extends StatelessWidget {
  const AdminContentWidth({
    super.key,
    required this.child,
    this.maxWidth = 1120,
  });

  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: SizedBox(width: double.infinity, child: child),
    ),
  );
}

const adminInput = InputDecoration(
  filled: true,
  fillColor: adminBackground,
  contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 12),
  border: OutlineInputBorder(
    borderRadius: BorderRadius.all(Radius.circular(10)),
  ),
  enabledBorder: OutlineInputBorder(
    borderRadius: BorderRadius.all(Radius.circular(10)),
    borderSide: BorderSide(color: adminBorder),
  ),
);

final adminPrimaryButton = FilledButton.styleFrom(
  backgroundColor: adminTeal,
  foregroundColor: Colors.white,
  minimumSize: const Size(0, 48),
);

AppBar adminAppBar(String title, {List<Widget>? actions}) => AppBar(
  title: Text(title),
  backgroundColor: adminBackground,
  foregroundColor: adminInk,
  actions: actions,
);

TextStyle? adminTitle(BuildContext context) => Theme.of(
  context,
).textTheme.titleMedium?.copyWith(color: adminInk, fontWeight: FontWeight.w700);

class AdminSection extends StatelessWidget {
  final String? title;
  final List<Widget> children;

  const AdminSection({super.key, this.title, required this.children});

  @override
  Widget build(BuildContext context) => AdminSurface(
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title case final heading?) ...[
            Text(heading, style: adminTitle(context)),
            const SizedBox(height: 12),
          ],
          ...children,
        ],
      ),
    ),
  );
}

class AdminFact extends StatelessWidget {
  final String label;
  final Object? value;

  const AdminFact(this.label, this.value, {super.key});

  @override
  Widget build(BuildContext context) {
    final type = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: type.labelMedium?.copyWith(color: adminMuted)),
          const SizedBox(height: 2),
          if (value case final Widget widget)
            widget
          else
            Text(
              value?.toString() ?? 'Chưa cập nhật',
              style: type.bodyMedium?.copyWith(color: adminInk),
            ),
        ],
      ),
    );
  }
}

class AdminSurface extends StatelessWidget {
  final Widget child;
  final VoidCallback? onTap;

  const AdminSurface({super.key, required this.child, this.onTap});

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: const BorderSide(color: adminBorder),
    ),
    clipBehavior: Clip.antiAlias,
    child: onTap == null ? child : InkWell(onTap: onTap, child: child),
  );
}

// Giữ ngày lịch của API trong controller, không chuyển múi giờ của ngày sinh.
class AdminCalendarField extends StatelessWidget {
  const AdminCalendarField({
    super.key,
    required this.controller,
    required this.label,
    this.enabled = true,
  });

  final TextEditingController controller;
  final String label;
  final bool enabled;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<TextEditingValue>(
    valueListenable: controller,
    builder: (context, value, _) {
      final selected = DateTime.tryParse(value.text);
      final first = DateTime(1850);
      final now = clinicNow();
      final today = DateTime(now.year, now.month, now.day);
      final valid = selected != null &&
          !selected.isBefore(first) &&
          !selected.isAfter(today);
      return Row(
        children: [
          Expanded(
            child: TextButton(
              style: TextButton.styleFrom(padding: EdgeInsets.zero),
              onPressed: !enabled
                  ? null
                  : () async {
                      final picked = await showDatePicker(
                        context: context,
                        firstDate: first,
                        lastDate: today,
                        initialDate: valid ? selected : today,
                      );
                      if (picked != null && context.mounted) {
                        controller.text = profileDateString(picked);
                      }
                    },
              child: InputDecorator(
                decoration: adminInput.copyWith(
                  labelText: label,
                  enabled: enabled,
                  suffixIcon: const Icon(Icons.calendar_today_outlined),
                ),
                child: Text(
                  profileDisplayDate(selected, missing: 'Chọn ngày'),
                  style: Theme.of(context).textTheme.bodyLarge,
                ),
              ),
            ),
          ),
          if (value.text.isNotEmpty)
            IconButton(
              onPressed: enabled ? controller.clear : null,
              icon: const Icon(Icons.clear),
              tooltip: 'Bỏ ${label.toLowerCase()}',
            ),
        ],
      );
    },
  );
}
