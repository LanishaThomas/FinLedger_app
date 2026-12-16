import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/currency_formatter.dart';
import '../../core/utils/date_formatters.dart';
import '../../data/local/finance_dao.dart';
import '../../data/repository/ledger_providers.dart';
import '../transactions/transaction_sheet.dart';

enum _SheetRange { monthly, yearly, allTime }

/// In-app Excel-style spreadsheet viewer for inspecting transactions in a
/// tabular grid without exporting/downloading a file.
class SpreadsheetViewScreen extends ConsumerStatefulWidget {
  const SpreadsheetViewScreen({super.key});

  @override
  ConsumerState<SpreadsheetViewScreen> createState() =>
      _SpreadsheetViewScreenState();
}

class _SpreadsheetViewScreenState extends ConsumerState<SpreadsheetViewScreen> {
  _SheetRange _range = _SheetRange.monthly;
  String _typeFilter = 'all'; // 'all', 'expense', 'income', 'transfer'
  String _search = '';

  static final DateFormat _cellDate = DateFormat('yyyy-MM-dd HH:mm');

  ({DateTime start, DateTime end, String label}) _resolveRange(
    ({int year, int month}) selected,
  ) {
    switch (_range) {
      case _SheetRange.monthly:
        return (
          start: DateTime(selected.year, selected.month, 1),
          end: DateTime(selected.year, selected.month + 1, 1),
          label: DateFormatters.monthYear(selected.year, selected.month),
        );
      case _SheetRange.yearly:
        return (
          start: DateTime(selected.year, 1, 1),
          end: DateTime(selected.year + 1, 1, 1),
          label: 'Year ${selected.year}',
        );
      case _SheetRange.allTime:
        return (
          start: DateTime(1970, 1, 1),
          end: DateTime(2100, 1, 1),
          label: 'All Time',
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.finColors;
    final config = ref.watch(currencyConfigProvider);
    final selected = ref.watch(selectedMonthProvider);
    final dao = ref.watch(financeDaoProvider);
    final resolved = _resolveRange(selected);

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Spreadsheet View'),
            Text(
              resolved.label,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
      body: Column(
        children: [
          // Controls: Range & Type Filters + Search
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final r in [
                        (_SheetRange.monthly, 'Monthly'),
                        (_SheetRange.yearly, 'Yearly'),
                        (_SheetRange.allTime, 'All Time'),
                      ]) ...[
                        ChoiceChip(
                          label: Text(r.$2),
                          selected: _range == r.$1,
                          onSelected: (sel) {
                            if (sel) setState(() => _range = r.$1);
                          },
                        ),
                        const SizedBox(width: 6),
                      ],
                      Container(
                        width: 1,
                        height: 24,
                        margin: const EdgeInsets.symmetric(horizontal: 6),
                        color: colors.strokeSubtle,
                      ),
                      for (final t in [
                        ('all', 'All Types'),
                        ('expense', 'Expense'),
                        ('income', 'Income'),
                        ('transfer', 'Transfer'),
                      ]) ...[
                        ChoiceChip(
                          label: Text(t.$2),
                          selected: _typeFilter == t.$1,
                          onSelected: (sel) {
                            if (sel) setState(() => _typeFilter = t.$1);
                          },
                        ),
                        const SizedBox(width: 6),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  onChanged: (v) => setState(() => _search = v.trim().toLowerCase()),
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: 'Filter cells (note, category, account, amount)...',
                    prefixIcon: Icon(
                      LucideIcons.search,
                      size: 16,
                      color: colors.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Live Excel Grid
          Expanded(
            child: StreamBuilder<List<TransactionWithDetails>>(
              stream: dao.watchTransactionsInRange(
                start: resolved.start,
                end: resolved.end,
              ),
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting &&
                    !snapshot.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.hasError) {
                  return Center(child: Text('Error: ${snapshot.error}'));
                }

                final allRows = snapshot.data ?? const <TransactionWithDetails>[];
                final rows = allRows.where((item) {
                  final tx = item.transaction;
                  if (_typeFilter != 'all' && tx.type != _typeFilter) {
                    return false;
                  }
                  if (_search.isNotEmpty) {
                    final amt = CurrencyFormatter.toMajorDecimalString(
                      tx.amountMinor,
                      decimalPlaces: config.decimalPlaces,
                    );
                    final hay = [
                      tx.note,
                      tx.type,
                      item.account.name,
                      item.destinationAccount?.name ?? '',
                      item.category?.name ?? '',
                      amt,
                    ].join(' ').toLowerCase();
                    if (!hay.contains(_search)) return false;
                  }
                  return true;
                }).toList(growable: false);

                var incomeMinor = 0;
                var expenseMinor = 0;
                for (final r in rows) {
                  if (r.transaction.type == 'income') {
                    incomeMinor += r.transaction.amountMinor;
                  } else if (r.transaction.type == 'expense') {
                    expenseMinor += r.transaction.amountMinor;
                  }
                }

                return Column(
                  children: [
                    // Summary Status Strip
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: colors.surfaceCardSubtle,
                        border: Border.symmetric(
                          horizontal: BorderSide(color: colors.strokeSubtle),
                        ),
                      ),
                      child: Wrap(
                        spacing: 16,
                        runSpacing: 4,
                        children: [
                          Text(
                            'Rows: ${rows.length}',
                            style: Theme.of(context).textTheme.labelMedium,
                          ),
                          Text(
                            'In: ${CurrencyFormatter.format(incomeMinor, config: config)}',
                            style: AppTheme.tabularCurrency(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: colors.semanticIncome,
                            ),
                          ),
                          Text(
                            'Out: ${CurrencyFormatter.format(expenseMinor, config: config)}',
                            style: AppTheme.tabularCurrency(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: colors.semanticExpense,
                            ),
                          ),
                          Text(
                            'Net: ${CurrencyFormatter.formatSignedDelta(incomeMinor - expenseMinor, config: config)}',
                            style: AppTheme.tabularCurrency(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: (incomeMinor - expenseMinor) >= 0
                                  ? colors.semanticIncome
                                  : colors.semanticExpense,
                            ),
                          ),
                        ],
                      ),
                    ),

                    if (rows.isEmpty)
                      Expanded(
                        child: Center(
                          child: Text(
                            'No matching transactions for ${resolved.label}.',
                            style: Theme.of(context).textTheme.bodyMedium,
                          ),
                        ),
                      )
                    else
                      Expanded(
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: SizedBox(
                            width: 910,
                            child: Column(
                              children: [
                                // Sticky Spreadsheet Header Row
                                Container(
                                  color: colors.brandPrimary
                                      .withValues(alpha: 0.1),
                                  child: Row(
                                    children: const [
                                      _SheetCell('#', width: 46, isHeader: true),
                                      _SheetCell('Date & Time', width: 138, isHeader: true),
                                      _SheetCell('Type', width: 88, isHeader: true),
                                      _SheetCell('Category', width: 130, isHeader: true),
                                      _SheetCell('Account', width: 130, isHeader: true),
                                      _SheetCell('To Account', width: 120, isHeader: true),
                                      _SheetCell(
                                        'Amount',
                                        width: 118,
                                        isHeader: true,
                                        alignRight: true,
                                      ),
                                      _SheetCell('Note', width: 140, isHeader: true),
                                    ],
                                  ),
                                ),

                                // Virtualized Data Rows
                                Expanded(
                                  child: ListView.builder(
                                    itemCount: rows.length,
                                    itemBuilder: (context, index) {
                                      final item = rows[index];
                                      final tx = item.transaction;
                                      final isTransfer = tx.type == 'transfer';
                                      final isIncome = tx.type == 'income';

                                      final amountColor = isTransfer
                                          ? colors.semanticTransfer
                                          : isIncome
                                              ? colors.semanticIncome
                                              : colors.semanticExpense;

                                      final amountText = isTransfer
                                          ? CurrencyFormatter.format(
                                              tx.amountMinor,
                                              config: config,
                                            )
                                          : CurrencyFormatter.formatSignedDelta(
                                              isIncome
                                                  ? tx.amountMinor
                                                  : -tx.amountMinor,
                                              config: config,
                                            );

                                      final rowBg = index.isEven
                                          ? colors.surfaceCard
                                          : colors.surfaceCanvas;

                                      return InkWell(
                                        onTap: () => showTransactionModalSheet(
                                          context,
                                          initial: item,
                                        ),
                                        child: Container(
                                          color: rowBg,
                                          child: Row(
                                            children: [
                                              _SheetCell(
                                                '${index + 1}',
                                                width: 46,
                                                color: colors.textSecondary,
                                              ),
                                              _SheetCell(
                                                _cellDate.format(
                                                  tx.timestamp.toLocal(),
                                                ),
                                                width: 138,
                                                tabular: true,
                                              ),
                                              _SheetCell(
                                                tx.type.toUpperCase(),
                                                width: 88,
                                                color: amountColor,
                                                bold: true,
                                              ),
                                              _SheetCell(
                                                isTransfer
                                                    ? 'Transfer'
                                                    : (item.category?.name ??
                                                        'Uncategorized'),
                                                width: 130,
                                              ),
                                              _SheetCell(
                                                item.account.name,
                                                width: 130,
                                              ),
                                              _SheetCell(
                                                item.destinationAccount?.name ??
                                                    '—',
                                                width: 120,
                                                color: item.destinationAccount ==
                                                        null
                                                    ? colors.textSecondary
                                                    : null,
                                              ),
                                              _SheetCell(
                                                amountText,
                                                width: 118,
                                                alignRight: true,
                                                tabular: true,
                                                bold: true,
                                                color: amountColor,
                                              ),
                                              _SheetCell(
                                                tx.note.isEmpty ? '—' : tx.note,
                                                width: 140,
                                                color: tx.note.isEmpty
                                                    ? colors.textSecondary
                                                    : null,
                                              ),
                                            ],
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _SheetCell extends StatelessWidget {
  final String text;
  final double width;
  final bool isHeader;
  final bool alignRight;
  final bool tabular;
  final bool bold;
  final Color? color;

  const _SheetCell(
    this.text, {
    required this.width,
    this.isHeader = false,
    this.alignRight = false,
    this.tabular = false,
    this.bold = false,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.finColors;
    final style = tabular
        ? AppTheme.tabularCurrency(
            fontSize: isHeader ? 12 : 12.5,
            fontWeight:
                (isHeader || bold) ? FontWeight.w700 : FontWeight.w500,
            color: color ?? colors.textPrimary,
          )
        : TextStyle(
            fontFamily: AppTheme.fontFamily,
            fontSize: isHeader ? 12 : 12.5,
            fontWeight:
                (isHeader || bold) ? FontWeight.w700 : FontWeight.w400,
            color: color ?? colors.textPrimary,
          );

    return Container(
      width: width,
      height: isHeader ? 40 : 42,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      alignment: alignRight ? Alignment.centerRight : Alignment.centerLeft,
      decoration: BoxDecoration(
        border: Border(
          right: BorderSide(color: colors.strokeSubtle),
          bottom: BorderSide(color: colors.strokeSubtle),
        ),
      ),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: style,
      ),
    );
  }
}
