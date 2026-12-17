import 'dart:convert';
import 'dart:io';

import 'package:csv/csv.dart';
import 'package:drift/drift.dart' show Value;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';

import '../../data/local/database.dart';
import '../../data/local/finance_dao.dart';
import 'currency_formatter.dart';
import 'date_formatters.dart';

/// Counts of restored entities returned after a JSON cold backup import.
class BackupRestoreSummary {
  final int accountsCount;
  final int categoriesCount;
  final int transactionsCount;
  final int budgetsCount;
  final int billsCount;
  final int savingsGoalsCount;
  final int cashbookEntriesCount;
  final int cashbookInstallmentsCount;

  const BackupRestoreSummary({
    required this.accountsCount,
    required this.categoriesCount,
    required this.transactionsCount,
    required this.budgetsCount,
    this.billsCount = 0,
    this.savingsGoalsCount = 0,
    this.cashbookEntriesCount = 0,
    this.cashbookInstallmentsCount = 0,
  });

  int get totalCount =>
      accountsCount +
      categoriesCount +
      transactionsCount +
      budgetsCount +
      billsCount +
      savingsGoalsCount +
      cashbookEntriesCount +
      cashbookInstallmentsCount;
}

/// Data portability engine for JSON Cold Backups (SAF), RFC 4180 CSV exports,
/// and multi-page PDF Monthly Financial Statements (`FR-07`).
class DataPortabilityService {
  final FinanceDao dao;

  DataPortabilityService({required this.dao});

  // ---------------------------------------------------------------------------
  // 1. JSON Cold Backup & Restore (Android SAF)
  // ---------------------------------------------------------------------------

  Future<String> buildBackupJsonString() async {
    final snapshot = await dao.fetchBackupSnapshot();
    final payload = {
      'app': 'FinLedger',
      'schemaVersion': 1,
      'exportedAt': DateTime.now().toUtc().toIso8601String(),
      'accounts': snapshot.accounts
          .map(
            (a) => {
              'id': a.id,
              'name': a.name,
              'type': a.type,
              'currencyCode': a.currencyCode,
              'initialBalanceMinor': a.initialBalanceMinor,
              'iconKey': a.iconKey,
              'colorValue': a.colorValue,
              'isExcludedFromNetWorth': a.isExcludedFromNetWorth,
              'isArchived': a.isArchived,
              'createdAt': a.createdAt.toUtc().toIso8601String(),
              'updatedAt': a.updatedAt.toUtc().toIso8601String(),
            },
          )
          .toList(growable: false),
      'categories': snapshot.categories
          .map(
            (c) => {
              'id': c.id,
              'name': c.name,
              'type': c.type,
              'iconKey': c.iconKey,
              'colorValue': c.colorValue,
              'isArchived': c.isArchived,
              'createdAt': c.createdAt.toUtc().toIso8601String(),
              'updatedAt': c.updatedAt.toUtc().toIso8601String(),
            },
          )
          .toList(growable: false),
      'transactions': snapshot.transactions
          .map(
            (t) => {
              'id': t.id,
              'amountMinor': t.amountMinor,
              'type': t.type,
              'accountId': t.accountId,
              'toAccountId': t.toAccountId,
              'categoryId': t.categoryId,
              'goalId': t.goalId,
              'timestamp': t.timestamp.toUtc().toIso8601String(),
              'note': t.note,
              'createdAt': t.createdAt.toUtc().toIso8601String(),
              'updatedAt': t.updatedAt.toUtc().toIso8601String(),
            },
          )
          .toList(growable: false),
      'budgets': snapshot.budgets
          .map(
            (b) => {
              'id': b.id,
              'categoryId': b.categoryId,
              'limitAmountMinor': b.limitAmountMinor,
              'yearMonth': b.yearMonth,
              'createdAt': b.createdAt.toUtc().toIso8601String(),
              'updatedAt': b.updatedAt.toUtc().toIso8601String(),
            },
          )
          .toList(growable: false),
      'bills': snapshot.bills
          .map(
            (b) => {
              'id': b.id,
              'title': b.title,
              'amountMinor': b.amountMinor,
              'frequency': b.frequency,
              'nextDueDate': b.nextDueDate.toUtc().toIso8601String(),
              'reminderDaysBefore': b.reminderDaysBefore,
              'reminderHour': b.reminderHour,
              'reminderMinute': b.reminderMinute,
              'accountId': b.accountId,
              'categoryId': b.categoryId,
              'iconKey': b.iconKey,
              'colorValue': b.colorValue,
              'isActive': b.isActive,
              'note': b.note,
              'createdAt': b.createdAt.toUtc().toIso8601String(),
              'updatedAt': b.updatedAt.toUtc().toIso8601String(),
            },
          )
          .toList(growable: false),
      'billPayments': snapshot.billPayments
          .map(
            (p) => {
              'id': p.id,
              'billId': p.billId,
              'periodKey': p.periodKey,
              'amountMinor': p.amountMinor,
              'accountId': p.accountId,
              'transactionId': p.transactionId,
              'paidAt': p.paidAt.toUtc().toIso8601String(),
              'createdAt': p.createdAt.toUtc().toIso8601String(),
              'updatedAt': p.updatedAt.toUtc().toIso8601String(),
            },
          )
          .toList(growable: false),
      'savingsGoals': snapshot.savingsGoals
          .map(
            (g) => {
              'id': g.id,
              'title': g.title,
              'targetAmountMinor': g.targetAmountMinor,
              'defaultDailyAmountMinor': g.defaultDailyAmountMinor,
              'fromAccountId': g.fromAccountId,
              'toAccountId': g.toAccountId,
              'targetDate': g.targetDate?.toUtc().toIso8601String(),
              'reminderEnabled': g.reminderEnabled,
              'reminderHour': g.reminderHour,
              'reminderMinute': g.reminderMinute,
              'iconKey': g.iconKey,
              'colorValue': g.colorValue,
              'createdAt': g.createdAt.toUtc().toIso8601String(),
              'updatedAt': g.updatedAt.toUtc().toIso8601String(),
            },
          )
          .toList(growable: false),
      'cashbookEntries': snapshot.cashbookEntries
          .map(
            (e) => {
              'id': e.id,
              'personName': e.personName,
              'direction': e.direction,
              'principalMinor': e.principalMinor,
              'accountId': e.accountId,
              'entryDate': e.entryDate.toUtc().toIso8601String(),
              'dueDate': e.dueDate?.toUtc().toIso8601String(),
              'note': e.note,
              'createdAt': e.createdAt.toUtc().toIso8601String(),
              'updatedAt': e.updatedAt.toUtc().toIso8601String(),
            },
          )
          .toList(growable: false),
      'cashbookInstallments': snapshot.cashbookInstallments
          .map(
            (i) => {
              'id': i.id,
              'entryId': i.entryId,
              'amountMinor': i.amountMinor,
              'kind': i.kind,
              'accountId': i.accountId,
              'timestamp': i.timestamp.toUtc().toIso8601String(),
              'note': i.note,
              'createdAt': i.createdAt.toUtc().toIso8601String(),
              'updatedAt': i.updatedAt.toUtc().toIso8601String(),
            },
          )
          .toList(growable: false),
    };
    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  /// Exports a full JSON cold backup via Storage Access Framework (`saveFile`)
  /// and falls back to OS share sheet if unsupported on the host platform.
  Future<bool> exportJsonBackup() async {
    final jsonString = await buildBackupJsonString();
    final bytes = Uint8List.fromList(utf8.encode(jsonString));
    final stamp = DateTime.now().toIso8601String().split('T').first;
    final fileName = 'finledger_backup_$stamp.json';

    return _saveOrShareBytes(
      bytes: bytes,
      fileName: fileName,
      mimeType: 'application/json',
      dialogTitle: 'Save FinLedger JSON Backup',
    );
  }

  /// Opens a `.json` backup via SAF (`FilePicker`) and atomically restores it.
  Future<BackupRestoreSummary?> pickAndRestoreJsonBackup() async {
    final picked = await FilePicker.pickFile(
      dialogTitle: 'Select FinLedger JSON Backup',
      type: FileType.custom,
      allowedExtensions: const ['json'],
    );
    if (picked == null) return null;

    final rawBytes = await picked.readAsBytes();
    final content = utf8.decode(rawBytes);

    return restoreFromJsonString(content);
  }

  /// Parses and validates [rawJson] and atomically restores all tables.
  Future<BackupRestoreSummary> restoreFromJsonString(String rawJson) async {
    final decoded = jsonDecode(rawJson);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Invalid FinLedger backup JSON object.');
    }

    final rawAccounts = decoded['accounts'];
    final rawCategories = decoded['categories'];
    final rawTransactions = decoded['transactions'];
    final rawBudgets = decoded['budgets'];

    if (rawAccounts is! List ||
        rawCategories is! List ||
        rawTransactions is! List ||
        rawBudgets is! List) {
      throw const FormatException(
        'Backup file is missing required FinLedger ledger arrays.',
      );
    }

    final now = DateTime.now().toUtc();

    final accountsList = rawAccounts.map((item) {
      final m = Map<String, dynamic>.from(item as Map);
      return AccountsCompanion(
        id: Value(m['id'] as String),
        name: Value(m['name'] as String),
        type: Value(m['type'] as String),
        currencyCode: Value(m['currencyCode'] as String? ?? 'USD'),
        initialBalanceMinor:
            Value((m['initialBalanceMinor'] as num? ?? 0).toInt()),
        iconKey: Value(m['iconKey'] as String? ?? 'account_bank'),
        colorValue: Value((m['colorValue'] as num? ?? 0xFF4F46E5).toInt()),
        isExcludedFromNetWorth:
            Value(m['isExcludedFromNetWorth'] as bool? ?? false),
        isArchived: Value(m['isArchived'] as bool? ?? false),
        createdAt: Value(
          DateTime.tryParse(m['createdAt'] as String? ?? '')?.toUtc() ?? now,
        ),
        updatedAt: Value(now),
        isDeleted: const Value(false),
      );
    }).toList(growable: false);

    final categoriesList = rawCategories.map((item) {
      final m = Map<String, dynamic>.from(item as Map);
      return CategoriesCompanion(
        id: Value(m['id'] as String),
        name: Value(m['name'] as String),
        type: Value(m['type'] as String),
        iconKey: Value(m['iconKey'] as String? ?? 'cat_shopping'),
        colorValue: Value((m['colorValue'] as num? ?? 0xFF64748B).toInt()),
        isArchived: Value(m['isArchived'] as bool? ?? false),
        createdAt: Value(
          DateTime.tryParse(m['createdAt'] as String? ?? '')?.toUtc() ?? now,
        ),
        updatedAt: Value(now),
        isDeleted: const Value(false),
      );
    }).toList(growable: false);

    final transactionsList = rawTransactions.map((item) {
      final m = Map<String, dynamic>.from(item as Map);
      return TransactionsCompanion(
        id: Value(m['id'] as String),
        amountMinor: Value((m['amountMinor'] as num).toInt()),
        type: Value(m['type'] as String),
        accountId: Value(m['accountId'] as String),
        toAccountId: Value(m['toAccountId'] as String?),
        categoryId: Value(m['categoryId'] as String?),
        goalId: Value(m['goalId'] as String?),
        timestamp: Value(DateTime.parse(m['timestamp'] as String).toUtc()),
        note: Value(m['note'] as String? ?? ''),
        createdAt: Value(
          DateTime.tryParse(m['createdAt'] as String? ?? '')?.toUtc() ?? now,
        ),
        updatedAt: Value(now),
        isDeleted: const Value(false),
      );
    }).toList(growable: false);

    final budgetsList = rawBudgets.map((item) {
      final m = Map<String, dynamic>.from(item as Map);
      return BudgetsCompanion(
        id: Value(m['id'] as String),
        categoryId: Value(m['categoryId'] as String),
        limitAmountMinor: Value((m['limitAmountMinor'] as num).toInt()),
        yearMonth: Value(m['yearMonth'] as String),
        createdAt: Value(
          DateTime.tryParse(m['createdAt'] as String? ?? '')?.toUtc() ?? now,
        ),
        updatedAt: Value(now),
        isDeleted: const Value(false),
      );
    }).toList(growable: false);

    final rawBills = decoded['bills'];
    final billsList = (rawBills is List ? rawBills : const []).map((item) {
      final m = Map<String, dynamic>.from(item as Map);
      return BillsCompanion(
        id: Value(m['id'] as String),
        title: Value(m['title'] as String),
        amountMinor: Value((m['amountMinor'] as num).toInt()),
        frequency: Value(m['frequency'] as String),
        nextDueDate: Value(DateTime.parse(m['nextDueDate'] as String).toUtc()),
        reminderDaysBefore:
            Value((m['reminderDaysBefore'] as num?)?.toInt() ?? 1),
        reminderHour: Value((m['reminderHour'] as num?)?.toInt() ?? 9),
        reminderMinute: Value((m['reminderMinute'] as num?)?.toInt() ?? 0),
        accountId: Value(m['accountId'] as String?),
        categoryId: Value(m['categoryId'] as String?),
        iconKey: Value(m['iconKey'] as String? ?? 'cat_utilities'),
        colorValue: Value((m['colorValue'] as num?)?.toInt() ?? 0xFF4F46E5),
        isActive: Value(m['isActive'] as bool? ?? true),
        note: Value(m['note'] as String? ?? ''),
        createdAt: Value(
          DateTime.tryParse(m['createdAt'] as String? ?? '')?.toUtc() ?? now,
        ),
        updatedAt: Value(now),
        isDeleted: const Value(false),
      );
    }).toList(growable: false);

    final rawGoals = decoded['savingsGoals'];
    final savingsGoalsList =
        (rawGoals is List ? rawGoals : const []).map((item) {
      final m = Map<String, dynamic>.from(item as Map);
      final rawTargetDate = m['targetDate'] as String?;
      return SavingsGoalsCompanion(
        id: Value(m['id'] as String),
        title: Value(m['title'] as String),
        targetAmountMinor: Value((m['targetAmountMinor'] as num).toInt()),
        defaultDailyAmountMinor:
            Value((m['defaultDailyAmountMinor'] as num).toInt()),
        fromAccountId: Value(m['fromAccountId'] as String),
        toAccountId: Value(m['toAccountId'] as String),
        targetDate: Value(
          rawTargetDate != null ? DateTime.parse(rawTargetDate).toUtc() : null,
        ),
        reminderEnabled: Value(m['reminderEnabled'] as bool? ?? true),
        reminderHour: Value((m['reminderHour'] as num?)?.toInt() ?? 20),
        reminderMinute: Value((m['reminderMinute'] as num?)?.toInt() ?? 0),
        iconKey: Value(m['iconKey'] as String? ?? 'util_savings'),
        colorValue: Value((m['colorValue'] as num?)?.toInt() ?? 0xFF10B981),
        createdAt: Value(
          DateTime.tryParse(m['createdAt'] as String? ?? '')?.toUtc() ?? now,
        ),
        updatedAt: Value(now),
        isDeleted: const Value(false),
      );
    }).toList(growable: false);

    final rawCbEntries = decoded['cashbookEntries'];
    final cashbookEntriesList =
        (rawCbEntries is List ? rawCbEntries : const []).map((item) {
      final m = Map<String, dynamic>.from(item as Map);
      final rawDueDate = m['dueDate'] as String?;
      return CashbookEntriesCompanion(
        id: Value(m['id'] as String),
        personName: Value(m['personName'] as String),
        direction: Value(m['direction'] as String),
        principalMinor: Value((m['principalMinor'] as num).toInt()),
        accountId: Value(m['accountId'] as String?),
        entryDate: Value(DateTime.parse(m['entryDate'] as String).toUtc()),
        dueDate: Value(
          rawDueDate != null ? DateTime.parse(rawDueDate).toUtc() : null,
        ),
        note: Value(m['note'] as String? ?? ''),
        createdAt: Value(
          DateTime.tryParse(m['createdAt'] as String? ?? '')?.toUtc() ?? now,
        ),
        updatedAt: Value(now),
        isDeleted: const Value(false),
      );
    }).toList(growable: false);

    final rawCbInstallments = decoded['cashbookInstallments'];
    final cashbookInstallmentsList =
        (rawCbInstallments is List ? rawCbInstallments : const []).map((item) {
      final m = Map<String, dynamic>.from(item as Map);
      return CashbookInstallmentsCompanion(
        id: Value(m['id'] as String),
        entryId: Value(m['entryId'] as String),
        amountMinor: Value((m['amountMinor'] as num).toInt()),
        kind: Value(m['kind'] as String? ?? 'repayment'),
        accountId: Value(m['accountId'] as String?),
        timestamp: Value(DateTime.parse(m['timestamp'] as String).toUtc()),
        note: Value(m['note'] as String? ?? ''),
        createdAt: Value(
          DateTime.tryParse(m['createdAt'] as String? ?? '')?.toUtc() ?? now,
        ),
        updatedAt: Value(now),
        isDeleted: const Value(false),
      );
    }).toList(growable: false);

    final rawBillPayments = decoded['billPayments'];
    final billPaymentsList =
        (rawBillPayments is List ? rawBillPayments : const []).map((item) {
      final m = Map<String, dynamic>.from(item as Map);
      return BillPaymentsCompanion(
        id: Value(m['id'] as String),
        billId: Value(m['billId'] as String),
        periodKey: Value(m['periodKey'] as String),
        amountMinor: Value((m['amountMinor'] as num).toInt()),
        accountId: Value(m['accountId'] as String?),
        transactionId: Value(m['transactionId'] as String?),
        paidAt: Value(DateTime.parse(m['paidAt'] as String).toUtc()),
        createdAt: Value(
          DateTime.tryParse(m['createdAt'] as String? ?? '')?.toUtc() ?? now,
        ),
        updatedAt: Value(now),
        isDeleted: const Value(false),
      );
    }).toList(growable: false);

    await dao.restoreBackupSnapshot(
      accountsList: accountsList,
      categoriesList: categoriesList,
      transactionsList: transactionsList,
      budgetsList: budgetsList,
      billsList: billsList,
      billPaymentsList: billPaymentsList,
      savingsGoalsList: savingsGoalsList,
      cashbookEntriesList: cashbookEntriesList,
      cashbookInstallmentsList: cashbookInstallmentsList,
    );

    return BackupRestoreSummary(
      accountsCount: accountsList.length,
      categoriesCount: categoriesList.length,
      transactionsCount: transactionsList.length,
      budgetsCount: budgetsList.length,
      billsCount: billsList.length,
      savingsGoalsCount: savingsGoalsList.length,
      cashbookEntriesCount: cashbookEntriesList.length,
      cashbookInstallmentsCount: cashbookInstallmentsList.length,
    );
  }

  // ---------------------------------------------------------------------------
  // 2. RFC 4180 CSV Export
  // ---------------------------------------------------------------------------

  /// Generates an RFC 4180 compliant CSV string for [records].
  String buildCsvString(
    List<TransactionWithDetails> records,
    CurrencyConfig config,
  ) {
    final rows = <List<dynamic>>[
      [
        'ID',
        'Timestamp (UTC)',
        'Type',
        'Account',
        'Destination Account',
        'Category',
        'Amount',
        'Formatted Amount',
        'Currency',
        'Note',
      ],
      for (final item in records)
        [
          item.transaction.id,
          item.transaction.timestamp.toUtc().toIso8601String(),
          item.transaction.type,
          item.account.name,
          item.destinationAccount?.name ?? '',
          item.category?.name ??
              (item.transaction.type == 'transfer' ? 'Transfer' : 'Uncategorized'),
          CurrencyFormatter.toMajorDecimalString(
            item.transaction.type == 'expense'
                ? -item.transaction.amountMinor
                : item.transaction.amountMinor,
            decimalPlaces: config.decimalPlaces,
          ),
          item.transaction.type == 'transfer'
              ? CurrencyFormatter.format(
                  item.transaction.amountMinor,
                  config: config,
                )
              : CurrencyFormatter.formatSignedDelta(
                  item.transaction.type == 'expense'
                      ? -item.transaction.amountMinor
                      : item.transaction.amountMinor,
                  config: config,
                ),
          config.code,
          item.transaction.note,
        ],
    ];

    return const ListToCsvConverter(
      fieldDelimiter: ',',
      textDelimiter: '"',
      eol: '\r\n',
    ).convert(rows);
  }

  /// Encodes CSV with a UTF-8 BOM (`0xEF, 0xBB, 0xBF`) so Excel displays
  /// currency symbols like `₹`, `€`, `£`, `¥` without mojibake.
  Uint8List buildCsvBytes(
    List<TransactionWithDetails> records,
    CurrencyConfig config,
  ) {
    final csvBytes = utf8.encode(buildCsvString(records, config));
    return Uint8List.fromList([0xEF, 0xBB, 0xBF, ...csvBytes]);
  }

  Future<bool> exportMonthlyCsv({
    required int year,
    required int month,
    required CurrencyConfig config,
  }) {
    final start = DateTime(year, month, 1);
    final end = DateTime(year, month + 1, 1);
    final ym = DateFormatters.yearMonthKey(year, month);
    return exportPeriodCsv(
      start: start,
      end: end,
      fileSlug: ym,
      config: config,
    );
  }

  Future<bool> exportYearlyCsv({
    required int year,
    required CurrencyConfig config,
  }) {
    return exportPeriodCsv(
      start: DateTime(year, 1, 1),
      end: DateTime(year + 1, 1, 1),
      fileSlug: '$year',
      config: config,
    );
  }

  Future<bool> exportPeriodCsv({
    required DateTime start,
    required DateTime end,
    required String fileSlug,
    required CurrencyConfig config,
  }) async {
    final records = await dao.fetchTransactionsInRange(start: start, end: end);
    final bytes = buildCsvBytes(records, config);

    return _saveOrShareBytes(
      bytes: bytes,
      fileName: 'finledger_statement_$fileSlug.csv',
      mimeType: 'text/csv',
      dialogTitle: 'Export Ledger CSV ($fileSlug)',
    );
  }

  // ---------------------------------------------------------------------------
  // 3. Formatted Multi-Page PDF Financial Statement (Monthly & Yearly)
  // ---------------------------------------------------------------------------

  Future<Uint8List> buildMonthlyStatementPdf({
    required int year,
    required int month,
    required CurrencyConfig config,
  }) {
    return buildPeriodStatementPdf(
      start: DateTime(year, month, 1),
      end: DateTime(year, month + 1, 1),
      periodLabel: DateFormatters.monthYear(year, month),
      config: config,
    );
  }

  Future<Uint8List> buildYearlyStatementPdf({
    required int year,
    required CurrencyConfig config,
  }) {
    return buildPeriodStatementPdf(
      start: DateTime(year, 1, 1),
      end: DateTime(year + 1, 1, 1),
      periodLabel: 'Full Year $year',
      config: config,
    );
  }

  Future<pw.ThemeData?> _loadPdfTheme() async {
    try {
      final regularData = await rootBundle.load('assets/fonts/Roboto-Regular.ttf');
      final boldData = await rootBundle.load('assets/fonts/Roboto-Bold.ttf');
      return pw.ThemeData.withFont(
        base: pw.Font.ttf(regularData),
        bold: pw.Font.ttf(boldData),
      );
    } catch (_) {
      return null;
    }
  }

  Future<Uint8List> buildPeriodStatementPdf({
    required DateTime start,
    required DateTime end,
    required String periodLabel,
    required CurrencyConfig config,
  }) async {
    final records = await dao.fetchTransactionsInRange(start: start, end: end);
    final summary = await dao.watchSummaryInRange(start: start, end: end).first;
    final breakdown = await dao
        .watchCategoryBreakdownInRange(start: start, end: end)
        .first;
    final accounts = await dao.watchAccountsWithBalances().first;
    final pdfTheme = await _loadPdfTheme();

    final doc = pw.Document(
      title: 'FinLedger Statement $periodLabel',
      author: 'FinLedger',
      theme: pdfTheme,
    );

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(28),
        header: (context) => pw.Padding(
          padding: const pw.EdgeInsets.only(bottom: 12),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    'FinLedger Statement',
                    style: pw.TextStyle(
                      fontSize: 18,
                      fontWeight: pw.FontWeight.bold,
                      color: PdfColor.fromInt(0xFF0F172A),
                    ),
                  ),
                  pw.Text(
                    '$periodLabel | Currency: ${config.code}',
                    style: pw.TextStyle(
                      fontSize: 10,
                      color: PdfColor.fromInt(0xFF64748B),
                    ),
                  ),
                ],
              ),
              pw.Text(
                'Page ${context.pageNumber} of ${context.pagesCount}',
                style: pw.TextStyle(
                  fontSize: 9,
                  color: PdfColor.fromInt(0xFF64748B),
                ),
              ),
            ],
          ),
        ),
        build: (context) => [
          // Balance Summary Card
          pw.Container(
            padding: const pw.EdgeInsets.all(14),
            decoration: pw.BoxDecoration(
              color: PdfColor.fromInt(0xFFF6F8FB),
              borderRadius: pw.BorderRadius.circular(8),
              border: pw.Border.all(color: PdfColor.fromInt(0xFFE2E8F0)),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                _pdfSummaryMetric(
                  'Total Income',
                  CurrencyFormatter.format(summary.incomeMinor, config: config),
                  0xFF10B981,
                ),
                _pdfSummaryMetric(
                  'Total Expense',
                  CurrencyFormatter.format(
                    summary.expenseMinor,
                    config: config,
                  ),
                  0xFFF43F5E,
                ),
                _pdfSummaryMetric(
                  'Net Balance',
                  CurrencyFormatter.formatSignedDelta(
                    summary.netBalanceMinor,
                    config: config,
                  ),
                  summary.netBalanceMinor >= 0 ? 0xFF10B981 : 0xFFF43F5E,
                ),
              ],
            ),
          ),
          pw.SizedBox(height: 16),

          // Account Balances Snapshot
          if (accounts.isNotEmpty) ...[
            pw.Text(
              'Account Balances',
              style: pw.TextStyle(
                fontSize: 13,
                fontWeight: pw.FontWeight.bold,
                color: PdfColor.fromInt(0xFF0F172A),
              ),
            ),
            pw.SizedBox(height: 6),
            pw.TableHelper.fromTextArray(
              headerStyle: pw.TextStyle(
                fontSize: 9,
                fontWeight: pw.FontWeight.bold,
                color: PdfColor.fromInt(0xFF0F172A),
              ),
              cellStyle: const pw.TextStyle(fontSize: 9),
              headerDecoration: pw.BoxDecoration(
                color: PdfColor.fromInt(0xFFF1F5F9),
              ),
              headers: const ['Account', 'Archetype', 'Balance'],
              data: [
                for (final a in accounts)
                  [
                    a.account.name,
                    a.account.type.toUpperCase(),
                    CurrencyFormatter.format(
                      a.currentBalanceMinor,
                      config: config,
                    ),
                  ],
              ],
            ),
            pw.SizedBox(height: 16),
          ],

          // Category Expense Breakdown
          if (breakdown.isNotEmpty) ...[
            pw.Text(
              'Expense Category Breakdown',
              style: pw.TextStyle(
                fontSize: 13,
                fontWeight: pw.FontWeight.bold,
                color: PdfColor.fromInt(0xFF0F172A),
              ),
            ),
            pw.SizedBox(height: 6),
            pw.TableHelper.fromTextArray(
              headerStyle: pw.TextStyle(
                fontSize: 9,
                fontWeight: pw.FontWeight.bold,
                color: PdfColor.fromInt(0xFF0F172A),
              ),
              cellStyle: const pw.TextStyle(fontSize: 9),
              headerDecoration: pw.BoxDecoration(
                color: PdfColor.fromInt(0xFFF1F5F9),
              ),
              headers: const ['Category', 'Share', 'Amount'],
              data: [
                for (final item in breakdown)
                  [
                    item.displayLabel,
                    '${item.percentage.toStringAsFixed(1)}%',
                    CurrencyFormatter.format(item.totalMinor, config: config),
                  ],
              ],
            ),
            pw.SizedBox(height: 16),
          ],

          // Transaction Ledger
          pw.Text(
            'Transactions (${records.length})',
            style: pw.TextStyle(
              fontSize: 13,
              fontWeight: pw.FontWeight.bold,
              color: PdfColor.fromInt(0xFF0F172A),
            ),
          ),
          pw.SizedBox(height: 6),
          if (records.isEmpty)
            pw.Text(
              'No transactions recorded for this period.',
              style: pw.TextStyle(
                fontSize: 10,
                color: PdfColor.fromInt(0xFF64748B),
              ),
            )
          else
            pw.TableHelper.fromTextArray(
              headerStyle: pw.TextStyle(
                fontSize: 8.5,
                fontWeight: pw.FontWeight.bold,
                color: PdfColor.fromInt(0xFF0F172A),
              ),
              cellStyle: const pw.TextStyle(fontSize: 8.5),
              headerDecoration: pw.BoxDecoration(
                color: PdfColor.fromInt(0xFFF1F5F9),
              ),
              headers: const [
                'Date',
                'Type',
                'Category',
                'Account',
                'Note',
                'Amount',
              ],
              data: [
                for (final item in records)
                  [
                    DateFormatters.shortDate(item.transaction.timestamp),
                    item.transaction.type.toUpperCase(),
                    item.transaction.type == 'transfer'
                        ? 'Transfer'
                        : (item.category?.name ?? 'Uncategorized'),
                    item.transaction.type == 'transfer'
                        ? '${item.account.name} -> ${item.destinationAccount?.name ?? ''}'
                        : item.account.name,
                    item.transaction.note,
                    CurrencyFormatter.formatSignedDelta(
                      item.transaction.type == 'expense'
                          ? -item.transaction.amountMinor
                          : item.transaction.amountMinor,
                      config: config,
                    ),
                  ],
              ],
            ),
        ],
      ),
    );

    return doc.save();
  }

  pw.Widget _pdfSummaryMetric(String label, String value, int hexColor) {
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Text(
          label,
          style: pw.TextStyle(
            fontSize: 9,
            color: PdfColor.fromInt(0xFF64748B),
          ),
        ),
        pw.SizedBox(height: 3),
        pw.Text(
          value,
          style: pw.TextStyle(
            fontSize: 14,
            fontWeight: pw.FontWeight.bold,
            color: PdfColor.fromInt(hexColor),
          ),
        ),
      ],
    );
  }

  Future<void> presentMonthlyPdfStatement({
    required int year,
    required int month,
    required CurrencyConfig config,
  }) {
    final ym = DateFormatters.yearMonthKey(year, month);
    return presentPeriodPdfStatement(
      start: DateTime(year, month, 1),
      end: DateTime(year, month + 1, 1),
      periodLabel: DateFormatters.monthYear(year, month),
      fileSlug: ym,
      config: config,
    );
  }

  Future<void> presentYearlyPdfStatement({
    required int year,
    required CurrencyConfig config,
  }) {
    return presentPeriodPdfStatement(
      start: DateTime(year, 1, 1),
      end: DateTime(year + 1, 1, 1),
      periodLabel: 'Full Year $year',
      fileSlug: '$year',
      config: config,
    );
  }

  Future<void> presentPeriodPdfStatement({
    required DateTime start,
    required DateTime end,
    required String periodLabel,
    required String fileSlug,
    required CurrencyConfig config,
  }) async {
    await Printing.layoutPdf(
      name: 'FinLedger_Statement_$fileSlug.pdf',
      onLayout: (_) => buildPeriodStatementPdf(
        start: start,
        end: end,
        periodLabel: periodLabel,
        config: config,
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Shared SAF Save / Share Helper
  // ---------------------------------------------------------------------------

  Future<bool> _saveOrShareBytes({
    required Uint8List bytes,
    required String fileName,
    required String mimeType,
    required String dialogTitle,
    Rect? sharePositionOrigin,
  }) async {
    try {
      final savedUri = await FilePicker.saveFile(
        dialogTitle: dialogTitle,
        fileName: fileName,
        bytes: bytes,
        mimeType: mimeType,
      );
      return savedUri != null;
    } catch (_) {
      // Fallback: write to temporary app directory and invoke OS share sheet.
      // Pass a non-zero sharePositionOrigin so iPadOS UIActivityViewController
      // popover presentation never crashes.
      final tempDir = await getTemporaryDirectory();
      final tempFile = File(p.join(tempDir.path, fileName));
      await tempFile.writeAsBytes(bytes, flush: true);
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(tempFile.path, mimeType: mimeType, name: fileName)],
          subject: dialogTitle,
          sharePositionOrigin:
              sharePositionOrigin ?? const Rect.fromLTWH(0, 0, 100, 100),
        ),
      );
      return true;
    }
  }
}
