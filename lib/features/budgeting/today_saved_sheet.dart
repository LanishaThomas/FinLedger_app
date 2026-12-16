import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/presentation/widgets/bento_card.dart';
import '../../core/presentation/widgets/category_badge.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/currency_formatter.dart';
import '../../core/utils/math_evaluator.dart';
import '../../data/local/finance_dao.dart';
import '../../data/repository/ledger_providers.dart';

/// Opens the "Today Saved" quick-transfer confirmation modal sheet, allowing
/// the user to adjust the fixed default amount and source/destination accounts
/// on transit before transferring.
Future<void> showTodaySavedSheet(
  BuildContext context,
  SavingsGoalWithProgress item,
) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => TodaySavedSheet(item: item),
  );
}

class TodaySavedSheet extends ConsumerStatefulWidget {
  final SavingsGoalWithProgress item;

  const TodaySavedSheet({super.key, required this.item});

  @override
  ConsumerState<TodaySavedSheet> createState() => _TodaySavedSheetState();
}

class _TodaySavedSheetState extends ConsumerState<TodaySavedSheet> {
  late final TextEditingController _amountController;
  late final TextEditingController _noteController;
  late String _fromAccountId;
  late String _toAccountId;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final config = ref.read(currencyConfigProvider);
    final goal = widget.item.goal;
    _amountController = TextEditingController(
      text: CurrencyFormatter.toMajorDecimalString(
        goal.defaultDailyAmountMinor,
        decimalPlaces: config.decimalPlaces,
        decimalSeparator: config.decimalSeparator,
      ),
    );
    _noteController = TextEditingController(text: 'Saved: ${goal.title}');
    _fromAccountId = goal.fromAccountId;
    _toAccountId = goal.toAccountId;
  }

  @override
  void dispose() {
    _amountController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  void _setAmountMinor(int minor, CurrencyConfig config) {
    _amountController.text = CurrencyFormatter.toMajorDecimalString(
      minor,
      decimalPlaces: config.decimalPlaces,
      decimalSeparator: config.decimalSeparator,
    );
  }

  Future<void> _confirm(CurrencyConfig config) async {
    final amountMinor = MathEvaluator.tryEvaluateToMinorUnits(
      _amountController.text.trim(),
      decimalPlaces: config.decimalPlaces,
      decimalSeparator: config.decimalSeparator,
    );
    if (amountMinor == null || amountMinor <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter a valid amount greater than zero.')),
      );
      return;
    }

    if (_fromAccountId == _toAccountId) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Source and destination accounts must be different.'),
        ),
      );
      return;
    }

    setState(() => _saving = true);
    try {
      await ref.read(financeDaoProvider).recordSavingsContribution(
            goalId: widget.item.goal.id,
            goalTitle: widget.item.goal.title,
            amountMinor: amountMinor,
            fromAccountId: _fromAccountId,
            toAccountId: _toAccountId,
            note: _noteController.text.trim(),
          );
      HapticFeedback.mediumImpact();
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.of(context).pop();
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'Transferred ${CurrencyFormatter.format(amountMinor, config: config)} '
            'to ${widget.item.goal.title}!',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.finColors;
    final config = ref.watch(currencyConfigProvider);
    final accounts =
        ref.watch(accountsWithBalancesProvider).valueOrNull ?? const [];
    final goal = widget.item.goal;

    final effectiveFrom = accounts.any((a) => a.account.id == _fromAccountId)
        ? _fromAccountId
        : (accounts.isNotEmpty ? accounts.first.account.id : null);
    final effectiveTo = accounts.any((a) => a.account.id == _toAccountId)
        ? _toAccountId
        : (accounts.length > 1
            ? accounts
                .firstWhere(
                  (a) => a.account.id != effectiveFrom,
                  orElse: () => accounts.first,
                )
                .account
                .id
            : null);

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: colors.strokeSubtle,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                CategoryBadge(
                  iconKey: goal.iconKey,
                  baseColor: Color(goal.colorValue),
                  size: 46,
                  iconSize: 22,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Saved Today',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      Text(
                        goal.title,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // Editable amount (defaults to fixed daily amount, changeable on transit)
            TextField(
              controller: _amountController,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              style: AppTheme.tabularCurrency(
                fontSize: 22,
                fontWeight: FontWeight.w700,
                color: colors.semanticIncome,
              ),
              decoration: InputDecoration(
                labelText: 'Saving Amount (editable)',
                prefixText: '${config.symbol} ',
              ),
            ),
            const SizedBox(height: 10),

            // Quick amount adjustment chips
            Wrap(
              spacing: 8,
              children: [
                ActionChip(
                  label: Text(
                    'Default (${CurrencyFormatter.format(goal.defaultDailyAmountMinor, config: config)})',
                  ),
                  onPressed: () =>
                      _setAmountMinor(goal.defaultDailyAmountMinor, config),
                ),
                ActionChip(
                  label: const Text('2×'),
                  onPressed: () => _setAmountMinor(
                    goal.defaultDailyAmountMinor * 2,
                    config,
                  ),
                ),
                if (goal.defaultDailyAmountMinor >= 200)
                  ActionChip(
                    label: const Text('½×'),
                    onPressed: () => _setAmountMinor(
                      (goal.defaultDailyAmountMinor / 2).round(),
                      config,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 14),

            // From -> To Account Transfer Selector
            BentoCard(
              padding: const EdgeInsets.all(12),
              child: Column(
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: effectiveFrom,
                    decoration: const InputDecoration(
                      labelText: 'Transfer From Account',
                    ),
                    items: [
                      for (final acc in accounts)
                        DropdownMenuItem(
                          value: acc.account.id,
                          child: Text(
                            '${acc.account.name} (${CurrencyFormatter.format(acc.currentBalanceMinor, config: config)})',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (v) {
                      if (v != null) setState(() => _fromAccountId = v);
                    },
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Icon(
                      LucideIcons.arrowDown,
                      size: 18,
                      color: colors.semanticTransfer,
                    ),
                  ),
                  DropdownButtonFormField<String>(
                    initialValue: effectiveTo,
                    decoration: const InputDecoration(
                      labelText: 'Transfer To Savings Account',
                    ),
                    items: [
                      for (final acc in accounts)
                        DropdownMenuItem(
                          value: acc.account.id,
                          child: Text(
                            '${acc.account.name} (${CurrencyFormatter.format(acc.currentBalanceMinor, config: config)})',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (v) {
                      if (v != null) setState(() => _toAccountId = v);
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            TextField(
              controller: _noteController,
              maxLength: 255,
              decoration: const InputDecoration(
                labelText: 'Note',
                counterText: '',
              ),
            ),
            const SizedBox(height: 16),

            FilledButton.icon(
              onPressed: _saving
                  ? null
                  : () {
                      if (effectiveFrom != null) _fromAccountId = effectiveFrom;
                      if (effectiveTo != null) _toAccountId = effectiveTo;
                      _confirm(config);
                    },
              style: FilledButton.styleFrom(
                backgroundColor: colors.semanticIncome,
              ),
              icon: const Icon(LucideIcons.check, size: 18),
              label: const Text('Confirm & Transfer to Savings'),
            ),
          ],
        ),
      ),
    );
  }
}
