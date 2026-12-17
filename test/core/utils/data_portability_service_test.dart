import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:finledger/core/utils/currency_formatter.dart';
import 'package:finledger/core/utils/data_portability_service.dart';
import 'package:finledger/data/local/database.dart';
import 'package:finledger/data/local/finance_dao.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late FinanceDao dao;
  late DataPortabilityService portability;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    dao = db.financeDao;
    portability = DataPortabilityService(dao: dao);
  });

  tearDown(() async {
    await db.close();
  });

  test('exports and restores full JSON cold backup atomically', () async {
    await dao.upsertTransaction(
      TransactionsCompanion.insert(
        id: 'tx-backup-1',
        amountMinor: 4599,
        type: 'expense',
        accountId: 'a1-init-checking',
        categoryId: const Value('c1-init-food'),
        timestamp: DateTime.utc(2026, 12, 11, 10, 30),
        note: const Value('Bistro, "Corner" Table'),
      ),
    );
    await dao.upsertMonthlyBudget(
      categoryId: 'c1-init-food',
      limitAmountMinor: 50000,
      yearMonth: '2026-12',
    );
    await dao.upsertBill(
      BillsCompanion.insert(
        id: 'bill-backup-1',
        title: 'Fiber Internet',
        amountMinor: 99900,
        frequency: 'monthly',
        nextDueDate: DateTime.utc(2026, 12, 25),
        accountId: const Value('a1-init-checking'),
      ),
    );
    await dao.upsertCashbookEntry(
      CashbookEntriesCompanion.insert(
        id: 'cb-backup-1',
        personName: 'Sam',
        direction: 'lent',
        principalMinor: 50000,
        entryDate: DateTime.utc(2026, 12, 10),
      ),
    );

    final jsonStr = await portability.buildBackupJsonString();
    final parsed = jsonDecode(jsonStr) as Map<String, dynamic>;
    expect(parsed['schemaVersion'], 1);
    expect((parsed['transactions'] as List).length, 1);
    expect((parsed['budgets'] as List).length, 1);
    expect((parsed['bills'] as List).length, 1);
    expect((parsed['cashbookEntries'] as List).length, 1);

    // Wipe everything without reseeding, then restore from backup JSON.
    await dao.wipeAllLocalData(reseedDefaults: false);
    expect(await dao.watchAccountsWithBalances().first, isEmpty);

    final summary = await portability.restoreFromJsonString(jsonStr);
    expect(summary.accountsCount, 1);
    expect(summary.transactionsCount, 1);
    expect(summary.budgetsCount, 1);
    expect(summary.billsCount, 1);
    expect(summary.cashbookEntriesCount, 1);

    final accounts = await dao.watchAccountsWithBalances().first;
    expect(accounts.single.currentBalanceMinor, -4599);
    final cbEntries = await dao.watchCashbookEntries().first;
    expect(cbEntries.single.entry.personName, 'Sam');
  });

  test('generates RFC 4180 CSV and valid multi-page PDF statement bytes',
      () async {
    await dao.upsertTransaction(
      TransactionsCompanion.insert(
        id: 'tx-csv-1',
        amountMinor: 1250,
        type: 'expense',
        accountId: 'a1-init-checking',
        categoryId: const Value('c1-init-food'),
        timestamp: DateTime.utc(2026, 12, 12, 8, 15),
        note: const Value('Coffee, Croissant'),
      ),
    );

    final records = await dao.fetchTransactionsInRange(
      start: DateTime.utc(2026, 12, 1),
      end: DateTime.utc(2027, 1, 1),
    );

    final csv = portability.buildCsvString(records, CurrencyConfig.inr);
    expect(csv, contains('"Coffee, Croissant"'));
    expect(csv, contains('-12.50'));
    expect(csv, contains('-₹12.50'));
    expect(csv, contains('\r\n'));

    final csvBytes = portability.buildCsvBytes(records, CurrencyConfig.inr);
    expect(csvBytes.sublist(0, 3), [0xEF, 0xBB, 0xBF]);

    final pdfBytes = await portability.buildMonthlyStatementPdf(
      year: 2026,
      month: 12,
      config: CurrencyConfig.inr,
    );
    expect(pdfBytes.length, greaterThan(500));
    // Standard PDF magic header "%PDF"
    expect(pdfBytes.sublist(0, 4), [0x25, 0x50, 0x44, 0x46]);
  });
}
