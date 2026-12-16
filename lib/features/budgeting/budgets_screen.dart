import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/presentation/widgets/bento_card.dart';
import '../../core/presentation/widgets/category_badge.dart';
import '../../core/presentation/widgets/month_switcher_bar.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/currency_formatter.dart';
import '../../core/utils/date_formatters.dart';
import '../../core/utils/math_evaluator.dart';
import '../../data/local/database.dart';
import '../../data/local/finance_dao.dart';
import '../../data/repository/ledger_providers.dart';
import 'bills_screen.dart';
import 'savings_screen.dart';

/// Monthly Budgeting Engine view (`FR-04`) with animated progress bars,
/// unbudgeted category quick-assign tray, and previous-month limit cloning.
class BudgetsScreen extends ConsumerStatefulWidget {
  const BudgetsScreen({super.key});

  @override
  ConsumerState<BudgetsScreen> createState() => _BudgetsScreenState();
}

class _BudgetsScreenState extends ConsumerState<BudgetsScreen> {
  bool _unbudgetedExpanded = true;

  Future<void> _copyFromPreviousMonth() async {
    final m = ref.read(selectedMonthProvider);
    final dao = ref.read(financeDaoProvider);
    final copied = await dao.copyBudgetsFromPreviousMonth(
      year: m.year,
      month: m.month,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          copied > 0
              ? 'Copied $copied budget limit(s) from previous month.'
              : 'No new limits to copy from previous month.',
        ),
      ),
    );
  }

  Future<void> _showAssignLimitDialog({
    required Category category,
    required CurrencyConfig config,
    Budget? existingBudget,
  }) async {
    final result = await showDialog<({String action, String text})>(
      context: context,
      builder: (_) => _AssignLimitDialog(
        category: category,
        config: config,
        existingBudget: existingBudget,
      ),
    );
    if (result == null) return;

    final dao = ref.read(financeDaoProvider);
    final m = ref.read(selectedMonthProvider);
    final ym = DateFormatters.yearMonthKey(m.year, m.month);

    if (result.action == 'delete' && existingBudget != null) {
      await dao.softDeleteBudget(existingBudget.id);
    } else if (result.action == 'save') {
      final minor = MathEvaluator.tryEvaluateToMinorUnits(
        result.text.trim(),
        decimalPlaces: config.decimalPlaces,
        decimalSeparator: config.decimalSeparator,
      );
      if (minor == null || minor <= 0) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Please enter a limit greater than zero.'),
            ),
          );
        }
      } else {
        await dao.upsertMonthlyBudget(
          categoryId: category.id,
          limitAmountMinor: minor,
          yearMonth: ym,
          existingId: existingBudget?.id,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.finColors;
    final config = ref.watch(currencyConfigProvider);
    final budgetsAsync = ref.watch(monthlyBudgetsProvider);
    final unbudgetedAsync = ref.watch(unbudgetedCategoriesProvider);

    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
          sliver: SliverList(
            delegate: SliverChildListDelegate([
              const MonthSwitcherBar(),
              const SizedBox(height: 12),

              // Subscriptions & Bills Reminder Shortcut
              BentoCard(
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const BillsScreen(),
                    ),
                  );
                },
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    CategoryBadge(
                      iconKey: 'util_bell',
                      baseColor: colors.brandPrimary,
                      size: 38,
                      iconSize: 18,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Subscriptions & Bill Reminders',
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                          Text(
                            'Monthly & yearly recurring bills with alerts',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      LucideIcons.chevronRight,
                      size: 18,
                      color: colors.textSecondary,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),

              // Savings Goals, Daily Alerts & Saving Plans Shortcut
              BentoCard(
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const SavingsScreen(),
                    ),
                  );
                },
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    CategoryBadge(
                      iconKey: 'util_savings',
                      baseColor: colors.semanticIncome,
                      size: 38,
                      iconSize: 18,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Savings Goals & Daily Plan',
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                          Text(
                            'Daily "Saved Today" transfers, targets & analysis',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      LucideIcons.chevronRight,
                      size: 18,
                      color: colors.textSecondary,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // Summary + Clone Utility Row
              budgetsAsync.when(
                data: (items) {
                  var totalLimit = 0;
                  var totalSpent = 0;
                  for (final item in items) {
                    totalLimit += item.budget.limitAmountMinor;
                    totalSpent += item.spentMinor;
                  }
                  final overallRatio = totalLimit > 0
                      ? (totalSpent / totalLimit).clamp(0.0, 1.0)
                      : 0.0;
                  final statusColor = _progressColor(
                    totalLimit > 0 ? (totalSpent / totalLimit) : 0.0,
                    colors,
                  );

                  return BentoCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'MONTHLY BUDGETS',
                                  style: Theme.of(context).textTheme.labelSmall,
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  '${CurrencyFormatter.format(totalSpent, config: config)} '
                                  '/ ${CurrencyFormatter.format(totalLimit, config: config)}',
                                  style: AppTheme.tabularCurrency(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w700,
                                    color: colors.textPrimary,
                                  ),
                                ),
                              ],
                            ),
                            OutlinedButton.icon(
                              onPressed: _copyFromPreviousMonth,
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 8,
                                ),
                                side: BorderSide(color: colors.strokeSubtle),
                              ),
                              icon: const Icon(LucideIcons.copy, size: 15),
                              label: const Text('Copy Prev'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        _AnimatedBudgetBar(
                          ratio: overallRatio,
                          color: statusColor,
                          trackColor: colors.surfaceCardSubtle,
                        ),
                      ],
                    ),
                  );
                },
                loading: () => const SizedBox.shrink(),
                error: (_, _) => const SizedBox.shrink(),
              ),
              const SizedBox(height: 14),

              // Active Budgeted Category Cards
              ...budgetsAsync.when(
                data: (items) {
                  if (items.isEmpty) {
                    return [
                      BentoCard(
                        padding: const EdgeInsets.all(22),
                        child: Column(
                          children: [
                            CategoryBadge(
                              iconKey: 'cat_utilities',
                              baseColor: colors.brandPrimary,
                              size: 48,
                              iconSize: 22,
                            ),
                            const SizedBox(height: 12),
                            Text(
                              'No budgets set for this month',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Assign limits from the unbudgeted categories tray below, or copy limits from last month.',
                              textAlign: TextAlign.center,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                    ];
                  }

                  return items
                      .map(
                        (item) => Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: _BudgetProgressCard(
                            item: item,
                            config: config,
                            statusColor: _progressColor(item.ratio, colors),
                            onTap: () => _showAssignLimitDialog(
                              category: item.category,
                              config: config,
                              existingBudget: item.budget,
                            ),
                          ),
                        ),
                      )
                      .toList(growable: false);
                },
                loading: () => [
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                ],
                error: (err, _) => [
                  BentoCard(child: Text('Error loading budgets: $err')),
                ],
              ),

              const SizedBox(height: 10),

              // Collapsible Unbudgeted Categories Tray
              unbudgetedAsync.when(
                data: (unbudgeted) {
                  if (unbudgeted.isEmpty) return const SizedBox.shrink();

                  return BentoCard(
                    padding: EdgeInsets.zero,
                    child: Column(
                      children: [
                        InkWell(
                          onTap: () => setState(
                            () => _unbudgetedExpanded = !_unbudgetedExpanded,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 14,
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  'Unbudgeted Categories (${unbudgeted.length})',
                                  style: Theme.of(context).textTheme.titleSmall,
                                ),
                                Icon(
                                  _unbudgetedExpanded
                                      ? LucideIcons.chevronUp
                                      : LucideIcons.chevronDown,
                                  size: 18,
                                  color: colors.textSecondary,
                                ),
                              ],
                            ),
                          ),
                        ),
                        if (_unbudgetedExpanded) ...[
                          Divider(height: 1, color: colors.strokeSubtle),
                          for (var i = 0; i < unbudgeted.length; i++) ...[
                            if (i > 0)
                              Divider(
                                height: 1,
                                indent: 68,
                                color: colors.strokeSubtle,
                              ),
                            ListTile(
                              leading: CategoryBadge(
                                iconKey: unbudgeted[i].category.iconKey,
                                baseColor:
                                    Color(unbudgeted[i].category.colorValue),
                                size: 38,
                                iconSize: 18,
                              ),
                              title: Text(unbudgeted[i].category.name),
                              subtitle: unbudgeted[i].spentMinor > 0
                                  ? Text(
                                      'Spent ${CurrencyFormatter.format(unbudgeted[i].spentMinor, config: config)}',
                                      style: AppTheme.tabularCurrency(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w500,
                                        color: colors.textSecondary,
                                      ),
                                    )
                                  : null,
                              trailing: TextButton.icon(
                                onPressed: () => _showAssignLimitDialog(
                                  category: unbudgeted[i].category,
                                  config: config,
                                ),
                                icon: const Icon(LucideIcons.plus, size: 15),
                                label: const Text('Set Limit'),
                              ),
                            ),
                          ],
                        ],
                      ],
                    ),
                  );
                },
                loading: () => const SizedBox.shrink(),
                error: (_, _) => const SizedBox.shrink(),
              ),
            ]),
          ),
        ),
      ],
    );
  }

  /// Threshold colors per SRS FR-04:
  /// <= 80% Indigo, 80.01%–99.99% Amber, >= 100% Rose Alert.
  Color _progressColor(double ratio, FinLedgerColors colors) {
    if (ratio >= 1.0) return colors.semanticExpense;
    if (ratio > 0.8) return colors.semanticWarning;
    return colors.brandPrimary;
  }
}

class _BudgetProgressCard extends StatelessWidget {
  final BudgetProgress item;
  final CurrencyConfig config;
  final Color statusColor;
  final VoidCallback onTap;

  const _BudgetProgressCard({
    required this.item,
    required this.config,
    required this.statusColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.finColors;
    final remaining = item.remainingMinor;
    final isOverspent = remaining < 0;

    return BentoCard(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              CategoryBadge(
                iconKey: item.category.iconKey,
                baseColor: Color(item.category.colorValue),
                size: 42,
                iconSize: 20,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.category.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      isOverspent
                          ? 'Overspent by ${CurrencyFormatter.format(remaining.abs(), config: config)}'
                          : '${CurrencyFormatter.format(remaining, config: config)} remaining',
                      style: AppTheme.tabularCurrency(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: isOverspent
                            ? colors.semanticExpense
                            : colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    CurrencyFormatter.format(item.spentMinor, config: config),
                    style: AppTheme.tabularCurrency(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: statusColor,
                    ),
                  ),
                  Text(
                    'of ${CurrencyFormatter.format(item.budget.limitAmountMinor, config: config)}',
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
                child: _AnimatedBudgetBar(
                  ratio: item.ratio.clamp(0.0, 1.0),
                  color: statusColor,
                  trackColor: colors.surfaceCardSubtle,
                ),
              ),
              const SizedBox(width: 10),
              Text(
                '${item.percentage.toStringAsFixed(0)}%',
                style: AppTheme.tabularCurrency(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: statusColor,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _AnimatedBudgetBar extends StatelessWidget {
  final double ratio;
  final Color color;
  final Color trackColor;

  const _AnimatedBudgetBar({
    required this.ratio,
    required this.color,
    required this.trackColor,
  });

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: SizedBox(
        height: 8,
        child: TweenAnimationBuilder<double>(
          tween: Tween<double>(begin: 0, end: ratio.clamp(0.0, 1.0)),
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeOutCubic,
          builder: (context, value, _) {
            return LinearProgressIndicator(
              value: value,
              backgroundColor: trackColor,
              valueColor: AlwaysStoppedAnimation<Color>(color),
            );
          },
        ),
      ),
    );
  }
}

class _AssignLimitDialog extends StatefulWidget {
  final Category category;
  final CurrencyConfig config;
  final Budget? existingBudget;

  const _AssignLimitDialog({
    required this.category,
    required this.config,
    required this.existingBudget,
  });

  @override
  State<_AssignLimitDialog> createState() => _AssignLimitDialogState();
}

class _AssignLimitDialogState extends State<_AssignLimitDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(
      text: widget.existingBudget != null
          ? CurrencyFormatter.toMajorDecimalString(
              widget.existingBudget!.limitAmountMinor,
              decimalPlaces: widget.config.decimalPlaces,
              decimalSeparator: widget.config.decimalSeparator,
            )
          : '',
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Row(
        children: [
          CategoryBadge(
            iconKey: widget.category.iconKey,
            baseColor: Color(widget.category.colorValue),
            size: 36,
            iconSize: 18,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              widget.category.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
      content: TextField(
        controller: _controller,
        autofocus: true,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(
          labelText: 'Monthly Limit',
          prefixText: '${widget.config.symbol} ',
          hintText: 'e.g. 500.00',
        ),
      ),
      actions: [
        if (widget.existingBudget != null)
          TextButton(
            onPressed: () => Navigator.of(context).pop((action: 'delete', text: '')),
            style: TextButton.styleFrom(
              foregroundColor: context.finColors.semanticExpense,
            ),
            child: const Text('Remove'),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(
            (action: 'save', text: _controller.text),
          ),
          child: const Text('Save Limit'),
        ),
      ],
    );
  }
}
