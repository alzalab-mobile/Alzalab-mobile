import 'package:flutter/material.dart';

import 'utils.dart';

enum PeriodKind { today, month, all, range }

class Period {
  final PeriodKind kind;
  final DateTimeRange? range;
  const Period(this.kind, [this.range]);

  static const month = Period(PeriodKind.month);
  static const all = Period(PeriodKind.all);

  bool contains(DateTime d) {
    final now = DateTime.now();
    switch (kind) {
      case PeriodKind.today:
        return d.year == now.year && d.month == now.month && d.day == now.day;
      case PeriodKind.month:
        return d.year == now.year && d.month == now.month;
      case PeriodKind.all:
        return true;
      case PeriodKind.range:
        final r = range;
        if (r == null) return true;
        final start = DateTime(r.start.year, r.start.month, r.start.day);
        final end = DateTime(r.end.year, r.end.month, r.end.day)
            .add(const Duration(days: 1));
        return !d.isBefore(start) && d.isBefore(end);
    }
  }

  String get label {
    switch (kind) {
      case PeriodKind.today:
        return 'اليوم';
      case PeriodKind.month:
        return 'هذا الشهر';
      case PeriodKind.all:
        return 'كل الفترات';
      case PeriodKind.range:
        final r = range;
        if (r == null) return 'فترة محددة';
        return 'من ${formatDateOnly(r.start)} إلى ${formatDateOnly(r.end)}';
    }
  }
}

class PeriodBar extends StatelessWidget {
  final Period value;
  final ValueChanged<Period> onChanged;
  const PeriodBar({super.key, required this.value, required this.onChanged});

  Future<void> _pickRange(BuildContext context) async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2024),
      lastDate: DateTime(now.year, now.month, now.day).add(const Duration(days: 1)),
      initialDateRange: value.range,
      helpText: 'اختر الفترة',
      saveText: 'تطبيق',
    );
    if (picked != null) onChanged(Period(PeriodKind.range, picked));
  }

  @override
  Widget build(BuildContext context) {
    Widget item(String text, PeriodKind k, VoidCallback onTap, {IconData? icon}) {
      final selected = value.kind == k;
      return Expanded(
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Container(
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: selected ? const Color(0xFF121619) : Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                  color: selected
                      ? const Color(0xFF121619)
                      : const Color(0xFFE5E7EB)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (icon != null) ...[
                  Icon(icon,
                      size: 15,
                      color: selected
                          ? const Color(0xFFD4AF37)
                          : const Color(0xFF4B5563)),
                  const SizedBox(width: 4),
                ],
                Flexible(
                  child: Text(
                    text,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      color: selected
                          ? const Color(0xFFD4AF37)
                          : const Color(0xFF4B5563),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            item('اليوم', PeriodKind.today,
                () => onChanged(const Period(PeriodKind.today))),
            const SizedBox(width: 6),
            item('هذا الشهر', PeriodKind.month,
                () => onChanged(const Period(PeriodKind.month))),
            const SizedBox(width: 6),
            item('الكل', PeriodKind.all,
                () => onChanged(const Period(PeriodKind.all))),
            const SizedBox(width: 6),
            item('فترة', PeriodKind.range, () => _pickRange(context),
                icon: Icons.date_range),
          ],
        ),
        if (value.kind == PeriodKind.range && value.range != null)
          Padding(
            padding: const EdgeInsets.only(top: 6, right: 4),
            child: Text(
              value.label,
              style: const TextStyle(color: Color(0xFF9A7818), fontSize: 13),
            ),
          ),
      ],
    );
  }
}
