import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../data/repository/ledger_providers.dart';
import '../../theme/app_theme.dart';
import '../../utils/date_formatters.dart';
import 'bento_card.dart';

/// Monthly temporal navigation bar (`< [Month Year] >`) with a Month-Year
/// grid picker modal (SRS FR-02).
class MonthSwitcherBar extends ConsumerWidget {
  const MonthSwitcherBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(selectedMonthProvider);
    final colors = context.finColors;

    return BentoCard(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          IconButton(
            tooltip: 'Previous month',
            onPressed: () =>
                ref.read(selectedMonthProvider.notifier).previousMonth(),
            icon: Icon(
              LucideIcons.chevronLeft,
              size: 20,
              color: colors.textPrimary,
            ),
          ),
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => _showMonthYearPicker(context, ref, selected),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    LucideIcons.calendar,
                    size: 16,
                    color: colors.brandPrimary,
                  ),
                  const SizedBox(width: 8),
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 200),
                    child: Text(
                      DateFormatters.monthYear(selected.year, selected.month),
                      key: ValueKey('${selected.year}-${selected.month}'),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    LucideIcons.chevronDown,
                    size: 16,
                    color: colors.textSecondary,
                  ),
                ],
              ),
            ),
          ),
          IconButton(
            tooltip: 'Next month',
            onPressed: () =>
                ref.read(selectedMonthProvider.notifier).nextMonth(),
            icon: Icon(
              LucideIcons.chevronRight,
              size: 20,
              color: colors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showMonthYearPicker(
    BuildContext context,
    WidgetRef ref,
    ({int year, int month}) initial,
  ) async {
    final result = await showDialog<({int year, int month})>(
      context: context,
      builder: (ctx) => _MonthYearPickerDialog(initial: initial),
    );
    if (result != null) {
      ref
          .read(selectedMonthProvider.notifier)
          .setMonth(result.year, result.month);
    }
  }
}

class _MonthYearPickerDialog extends StatefulWidget {
  final ({int year, int month}) initial;

  const _MonthYearPickerDialog({required this.initial});

  @override
  State<_MonthYearPickerDialog> createState() => _MonthYearPickerDialogState();
}

class _MonthYearPickerDialogState extends State<_MonthYearPickerDialog> {
  late int _year = widget.initial.year;

  @override
  Widget build(BuildContext context) {
    final colors = context.finColors;

    return AlertDialog(
      backgroundColor: colors.surfaceCard,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: colors.strokeSubtle),
      ),
      title: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          IconButton(
            onPressed: () => setState(() => _year--),
            icon: const Icon(LucideIcons.chevronLeft, size: 20),
          ),
          Text(
            '$_year',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          IconButton(
            onPressed: () => setState(() => _year++),
            icon: const Icon(LucideIcons.chevronRight, size: 20),
          ),
        ],
      ),
      content: SizedBox(
        width: 280,
        child: GridView.builder(
          shrinkWrap: true,
          itemCount: 12,
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3,
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: 2.1,
          ),
          itemBuilder: (context, index) {
            final month = index + 1;
            final isSelected =
                _year == widget.initial.year && month == widget.initial.month;
            return InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => Navigator.of(context).pop((year: _year, month: month)),
              child: Container(
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: isSelected
                      ? colors.brandPrimary
                      : colors.surfaceCardSubtle,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color:
                        isSelected ? colors.brandPrimary : colors.strokeSubtle,
                  ),
                ),
                child: Text(
                  DateFormatters.shortMonth(_year, month),
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        color: isSelected ? Colors.white : colors.textPrimary,
                      ),
                ),
              ),
            );
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () {
            final now = DateTime.now();
            Navigator.of(context).pop((year: now.year, month: now.month));
          },
          child: const Text('Today'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
      ],
    );
  }
}
