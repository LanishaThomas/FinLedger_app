import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/presentation/widgets/bento_card.dart';
import '../../core/presentation/widgets/category_badge.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/currency_formatter.dart';
import '../../core/utils/date_formatters.dart';
import '../../data/local/database.dart';
import '../../data/local/finance_dao.dart';
import '../../data/repository/ledger_providers.dart';
import 'cashbook_sheets.dart';

enum _CashbookFilter { all, lent, borrowed, settled }

/// Personal Cashbook ledger for tracking money lent to or borrowed from people,
/// with random partial installments subtracted from total principal.
class CashbookScreen extends ConsumerStatefulWidget {
  const CashbookScreen({super.key});

  @override
  ConsumerState<CashbookScreen> createState() => _CashbookScreenState();
}

class _CashbookScreenState extends ConsumerState<CashbookScreen> {
  _CashbookFilter _filter = _CashbookFilter.all;
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<CashbookEntryWithInstallments> _applyFilters(
    List<CashbookEntryWithInstallments> items,
  ) {
    final q = _searchQuery.trim().toLowerCase();
    return items.where((item) {
      if (q.isNotEmpty) {
        final nameMatch = item.entry.personName.toLowerCase().contains(q);
        final noteMatch = item.entry.note.toLowerCase().contains(q);
        if (!nameMatch && !noteMatch) return false;
      }

      switch (_filter) {
        case _CashbookFilter.all:
          return true;
        case _CashbookFilter.lent:
          return item.entry.direction == 'lent' && !item.isSettled;
        case _CashbookFilter.borrowed:
          return item.entry.direction == 'borrowed' && !item.isSettled;
        case _CashbookFilter.settled:
          return item.isSettled;
      }
    }).toList();
  }

  Future<void> _confirmDeleteEntry(
    CashbookEntryWithInstallments item,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Cashbook Entry?'),
        content: Text(
          'Remove "${item.entry.personName}" and its ${item.installments.length} installment record(s) from Cashbook?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      final dao = ref.read(financeDaoProvider);
      await dao.softDeleteCashbookEntry(item.entry.id);
      await ref
          .read(billNotificationServiceProvider)
          .cancelCashbookDueReminder(item.entry.id);
    }
  }

  Future<void> _confirmDeleteInstallment(
    CashbookInstallment installment,
    CurrencyConfig config,
  ) async {
    final label = CurrencyFormatter.format(
      installment.amountMinor,
      config: config,
    );
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Undo Installment?'),
        content: Text('Remove installment entry of $label?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      final repo = ref.read(financeRepositoryProvider);
      await repo.dao.softDeleteCashbookInstallment(installment.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.finColors;
    final config = ref.watch(currencyConfigProvider);
    final entriesAsync = ref.watch(cashbookEntriesProvider);
    final summary = ref.watch(cashbookSummaryProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Cashbook'),
        actions: [
          IconButton(
            tooltip: 'New Cashbook Entry',
            onPressed: () => showCashbookEntryFormSheet(context),
            icon: Icon(LucideIcons.plus, color: colors.textPrimary, size: 22),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => showCashbookEntryFormSheet(context),
        backgroundColor: colors.brandPrimary,
        foregroundColor: Colors.white,
        icon: const Icon(LucideIcons.plus, size: 18),
        label: const Text('Add Entry'),
      ),
      body: entriesAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, _) => Center(child: Text('Unable to load Cashbook: $err')),
        data: (allEntries) {
          final filtered = _applyFilters(allEntries);
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
            children: [
              _CashbookSummaryBanner(summary: summary, config: config),
              const SizedBox(height: 12),

              // Search bar
              TextField(
                controller: _searchController,
                onChanged: (v) => setState(() => _searchQuery = v),
                decoration: InputDecoration(
                  hintText: 'Search person or note...',
                  prefixIcon: Icon(
                    LucideIcons.search,
                    size: 18,
                    color: colors.textSecondary,
                  ),
                  suffixIcon: _searchQuery.isNotEmpty
                      ? IconButton(
                          onPressed: () {
                            _searchController.clear();
                            setState(() => _searchQuery = '');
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
              const SizedBox(height: 12),

              // Filter chips
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _FilterPill(
                      label: 'All (${allEntries.length})',
                      selected: _filter == _CashbookFilter.all,
                      onTap: () =>
                          setState(() => _filter = _CashbookFilter.all),
                    ),
                    const SizedBox(width: 8),
                    _FilterPill(
                      label: 'Lent (To Receive)',
                      selected: _filter == _CashbookFilter.lent,
                      onTap: () =>
                          setState(() => _filter = _CashbookFilter.lent),
                    ),
                    const SizedBox(width: 8),
                    _FilterPill(
                      label: 'Borrowed (To Pay)',
                      selected: _filter == _CashbookFilter.borrowed,
                      onTap: () =>
                          setState(() => _filter = _CashbookFilter.borrowed),
                    ),
                    const SizedBox(width: 8),
                    _FilterPill(
                      label: 'Settled',
                      selected: _filter == _CashbookFilter.settled,
                      onTap: () =>
                          setState(() => _filter = _CashbookFilter.settled),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              if (filtered.isEmpty)
                _EmptyCashbookCard(
                  hasEntries: allEntries.isNotEmpty,
                  onAdd: () => showCashbookEntryFormSheet(context),
                )
              else
                for (final item in filtered) ...[
                  _CashbookEntryCard(
                    item: item,
                    config: config,
                    onRecordInstallment: () => showCashbookInstallmentSheet(
                      context,
                      item: item,
                      initialKind: 'repayment',
                    ),
                    onAddPrincipal: () => showCashbookInstallmentSheet(
                      context,
                      item: item,
                      initialKind: 'principal_add',
                    ),
                    onEdit: () =>
                        showCashbookEntryFormSheet(context, existing: item),
                    onDelete: () => _confirmDeleteEntry(item),
                    onDeleteInstallment: (inst) =>
                        _confirmDeleteInstallment(inst, config),
                  ),
                  const SizedBox(height: 12),
                ],
            ],
          );
        },
      ),
    );
  }
}

class _CashbookSummaryBanner extends StatelessWidget {
  final CashbookSummary summary;
  final CurrencyConfig config;

  const _CashbookSummaryBanner({
    required this.summary,
    required this.config,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.finColors;
    final netPositive = summary.netPositionMinor >= 0;

    return BentoCard(
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          Expanded(
            child: _SummaryStat(
              label: 'To Receive',
              value: CurrencyFormatter.format(
                summary.toReceiveMinor,
                config: config,
              ),
              color: colors.semanticIncome,
            ),
          ),
          Container(width: 1, height: 34, color: colors.strokeSubtle),
          Expanded(
            child: _SummaryStat(
              label: 'To Pay Back',
              value: CurrencyFormatter.format(
                summary.toPayMinor,
                config: config,
              ),
              color: colors.semanticExpense,
            ),
          ),
          Container(width: 1, height: 34, color: colors.strokeSubtle),
          Expanded(
            child: _SummaryStat(
              label: 'Net Balance',
              value: CurrencyFormatter.formatSignedDelta(
                summary.netPositionMinor,
                config: config,
              ),
              color: netPositive
                  ? colors.semanticIncome
                  : colors.semanticExpense,
            ),
          ),
        ],
      ),
    );
  }
}

class _SummaryStat extends StatelessWidget {
  final String label;
  final String value;
  final Color color;

  const _SummaryStat({
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.finColors;
    return Column(
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: colors.textSecondary,
          ),
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 4),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            value,
            style: AppTheme.tabularCurrency(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ),
      ],
    );
  }
}

class _FilterPill extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _FilterPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.finColors;
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onTap(),
      selectedColor: colors.brandPrimary.withValues(alpha: 0.14),
      labelStyle: TextStyle(
        fontSize: 12.5,
        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
        color: selected ? colors.brandPrimary : colors.textPrimary,
      ),
    );
  }
}

class _CashbookEntryCard extends StatefulWidget {
  final CashbookEntryWithInstallments item;
  final CurrencyConfig config;
  final VoidCallback onRecordInstallment;
  final VoidCallback onAddPrincipal;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final ValueChanged<CashbookInstallment> onDeleteInstallment;

  const _CashbookEntryCard({
    required this.item,
    required this.config,
    required this.onRecordInstallment,
    required this.onAddPrincipal,
    required this.onEdit,
    required this.onDelete,
    required this.onDeleteInstallment,
  });

  @override
  State<_CashbookEntryCard> createState() => _CashbookEntryCardState();
}

class _CashbookEntryCardState extends State<_CashbookEntryCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.finColors;
    final item = widget.item;
    final entry = item.entry;
    final config = widget.config;
    final isLent = entry.direction == 'lent';
    final accent = isLent ? colors.semanticIncome : colors.semanticExpense;
    final isSettled = item.isSettled;

    return BentoCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              CategoryBadge(
                iconKey: isLent ? 'cashbook_lent' : 'cashbook_borrowed',
                baseColor: isSettled ? colors.textSecondary : accent,
                size: 42,
                iconSize: 20,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            entry.personName,
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: colors.textPrimary,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: (isSettled ? colors.semanticIncome : accent)
                                .withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            isSettled
                                ? 'Settled'
                                : (isLent ? 'Owed to you' : 'You owe'),
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: isSettled
                                  ? colors.semanticIncome
                                  : accent,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${DateFormatters.shortDate(entry.entryDate.toLocal())}'
                      '${entry.dueDate != null ? ' • Due ${DateFormatters.shortDate(entry.dueDate!.toLocal())}' : ''}',
                      style: TextStyle(
                        fontSize: 12,
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              PopupMenuButton<String>(
                icon: Icon(
                  LucideIcons.ellipsisVertical,
                  size: 18,
                  color: colors.textSecondary,
                ),
                onSelected: (value) {
                  switch (value) {
                    case 'add_principal':
                      widget.onAddPrincipal();
                    case 'edit':
                      widget.onEdit();
                    case 'delete':
                      widget.onDelete();
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(
                    value: 'add_principal',
                    child: Text('Add More Principal (+)'),
                  ),
                  PopupMenuItem(
                    value: 'edit',
                    child: Text('Edit Details'),
                  ),
                  PopupMenuItem(
                    value: 'delete',
                    child: Text('Delete Entry'),
                  ),
                ],
              ),
            ],
          ),

          if (entry.note.trim().isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              entry.note,
              style: TextStyle(
                fontSize: 12.5,
                color: colors.textSecondary,
              ),
            ),
          ],

          const SizedBox(height: 12),

          // Remaining vs Total Principal metrics
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Remaining',
                    style: TextStyle(fontSize: 11.5, color: colors.textSecondary),
                  ),
                  Text(
                    CurrencyFormatter.format(
                      item.remainingMinor,
                      config: config,
                    ),
                    style: AppTheme.tabularCurrency(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: isSettled ? colors.semanticIncome : accent,
                    ),
                  ),
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    'Paid ${CurrencyFormatter.format(item.totalPaidMinor, config: config)} '
                    'of ${CurrencyFormatter.format(item.totalPrincipalMinor, config: config)}',
                    style: AppTheme.tabularCurrency(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: colors.textSecondary,
                    ),
                  ),
                ],
              ),
            ],
          ),

          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: item.progressRatio,
              minHeight: 7,
              backgroundColor: colors.strokeSubtle,
              valueColor: AlwaysStoppedAnimation<Color>(
                isSettled ? colors.semanticIncome : accent,
              ),
            ),
          ),

          const SizedBox(height: 12),

          // Direct + / - Action Row inside this Person's Cashbook + Ledger toggle
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: widget.onAddPrincipal,
                  icon: const Icon(LucideIcons.plus, size: 15),
                  label: const Text('+ Add'),
                ),
              ),
              if (!isSettled) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton.tonalIcon(
                    onPressed: widget.onRecordInstallment,
                    icon: const Icon(LucideIcons.minus, size: 15),
                    label: Text(isLent ? '- Got Paid' : '- Paid Back'),
                  ),
                ),
              ],
              const SizedBox(width: 4),
              IconButton(
                tooltip: _expanded ? 'Hide ledger' : 'Show ledger history',
                onPressed: () => setState(() => _expanded = !_expanded),
                icon: Icon(
                  _expanded ? LucideIcons.chevronUp : LucideIcons.chevronDown,
                  size: 18,
                  color: colors.textSecondary,
                ),
              ),
            ],
          ),

          if (_expanded) ...[
            const Divider(height: 20),
            for (final inst in item.installments)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: [
                    Icon(
                      inst.kind == 'repayment'
                          ? LucideIcons.minusCircle
                          : LucideIcons.plusCircle,
                      size: 15,
                      color: inst.kind == 'repayment'
                          ? colors.semanticIncome
                          : colors.brandPrimary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            inst.kind == 'repayment'
                                ? (isLent ? 'Paid back (-)' : 'Repaid (-)')
                                : (isLent ? 'Lent (+)' : 'Borrowed (+)'),
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: colors.textPrimary,
                            ),
                          ),
                          Text(
                            '${DateFormatters.shortDate(inst.timestamp.toLocal())}'
                            '${inst.note.isNotEmpty ? ' • ${inst.note}' : ''}',
                            style: TextStyle(
                              fontSize: 11,
                              color: colors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      '${inst.kind == 'repayment' ? '-' : '+'}'
                      '${CurrencyFormatter.format(inst.amountMinor, config: config)}',
                      style: AppTheme.tabularCurrency(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: inst.kind == 'repayment'
                            ? colors.semanticIncome
                            : colors.brandPrimary,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Undo entry',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => widget.onDeleteInstallment(inst),
                      icon: Icon(
                        LucideIcons.trash2,
                        size: 15,
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            // Initial principal entry at creation of this person's Cashbook
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                children: [
                  Icon(
                    LucideIcons.plusCircle,
                    size: 15,
                    color: colors.brandPrimary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isLent ? 'Initial lent (+)' : 'Initial borrowed (+)',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: colors.textPrimary,
                          ),
                        ),
                        Text(
                          '${DateFormatters.shortDate(entry.entryDate.toLocal())}'
                          '${entry.note.isNotEmpty ? ' • ${entry.note}' : ''}',
                          style: TextStyle(
                            fontSize: 11,
                            color: colors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    '+${CurrencyFormatter.format(entry.principalMinor, config: config)}',
                    style: AppTheme.tabularCurrency(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: colors.brandPrimary,
                    ),
                  ),
                  const SizedBox(width: 32),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _EmptyCashbookCard extends StatelessWidget {
  final bool hasEntries;
  final VoidCallback onAdd;

  const _EmptyCashbookCard({
    required this.hasEntries,
    required this.onAdd,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.finColors;
    return BentoCard(
      padding: const EdgeInsets.all(24),
      child: Column(
        children: [
          CategoryBadge(
            iconKey: 'util_cashbook',
            baseColor: colors.brandPrimary,
            size: 52,
            iconSize: 24,
          ),
          const SizedBox(height: 12),
          Text(
            hasEntries ? 'No matching entries' : 'Track Lent & Borrowed Money',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: colors.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            hasEntries
                ? 'Try clearing your search or switching the filter.'
                : 'Record money you lent or borrowed and subtract partial installments anytime as repayments come in.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: colors.textSecondary),
          ),
          if (!hasEntries) ...[
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: onAdd,
              icon: const Icon(LucideIcons.plus, size: 16),
              label: const Text('Add First Entry'),
            ),
          ],
        ],
      ),
    );
  }
}
