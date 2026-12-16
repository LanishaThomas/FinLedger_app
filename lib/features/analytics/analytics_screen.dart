import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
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
import '../budgeting/savings_screen.dart';

/// Visual Analytics & Insights screen (`FR-05`) featuring Monthly/Yearly
/// toggle, Download action matching the active period, interactive `fl_chart`
/// Donut Chart, ranked category bars, and cashflow velocity bar chart.
class AnalyticsScreen extends ConsumerStatefulWidget {
  const AnalyticsScreen({super.key});

  @override
  ConsumerState<AnalyticsScreen> createState() => _AnalyticsScreenState();
}

class _AnalyticsScreenState extends ConsumerState<AnalyticsScreen> {
  String _selectedType = 'expense'; // 'expense' or 'income'
  bool _isYearly = false;
  int _touchedIndex = -1;
  bool _exporting = false;

  Future<void> _showDownloadOptions() async {
    final selected = ref.read(selectedMonthProvider);
    final config = ref.read(currencyConfigProvider);
    final portability = ref.read(dataPortabilityServiceProvider);
    final periodTitle = _isYearly
        ? 'Full Year ${selected.year}'
        : DateFormatters.monthYear(selected.year, selected.month);

    final format = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      builder: (ctx) {
        final colors = ctx.finColors;
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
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
              const SizedBox(height: 16),
              Text(
                'Download ${_isYearly ? 'Yearly' : 'Monthly'} Report',
                style: Theme.of(ctx).textTheme.titleLarge,
              ),
              const SizedBox(height: 4),
              Text(
                periodTitle,
                style: Theme.of(ctx).textTheme.bodySmall,
              ),
              const SizedBox(height: 16),
              BentoCard(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    ListTile(
                      leading: CategoryBadge(
                        iconKey: 'cat_education',
                        baseColor: colors.brandPrimary,
                      ),
                      title: const Text('PDF Financial Statement'),
                      subtitle: Text('Summary, breakdown & ledger ($periodTitle)'),
                      trailing: const Icon(LucideIcons.chevronRight, size: 18),
                      onTap: () => Navigator.of(ctx).pop('pdf'),
                    ),
                    Divider(height: 1, indent: 68, color: colors.strokeSubtle),
                    ListTile(
                      leading: CategoryBadge(
                        iconKey: 'cat_investment',
                        baseColor: colors.semanticIncome,
                      ),
                      title: const Text('CSV Spreadsheet (Excel)'),
                      subtitle: Text('RFC 4180 transactions export ($periodTitle)'),
                      trailing: const Icon(LucideIcons.chevronRight, size: 18),
                      onTap: () => Navigator.of(ctx).pop('csv'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );

    if (format == null || !mounted) return;
    setState(() => _exporting = true);
    try {
      if (format == 'pdf') {
        if (_isYearly) {
          await portability.presentYearlyPdfStatement(
            year: selected.year,
            config: config,
          );
        } else {
          await portability.presentMonthlyPdfStatement(
            year: selected.year,
            month: selected.month,
            config: config,
          );
        }
      } else if (format == 'csv') {
        final saved = _isYearly
            ? await portability.exportYearlyCsv(
                year: selected.year,
                config: config,
              )
            : await portability.exportMonthlyCsv(
                year: selected.year,
                month: selected.month,
                config: config,
              );
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                saved
                    ? '${_isYearly ? 'Yearly' : 'Monthly'} CSV exported.'
                    : 'Export cancelled.',
              ),
            ),
          );
        }
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.finColors;
    final config = ref.watch(currencyConfigProvider);
    final selected = ref.watch(selectedMonthProvider);

    final breakdownAsync = _isYearly
        ? ref.watch(yearlyCategoryBreakdownProvider(_selectedType))
        : ref.watch(categoryBreakdownProvider(_selectedType));

    final cashflowAsync = _isYearly
        ? ref.watch(yearlyCashflowProvider)
        : ref.watch(trailingCashflowProvider);
    final savingsAsync = ref.watch(savingsAnalyticsProvider);

    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
          sliver: SliverList(
            delegate: SliverChildListDelegate([
              // Period Mode Toggle (Monthly / Yearly) + Download Button
              Row(
                children: [
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: colors.surfaceCard,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: colors.strokeSubtle),
                      ),
                      child: Row(
                        children: [
                          for (final opt in [
                            (false, 'Monthly'),
                            (true, 'Yearly'),
                          ])
                            Expanded(
                              child: GestureDetector(
                                onTap: () => setState(() {
                                  _isYearly = opt.$1;
                                  _touchedIndex = -1;
                                }),
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 160),
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 9),
                                  decoration: BoxDecoration(
                                    color: _isYearly == opt.$1
                                        ? colors.brandPrimary
                                            .withValues(alpha: 0.14)
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Center(
                                    child: Text(
                                      opt.$2,
                                      style: Theme.of(context)
                                          .textTheme
                                          .labelLarge
                                          ?.copyWith(
                                            color: _isYearly == opt.$1
                                                ? colors.brandPrimary
                                                : colors.textSecondary,
                                          ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  BentoCard(
                    onTap: _exporting ? null : _showDownloadOptions,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 11,
                    ),
                    borderRadius: 14,
                    borderColor: colors.brandPrimary.withValues(alpha: 0.35),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_exporting)
                          const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        else
                          Icon(
                            LucideIcons.download,
                            size: 17,
                            color: colors.brandPrimary,
                          ),
                        const SizedBox(width: 6),
                        Text(
                          'Download',
                          style:
                              Theme.of(context).textTheme.labelLarge?.copyWith(
                                    color: colors.brandPrimary,
                                  ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),

              // Month Switcher or Year Switcher
              if (_isYearly)
                _YearSwitcherBar(
                  year: selected.year,
                  onPrevious: () => ref
                      .read(selectedMonthProvider.notifier)
                      .setMonth(selected.year - 1, selected.month),
                  onNext: () => ref
                      .read(selectedMonthProvider.notifier)
                      .setMonth(selected.year + 1, selected.month),
                )
              else
                const MonthSwitcherBar(),
              const SizedBox(height: 12),

              // Expense / Income Toggle
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: colors.surfaceCard,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: colors.strokeSubtle),
                ),
                child: Row(
                  children: [
                    for (final opt in [
                      ('expense', 'Expenses', colors.semanticExpense),
                      ('income', 'Income', colors.semanticIncome),
                    ])
                      Expanded(
                        child: GestureDetector(
                          onTap: () => setState(() {
                            _selectedType = opt.$1;
                            _touchedIndex = -1;
                          }),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 160),
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            decoration: BoxDecoration(
                              color: _selectedType == opt.$1
                                  ? opt.$3.withValues(alpha: 0.14)
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Center(
                              child: Text(
                                opt.$2,
                                style: Theme.of(context)
                                    .textTheme
                                    .labelLarge
                                    ?.copyWith(
                                      color: _selectedType == opt.$1
                                          ? opt.$3
                                          : colors.textSecondary,
                                    ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // Interactive Donut Chart + Ranked Breakdown
              breakdownAsync.when(
                data: (items) {
                  if (items.isEmpty) {
                    return BentoCard(
                      padding: const EdgeInsets.all(28),
                      child: Column(
                        children: [
                          CategoryBadge(
                            iconKey: 'cat_investment',
                            baseColor: colors.brandPrimary,
                            size: 52,
                            iconSize: 24,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            'No $_selectedType data for this ${_isYearly ? 'year' : 'month'}',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Record transactions to unlock visual breakdowns.',
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    );
                  }

                  final slices = _buildDonutSlices(items, colors);
                  var totalMinor = 0;
                  for (final item in items) {
                    totalMinor += item.totalMinor;
                  }

                  final validTouched =
                      _touchedIndex >= 0 && _touchedIndex < slices.length
                          ? slices[_touchedIndex]
                          : null;

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      BentoCard(
                        padding: const EdgeInsets.all(18),
                        child: Column(
                          children: [
                            SizedBox(
                              height: 230,
                              child: Stack(
                                alignment: Alignment.center,
                                children: [
                                  PieChart(
                                    PieChartData(
                                      pieTouchData: PieTouchData(
                                        touchCallback: (event, response) {
                                          if (!event
                                                  .isInterestedForInteractions ||
                                              response == null ||
                                              response.touchedSection == null) {
                                            return;
                                          }
                                          final idx = response.touchedSection!
                                              .touchedSectionIndex;
                                          setState(() {
                                            _touchedIndex =
                                                _touchedIndex == idx ? -1 : idx;
                                          });
                                        },
                                      ),
                                      borderData: FlBorderData(show: false),
                                      sectionsSpace: 2.5,
                                      centerSpaceRadius: 62,
                                      sections: [
                                        for (var i = 0; i < slices.length; i++)
                                          PieChartSectionData(
                                            value:
                                                slices[i].totalMinor.toDouble(),
                                            color: slices[i].color,
                                            radius: _touchedIndex == i ? 46 : 38,
                                            showTitle: false,
                                          ),
                                      ],
                                    ),
                                  ),
                                  SizedBox(
                                    width: 112,
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          validTouched?.label ??
                                              (_selectedType == 'expense'
                                                  ? 'Total Spend'
                                                  : 'Total Income'),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          textAlign: TextAlign.center,
                                          style: Theme.of(context)
                                              .textTheme
                                              .labelSmall,
                                        ),
                                        const SizedBox(height: 2),
                                        FittedBox(
                                          fit: BoxFit.scaleDown,
                                          child: Text(
                                            CurrencyFormatter.format(
                                              validTouched?.totalMinor ??
                                                  totalMinor,
                                              config: config,
                                            ),
                                            style: AppTheme.tabularCurrency(
                                              fontSize: 17,
                                              fontWeight: FontWeight.w700,
                                              color: colors.textPrimary,
                                            ),
                                          ),
                                        ),
                                        if (validTouched != null) ...[
                                          const SizedBox(height: 2),
                                          Text(
                                            '${validTouched.percentage.toStringAsFixed(1)}%',
                                            style: AppTheme.tabularCurrency(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w600,
                                              color: validTouched.color,
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 12,
                              runSpacing: 6,
                              alignment: WrapAlignment.center,
                              children: [
                                for (var i = 0; i < slices.length; i++)
                                  GestureDetector(
                                    onTap: () => setState(() {
                                      _touchedIndex =
                                          _touchedIndex == i ? -1 : i;
                                    }),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Container(
                                          width: 10,
                                          height: 10,
                                          decoration: BoxDecoration(
                                            color: slices[i].color,
                                            shape: BoxShape.circle,
                                          ),
                                        ),
                                        const SizedBox(width: 5),
                                        Text(
                                          '${slices[i].label} '
                                          '(${slices[i].percentage.toStringAsFixed(1)}%)',
                                          style: Theme.of(context)
                                              .textTheme
                                              .bodySmall,
                                        ),
                                      ],
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),

                      // Ranked Category Breakdown List
                      BentoCard(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Category Breakdown',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            const SizedBox(height: 14),
                            for (var i = 0; i < items.length; i++) ...[
                              if (i > 0) const SizedBox(height: 14),
                              _RankedCategoryBarRow(
                                item: items[i],
                                config: config,
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  );
                },
                loading: () => const Padding(
                  padding: EdgeInsets.all(32),
                  child: Center(child: CircularProgressIndicator()),
                ),
                error: (err, _) => BentoCard(child: Text('Error: $err')),
              ),

              const SizedBox(height: 14),

              // 6-Month or 12-Month Cashflow Velocity Bar Chart
              cashflowAsync.when(
                data: (points) => _CashflowVelocityCard(
                  title: _isYearly
                      ? '${selected.year} Cashflow (Jan–Dec)'
                      : '6-Month Cashflow',
                  points: points,
                  config: config,
                  compactBars: _isYearly,
                ),
                loading: () => const SizedBox.shrink(),
                error: (_, _) => const SizedBox.shrink(),
              ),
              const SizedBox(height: 14),

              // Savings Analysis Summary Card
              savingsAsync.when(
                data: (s) => BentoCard(
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const SavingsScreen(),
                      ),
                    );
                  },
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              CategoryBadge(
                                iconKey: 'util_savings',
                                baseColor: colors.semanticIncome,
                                size: 36,
                                iconSize: 18,
                              ),
                              const SizedBox(width: 10),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Savings Analysis',
                                    style:
                                        Theme.of(context).textTheme.titleSmall,
                                  ),
                                  Text(
                                    '${s.savingsRatePercent.toStringAsFixed(1)}% of income saved • ${s.daysSavedThisMonth} active days',
                                    style:
                                        Theme.of(context).textTheme.bodySmall,
                                  ),
                                ],
                              ),
                            ],
                          ),
                          Icon(
                            LucideIcons.chevronRight,
                            size: 18,
                            color: colors.textSecondary,
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Saved This Month',
                                style: Theme.of(context).textTheme.labelSmall,
                              ),
                              Text(
                                CurrencyFormatter.format(
                                  s.monthlySavedMinor,
                                  config: config,
                                ),
                                style: AppTheme.tabularCurrency(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                  color: colors.semanticIncome,
                                ),
                              ),
                            ],
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                'Total Savings Balance',
                                style: Theme.of(context).textTheme.labelSmall,
                              ),
                              Text(
                                CurrencyFormatter.format(
                                  s.totalSavingsAccountsBalanceMinor,
                                  config: config,
                                ),
                                style: AppTheme.tabularCurrency(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                  color: colors.textPrimary,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                loading: () => const SizedBox.shrink(),
                error: (_, _) => const SizedBox.shrink(),
              ),
            ]),
          ),
        ),
      ],
    );
  }

  /// Consolidates slices under 2% into a single "Other" slice (SRS FR-05).
  List<_DonutSlice> _buildDonutSlices(
    List<CategorySpendBreakdown> items,
    FinLedgerColors colors,
  ) {
    final slices = <_DonutSlice>[];
    var otherMinor = 0;
    var otherPct = 0.0;

    for (final item in items) {
      if (item.percentage < 2.0 && items.length > 1) {
        otherMinor += item.totalMinor;
        otherPct += item.percentage;
      } else {
        slices.add(
          _DonutSlice(
            label: item.category?.name ?? 'Uncategorized',
            totalMinor: item.totalMinor,
            percentage: item.percentage,
            color: Color(
              item.category?.colorValue ?? colors.brandPrimary.toARGB32(),
            ),
          ),
        );
      }
    }

    if (otherMinor > 0) {
      slices.add(
        _DonutSlice(
          label: 'Other',
          totalMinor: otherMinor,
          percentage: otherPct,
          color: colors.textSecondary,
        ),
      );
    }
    return slices;
  }
}

class _YearSwitcherBar extends StatelessWidget {
  final int year;
  final VoidCallback onPrevious;
  final VoidCallback onNext;

  const _YearSwitcherBar({
    required this.year,
    required this.onPrevious,
    required this.onNext,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.finColors;
    return BentoCard(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          IconButton(
            tooltip: 'Previous year',
            onPressed: onPrevious,
            icon: Icon(
              LucideIcons.chevronLeft,
              size: 20,
              color: colors.textPrimary,
            ),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                LucideIcons.calendar,
                size: 16,
                color: colors.brandPrimary,
              ),
              const SizedBox(width: 8),
              Text(
                'Year $year',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ],
          ),
          IconButton(
            tooltip: 'Next year',
            onPressed: onNext,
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
}

class _DonutSlice {
  final String label;
  final int totalMinor;
  final double percentage;
  final Color color;

  const _DonutSlice({
    required this.label,
    required this.totalMinor,
    required this.percentage,
    required this.color,
  });
}

class _RankedCategoryBarRow extends StatelessWidget {
  final CategorySpendBreakdown item;
  final CurrencyConfig config;

  const _RankedCategoryBarRow({
    required this.item,
    required this.config,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.finColors;
    final catColor = Color(
      item.category?.colorValue ?? colors.textSecondary.toARGB32(),
    );
    final fraction = (item.percentage / 100.0).clamp(0.0, 1.0);

    return Row(
      children: [
        CategoryBadge(
          iconKey: item.category?.iconKey ?? 'cat_shopping',
          baseColor: catColor,
          size: 38,
          iconSize: 18,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      item.category?.name ?? 'Uncategorized',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    CurrencyFormatter.format(item.totalMinor, config: config),
                    style: AppTheme.tabularCurrency(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: colors.textPrimary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: fraction,
                        minHeight: 6,
                        backgroundColor: colors.surfaceCardSubtle,
                        valueColor: AlwaysStoppedAnimation<Color>(catColor),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  SizedBox(
                    width: 48,
                    child: Text(
                      '${item.percentage.toStringAsFixed(1)}%',
                      textAlign: TextAlign.right,
                      style: AppTheme.tabularCurrency(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: colors.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _CashflowVelocityCard extends StatelessWidget {
  final String title;
  final List<MonthlyCashflowPoint> points;
  final CurrencyConfig config;
  final bool compactBars;

  const _CashflowVelocityCard({
    required this.title,
    required this.points,
    required this.config,
    this.compactBars = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.finColors;
    var maxMinor = 0;
    for (final p in points) {
      maxMinor = math.max(maxMinor, math.max(p.incomeMinor, p.expenseMinor));
    }
    final maxY = maxMinor > 0 ? (maxMinor / 100.0) * 1.18 : 100.0;
    final rodWidth = compactBars ? 5.5 : 10.0;

    return BentoCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              Row(
                children: [
                  _LegendDot(
                    color: colors.semanticIncome,
                    label: 'Income',
                  ),
                  const SizedBox(width: 12),
                  _LegendDot(
                    color: colors.semanticExpense,
                    label: 'Expense',
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 18),
          SizedBox(
            height: 200,
            child: BarChart(
              BarChartData(
                maxY: maxY,
                gridData: FlGridData(
                  show: true,
                  drawVerticalLine: false,
                  getDrawingHorizontalLine: (_) => FlLine(
                    color: colors.strokeSubtle,
                    strokeWidth: 1,
                  ),
                ),
                borderData: FlBorderData(show: false),
                titlesData: FlTitlesData(
                  topTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  rightTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  leftTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 44,
                      getTitlesWidget: (value, meta) {
                        return SideTitleWidget(
                          axisSide: meta.axisSide,
                          child: Text(
                            _compactAxisLabel(value, config.symbol),
                            style: AppTheme.tabularCurrency(
                              fontSize: 10,
                              fontWeight: FontWeight.w500,
                              color: colors.textSecondary,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      getTitlesWidget: (value, meta) {
                        final idx = value.toInt();
                        if (idx < 0 || idx >= points.length) {
                          return const SizedBox.shrink();
                        }
                        final pt = points[idx];
                        final label = compactBars
                            ? DateFormatters.shortMonth(pt.year, pt.month)
                                .substring(0, 1)
                            : DateFormatters.shortMonth(pt.year, pt.month);
                        return SideTitleWidget(
                          axisSide: meta.axisSide,
                          child: Text(
                            label,
                            style: Theme.of(context).textTheme.labelSmall,
                          ),
                        );
                      },
                    ),
                  ),
                ),
                barGroups: [
                  for (var i = 0; i < points.length; i++)
                    BarChartGroupData(
                      x: i,
                      barsSpace: compactBars ? 2 : 4,
                      barRods: [
                        BarChartRodData(
                          toY: points[i].incomeMinor / 100.0,
                          color: colors.semanticIncome,
                          width: rodWidth,
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(3),
                          ),
                        ),
                        BarChartRodData(
                          toY: points[i].expenseMinor / 100.0,
                          color: colors.semanticExpense,
                          width: rodWidth,
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(3),
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _compactAxisLabel(double value, String symbol) {
    if (value >= 1000000) {
      return '$symbol${(value / 1000000).toStringAsFixed(1)}M';
    }
    if (value >= 1000) {
      return '$symbol${(value / 1000).toStringAsFixed(0)}k';
    }
    return '$symbol${value.toStringAsFixed(0)}';
  }
}

class _LegendDot extends StatelessWidget {
  final Color color;
  final String label;

  const _LegendDot({required this.color, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 5),
        Text(label, style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }
}
