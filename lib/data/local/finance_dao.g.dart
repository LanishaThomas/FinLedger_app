// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'finance_dao.dart';

// ignore_for_file: type=lint
mixin _$FinanceDaoMixin on DatabaseAccessor<AppDatabase> {
  $AccountsTable get accounts => attachedDatabase.accounts;
  $CategoriesTable get categories => attachedDatabase.categories;
  $SavingsGoalsTable get savingsGoals => attachedDatabase.savingsGoals;
  $TransactionsTable get transactions => attachedDatabase.transactions;
  $BudgetsTable get budgets => attachedDatabase.budgets;
  $BillsTable get bills => attachedDatabase.bills;
  $BillPaymentsTable get billPayments => attachedDatabase.billPayments;
  $CashbookEntriesTable get cashbookEntries => attachedDatabase.cashbookEntries;
  $CashbookInstallmentsTable get cashbookInstallments =>
      attachedDatabase.cashbookInstallments;
  FinanceDaoManager get managers => FinanceDaoManager(this);
}

class FinanceDaoManager {
  final _$FinanceDaoMixin _db;
  FinanceDaoManager(this._db);
  $$AccountsTableTableManager get accounts =>
      $$AccountsTableTableManager(_db.attachedDatabase, _db.accounts);
  $$CategoriesTableTableManager get categories =>
      $$CategoriesTableTableManager(_db.attachedDatabase, _db.categories);
  $$SavingsGoalsTableTableManager get savingsGoals =>
      $$SavingsGoalsTableTableManager(_db.attachedDatabase, _db.savingsGoals);
  $$TransactionsTableTableManager get transactions =>
      $$TransactionsTableTableManager(_db.attachedDatabase, _db.transactions);
  $$BudgetsTableTableManager get budgets =>
      $$BudgetsTableTableManager(_db.attachedDatabase, _db.budgets);
  $$BillsTableTableManager get bills =>
      $$BillsTableTableManager(_db.attachedDatabase, _db.bills);
  $$BillPaymentsTableTableManager get billPayments =>
      $$BillPaymentsTableTableManager(_db.attachedDatabase, _db.billPayments);
  $$CashbookEntriesTableTableManager get cashbookEntries =>
      $$CashbookEntriesTableTableManager(
        _db.attachedDatabase,
        _db.cashbookEntries,
      );
  $$CashbookInstallmentsTableTableManager get cashbookInstallments =>
      $$CashbookInstallmentsTableTableManager(
        _db.attachedDatabase,
        _db.cashbookInstallments,
      );
}
