import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/presentation/widgets/category_badge.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/currency_formatter.dart';
import '../../core/utils/math_evaluator.dart';
import '../../data/local/database.dart';
import '../../data/local/finance_dao.dart';
import '../../data/repository/ledger_providers.dart';

/// Multi-select filter modal sheet for the Records Ledger (`FR-02`).
Future<void> showRecordsFilterSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => const RecordsFilterSheet(),
  );
}

class RecordsFilterSheet extends ConsumerStatefulWidget {
  const RecordsFilterSheet({super.key});

  @override
  ConsumerState<RecordsFilterSheet> createState() => _RecordsFilterSheetState();
}

class _RecordsFilterSheetState extends ConsumerState<RecordsFilterSheet> {
  late Set<String> _accountIds;
  late Set<String> _categoryIds;
  late Set<String> _types;
  late TextEditingController _minCtrl;
  late TextEditingController _maxCtrl;

  @override
  void initState() {
    super.initState();
    final current = ref.read(transactionFilterProvider);
    final config = ref.read(currencyConfigProvider);
    _accountIds = Set<String>.from(current.accountIds);
    _categoryIds = Set<String>.from(current.categoryIds);
    _types = Set<String>.from(current.types);
    _minCtrl = TextEditingController(
      text: current.minAmountMinor != null
          ? CurrencyFormatter.toMajorDecimalString(
              current.minAmountMinor!,
              decimalPlaces: config.decimalPlaces,
              decimalSeparator: config.decimalSeparator,
            )
          : '',
    );
    _maxCtrl = TextEditingController(
      text: current.maxAmountMinor != null
          ? CurrencyFormatter.toMajorDecimalString(
              current.maxAmountMinor!,
              decimalPlaces: config.decimalPlaces,
              decimalSeparator: config.decimalSeparator,
            )
          : '',
    );
  }

  @override
  void dispose() {
    _minCtrl.dispose();
    _maxCtrl.dispose();
    super.dispose();
  }

  void _apply(CurrencyConfig config) {
    final current = ref.read(transactionFilterProvider);
    final minMinor = _minCtrl.text.trim().isEmpty
        ? null
        : MathEvaluator.tryEvaluateToMinorUnits(
            _minCtrl.text.trim(),
            decimalPlaces: config.decimalPlaces,
            decimalSeparator: config.decimalSeparator,
          );
    final maxMinor = _maxCtrl.text.trim().isEmpty
        ? null
        : MathEvaluator.tryEvaluateToMinorUnits(
            _maxCtrl.text.trim(),
            decimalPlaces: config.decimalPlaces,
            decimalSeparator: config.decimalSeparator,
          );

    ref.read(transactionFilterProvider.notifier).applyFilter(
          current.copyWith(
            accountIds: _accountIds,
            categoryIds: _categoryIds,
            types: _types,
            minAmountMinor: () => minMinor,
            maxAmountMinor: () => maxMinor,
          ),
        );
    Navigator.of(context).pop();
  }

  void _reset() {
    final currentSearch = ref.read(transactionFilterProvider).searchQuery;
    ref.read(transactionFilterProvider.notifier).applyFilter(
          TransactionFilter(searchQuery: currentSearch),
        );
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.finColors;
    final config = ref.watch(currencyConfigProvider);
    final accounts =
        ref.watch(accountsWithBalancesProvider).valueOrNull ?? const [];
    final categories =
        ref.watch(categoriesByTypeProvider(null)).valueOrNull ?? const <Category>[];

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
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Filter Ledger',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                TextButton(
                  onPressed: _reset,
                  child: const Text('Reset'),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // Transaction Types
            Text(
              'Transaction Type',
              style: Theme.of(context).textTheme.labelLarge,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final entry in [
                  ('expense', 'Expense', colors.semanticExpense),
                  ('income', 'Income', colors.semanticIncome),
                  ('transfer', 'Transfer', colors.semanticTransfer),
                ])
                  FilterChip(
                    selected: _types.contains(entry.$1),
                    label: Text(entry.$2),
                    selectedColor: entry.$3.withValues(alpha: 0.16),
                    checkmarkColor: entry.$3,
                    onSelected: (selected) {
                      setState(() {
                        if (selected) {
                          _types.add(entry.$1);
                        } else {
                          _types.remove(entry.$1);
                        }
                      });
                    },
                  ),
              ],
            ),
            const SizedBox(height: 16),

            // Accounts
            Text(
              'Accounts',
              style: Theme.of(context).textTheme.labelLarge,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final item in accounts)
                  FilterChip(
                    selected: _accountIds.contains(item.account.id),
                    avatar: CategoryBadge(
                      iconKey: item.account.iconKey,
                      baseColor: Color(item.account.colorValue),
                      size: 22,
                      iconSize: 12,
                    ),
                    label: Text(item.account.name),
                    onSelected: (selected) {
                      setState(() {
                        if (selected) {
                          _accountIds.add(item.account.id);
                        } else {
                          _accountIds.remove(item.account.id);
                        }
                      });
                    },
                  ),
              ],
            ),
            const SizedBox(height: 16),

            // Categories
            Text(
              'Categories',
              style: Theme.of(context).textTheme.labelLarge,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final cat in categories)
                  FilterChip(
                    selected: _categoryIds.contains(cat.id),
                    avatar: CategoryBadge(
                      iconKey: cat.iconKey,
                      baseColor: Color(cat.colorValue),
                      size: 22,
                      iconSize: 12,
                    ),
                    label: Text(cat.name),
                    onSelected: (selected) {
                      setState(() {
                        if (selected) {
                          _categoryIds.add(cat.id);
                        } else {
                          _categoryIds.remove(cat.id);
                        }
                      });
                    },
                  ),
              ],
            ),
            const SizedBox(height: 16),

            // Amount Range
            Text(
              'Amount Range (${config.symbol})',
              style: Theme.of(context).textTheme.labelLarge,
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _minCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      labelText: 'Min',
                      prefixText: '${config.symbol} ',
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: _maxCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      labelText: 'Max',
                      prefixText: '${config.symbol} ',
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),

            FilledButton.icon(
              onPressed: () => _apply(config),
              icon: const Icon(LucideIcons.check, size: 18),
              label: const Text('Apply Filters'),
            ),
          ],
        ),
      ),
    );
  }
}
