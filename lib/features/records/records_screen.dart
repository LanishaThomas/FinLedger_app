import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/presentation/widgets/bento_card.dart';
import '../../core/presentation/widgets/category_badge.dart';
import '../../core/presentation/widgets/month_switcher_bar.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/currency_formatter.dart';
import '../../core/utils/date_formatters.dart';
import '../../data/local/finance_dao.dart';
import '../../data/repository/ledger_providers.dart';
import '../transactions/transaction_sheet.dart';
import 'cashbook_screen.dart';
import 'records_filter_sheet.dart';
import 'spreadsheet_view_screen.dart';

/// Records Ledger feed screen (`FR-02`): monthly switcher, tri-metric Bento
/// summary strip, debounced search, filters, and virtualized daily slivers.
class RecordsScreen extends ConsumerStatefulWidget {
  const RecordsScreen({super.key});

  @override
  ConsumerState<RecordsScreen> createState() => _RecordsScreenState();
}

class _RecordsScreenState extends ConsumerState<RecordsScreen> {
  final TextEditingController _searchController = TextEditingController();
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _searchController.text = ref.read(transactionFilterProvider).searchQuery;
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _onSearchChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () {
      if (!mounted) return;
      ref.read(transactionFilterProvider.notifier).setSearchQuery(value);
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.finColors;
    final config = ref.watch(currencyConfigProvider);
    final summaryAsync = ref.watch(monthlySummaryProvider);
    final groupsAsync = ref.watch(monthlyGroupedTransactionsProvider);
    final filter = ref.watch(transactionFilterProvider);
    final cashbookSummary = ref.watch(cashbookSummaryProvider);

    final hasStructuredFilters = filter.accountIds.isNotEmpty ||
        filter.categoryIds.isNotEmpty ||
        filter.types.isNotEmpty ||
        filter.minAmountMinor != null ||
        filter.maxAmountMinor != null;

    return GestureDetector(
      onHorizontalDragEnd: (details) {
        final v = details.primaryVelocity ?? 0;
        if (v > 350) {
          ref.read(selectedMonthProvider.notifier).previousMonth();
        } else if (v < -350) {
          ref.read(selectedMonthProvider.notifier).nextMonth();
        }
      },
      child: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const MonthSwitcherBar(),
                  const SizedBox(height: 12),

                  // Tri-Metric Summary Header Strip
                  summaryAsync.when(
                    data: (summary) => _SummaryHeaderStrip(
                      summary: summary,
                      config: config,
                    ),
                    loading: () => _SummaryHeaderStrip(
                      summary: const MonthlySummary(
                        incomeMinor: 0,
                        expenseMinor: 0,
                      ),
                      config: config,
                    ),
                    error: (_, _) => const SizedBox.shrink(),
                  ),
                  const SizedBox(height: 10),

                  // Cashbook Quick Access Bento Card on Main Screen
                  _CashbookOverviewCard(
                    summary: cashbookSummary,
                    config: config,
                    onTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const CashbookScreen(),
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 12),

                  // Debounced Search Bar + Filter Button
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _searchController,
                          onChanged: _onSearchChanged,
                          decoration: InputDecoration(
                            hintText: 'Search notes, categories, amounts...',
                            prefixIcon: Icon(
                              LucideIcons.search,
                              size: 18,
                              color: colors.textSecondary,
                            ),
                            suffixIcon: _searchController.text.isNotEmpty
                                ? IconButton(
                                    onPressed: () {
                                      _searchController.clear();
                                      ref
                                          .read(transactionFilterProvider
                                              .notifier)
                                          .setSearchQuery('');
                                      setState(() {});
                                    },
                                    icon: Icon(
                                      LucideIcons.x,
                                      size: 16,
                                      color: colors.textSecondary,
                                    ),
                                  )
                                : null,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      BentoCard(
                        padding: const EdgeInsets.all(13),
                        borderRadius: 12,
                        onTap: () {
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const SpreadsheetViewScreen(),
                            ),
                          );
                        },
                        child: Icon(
                          LucideIcons.table2,
                          size: 20,
                          color: colors.textPrimary,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Badge(
                        isLabelVisible: hasStructuredFilters,
                        backgroundColor: colors.brandPrimary,
                        child: BentoCard(
                          padding: const EdgeInsets.all(13),
                          borderRadius: 12,
                          borderColor: hasStructuredFilters
                              ? colors.brandPrimary
                              : colors.strokeSubtle,
                          onTap: () => showRecordsFilterSheet(context),
                          child: Icon(
                            LucideIcons.slidersHorizontal,
                            size: 20,
                            color: hasStructuredFilters
                                ? colors.brandPrimary
                                : colors.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (filter.isActive) ...[
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Filtered view active',
                          style: Theme.of(context)
                              .textTheme
                              .bodySmall
                              ?.copyWith(color: colors.brandPrimary),
                        ),
                        TextButton(
                          onPressed: () {
                            _searchController.clear();
                            ref
                                .read(transactionFilterProvider.notifier)
                                .clearAll();
                          },
                          child: const Text('Clear all'),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 12),
                ],
              ),
            ),
          ),

          // Virtualized Daily Grouped Sliver Feed
          ...groupsAsync.when(
            data: (groups) {
              if (groups.isEmpty) {
                return [
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
                    sliver: SliverToBoxAdapter(
                      child: BentoCard(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 24,
                          vertical: 36,
                        ),
                        child: Column(
                          children: [
                            CategoryBadge(
                              iconKey: 'util_search',
                              baseColor: colors.brandPrimary,
                              size: 56,
                              iconSize: 26,
                            ),
                            const SizedBox(height: 16),
                            Text(
                              filter.isActive
                                  ? 'No matching records'
                                  : 'No transactions this month',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            const SizedBox(height: 6),
                            Text(
                              filter.isActive
                                  ? 'Try adjusting your search query or filters.'
                                  : 'Tap the + button below to record an expense, income, or transfer.',
                              textAlign: TextAlign.center,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                            if (!filter.isActive) ...[
                              const SizedBox(height: 18),
                              FilledButton.icon(
                                onPressed: () =>
                                    showTransactionModalSheet(context),
                                icon: const Icon(LucideIcons.plus, size: 18),
                                label: const Text('Add Transaction'),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ];
              }

              return [
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 100),
                  sliver: SliverList.builder(
                    itemCount: groups.length,
                    itemBuilder: (context, index) {
                      final group = groups[index];
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 14),
                        child: _DailyGroupCard(group: group, config: config),
                      );
                    },
                  ),
                ),
              ];
            },
            loading: () => [
              const SliverFillRemaining(
                hasScrollBody: false,
                child: Center(child: CircularProgressIndicator()),
              ),
            ],
            error: (err, _) => [
              SliverPadding(
                padding: const EdgeInsets.all(16),
                sliver: SliverToBoxAdapter(
                  child: BentoCard(
                    child: Text('Unable to load records: $err'),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SummaryHeaderStrip extends StatelessWidget {
  final MonthlySummary summary;
  final CurrencyConfig config;

  const _SummaryHeaderStrip({
    required this.summary,
    required this.config,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.finColors;
    final net = summary.netBalanceMinor;
    final netColor =
        net >= 0 ? colors.semanticIncome : colors.semanticExpense;

    return BentoCard(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
      child: Row(
        children: [
          Expanded(
            child: _MetricColumn(
              label: 'EXPENSE',
              value: CurrencyFormatter.format(
                summary.expenseMinor,
                config: config,
              ),
              valueColor: colors.semanticExpense,
            ),
          ),
          Container(width: 1, height: 34, color: colors.strokeSubtle),
          Expanded(
            child: _MetricColumn(
              label: 'INCOME',
              value: CurrencyFormatter.format(
                summary.incomeMinor,
                config: config,
              ),
              valueColor: colors.semanticIncome,
            ),
          ),
          Container(width: 1, height: 34, color: colors.strokeSubtle),
          Expanded(
            child: _MetricColumn(
              label: 'BALANCE',
              value: CurrencyFormatter.formatSignedDelta(
                net,
                config: config,
              ),
              valueColor: netColor,
            ),
          ),
        ],
      ),
    );
  }
}

class _MetricColumn extends StatelessWidget {
  final String label;
  final String value;
  final Color valueColor;

  const _MetricColumn({
    required this.label,
    required this.value,
    required this.valueColor,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: Theme.of(context).textTheme.labelSmall,
        ),
        const SizedBox(height: 4),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            value,
            style: AppTheme.tabularCurrency(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: valueColor,
            ),
          ),
        ),
      ],
    );
  }
}

class _DailyGroupCard extends StatelessWidget {
  final DailyTransactionGroup group;
  final CurrencyConfig config;

  const _DailyGroupCard({
    required this.group,
    required this.config,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.finColors;
    final netColor = group.netMinor > 0
        ? colors.semanticIncome
        : group.netMinor < 0
            ? colors.semanticExpense
            : colors.textSecondary;

    return BentoCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: colors.surfaceCardSubtle,
              border: Border(
                bottom: BorderSide(color: colors.strokeSubtle),
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  DateFormatters.dayHeader(group.date),
                  style: Theme.of(context).textTheme.labelLarge,
                ),
                Text(
                  CurrencyFormatter.formatSignedDelta(
                    group.netMinor,
                    config: config,
                  ),
                  style: AppTheme.tabularCurrency(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: netColor,
                  ),
                ),
              ],
            ),
          ),
          for (var i = 0; i < group.items.length; i++) ...[
            if (i > 0)
              Divider(
                height: 1,
                indent: 68,
                color: colors.strokeSubtle,
              ),
            _TransactionRow(
              item: group.items[i],
              config: config,
            ),
          ],
        ],
      ),
    );
  }
}

class _TransactionRow extends StatelessWidget {
  final TransactionWithDetails item;
  final CurrencyConfig config;

  const _TransactionRow({
    required this.item,
    required this.config,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.finColors;
    final tx = item.transaction;
    final isTransfer = tx.type == 'transfer';
    final isIncome = tx.type == 'income';

    final iconKey = isTransfer
        ? 'util_transfer'
        : (item.category?.iconKey ?? 'cat_shopping');

    final badgeColor = isTransfer
        ? colors.semanticTransfer
        : Color(item.category?.colorValue ?? colors.textSecondary.toARGB32());

    final title = isTransfer
        ? '${item.account.name} → ${item.destinationAccount?.name ?? 'Account'}'
        : (tx.note.isNotEmpty
            ? tx.note
            : (item.category?.name ?? 'Uncategorized'));

    final subtitle = isTransfer
        ? (tx.note.isNotEmpty ? tx.note : 'Transfer')
        : '${item.category?.name ?? 'Uncategorized'} • ${item.account.name}';

    final amountColor = isTransfer
        ? colors.semanticTransfer
        : isIncome
            ? colors.semanticIncome
            : colors.semanticExpense;

    final formattedAmount = isTransfer
        ? CurrencyFormatter.format(tx.amountMinor, config: config)
        : CurrencyFormatter.formatSignedDelta(
            isIncome ? tx.amountMinor : -tx.amountMinor,
            config: config,
          );

    return InkWell(
      onTap: () => showTransactionModalSheet(context, initial: item),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            CategoryBadge(
              iconKey: iconKey,
              baseColor: badgeColor,
              size: 42,
              iconSize: 20,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Text(
              formattedAmount,
              style: AppTheme.tabularCurrency(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: amountColor,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CashbookOverviewCard extends StatelessWidget {
  final CashbookSummary summary;
  final CurrencyConfig config;
  final VoidCallback onTap;

  const _CashbookOverviewCard({
    required this.summary,
    required this.config,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.finColors;
    final hasActive = summary.activeCount > 0;

    return BentoCard(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          CategoryBadge(
            iconKey: 'util_cashbook',
            baseColor: colors.brandPrimary,
            size: 38,
            iconSize: 18,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      'Cashbook',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: colors.textPrimary,
                      ),
                    ),
                    if (hasActive) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 1.5,
                        ),
                        decoration: BoxDecoration(
                          color: colors.brandPrimary.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          '${summary.activeCount} active',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: colors.brandPrimary,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  hasActive
                      ? 'Get ${CurrencyFormatter.format(summary.toReceiveMinor, config: config)} • Pay ${CurrencyFormatter.format(summary.toPayMinor, config: config)}'
                      : 'Track money lent or borrowed & partial installments',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: colors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Icon(
            LucideIcons.chevronRight,
            size: 18,
            color: colors.textSecondary,
          ),
        ],
      ),
    );
  }
}
