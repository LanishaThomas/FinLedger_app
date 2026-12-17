import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/presentation/widgets/bento_card.dart';
import '../../core/presentation/widgets/category_badge.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/currency_formatter.dart';
import '../../core/utils/date_formatters.dart';
import '../../core/utils/math_evaluator.dart';
import '../../data/local/finance_dao.dart';
import '../../data/repository/ledger_providers.dart';
import 'bill_form_sheet.dart';

/// Subscriptions & Monthly/Yearly Bills Reminder screen with notification
/// permission prompt, recurring totals, and one-tap "Mark Paid".
class BillsScreen extends ConsumerStatefulWidget {
  const BillsScreen({super.key});

  @override
  ConsumerState<BillsScreen> createState() => _BillsScreenState();
}

class _BillsScreenState extends ConsumerState<BillsScreen> {
  bool? _notificationsEnabled;

  @override
  void initState() {
    super.initState();
    _checkAndPromptPermission();
  }

  Future<void> _checkAndPromptPermission() async {
    final service = ref.read(billNotificationServiceProvider);
    var enabled = await service.areNotificationsEnabled();
    if (!enabled) {
      enabled = await service.requestNotificationPermission();
    }
    if (mounted) {
      setState(() => _notificationsEnabled = enabled);
    }
  }

  Future<void> _requestPermissionExplicitly() async {
    final service = ref.read(billNotificationServiceProvider);
    final granted = await service.requestNotificationPermission();
    if (!mounted) return;
    setState(() => _notificationsEnabled = granted);

    if (granted) {
      final config = ref.read(currencyConfigProvider);
      final bills = ref.read(billsProvider).valueOrNull ?? const [];
      await service.syncAllBillReminders(
        bills.map((e) => e.bill).toList(growable: false),
        config,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Notifications enabled and reminders scheduled.'),
          ),
        );
      }
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Notification permission denied. Enable it in Android App Settings.',
          ),
        ),
      );
    }
  }

  Future<void> _onTogglePeriodTick({
    required BillWithDetails item,
    required String periodKey,
    required String periodLabel,
  }) async {
    final dao = ref.read(financeDaoProvider);
    final service = ref.read(billNotificationServiceProvider);
    final config = ref.read(currencyConfigProvider);
    final currentlyPaid = item.isPeriodPaid(periodKey);

    if (currentlyPaid) {
      final existingPayment = item.paymentsByPeriod[periodKey];
      final hadExpense = existingPayment?.transactionId != null;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Unmark $periodLabel as Paid?'),
          content: Text(
            hadExpense
                ? 'This will untick $periodLabel and remove its linked expense from your account balance & Analytics.'
                : 'This will untick $periodLabel from "${item.bill.title}".',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Unmark'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;

      await dao.setBillPeriodPaid(
        item: item,
        periodKey: periodKey,
        isPaid: false,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Unmarked $periodLabel for "${item.bill.title}".')),
      );
      return;
    }

    final accounts =
        ref.read(accountsWithBalancesProvider).valueOrNull ?? const [];
    final result = await showModalBottomSheet<
        ({bool deductAsExpense, String? accountId, int amountMinor})>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _TickPeriodSheet(
        item: item,
        periodLabel: periodLabel,
        accounts: accounts,
        config: config,
      ),
    );
    if (result == null || !mounted) return;

    final nextDue = await dao.setBillPeriodPaid(
      item: item,
      periodKey: periodKey,
      isPaid: true,
      deductAsExpense: result.deductAsExpense,
      accountId: result.accountId,
      amountMinor: result.amountMinor,
    );

    if (nextDue != null) {
      final updatedBill = item.bill.copyWith(nextDueDate: nextDue.toUtc());
      await service.scheduleBillReminder(updatedBill, config);
    }

    if (!mounted) return;
    final msg = result.deductAsExpense && result.accountId != null
        ? 'Marked $periodLabel paid & deducted from account.'
        : 'Marked $periodLabel paid.';
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.finColors;
    final config = ref.watch(currencyConfigProvider);
    final billsAsync = ref.watch(billsProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Subscriptions & Bills'),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => showBillFormSheet(context),
        backgroundColor: colors.brandPrimary,
        foregroundColor: Colors.white,
        icon: const Icon(LucideIcons.plus, size: 18),
        label: const Text('Add Bill'),
      ),
      body: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
            sliver: SliverList(
              delegate: SliverChildListDelegate([
                // Notification Permission Banner if not granted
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
                                'Enable Bill Notifications',
                                style: Theme.of(context).textTheme.titleSmall,
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Allow notifications so FinLedger can alert you before monthly & yearly bills are due.',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(
                          onPressed: _requestPermissionExplicitly,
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

                ...billsAsync.when(
                  data: (items) {
                    var monthlyNormMinor = 0;
                    var yearlyTotalMinor = 0;
                    var activeCount = 0;
                    for (final item in items) {
                      if (!item.bill.isActive) continue;
                      activeCount++;
                      monthlyNormMinor += item.monthlyEquivalentMinor;
                      yearlyTotalMinor += item.bill.frequency == 'yearly'
                          ? item.bill.amountMinor
                          : item.bill.amountMinor * 12;
                    }

                    return [
                      // Recurring Cost Summary Bento Card
                      BentoCard(
                        padding: const EdgeInsets.all(18),
                        backgroundColor:
                            colors.brandPrimary.withValues(alpha: 0.08),
                        borderColor:
                            colors.brandPrimary.withValues(alpha: 0.25),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'MONTHLY RECURRING',
                                    style: Theme.of(context)
                                        .textTheme
                                        .labelSmall
                                        ?.copyWith(color: colors.brandPrimary),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    CurrencyFormatter.format(
                                      monthlyNormMinor,
                                      config: config,
                                    ),
                                    style: AppTheme.tabularCurrency(
                                      fontSize: 22,
                                      fontWeight: FontWeight.w700,
                                      color: colors.textPrimary,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '$activeCount active ${activeCount == 1 ? 'reminder' : 'reminders'}',
                                    style:
                                        Theme.of(context).textTheme.bodySmall,
                                  ),
                                ],
                              ),
                            ),
                            Container(
                              width: 1,
                              height: 44,
                              color: colors.strokeSubtle,
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'YEARLY RUN RATE',
                                    style:
                                        Theme.of(context).textTheme.labelSmall,
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    CurrencyFormatter.format(
                                      yearlyTotalMinor,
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
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),

                      if (items.isEmpty)
                        BentoCard(
                          padding: const EdgeInsets.all(28),
                          child: Column(
                            children: [
                              CategoryBadge(
                                iconKey: 'util_bell',
                                baseColor: colors.brandPrimary,
                                size: 54,
                                iconSize: 24,
                              ),
                              const SizedBox(height: 14),
                              Text(
                                'No subscriptions or bills yet',
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'Add monthly or yearly bills like rent, streaming, or insurance to get timely notifications.',
                                textAlign: TextAlign.center,
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          ),
                        )
                      else
                        for (final item in items) ...[
                          _BillCard(
                            item: item,
                            config: config,
                            onTap: () =>
                                showBillFormSheet(context, existing: item),
                            onTogglePeriod: (periodKey, periodLabel) =>
                                _onTogglePeriodTick(
                              item: item,
                              periodKey: periodKey,
                              periodLabel: periodLabel,
                            ),
                            onToggleActive: (active) async {
                              await ref
                                  .read(financeDaoProvider)
                                  .toggleBillActive(
                                    item.bill.id,
                                    isActive: active,
                                  );
                              final updated = item.bill.copyWith(
                                isActive: active,
                              );
                              final notifier =
                                  ref.read(billNotificationServiceProvider);
                              if (active) {
                                await notifier.scheduleBillReminder(
                                  updated,
                                  config,
                                );
                              } else {
                                await notifier.cancelBillReminder(item.bill.id);
                              }
                            },
                          ),
                          const SizedBox(height: 10),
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
                    BentoCard(child: Text('Failed to load bills: $err')),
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

class _BillCard extends StatefulWidget {
  final BillWithDetails item;
  final CurrencyConfig config;
  final VoidCallback onTap;
  final void Function(String periodKey, String periodLabel) onTogglePeriod;
  final ValueChanged<bool> onToggleActive;

  const _BillCard({
    required this.item,
    required this.config,
    required this.onTap,
    required this.onTogglePeriod,
    required this.onToggleActive,
  });

  @override
  State<_BillCard> createState() => _BillCardState();
}

class _BillCardState extends State<_BillCard> {
  static const _monthNames = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  late int _displayYear;

  @override
  void initState() {
    super.initState();
    _displayYear = DateTime.now().year;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.finColors;
    final item = widget.item;
    final bill = item.bill;
    final days = item.daysUntilDue();
    final isYearly = bill.frequency == 'yearly';

    final dueText = days < 0
        ? 'Overdue by ${days.abs()}d'
        : days == 0
            ? 'Due today'
            : days == 1
                ? 'Due tomorrow'
                : 'Due in $days days';

    final dueColor = !bill.isActive
        ? colors.textSecondary
        : days <= 0
            ? colors.semanticExpense
            : days <= 3
                ? colors.semanticWarning
                : colors.semanticIncome;

    final timeStr = TimeOfDay(
      hour: bill.reminderHour,
      minute: bill.reminderMinute,
    ).format(context);

    final reminderLabel = bill.reminderDaysBefore == 0
        ? 'Alert on due day at $timeStr'
        : 'Alert ${bill.reminderDaysBefore}d before at $timeStr';

    final paidThisYearCount = isYearly
        ? 0
        : List.generate(
            12,
            (i) => DateFormatters.yearMonthKey(_displayYear, i + 1),
          ).where(item.isPeriodPaid).length;

    final currentYear = DateTime.now().year;
    final yearlyChoices = [
      currentYear - 1,
      currentYear,
      currentYear + 1,
      currentYear + 2,
    ];

    return BentoCard(
      onTap: widget.onTap,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              CategoryBadge(
                iconKey: bill.iconKey,
                baseColor: Color(bill.colorValue),
                size: 44,
                iconSize: 20,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            bill.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: colors.surfaceCardSubtle,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: colors.strokeSubtle),
                          ),
                          child: Text(
                            isYearly ? 'Yearly' : 'Monthly',
                            style: Theme.of(context).textTheme.labelSmall,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${DateFormatters.shortDate(bill.nextDueDate)} • $dueText',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: dueColor,
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                CurrencyFormatter.format(
                  bill.amountMinor,
                  config: widget.config,
                ),
                style: AppTheme.tabularCurrency(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: bill.isActive
                      ? colors.textPrimary
                      : colors.textSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Divider(height: 1, color: colors.strokeSubtle),
          const SizedBox(height: 8),
          Row(
            children: [
              Icon(
                LucideIcons.bell,
                size: 14,
                color: colors.textSecondary,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  bill.isActive ? reminderLabel : 'Reminder paused',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              Switch.adaptive(
                value: bill.isActive,
                onChanged: widget.onToggleActive,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Divider(height: 1, color: colors.strokeSubtle),
          const SizedBox(height: 8),

          // Month / Year Paid Tickboxes
          if (!isYearly) ...[
            Row(
              children: [
                Text(
                  'Paid Months',
                  style: Theme.of(context).textTheme.labelMedium,
                ),
                const SizedBox(width: 6),
                Text(
                  '($paidThisYearCount/12)',
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: colors.semanticIncome,
                        fontWeight: FontWeight.w700,
                      ),
                ),
                const Spacer(),
                IconButton(
                  tooltip: 'Previous year',
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                  onPressed: () => setState(() => _displayYear--),
                  icon: Icon(
                    LucideIcons.chevronLeft,
                    size: 16,
                    color: colors.textSecondary,
                  ),
                ),
                Text(
                  '$_displayYear',
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
                IconButton(
                  tooltip: 'Next year',
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                  onPressed: () => setState(() => _displayYear++),
                  icon: Icon(
                    LucideIcons.chevronRight,
                    size: 16,
                    color: colors.textSecondary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (var m = 1; m <= 12; m++)
                  _PeriodTickBox(
                    label: _monthNames[m - 1],
                    checked: item.isPeriodPaid(
                      DateFormatters.yearMonthKey(_displayYear, m),
                    ),
                    onTap: () => widget.onTogglePeriod(
                      DateFormatters.yearMonthKey(_displayYear, m),
                      '${_monthNames[m - 1]} $_displayYear',
                    ),
                  ),
              ],
            ),
          ] else ...[
            Text(
              'Paid Years',
              style: Theme.of(context).textTheme.labelMedium,
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final yr in yearlyChoices)
                  _PeriodTickBox(
                    label: '$yr',
                    checked: item.isPeriodPaid('$yr'),
                    onTap: () => widget.onTogglePeriod('$yr', '$yr'),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _PeriodTickBox extends StatelessWidget {
  final String label;
  final bool checked;
  final VoidCallback onTap;

  const _PeriodTickBox({
    required this.label,
    required this.checked,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.finColors;
    final activeColor = colors.semanticIncome;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
        decoration: BoxDecoration(
          color: checked
              ? activeColor.withValues(alpha: 0.14)
              : colors.surfaceCardSubtle,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: checked ? activeColor : colors.strokeSubtle,
            width: checked ? 1.4 : 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              checked ? LucideIcons.squareCheck : LucideIcons.square,
              size: 14,
              color: checked ? activeColor : colors.textSecondary,
            ),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: checked ? FontWeight.w700 : FontWeight.w500,
                color: checked ? activeColor : colors.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TickPeriodSheet extends StatefulWidget {
  final BillWithDetails item;
  final String periodLabel;
  final List<AccountWithBalance> accounts;
  final CurrencyConfig config;

  const _TickPeriodSheet({
    required this.item,
    required this.periodLabel,
    required this.accounts,
    required this.config,
  });

  @override
  State<_TickPeriodSheet> createState() => _TickPeriodSheetState();
}

class _TickPeriodSheetState extends State<_TickPeriodSheet> {
  late bool _deductAsExpense;
  String? _selectedAccountId;
  late final TextEditingController _amountController;

  @override
  void initState() {
    super.initState();
    _deductAsExpense = widget.accounts.isNotEmpty;
    final billAccId = widget.item.bill.accountId;
    if (widget.accounts.isNotEmpty) {
      _selectedAccountId = widget.accounts.any((a) => a.account.id == billAccId)
          ? billAccId!
          : widget.accounts.first.account.id;
    }
    _amountController = TextEditingController(
      text: CurrencyFormatter.toMajorDecimalString(
        widget.item.bill.amountMinor,
        decimalPlaces: widget.config.decimalPlaces,
        decimalSeparator: widget.config.decimalSeparator,
      ),
    );
  }

  @override
  void dispose() {
    _amountController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.finColors;
    final bill = widget.item.bill;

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
                  iconKey: bill.iconKey,
                  baseColor: Color(bill.colorValue),
                  size: 40,
                  iconSize: 18,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Tick ${widget.periodLabel} Paid • ${bill.title}',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      Text(
                        'Choose whether to deduct this payment as an expense.',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),

            if (widget.accounts.isNotEmpty)
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: colors.surfaceCardSubtle,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: colors.strokeSubtle),
                ),
                child: Column(
                  children: [
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: const Text('Reduce as Expense in Account'),
                      subtitle: Text(
                        'Deducts from balance & shows as Subscription (${bill.title}) in Analytics',
                      ),
                      value: _deductAsExpense,
                      onChanged: (v) => setState(() => _deductAsExpense = v),
                    ),
                    if (_deductAsExpense) ...[
                      const SizedBox(height: 8),
                      DropdownButtonFormField<String>(
                        initialValue: _selectedAccountId,
                        decoration: const InputDecoration(
                          labelText: 'Pay From Account',
                          prefixIcon: Icon(LucideIcons.wallet, size: 17),
                          isDense: true,
                        ),
                        items: [
                          for (final acc in widget.accounts)
                            DropdownMenuItem(
                              value: acc.account.id,
                              child: Text(
                                '${acc.account.name} (${CurrencyFormatter.format(acc.currentBalanceMinor, config: widget.config)})',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: (val) {
                          if (val != null) {
                            setState(() => _selectedAccountId = val);
                          }
                        },
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _amountController,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        style: AppTheme.tabularCurrency(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: colors.semanticExpense,
                        ),
                        decoration: InputDecoration(
                          labelText: 'Amount Paid (${widget.config.code})',
                          prefixText: '${widget.config.symbol} ',
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                  ],
                ),
              ),
            const SizedBox(height: 18),
            FilledButton.icon(
              onPressed: () {
                var amountMinor = bill.amountMinor;
                if (_deductAsExpense) {
                  final parsed = MathEvaluator.tryEvaluateToMinorUnits(
                    _amountController.text.trim(),
                    decimalPlaces: widget.config.decimalPlaces,
                    decimalSeparator: widget.config.decimalSeparator,
                  );
                  if (parsed == null || parsed <= 0) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Enter a valid positive amount.'),
                      ),
                    );
                    return;
                  }
                  amountMinor = parsed;
                }
                Navigator.of(context).pop((
                  deductAsExpense: _deductAsExpense,
                  accountId: _deductAsExpense ? _selectedAccountId : null,
                  amountMinor: amountMinor,
                ));
              },
              icon: const Icon(LucideIcons.squareCheck, size: 18),
              label: Text(
                _deductAsExpense
                    ? 'Tick ${widget.periodLabel} & Deduct Expense'
                    : 'Tick ${widget.periodLabel} Only',
              ),
            ),
          ],
        ),
      ),
    );
  }
}
