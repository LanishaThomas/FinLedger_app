import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/presentation/widgets/bento_card.dart';
import '../../core/presentation/widgets/category_badge.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/currency_formatter.dart';
import '../../data/local/database.dart';
import '../../data/local/finance_dao.dart';
import '../../data/repository/ledger_providers.dart';
import 'account_form_sheet.dart';

/// Multi-Account Management view (`FR-03`) displaying Net Worth aggregation
/// and live SQL-computed account balances.
class AccountsScreen extends ConsumerWidget {
  const AccountsScreen({super.key});

  String _archetypeLabel(String type) {
    return switch (type) {
      'bank' => 'Bank Account',
      'cash' => 'Cash',
      'card' => 'Credit Card',
      'wallet' => 'Digital Wallet',
      'savings' => 'Savings',
      _ => type,
    };
  }

  Future<void> _confirmRemoveAccount(
    BuildContext context,
    WidgetRef ref,
    Account account,
  ) async {
    final dao = ref.read(financeDaoProvider);
    final txCount = await dao.countTransactionsForAccount(account.id);
    if (!context.mounted) return;

    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Remove "${account.name}"?'),
        content: Text(
          txCount > 0
              ? 'This account has $txCount linked transaction(s). '
                  'Archiving hides it from active pickers while preserving history.'
              : 'This account has no transactions and can be deleted cleanly.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          if (txCount > 0)
            TextButton(
              onPressed: () => Navigator.of(ctx).pop('archive'),
              child: const Text('Archive'),
            ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: context.finColors.semanticExpense,
            ),
            onPressed: () => Navigator.of(ctx).pop('delete'),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (action == 'archive') {
      await dao.setAccountArchived(account.id, archived: true);
    } else if (action == 'delete') {
      await dao.softDeleteAccount(account.id);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.finColors;
    final config = ref.watch(currencyConfigProvider);
    final netWorthAsync = ref.watch(netWorthMinorProvider);
    final accountsAsync = ref.watch(accountsWithBalancesProvider);

    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
          sliver: SliverList(
            delegate: SliverChildListDelegate([
              // Net Worth Bento Header Card
              BentoCard(
                padding: const EdgeInsets.all(20),
                backgroundColor: colors.brandPrimary.withValues(alpha: 0.08),
                borderColor: colors.brandPrimary.withValues(alpha: 0.25),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'TOTAL NET WORTH',
                          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                                color: colors.brandPrimary,
                                letterSpacing: 0.8,
                              ),
                        ),
                        FilledButton.icon(
                          onPressed: () => showAccountFormSheet(context),
                          style: FilledButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 8,
                            ),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          icon: const Icon(LucideIcons.plus, size: 16),
                          label: const Text('Add'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    netWorthAsync.when(
                      data: (netWorth) => Text(
                        CurrencyFormatter.format(netWorth, config: config),
                        style: AppTheme.tabularCurrency(
                          fontSize: 30,
                          fontWeight: FontWeight.w700,
                          color: colors.textPrimary,
                        ),
                      ),
                      loading: () => const SizedBox(
                        height: 36,
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      ),
                      error: (_, _) => const Text('—'),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Live SQL balance aggregation across included accounts',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Active Accounts',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  accountsAsync.whenData(
                        (list) => Text(
                          '${list.length} ${list.length == 1 ? 'account' : 'accounts'}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ).value ??
                      const SizedBox.shrink(),
                ],
              ),
              const SizedBox(height: 10),

              ...accountsAsync.when(
                data: (list) {
                  if (list.isEmpty) {
                    return [
                      BentoCard(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          children: [
                            Text(
                              'No active accounts',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            const SizedBox(height: 8),
                            FilledButton.icon(
                              onPressed: () => showAccountFormSheet(context),
                              icon: const Icon(LucideIcons.plus, size: 16),
                              label: const Text('Create First Account'),
                            ),
                          ],
                        ),
                      ),
                    ];
                  }

                  return list
                      .map(
                        (item) => Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: _AccountBentoCard(
                            item: item,
                            config: config,
                            archetypeLabel: _archetypeLabel(item.account.type),
                            onEdit: () => showAccountFormSheet(
                              context,
                              existing: item.account,
                            ),
                            onDelete: () => _confirmRemoveAccount(
                              context,
                              ref,
                              item.account,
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
                  BentoCard(child: Text('Failed to load accounts: $err')),
                ],
              ),
            ]),
          ),
        ),
      ],
    );
  }
}

class _AccountBentoCard extends StatelessWidget {
  final AccountWithBalance item;
  final CurrencyConfig config;
  final String archetypeLabel;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  const _AccountBentoCard({
    required this.item,
    required this.config,
    required this.archetypeLabel,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.finColors;
    final acc = item.account;
    final balance = item.currentBalanceMinor;
    final balanceColor =
        balance >= 0 ? colors.textPrimary : colors.semanticExpense;

    return BentoCard(
      onTap: onEdit,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      child: Row(
        children: [
          CategoryBadge(
            iconKey: acc.iconKey,
            baseColor: Color(acc.colorValue),
            size: 46,
            iconSize: 22,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  acc.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: 3),
                Wrap(
                  spacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      archetypeLabel,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    if (acc.isExcludedFromNetWorth)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: colors.surfaceCardSubtle,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: colors.strokeSubtle),
                        ),
                        child: Text(
                          'Excluded',
                          style: Theme.of(context).textTheme.labelSmall,
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            CurrencyFormatter.format(balance, config: config),
            style: AppTheme.tabularCurrency(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: balanceColor,
            ),
          ),
          PopupMenuButton<String>(
            icon: Icon(
              LucideIcons.ellipsisVertical,
              size: 18,
              color: colors.textSecondary,
            ),
            onSelected: (value) {
              if (value == 'edit') onEdit();
              if (value == 'delete') onDelete();
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'edit', child: Text('Edit Account')),
              PopupMenuItem(value: 'delete', child: Text('Archive / Delete')),
            ],
          ),
        ],
      ),
    );
  }
}
