import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/presentation/widgets/category_badge.dart';
import '../../core/theme/app_theme.dart';
import '../../data/repository/ledger_providers.dart';
import '../accounts/accounts_screen.dart';
import '../analytics/analytics_screen.dart';
import '../budgeting/bills_screen.dart';
import '../budgeting/budgets_screen.dart';
import '../budgeting/savings_screen.dart';
import '../budgeting/today_saved_sheet.dart';
import '../records/cashbook_screen.dart';
import '../records/records_screen.dart';
import '../settings/settings_sheet.dart';
import '../transactions/transaction_sheet.dart';

/// Core 4-tab Bottom Navigation Shell paired with a central raised `+` FAB
/// and top-right Profile/Settings trigger (SRS Section 4.4).
class HomeShell extends ConsumerStatefulWidget {
  const HomeShell({super.key});

  @override
  ConsumerState<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends ConsumerState<HomeShell>
    with WidgetsBindingObserver {
  int _selectedIndex = 0;
  StreamSubscription<String>? _notificationSub;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final notifications = ref.read(billNotificationServiceProvider);
    _notificationSub = notifications.payloadStream.listen(_handlePayload);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final initial = notifications.consumeInitialPayload();
      if (initial != null) {
        _handlePayload(initial);
      }
      _syncAllRemindersOnLaunch();
    });
  }

  Future<void> _syncAllRemindersOnLaunch() async {
    final notifications = ref.read(billNotificationServiceProvider);
    final enabled = await notifications.areNotificationsEnabled();
    if (!enabled) return;

    final dao = ref.read(financeDaoProvider);
    final config = ref.read(currencyConfigProvider);
    final billRows = await dao.watchBills().first;
    final goalRows = await dao.watchSavingsGoalsWithProgress().first;
    final cashbookRows = await dao.watchCashbookEntries().first;

    await notifications.syncAllReminders(
      bills: billRows.map((b) => b.bill).toList(growable: false),
      goals: goalRows.map((g) => g.goal).toList(growable: false),
      cashbookItems: cashbookRows
          .map((c) => (entry: c.entry, remainingMinor: c.remainingMinor))
          .toList(growable: false),
      config: config,
    );
  }

  @override
  void dispose() {
    _notificationSub?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _handlePayload(String payload) async {
    if (!mounted) return;
    if (payload.startsWith('savings:')) {
      final goalId = payload.substring('savings:'.length);
      final goal = await ref
          .read(financeDaoProvider)
          .getSavingsGoalWithProgress(goalId);
      if (!mounted) return;
      if (goal != null) {
        await showTodaySavedSheet(context, goal);
      } else {
        await Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => const SavingsScreen()),
        );
      }
    } else if (payload.startsWith('bill:')) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => const BillsScreen()),
      );
    } else if (payload.startsWith('cashbook:')) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => const CashbookScreen()),
      );
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.read(autoSyncProvider.notifier).retryNow();
    }
  }

  static const _screens = [
    RecordsScreen(),
    AnalyticsScreen(),
    BudgetsScreen(),
    AccountsScreen(),
  ];

  static const _titles = [
    'My Ledger',
    'Analytics',
    'Budgets',
    'Accounts',
  ];

  @override
  Widget build(BuildContext context) {
    final colors = context.finColors;
    final syncStatus = ref.watch(autoSyncProvider);
    final dueSoonCount = ref.watch(dueSoonBillsCountProvider);
    final cashbookSummary = ref.watch(cashbookSummaryProvider);

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 16,
        title: Row(
          children: [
            CategoryBadge(
              iconKey: 'account_wallet',
              baseColor: colors.brandPrimary,
              size: 34,
              iconSize: 17,
            ),
            const SizedBox(width: 10),
            Text(_titles[_selectedIndex]),
          ],
        ),
        actions: [
          if (syncStatus.isSyncing)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: colors.brandPrimary,
                ),
              ),
            ),
          IconButton(
            tooltip: 'Cashbook (Lent & Borrowed)',
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const CashbookScreen(),
                ),
              );
            },
            icon: Badge.count(
              count: cashbookSummary.activeCount,
              isLabelVisible: cashbookSummary.activeCount > 0,
              backgroundColor: colors.brandPrimary,
              child: Icon(
                LucideIcons.bookOpen,
                size: 20,
                color: colors.textPrimary,
              ),
            ),
          ),
          IconButton(
            tooltip: 'Subscriptions & Bill Reminders',
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const BillsScreen(),
                ),
              );
            },
            icon: Badge.count(
              count: dueSoonCount,
              isLabelVisible: dueSoonCount > 0,
              backgroundColor: colors.semanticExpense,
              child: Icon(
                LucideIcons.bellRing,
                size: 20,
                color: colors.textPrimary,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: IconButton(
              tooltip: 'Preferences & Categories',
              onPressed: () => showSettingsSheet(context),
              icon: Icon(
                LucideIcons.settings,
                size: 21,
                color: colors.textPrimary,
              ),
            ),
          ),
        ],
      ),
      body: IndexedStack(
        index: _selectedIndex,
        children: _screens,
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerDocked,
      floatingActionButton: SizedBox(
        width: 56,
        height: 56,
        child: FloatingActionButton(
          tooltip: 'Add Transaction',
          onPressed: () => showTransactionModalSheet(context),
          backgroundColor: colors.brandPrimary,
          foregroundColor: Colors.white,
          elevation: 3,
          shape: RoundedSuperellipseBorder(
            borderRadius: BorderRadius.circular(18),
          ),
          child: const Icon(LucideIcons.plus, size: 26),
        ),
      ),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: colors.surfaceCard,
          border: Border(
            top: BorderSide(color: colors.strokeSubtle, width: 1),
          ),
        ),
        child: BottomAppBar(
          height: 66,
          padding: EdgeInsets.zero,
          color: colors.surfaceCard,
          surfaceTintColor: Colors.transparent,
          notchMargin: 8,
          shape: const AutomaticNotchedShape(
            RoundedRectangleBorder(),
            RoundedRectangleBorder(
              borderRadius: BorderRadius.all(Radius.circular(20)),
            ),
          ),
          child: Row(
            children: [
              _NavTabButton(
                label: 'Records',
                icon: LucideIcons.receiptText,
                selected: _selectedIndex == 0,
                onTap: () => setState(() => _selectedIndex = 0),
              ),
              _NavTabButton(
                label: 'Analytics',
                icon: LucideIcons.pieChart,
                selected: _selectedIndex == 1,
                onTap: () => setState(() => _selectedIndex = 1),
              ),
              const SizedBox(width: 64), // Clearance for central raised FAB
              _NavTabButton(
                label: 'Budgets',
                icon: LucideIcons.target,
                selected: _selectedIndex == 2,
                onTap: () => setState(() => _selectedIndex = 2),
              ),
              _NavTabButton(
                label: 'Accounts',
                icon: LucideIcons.landmark,
                selected: _selectedIndex == 3,
                onTap: () => setState(() => _selectedIndex = 3),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavTabButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  const _NavTabButton({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.finColors;
    final tint = selected ? colors.brandPrimary : colors.textSecondary;

    return Expanded(
      child: InkWell(
        onTap: onTap,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 20, color: tint),
            const SizedBox(height: 4),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: tint,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    letterSpacing: 0,
                  ),
            ),
          ],
        ),
      ),
    );
  }
}
