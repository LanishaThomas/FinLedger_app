import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/presentation/widgets/bento_card.dart';
import '../../core/presentation/widgets/category_badge.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/currency_formatter.dart';
import '../../core/utils/date_formatters.dart';
import '../../data/local/finance_dao.dart';
import '../../data/repository/ledger_providers.dart';
import 'savings_form_sheet.dart';
import 'today_saved_sheet.dart';

/// Savings Goals, Daily "Saved Today" Transfer Workflow, Saving Plan Generator,
/// and Savings Analysis screen.
class SavingsScreen extends ConsumerStatefulWidget {
  const SavingsScreen({super.key});

  @override
  ConsumerState<SavingsScreen> createState() => _SavingsScreenState();
}

class _SavingsScreenState extends ConsumerState<SavingsScreen> {
  bool? _notificationsEnabled;

  @override
  void initState() {
    super.initState();
    _checkPermission();
  }

  Future<void> _checkPermission() async {
    final service = ref.read(billNotificationServiceProvider);
    var enabled = await service.areNotificationsEnabled();
    if (!enabled) {
      enabled = await service.requestNotificationPermission();
    }
    if (mounted) setState(() => _notificationsEnabled = enabled);
  }

  Future<void> _allowNotifications() async {
    final granted = await ref
        .read(billNotificationServiceProvider)
        .requestNotificationPermission();
    if (mounted) {
      setState(() => _notificationsEnabled = granted);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            granted
                ? 'Daily savings notifications enabled.'
                : 'Enable notifications in Android Settings to get daily alerts.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.finColors;
    final config = ref.watch(currencyConfigProvider);
    final goalsAsync = ref.watch(savingsGoalsProvider);
    final analyticsAsync = ref.watch(savingsAnalyticsProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Savings & Goals'),
        actions: [
          if (_notificationsEnabled == true)
            IconButton(
              tooltip: 'Send test savings notification',
              onPressed: () {
                final goals = goalsAsync.valueOrNull ?? const [];
                if (goals.isEmpty) {
                  ref
                      .read(billNotificationServiceProvider)
                      .showTestNotification(config);
                } else {
                  ref
                      .read(billNotificationServiceProvider)
                      .showTestSavingsNotification(goals.first.goal, config);
                }
              },
              icon: Icon(
                LucideIcons.bellRing,
                size: 20,
                color: colors.semanticIncome,
              ),
            ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => showSavingsFormSheet(context),
        backgroundColor: colors.semanticIncome,
        foregroundColor: Colors.white,
        icon: const Icon(LucideIcons.plus, size: 18),
        label: const Text('New Goal'),
      ),
      body: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
            sliver: SliverList(
              delegate: SliverChildListDelegate([
                if (_notificationsEnabled == false) ...[
                  BentoCard(
                    backgroundColor:
                        colors.semanticWarning.withValues(alpha: 0.12),
                    borderColor: colors.semanticWarning.withValues(alpha: 0.4),
                    child: Row(
                      children: [
                        CategoryBadge(
                          iconKey: 'util_bell',
                          baseColor: colors.semanticWarning,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Enable Savings Notifications',
                                style: Theme.of(context).textTheme.titleSmall,
                              ),
                              Text(
                                'Get daily alerts with a one-tap "Saved Today" transfer prompt.',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(
                          onPressed: _allowNotifications,
                          style: FilledButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            minimumSize: Size.zero,
                          ),
                          child: const Text('Allow'),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                ],

                // Savings Analysis Card
                analyticsAsync.when(
                  data: (summary) => _SavingsAnalyticsCard(
                    summary: summary,
                    config: config,
                  ),
                  loading: () => const SizedBox.shrink(),
                  error: (_, _) => const SizedBox.shrink(),
                ),
                const SizedBox(height: 14),

                Text(
                  'Savings Goals & Plans',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 10),

                ...goalsAsync.when(
                  data: (goals) {
                    if (goals.isEmpty) {
                      return [
                        BentoCard(
                          padding: const EdgeInsets.all(26),
                          child: Column(
                            children: [
                              CategoryBadge(
                                iconKey: 'util_savings',
                                baseColor: colors.semanticIncome,
                                size: 54,
                                iconSize: 24,
                              ),
                              const SizedBox(height: 14),
                              Text(
                                'No savings goals yet',
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'Set a saving target, deadline, and default daily amount to get a step-by-step saving plan and daily notifications.',
                                textAlign: TextAlign.center,
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                      ];
                    }

                    return [
                      for (final item in goals) ...[
                        _SavingsGoalCard(
                          item: item,
                          config: config,
                          onTap: () =>
                              showSavingsFormSheet(context, existing: item),
                          onSavedToday: () =>
                              showTodaySavedSheet(context, item),
                        ),
                        const SizedBox(height: 12),
                      ],
                    ];
                  },
                  loading: () => const [
                    Padding(
                      padding: EdgeInsets.all(32),
                      child: Center(child: CircularProgressIndicator()),
                    ),
                  ],
                  error: (err, _) => [
                    BentoCard(child: Text('Error loading savings: $err')),
                  ],
                ),
              ]),
            ),
          ),
        ],
      ),
    );
  }
}

class _SavingsAnalyticsCard extends StatelessWidget {
  final SavingsAnalyticsSummary summary;
  final CurrencyConfig config;

  const _SavingsAnalyticsCard({
    required this.summary,
    required this.config,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.finColors;
    var maxSaved = 0;
    for (final p in summary.trailingSixMonths) {
      maxSaved = math.max(maxSaved, p.savedMinor);
    }
    final maxY = maxSaved > 0 ? (maxSaved / 100.0) * 1.2 : 100.0;

    return BentoCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'SAVINGS ANALYSIS',
                style: Theme.of(context)
                    .textTheme
                    .labelSmall
                    ?.copyWith(color: colors.semanticIncome),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: colors.semanticIncome.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '${summary.savingsRatePercent.toStringAsFixed(1)}% Income Saved',
                  style: AppTheme.tabularCurrency(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: colors.semanticIncome,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'This Month Saved',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    Text(
                      CurrencyFormatter.format(
                        summary.monthlySavedMinor,
                        config: config,
                      ),
                      style: AppTheme.tabularCurrency(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        color: colors.semanticIncome,
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Savings Accounts',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    Text(
                      CurrencyFormatter.format(
                        summary.totalSavingsAccountsBalanceMinor,
                        config: config,
                      ),
                      style: AppTheme.tabularCurrency(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: colors.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    'Active Days',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  Text(
                    '${summary.daysSavedThisMonth}d',
                    style: AppTheme.tabularCurrency(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: colors.brandPrimary,
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 130,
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
                  leftTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      getTitlesWidget: (value, meta) {
                        final idx = value.toInt();
                        if (idx < 0 ||
                            idx >= summary.trailingSixMonths.length) {
                          return const SizedBox.shrink();
                        }
                        final pt = summary.trailingSixMonths[idx];
                        return SideTitleWidget(
                          axisSide: meta.axisSide,
                          child: Text(
                            DateFormatters.shortMonth(pt.year, pt.month),
                            style: Theme.of(context).textTheme.labelSmall,
                          ),
                        );
                      },
                    ),
                  ),
                ),
                barGroups: [
                  for (var i = 0; i < summary.trailingSixMonths.length; i++)
                    BarChartGroupData(
                      x: i,
                      barRods: [
                        BarChartRodData(
                          toY: summary.trailingSixMonths[i].savedMinor / 100.0,
                          color: colors.semanticIncome,
                          width: 14,
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(4),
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
}

class _SavingsGoalCard extends StatefulWidget {
  final SavingsGoalWithProgress item;
  final CurrencyConfig config;
  final VoidCallback onTap;
  final VoidCallback onSavedToday;

  const _SavingsGoalCard({
    required this.item,
    required this.config,
    required this.onTap,
    required this.onSavedToday,
  });

  @override
  State<_SavingsGoalCard> createState() => _SavingsGoalCardState();
}

class _SavingsGoalCardState extends State<_SavingsGoalCard> {
  bool _showPlan = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.finColors;
    final goal = widget.item.goal;
    final config = widget.config;
    final goalColor = Color(goal.colorValue);

    final plan = SavingsPlanCalculator.build(
      targetAmountMinor: goal.targetAmountMinor,
      savedAmountMinor: widget.item.savedMinor,
      defaultDailyAmountMinor: goal.defaultDailyAmountMinor,
      targetDate: goal.targetDate,
    );

    final pct = (widget.item.progressRatio * 100).toStringAsFixed(0);

    return BentoCard(
      onTap: widget.onTap,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              CategoryBadge(
                iconKey: goal.iconKey,
                baseColor: goalColor,
                size: 44,
                iconSize: 21,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      goal.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${widget.item.fromAccount.name} → ${widget.item.toAccount.name}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    CurrencyFormatter.format(
                      widget.item.savedMinor,
                      config: config,
                    ),
                    style: AppTheme.tabularCurrency(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: goalColor,
                    ),
                  ),
                  Text(
                    'of ${CurrencyFormatter.format(goal.targetAmountMinor, config: config)}',
                    style: AppTheme.tabularCurrency(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: colors.textSecondary,
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: widget.item.progressRatio,
                    minHeight: 8,
                    backgroundColor: colors.surfaceCardSubtle,
                    valueColor: AlwaysStoppedAnimation<Color>(goalColor),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Text(
                '$pct%',
                style: AppTheme.tabularCurrency(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: goalColor,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Today Saved CTA + Saving Plan Expander
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: widget.onSavedToday,
                  style: FilledButton.styleFrom(
                    backgroundColor: widget.item.savedToday
                        ? colors.brandPrimary
                        : colors.semanticIncome,
                    padding: const EdgeInsets.symmetric(vertical: 10),
                  ),
                  icon: Icon(
                    widget.item.savedToday
                        ? LucideIcons.circleCheck
                        : LucideIcons.piggyBank,
                    size: 17,
                  ),
                  label: Text(
                    widget.item.savedToday
                        ? 'Saved Today (Add More)'
                        : 'Saved Today • ${CurrencyFormatter.format(goal.defaultDailyAmountMinor, config: config)}',
                  ),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: () => setState(() => _showPlan = !_showPlan),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  side: BorderSide(color: colors.strokeSubtle),
                ),
                icon: Icon(
                  _showPlan ? LucideIcons.chevronUp : LucideIcons.sparkles,
                  size: 15,
                ),
                label: const Text('Plan'),
              ),
            ],
          ),

          if (_showPlan) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colors.surfaceCardSubtle,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: colors.strokeSubtle),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        goal.targetDate != null
                            ? 'Deadline: ${DateFormatters.shortDate(goal.targetDate!)} (${plan.daysRemaining}d left)'
                            : 'No deadline set',
                        style: Theme.of(context).textTheme.labelMedium,
                      ),
                      Text(
                        plan.isOnTrack ? 'On Track' : 'Behind Pace',
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                              color: plan.isOnTrack
                                  ? colors.semanticIncome
                                  : colors.semanticWarning,
                            ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Daily needed: ${CurrencyFormatter.format(plan.requiredDailyMinor, config: config)}\n'
                    'Weekly needed: ${CurrencyFormatter.format(plan.requiredWeeklyMinor, config: config)}\n'
                    'Monthly needed: ${CurrencyFormatter.format(plan.requiredMonthlyMinor, config: config)}',
                    style: AppTheme.tabularCurrency(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: colors.textPrimary,
                      height: 1.5,
                    ),
                  ),
                  if (plan.projectedCompletionDate != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      'At ${CurrencyFormatter.format(goal.defaultDailyAmountMinor, config: config)}/day, '
                      'goal finishes around ${DateFormatters.shortDate(plan.projectedCompletionDate!)}.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                  if (plan.milestones.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        for (final m in plan.milestones)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: colors.surfaceCard,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: colors.strokeSubtle),
                            ),
                            child: Text(
                              '${m.percent}% (${DateFormatters.shortDate(m.date)})',
                              style: Theme.of(context).textTheme.labelSmall,
                            ),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
