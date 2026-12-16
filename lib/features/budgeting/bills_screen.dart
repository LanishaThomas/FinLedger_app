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

  Future<void> _markPaid(BillWithDetails item) async {
    final dao = ref.read(financeDaoProvider);
    final service = ref.read(billNotificationServiceProvider);
    final config = ref.read(currencyConfigProvider);

    final nextDue = await dao.markBillPaid(item, recordTransaction: true);

    final updatedBill = item.bill.copyWith(nextDueDate: nextDue.toUtc());
    await service.scheduleBillReminder(updatedBill, config);

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Recorded "${item.bill.title}" expense. Next due ${DateFormatters.shortDate(nextDue)}.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.finColors;
    final config = ref.watch(currencyConfigProvider);
    final billsAsync = ref.watch(billsProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Subscriptions & Bills'),
        actions: [
          if (_notificationsEnabled == true)
            IconButton(
              tooltip: 'Send test notification',
              onPressed: () async {
                await ref
                    .read(billNotificationServiceProvider)
                    .showTestNotification(config);
              },
              icon: Icon(
                LucideIcons.bellRing,
                size: 20,
                color: colors.brandPrimary,
              ),
            ),
        ],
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
                            onMarkPaid: () => _markPaid(item),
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

class _BillCard extends StatelessWidget {
  final BillWithDetails item;
  final CurrencyConfig config;
  final VoidCallback onTap;
  final VoidCallback onMarkPaid;
  final ValueChanged<bool> onToggleActive;

  const _BillCard({
    required this.item,
    required this.config,
    required this.onTap,
    required this.onMarkPaid,
    required this.onToggleActive,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.finColors;
    final bill = item.bill;
    final days = item.daysUntilDue();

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

    return BentoCard(
      onTap: onTap,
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
                            bill.frequency == 'yearly' ? 'Yearly' : 'Monthly',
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
                CurrencyFormatter.format(bill.amountMinor, config: config),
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
              TextButton.icon(
                onPressed: onMarkPaid,
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                icon: const Icon(LucideIcons.checkCheck, size: 15),
                label: const Text('Mark Paid'),
              ),
              const SizedBox(width: 4),
              Switch.adaptive(
                value: bill.isActive,
                onChanged: onToggleActive,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
