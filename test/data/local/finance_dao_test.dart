import 'package:drift/drift.dart' hide isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:finledger/core/theme/app_icon_registry.dart';
import 'package:finledger/core/utils/bill_notification_service.dart';
import 'package:finledger/data/local/database.dart';
import 'package:finledger/data/local/finance_dao.dart';

void main() {
  late AppDatabase db;
  late FinanceDao dao;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    dao = db.financeDao;
  });

  tearDown(() async {
    await db.close();
  });

  test('seeds default categories and Main Checking account on creation',
      () async {
    final accounts = await dao.watchAccountsWithBalances().first;
    final categories = await dao.watchCategories().first;

    expect(accounts.length, 1);
    expect(accounts.first.account.id, 'a1-init-checking');
    expect(accounts.first.account.name, 'Main Checking');
    expect(accounts.first.currentBalanceMinor, 0);

    expect(
      categories.map((c) => c.id),
      containsAll(['c1-init-food', 'c2-init-groceries', 'c3-init-salary']),
    );
  });

  test('computes dynamic SQL balances across income, expense, and transfers',
      () async {
    await dao.upsertAccount(
      AccountsCompanion.insert(
        id: 'a2-savings',
        name: 'Vault Savings',
        type: 'savings',
        initialBalanceMinor: const Value(10000), // $100.00
        iconKey: const Value('account_savings'),
      ),
    );

    final ts = DateTime(2026, 12, 10, 14, 30);

    // +$500.00 income into checking
    await dao.upsertTransaction(
      TransactionsCompanion.insert(
        id: 'tx-1',
        amountMinor: 50000,
        type: 'income',
        accountId: 'a1-init-checking',
        categoryId: const Value('c3-init-salary'),
        timestamp: ts,
        note: const Value('Payroll'),
      ),
    );

    // -$42.50 expense from checking
    await dao.upsertTransaction(
      TransactionsCompanion.insert(
        id: 'tx-2',
        amountMinor: 4250,
        type: 'expense',
        accountId: 'a1-init-checking',
        categoryId: const Value('c1-init-food'),
        timestamp: ts,
        note: const Value('Team Lunch'),
      ),
    );

    // $150.00 transfer from checking -> savings
    await dao.upsertTransaction(
      TransactionsCompanion.insert(
        id: 'tx-3',
        amountMinor: 15000,
        type: 'transfer',
        accountId: 'a1-init-checking',
        toAccountId: const Value('a2-savings'),
        timestamp: ts,
        note: const Value('Monthly savings'),
      ),
    );

    final balances = await dao.watchAccountsWithBalances().first;
    final checking =
        balances.firstWhere((b) => b.account.id == 'a1-init-checking');
    final savings = balances.firstWhere((b) => b.account.id == 'a2-savings');

    expect(checking.currentBalanceMinor, 50000 - 4250 - 15000); // 30750
    expect(savings.currentBalanceMinor, 10000 + 15000); // 25000

    final netWorth = await dao.watchNetWorthMinor().first;
    expect(netWorth, 30750 + 25000);

    // Soft delete expense -> checking balance increases by 4250
    await dao.softDeleteTransaction('tx-2');
    final updatedBalances = await dao.watchAccountsWithBalances().first;
    final updatedChecking =
        updatedBalances.firstWhere((b) => b.account.id == 'a1-init-checking');
    expect(updatedChecking.currentBalanceMinor, 35000);
  });

  test('groups monthly transactions, filters, and computes category breakdown',
      () async {
    await dao.upsertTransaction(
      TransactionsCompanion.insert(
        id: 'tx-a',
        amountMinor: 650,
        type: 'expense',
        accountId: 'a1-init-checking',
        categoryId: const Value('c1-init-food'),
        timestamp: DateTime(2026, 12, 5, 9, 0),
        note: const Value('Coffee'),
      ),
    );
    await dao.upsertTransaction(
      TransactionsCompanion.insert(
        id: 'tx-b',
        amountMinor: 3600,
        type: 'expense',
        accountId: 'a1-init-checking',
        categoryId: const Value('c2-init-groceries'),
        timestamp: DateTime(2026, 12, 5, 18, 0),
        note: const Value('Whole Foods'),
      ),
    );
    await dao.upsertTransaction(
      TransactionsCompanion.insert(
        id: 'tx-c',
        amountMinor: 260000,
        type: 'income',
        accountId: 'a1-init-checking',
        categoryId: const Value('c3-init-salary'),
        timestamp: DateTime(2026, 12, 4, 12, 0),
        note: const Value('Tech Corp Payroll'),
      ),
    );

    final summary =
        await dao.watchMonthlySummary(year: 2026, month: 12).first;
    expect(summary.incomeMinor, 260000);
    expect(summary.expenseMinor, 4250);
    expect(summary.netBalanceMinor, 255750);

    final groups = await dao
        .watchMonthlyGroupedTransactions(year: 2026, month: 12)
        .first;
    expect(groups.length, 2);
    expect(groups.first.date, DateTime(2026, 12, 5));
    expect(groups.first.netMinor, -4250);

    final searched = await dao
        .watchMonthlyTransactions(
          year: 2026,
          month: 12,
          filter: const TransactionFilter(searchQuery: '36.00'),
        )
        .first;
    expect(searched.length, 1);
    expect(searched.first.transaction.id, 'tx-b');

    final breakdown = await dao
        .watchCategorySpendingBreakdown(year: 2026, month: 12)
        .first;
    expect(breakdown.length, 2);
    expect(breakdown.first.category?.id, 'c2-init-groceries');
    expect(breakdown.first.totalMinor, 3600);
  });

  test('computes monthly budgets, unbudgeted tray, and idempotent month copy',
      () async {
    await dao.upsertMonthlyBudget(
      categoryId: 'c1-init-food',
      limitAmountMinor: 20000,
      yearMonth: '2026-11',
    );
    await dao.upsertTransaction(
      TransactionsCompanion.insert(
        id: 'tx-b1',
        amountMinor: 16500, // 82.5% of 20000
        type: 'expense',
        accountId: 'a1-init-checking',
        categoryId: const Value('c1-init-food'),
        timestamp: DateTime(2026, 12, 10),
      ),
    );

    final copiedFirst = await dao.copyBudgetsFromPreviousMonth(
      year: 2026,
      month: 12,
    );
    final copiedSecond = await dao.copyBudgetsFromPreviousMonth(
      year: 2026,
      month: 12,
    );
    expect(copiedFirst, 1);
    expect(copiedSecond, 0);

    final budgets = await dao.watchMonthlyBudgets(year: 2026, month: 12).first;
    expect(budgets.length, 1);
    expect(budgets.first.category.id, 'c1-init-food');
    expect(budgets.first.spentMinor, 16500);
    expect(budgets.first.remainingMinor, 3500);

    final unbudgeted = await dao
        .watchUnbudgetedExpenseCategories(year: 2026, month: 12)
        .first;
    expect(
      unbudgeted.any((u) => u.category.id == 'c1-init-food'),
      isFalse,
    );
    expect(
      unbudgeted.any((u) => u.category.id == 'c2-init-groceries'),
      isTrue,
    );
  });

  test('computes trailing 6-month cashflow and category reassignment', () async {
    await dao.upsertTransaction(
      TransactionsCompanion.insert(
        id: 'tx-cf1',
        amountMinor: 100000,
        type: 'income',
        accountId: 'a1-init-checking',
        categoryId: const Value('c3-init-salary'),
        timestamp: DateTime(2026, 10, 15),
      ),
    );
    await dao.upsertTransaction(
      TransactionsCompanion.insert(
        id: 'tx-cf2',
        amountMinor: 2500,
        type: 'expense',
        accountId: 'a1-init-checking',
        categoryId: const Value('c1-init-food'),
        timestamp: DateTime(2026, 12, 12),
      ),
    );

    final points = await dao
        .watchTrailingSixMonthCashflow(endYear: 2026, endMonth: 12)
        .first;
    expect(points.length, 6);
    expect(points.first.month, 7);
    expect(points.last.month, 12);
    expect(points[3].incomeMinor, 100000); // October
    expect(points.last.expenseMinor, 2500); // December

    final yearlyPoints = await dao.watchYearlyCashflow(2026).first;
    expect(yearlyPoints.length, 12);
    expect(yearlyPoints[9].incomeMinor, 100000); // Oct (index 9)
    expect(yearlyPoints[11].expenseMinor, 2500); // Dec (index 11)

    final yearlyBreakdown = await dao
        .watchYearlyCategoryBreakdown(year: 2026, type: 'expense')
        .first;
    expect(yearlyBreakdown.single.totalMinor, 2500);

    await dao.reassignToUncategorizedAndDelete(
      fromCategoryId: 'c1-init-food',
      type: 'expense',
    );
    final txs = await dao
        .watchMonthlyTransactions(year: 2026, month: 12)
        .first;
    expect(txs.first.category?.id, 'c0-uncategorized-expense');
  });

  test('manages monthly/yearly bills, markPaid, and reminder date math',
      () async {
    expect(
      BillDateHelper.advanceDueDate(DateTime(2026, 1, 31, 9, 0), 'monthly'),
      DateTime(2026, 2, 28, 9, 0),
    );
    expect(
      BillDateHelper.advanceDueDate(DateTime(2024, 2, 29, 9, 0), 'yearly'),
      DateTime(2025, 2, 28, 9, 0),
    );
    expect(
      BillDateHelper.nextDueFromLastPaid(
        DateTime(2026, 12, 10),
        'monthly',
        now: DateTime(2026, 12, 17, 10, 0),
      ),
      DateTime(2027, 1, 10, 9, 0),
    );
    expect(
      BillDateHelper.nextDueFromLastPaid(
        DateTime(2025, 11, 5),
        'monthly',
        now: DateTime(2026, 12, 17, 10, 0),
      ),
      DateTime(2027, 1, 5, 9, 0),
    );
    expect(
      BillDateHelper.nextDueFromLastPaid(
        DateTime(2026, 12, 10),
        'yearly',
        now: DateTime(2026, 12, 17, 10, 0),
      ),
      DateTime(2027, 12, 10, 9, 0),
    );

    final due = DateTime(2026, 12, 20, 9, 0);
    await dao.upsertBill(
      BillsCompanion.insert(
        id: 'bill-1',
        title: 'Cloud Storage',
        amountMinor: 19900,
        frequency: 'monthly',
        nextDueDate: due.toUtc(),
        reminderDaysBefore: const Value(2),
        reminderHour: const Value(9),
        reminderMinute: const Value(30),
        accountId: const Value('a1-init-checking'),
        categoryId: const Value('c5-init-utilities'),
      ),
    );

    final bills = await dao.watchBills().first;
    expect(bills.length, 1);

    final scheduled = BillNotificationService.computeReminderDateTime(
      bills.single.bill,
      now: DateTime(2026, 12, 16, 12, 0),
    );
    expect(scheduled, DateTime(2026, 12, 18, 9, 30));

    final nextDue = await dao.setBillPeriodPaid(
      item: bills.single,
      periodKey: '2026-12',
      isPaid: true,
      deductAsExpense: true,
    );
    expect(nextDue, DateTime(2027, 1, 20, 9, 0));

    final balances = await dao.watchAccountsWithBalances().first;
    expect(balances.single.currentBalanceMinor, -19900);

    // Ticking a month WITHOUT reducing expense leaves account balance unchanged.
    var updatedBills = await dao.watchBills().first;
    expect(updatedBills.single.isPeriodPaid('2026-12'), isTrue);
    await dao.setBillPeriodPaid(
      item: updatedBills.single,
      periodKey: '2026-11',
      isPaid: true,
      deductAsExpense: false,
    );
    expect((await dao.watchBills().first).single.isPeriodPaid('2026-11'), isTrue);
    expect((await dao.watchAccountsWithBalances().first).single.currentBalanceMinor, -19900);

    // Ticking another month from a chosen account deducts from that account.
    await dao.upsertAccount(
      AccountsCompanion.insert(
        id: 'a2-bill-card',
        name: 'Credit Card',
        type: 'card',
        initialBalanceMinor: const Value(50000),
      ),
    );
    updatedBills = await dao.watchBills().first;
    await dao.setBillPeriodPaid(
      item: updatedBills.single,
      periodKey: '2027-01',
      isPaid: true,
      deductAsExpense: true,
      accountId: 'a2-bill-card',
      amountMinor: 19900,
    );
    final allAccounts = await dao.watchAccountsWithBalances().first;
    final card = allAccounts.firstWhere((a) => a.account.id == 'a2-bill-card');
    expect(card.currentBalanceMinor, 30100);

    final now = DateTime.now();
    final subBreakdown = await dao
        .watchCategoryBreakdownInRange(
          start: DateTime(now.year, now.month, 1),
          end: DateTime(now.year, now.month + 1, 1),
          type: 'expense',
        )
        .first;
    expect(subBreakdown.single.category?.name, 'Subscription');
    expect(subBreakdown.single.displayLabel, 'Subscription (Cloud Storage)');
    expect(subBreakdown.single.totalMinor, 39800);

    // Unticking 2027-01 removes its tick and refunds the linked expense.
    updatedBills = await dao.watchBills().first;
    await dao.setBillPeriodPaid(
      item: updatedBills.single,
      periodKey: '2027-01',
      isPaid: false,
    );
    expect((await dao.watchBills().first).single.isPeriodPaid('2027-01'), isFalse);
    final cardAfterUntick = (await dao.watchAccountsWithBalances().first)
        .firstWhere((a) => a.account.id == 'a2-bill-card');
    expect(cardAfterUntick.currentBalanceMinor, 50000);
  });

  test('computes savings plan, Today Saved transfer, and savings analytics',
      () async {
    expect(
      AppIconRegistry.suggestSubscriptionPreset('Netflix 4K')?.iconKey,
      'sub_netflix',
    );
    expect(
      AppIconRegistry.suggestSubscriptionPreset('Spotify Duo')?.iconKey,
      'sub_spotify',
    );

    final plan = SavingsPlanCalculator.build(
      targetAmountMinor: 30000,
      savedAmountMinor: 0,
      defaultDailyAmountMinor: 1000,
      targetDate: DateTime(2026, 12, 31),
      now: DateTime(2026, 12, 16),
    );
    expect(plan.daysRemaining, 15);
    expect(plan.requiredDailyMinor, 2000);
    expect(plan.isOnTrack, isFalse);
    expect(plan.milestones.length, 4);

    await dao.upsertAccount(
      AccountsCompanion.insert(
        id: 'a2-savings-vault',
        name: 'Savings Vault',
        type: 'savings',
        initialBalanceMinor: const Value(0),
      ),
    );

    await dao.upsertSavingsGoal(
      SavingsGoalsCompanion.insert(
        id: 'goal-1',
        title: 'Emergency Fund',
        targetAmountMinor: 30000,
        defaultDailyAmountMinor: 1000,
        fromAccountId: 'a1-init-checking',
        toAccountId: 'a2-savings-vault',
        targetDate: Value(DateTime.utc(2026, 12, 31)),
      ),
    );

    await dao.recordSavingsContribution(
      goalId: 'goal-1',
      goalTitle: 'Emergency Fund',
      amountMinor: 1500, // Changed on transit from default 1000 -> 1500
      fromAccountId: 'a1-init-checking',
      toAccountId: 'a2-savings-vault',
    );

    final goals = await dao.watchSavingsGoalsWithProgress().first;
    expect(goals.single.savedMinor, 1500);
    expect(goals.single.savedToday, isTrue);

    final now = DateTime.now();
    final analytics = await dao
        .watchSavingsAnalytics(endYear: now.year, endMonth: now.month)
        .first;
    expect(analytics.totalSavingsAccountsBalanceMinor, 1500);
    expect(analytics.monthlySavedMinor, 1500);
    expect(analytics.daysSavedThisMonth, 1);
  });

  test('Cashbook tracks lent/borrowed principals and random partial installments', () async {
    await dao.upsertAccount(
      AccountsCompanion.insert(
        id: 'a1-wallet',
        name: 'Wallet',
        type: 'cash',
        initialBalanceMinor: const Value(500000),
      ),
    );

    final lentEntry = CashbookEntriesCompanion.insert(
      id: 'cb-lent-1',
      personName: 'Rahul',
      direction: 'lent',
      principalMinor: 100000, // ₹1,000.00
      accountId: const Value('a1-wallet'),
      entryDate: DateTime.utc(2026, 6, 1),
      note: const Value('Flight split • GoAir'),
    );
    await dao.upsertCashbookEntry(lentEntry, recordInAccount: true);

    var entries = await dao.watchCashbookEntries().first;
    expect(entries.length, 1);
    expect(entries.single.remainingMinor, 100000);
    expect(entries.single.isSettled, isFalse);

    var wallet = (await dao.watchAccountsWithBalances().first)
        .firstWhere((a) => a.account.id == 'a1-wallet');
    expect(wallet.currentBalanceMinor, 400000);

    // Random partial installment #1: ₹350.00 back
    await dao.recordCashbookInstallment(
      entry: entries.single.entry,
      amountMinor: 35000,
      kind: 'repayment',
      accountId: 'a1-wallet',
      note: 'UPI 1',
      recordInAccount: true,
      timestamp: DateTime.utc(2026, 6, 5),
    );

    entries = await dao.watchCashbookEntries().first;
    expect(entries.single.totalPaidMinor, 35000);
    expect(entries.single.remainingMinor, 65000);
    expect(entries.single.isSettled, isFalse);

    wallet = (await dao.watchAccountsWithBalances().first)
        .firstWhere((a) => a.account.id == 'a1-wallet');
    expect(wallet.currentBalanceMinor, 435000);

    // Borrowed ₹200.00 more (add to principal) and get another ₹850.00 back -> settled!
    await dao.recordCashbookInstallment(
      entry: entries.single.entry,
      amountMinor: 20000,
      kind: 'principal_add',
      note: 'Lunch extra',
      recordInAccount: false,
      timestamp: DateTime.utc(2026, 6, 7),
    );
    entries = await dao.watchCashbookEntries().first;
    expect(entries.single.totalPrincipalMinor, 120000);
    expect(entries.single.remainingMinor, 85000);

    await dao.recordCashbookInstallment(
      entry: entries.single.entry,
      amountMinor: 85000,
      kind: 'repayment',
      note: 'Final settlement',
      recordInAccount: false,
      timestamp: DateTime.utc(2026, 6, 10),
    );

    entries = await dao.watchCashbookEntries().first;
    expect(entries.single.totalPaidMinor, 120000);
    expect(entries.single.remainingMinor, 0);
    expect(entries.single.isSettled, isTrue);

    // Undo final installment -> reverts back to 85000 remaining
    final finalInst = entries.single.installments.first;
    await dao.softDeleteCashbookInstallment(finalInst.id);
    entries = await dao.watchCashbookEntries().first;
    expect(entries.single.remainingMinor, 85000);
    expect(entries.single.isSettled, isFalse);

    // Borrowed money (recorded into account) + random partial payback
    await dao.upsertCashbookEntry(
      CashbookEntriesCompanion.insert(
        id: 'cb-borrowed-1',
        personName: 'Anita',
        direction: 'borrowed',
        principalMinor: 50000, // ₹500.00
        accountId: const Value('a1-wallet'),
        entryDate: DateTime.utc(2026, 6, 12),
      ),
      recordInAccount: true,
    );
    entries = await dao.watchCashbookEntries().first;
    final borrowed = entries.firstWhere((e) => e.entry.id == 'cb-borrowed-1');
    await dao.recordCashbookInstallment(
      entry: borrowed.entry,
      amountMinor: 12500,
      kind: 'repayment',
      note: 'First payback',
      recordInAccount: false,
    );
    entries = await dao.watchCashbookEntries().first;
    final updatedBorrowed =
        entries.firstWhere((e) => e.entry.id == 'cb-borrowed-1');
    expect(updatedBorrowed.remainingMinor, 37500);

    // Verify Analytics categorizes Lending (Expense) & Borrowing (Income) with
    // person names in brackets.
    final expBreakdown = await dao
        .watchCategoryBreakdownInRange(
          start: DateTime.utc(2026, 6, 1),
          end: DateTime.utc(2026, 7, 1),
          type: 'expense',
        )
        .first;
    expect(expBreakdown.single.category?.name, 'Lending');
    expect(expBreakdown.single.displayLabel, 'Lending (Rahul)');
    expect(expBreakdown.single.totalMinor, 100000);

    final incBreakdown = await dao
        .watchCategoryBreakdownInRange(
          start: DateTime.utc(2026, 6, 1),
          end: DateTime.utc(2026, 7, 1),
          type: 'income',
        )
        .first;
    expect(incBreakdown.length, 2);
    expect(incBreakdown.map((i) => i.displayLabel),
        containsAll(['Borrowing (Anita)', 'Borrowing (Rahul)']));
    expect(
      incBreakdown.firstWhere((i) => i.displayLabel == 'Borrowing (Anita)').totalMinor,
      50000,
    );
    expect(
      incBreakdown.firstWhere((i) => i.displayLabel == 'Borrowing (Rahul)').totalMinor,
      35000,
    );

    // Same person added again in Lent ("rahul ") merges into the single Rahul
    // Lent Cashbook instead of creating a duplicate card, while lending & borrowing
    // for the same person stay strictly separate (at most 1 in Lent, 1 in Borrowed).
    await dao.upsertCashbookEntry(
      CashbookEntriesCompanion.insert(
        id: 'cb-lent-rahul-dup',
        personName: '  rahul ',
        direction: 'lent',
        principalMinor: 15000,
        accountId: const Value('a1-wallet'),
        entryDate: DateTime.utc(2026, 6, 15),
      ),
      recordInAccount: true,
    );
    await dao.upsertCashbookEntry(
      CashbookEntriesCompanion.insert(
        id: 'cb-borrowed-rahul',
        personName: 'Rahul',
        direction: 'borrowed',
        principalMinor: 20000,
        entryDate: DateTime.utc(2026, 6, 16),
      ),
      recordInAccount: false,
    );

    entries = await dao.watchCashbookEntries().first;
    final rahulLentList = entries
        .where((e) =>
            e.entry.direction == 'lent' &&
            e.entry.personName.toLowerCase() == 'rahul')
        .toList();
    final rahulBorrowedList = entries
        .where((e) =>
            e.entry.direction == 'borrowed' &&
            e.entry.personName.toLowerCase() == 'rahul')
        .toList();
    expect(rahulLentList.length, 1);
    expect(rahulBorrowedList.length, 1);
    expect(rahulLentList.single.totalPrincipalMinor, 135000);
    expect(rahulLentList.single.remainingMinor, 100000);
  });
}
