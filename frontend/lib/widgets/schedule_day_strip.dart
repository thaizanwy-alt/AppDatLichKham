import 'package:flutter/material.dart';

String scheduleDate(String value) {
  final day = DateTime.parse(value);
  return '${day.day.toString().padLeft(2, '0')}/${day.month.toString().padLeft(2, '0')}/${day.year}';
}

/// Horizontal only; the containing screen owns vertical scrolling.
class ScheduleDayStrip extends StatelessWidget {
  final List<String> days;
  final String selected;
  final ValueChanged<String>? onChanged;
  final String Function(String)? status;
  final String keyPrefix;
  const ScheduleDayStrip({
    super.key,
    required this.days,
    required this.selected,
    required this.onChanged,
    this.status,
    this.keyPrefix = 'day',
  });
  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: Row(
      children: [
        for (final value in days)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Tooltip(
              message: scheduleDate(value),
              child: ChoiceChip(
                key: ValueKey('$keyPrefix-$value'),
                selected: selected == value,
                showCheckmark: false,
                label: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      DateTime.parse(value).weekday == 7
                          ? 'CN'
                          : 'T${DateTime.parse(value).weekday + 1}',
                      style: Theme.of(context).textTheme.labelSmall,
                    ),
                    Text(
                      '${DateTime.parse(value).day}/${DateTime.parse(value).month}',
                    ),
                    if (status != null)
                      Text(
                        status!(value),
                        style: Theme.of(context).textTheme.labelSmall,
                      ),
                  ],
                ),
                onSelected: onChanged == null ? null : (_) => onChanged!(value),
              ),
            ),
          ),
      ],
    ),
  );
}
