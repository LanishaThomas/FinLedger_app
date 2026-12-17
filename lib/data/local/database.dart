import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'finance_dao.dart';

part 'database.g.dart';

/// Multi-account ledger table storing account metadata and initial minor-unit
/// balances (SRS Section 6.2).
class Accounts extends Table {
  TextColumn get id => text()(); // UUIDv4
  TextColumn get name => text().withLength(min: 1, max: 64)();
  TextColumn get type => text()(); // 'bank', 'cash', 'card', 'wallet', 'savings'
  TextColumn get currencyCode =>
      text().withLength(min: 3, max: 3).withDefault(const Constant('USD'))();
  IntColumn get initialBalanceMinor =>
      integer().withDefault(const Constant(0))();
  TextColumn get iconKey =>
      text().withDefault(const Constant('account_bank'))();
  IntColumn get colorValue =>
      integer().withDefault(const Constant(0xFF4F46E5))();
  BoolColumn get isExcludedFromNetWorth =>
      boolean().withDefault(const Constant(false))();
  BoolColumn get isArchived => boolean().withDefault(const Constant(false))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
  BoolColumn get isDeleted => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

/// Income/Expense category taxonomy table with vector icon keys and ARGB color
/// swatches (SRS Section 6.2).
class Categories extends Table {
  TextColumn get id => text()(); // UUIDv4
  TextColumn get name => text().withLength(min: 1, max: 64)();
  TextColumn get type => text()(); // 'income' or 'expense'
  TextColumn get iconKey =>
      text().withDefault(const Constant('cat_shopping'))();
  IntColumn get colorValue =>
      integer().withDefault(const Constant(0xFF64748B))();
  BoolColumn get isArchived => boolean().withDefault(const Constant(false))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
  BoolColumn get isDeleted => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

/// Financial transactions ledger storing minor-unit integers (`amountMinor`)
/// for income, expense, and inter-account transfers (SRS Section 6.2).
class Transactions extends Table {
  TextColumn get id => text()(); // UUIDv4
  IntColumn get amountMinor => integer()(); // Minor units (e.g., Cents/Paise)
  TextColumn get type => text()(); // 'income', 'expense', 'transfer'
  @ReferenceName('outgoingTransactions')
  TextColumn get accountId => text().references(Accounts, #id)();
  @ReferenceName('incomingTransactions')
  TextColumn get toAccountId => text().nullable().references(Accounts, #id)();
  TextColumn get categoryId => text().nullable().references(Categories, #id)();
  @ReferenceName('goalTransactions')
  TextColumn get goalId => text().nullable().references(SavingsGoals, #id)();
  DateTimeColumn get timestamp => dateTime()();
  TextColumn get note =>
      text().withLength(min: 0, max: 255).withDefault(const Constant(''))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
  BoolColumn get isDeleted => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

/// Per-category monthly spending limits in minor units (SRS Section 6.2).
class Budgets extends Table {
  TextColumn get id => text()(); // UUIDv4
  TextColumn get categoryId => text().references(Categories, #id)();
  IntColumn get limitAmountMinor => integer()();
  TextColumn get yearMonth => text().withLength(min: 7, max: 7)(); // YYYY-MM
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
  BoolColumn get isDeleted => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

/// Recurring monthly/yearly subscriptions & bill reminders table.
class Bills extends Table {
  TextColumn get id => text()(); // UUIDv4
  TextColumn get title => text().withLength(min: 1, max: 64)();
  IntColumn get amountMinor => integer()();
  TextColumn get frequency => text()(); // 'monthly' or 'yearly'
  DateTimeColumn get nextDueDate => dateTime()();
  IntColumn get reminderDaysBefore =>
      integer().withDefault(const Constant(1))();
  IntColumn get reminderHour => integer().withDefault(const Constant(9))();
  IntColumn get reminderMinute => integer().withDefault(const Constant(0))();
  TextColumn get accountId => text().nullable().references(Accounts, #id)();
  TextColumn get categoryId => text().nullable().references(Categories, #id)();
  TextColumn get iconKey =>
      text().withDefault(const Constant('cat_utilities'))();
  IntColumn get colorValue =>
      integer().withDefault(const Constant(0xFF4F46E5))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  TextColumn get note =>
      text().withLength(min: 0, max: 255).withDefault(const Constant(''))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
  BoolColumn get isDeleted => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

/// Savings goals & daily/recurring saving reminder plans.
class SavingsGoals extends Table {
  TextColumn get id => text()(); // UUIDv4
  TextColumn get title => text().withLength(min: 1, max: 64)();
  IntColumn get targetAmountMinor => integer()();
  IntColumn get defaultDailyAmountMinor => integer()();
  @ReferenceName('savingsSourceGoals')
  TextColumn get fromAccountId => text().references(Accounts, #id)();
  @ReferenceName('savingsTargetGoals')
  TextColumn get toAccountId => text().references(Accounts, #id)();
  DateTimeColumn get targetDate => dateTime().nullable()();
  BoolColumn get reminderEnabled =>
      boolean().withDefault(const Constant(true))();
  IntColumn get reminderHour => integer().withDefault(const Constant(20))();
  IntColumn get reminderMinute => integer().withDefault(const Constant(0))();
  TextColumn get iconKey =>
      text().withDefault(const Constant('util_savings'))();
  IntColumn get colorValue =>
      integer().withDefault(const Constant(0xFF10B981))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
  BoolColumn get isDeleted => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

/// Cashbook lent/borrowed ledger entries per person.
class CashbookEntries extends Table {
  TextColumn get id => text()(); // UUIDv4
  TextColumn get personName => text().withLength(min: 1, max: 64)();
  TextColumn get direction => text()(); // 'lent' or 'borrowed'
  IntColumn get principalMinor => integer()();
  TextColumn get accountId => text().nullable().references(Accounts, #id)();
  DateTimeColumn get entryDate => dateTime()();
  DateTimeColumn get dueDate => dateTime().nullable()();
  TextColumn get note =>
      text().withLength(min: 0, max: 255).withDefault(const Constant(''))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
  BoolColumn get isDeleted => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

/// Partial/random installments (repayments or additional principal) on a
/// [CashbookEntries] record.
class CashbookInstallments extends Table {
  TextColumn get id => text()(); // UUIDv4
  TextColumn get entryId => text().references(CashbookEntries, #id)();
  IntColumn get amountMinor => integer()();
  TextColumn get kind =>
      text().withDefault(const Constant('repayment'))(); // 'repayment' | 'principal_add'
  TextColumn get accountId => text().nullable().references(Accounts, #id)();
  DateTimeColumn get timestamp => dateTime()();
  TextColumn get note =>
      text().withLength(min: 0, max: 255).withDefault(const Constant(''))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
  BoolColumn get isDeleted => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

/// Monthly/yearly paid period ticks for a [Bills] item, with optional linked
/// expense [Transactions] record when user opts to deduct from an account.
class BillPayments extends Table {
  TextColumn get id => text()(); // UUIDv4
  TextColumn get billId => text().references(Bills, #id)();
  TextColumn get periodKey => text().withLength(min: 4, max: 7)(); // 'YYYY-MM' or 'YYYY'
  IntColumn get amountMinor => integer()();
  TextColumn get accountId => text().nullable().references(Accounts, #id)();
  TextColumn get transactionId =>
      text().nullable().references(Transactions, #id)();
  DateTimeColumn get paidAt => dateTime()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
  BoolColumn get isDeleted => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

@DriftDatabase(
  tables: [
    Accounts,
    Categories,
    Transactions,
    Budgets,
    Bills,
    BillPayments,
    SavingsGoals,
    CashbookEntries,
    CashbookInstallments,
  ],
  daos: [FinanceDao],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase() : super(_openConnection());

  /// Isolated constructor for unit tests (e.g., `NativeDatabase.memory()`).
  AppDatabase.forTesting(super.e);

  @override
  int get schemaVersion => 9;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (Migrator m) async {
          await m.createAll();

          // Performance indexes for 10,000+ record ledger queries & sync deltas.
          await customStatement(
            'CREATE INDEX IF NOT EXISTS idx_transactions_timestamp '
            'ON transactions(timestamp);',
          );
          await customStatement(
            'CREATE INDEX IF NOT EXISTS idx_transactions_account '
            'ON transactions(account_id);',
          );
          await customStatement(
            'CREATE INDEX IF NOT EXISTS idx_transactions_to_account '
            'ON transactions(to_account_id);',
          );
          await customStatement(
            'CREATE INDEX IF NOT EXISTS idx_transactions_category '
            'ON transactions(category_id);',
          );
          await customStatement(
            'CREATE INDEX IF NOT EXISTS idx_transactions_goal '
            'ON transactions(goal_id);',
          );
          await customStatement(
            'CREATE INDEX IF NOT EXISTS idx_budgets_year_month '
            'ON budgets(year_month);',
          );
          await customStatement(
            'CREATE INDEX IF NOT EXISTS idx_bills_next_due '
            'ON bills(next_due_date);',
          );
          await customStatement(
            'CREATE INDEX IF NOT EXISTS idx_bill_payments_bill '
            'ON bill_payments(bill_id);',
          );
          await customStatement(
            'CREATE INDEX IF NOT EXISTS idx_cashbook_installments_entry '
            'ON cashbook_installments(entry_id);',
          );

          // Seed initial default categories and primary checking account.
          await seedDefaults();
        },
        onUpgrade: (Migrator m, int from, int to) async {
          if (from < 2) {
            await m.createTable(bills);
            await customStatement(
              'CREATE INDEX IF NOT EXISTS idx_bills_next_due '
              'ON bills(next_due_date);',
            );
          }
          if (from < 3) {
            await m.createTable(savingsGoals);
            await m.addColumn(transactions, transactions.goalId);
            await customStatement(
              'CREATE INDEX IF NOT EXISTS idx_transactions_goal '
              'ON transactions(goal_id);',
            );
          }
          if (from < 4) {
            await m.createTable(cashbookEntries);
            await m.createTable(cashbookInstallments);
            await customStatement(
              'CREATE INDEX IF NOT EXISTS idx_cashbook_installments_entry '
              'ON cashbook_installments(entry_id);',
            );
          }
          if (from < 5) {
            await _seedCashbookCategories();
            final now = DateTime.now().toUtc();
            await (update(transactions)
                  ..where(
                    (t) =>
                        t.categoryId.isNull() &
                        t.note.like('Cashbook%') &
                        t.type.equals('expense'),
                  ))
                .write(
              TransactionsCompanion(
                categoryId: const Value('c9-cashbook-expense'),
                updatedAt: Value(now),
              ),
            );
            await (update(transactions)
                  ..where(
                    (t) =>
                        t.categoryId.isNull() &
                        t.note.like('Cashbook%') &
                        t.type.equals('income'),
                  ))
                .write(
              TransactionsCompanion(
                categoryId: const Value('c10-cashbook-income'),
                updatedAt: Value(now),
              ),
            );
          }
          if (from < 6) {
            await _seedCashbookCategories();
            final now = DateTime.now().toUtc();
            await (update(categories)
                  ..where((c) => c.id.equals('c9-cashbook-expense')))
                .write(
              CategoriesCompanion(
                name: const Value('Lending'),
                updatedAt: Value(now),
              ),
            );
            await (update(categories)
                  ..where((c) => c.id.equals('c10-cashbook-income')))
                .write(
              CategoriesCompanion(
                name: const Value('Borrowing'),
                updatedAt: Value(now),
              ),
            );
          }
          if (from < 7) {
            await financeDao.consolidateDuplicateCashbookEntries();
          }
          if (from < 8) {
            await _seedCashbookCategories();
            final now = DateTime.now().toUtc();
            await (update(transactions)
                  ..where(
                    (t) =>
                        t.type.equals('expense') &
                        (t.note.like('Bill paid: %') |
                            t.note.like('Subscription: %')),
                  ))
                .write(
              TransactionsCompanion(
                categoryId: const Value('c11-subscription-expense'),
                updatedAt: Value(now),
              ),
            );
          }
          if (from < 9) {
            await m.createTable(billPayments);
            await customStatement(
              'CREATE INDEX IF NOT EXISTS idx_bill_payments_bill '
              'ON bill_payments(bill_id);',
            );
          }
        },
        beforeOpen: (details) async {
          await customStatement('PRAGMA foreign_keys = ON;');
        },
      );

  /// Seeds default initial categories and the primary checking account.
  Future<void> seedDefaults() async {
    await batch((b) {
      b.insertAll(
        categories,
        [
          CategoriesCompanion.insert(
            id: 'c1-init-food',
            name: 'Food & Dining',
            type: 'expense',
            iconKey: const Value('cat_food'),
            colorValue: const Value(0xFFF43F5E),
          ),
          CategoriesCompanion.insert(
            id: 'c2-init-groceries',
            name: 'Groceries',
            type: 'expense',
            iconKey: const Value('cat_groceries'),
            colorValue: const Value(0xFFFB923C),
          ),
          CategoriesCompanion.insert(
            id: 'c3-init-salary',
            name: 'Salary',
            type: 'income',
            iconKey: const Value('cat_salary'),
            colorValue: const Value(0xFF10B981),
          ),
          CategoriesCompanion.insert(
            id: 'c4-init-transport',
            name: 'Transport',
            type: 'expense',
            iconKey: const Value('cat_transport'),
            colorValue: const Value(0xFF0EA5E9),
          ),
          CategoriesCompanion.insert(
            id: 'c5-init-utilities',
            name: 'Utilities',
            type: 'expense',
            iconKey: const Value('cat_utilities'),
            colorValue: const Value(0xFFF59E0B),
          ),
          CategoriesCompanion.insert(
            id: 'c6-init-entertainment',
            name: 'Entertainment',
            type: 'expense',
            iconKey: const Value('cat_entertainment'),
            colorValue: const Value(0xFF8B5CF6),
          ),
          CategoriesCompanion.insert(
            id: 'c7-init-housing',
            name: 'Housing',
            type: 'expense',
            iconKey: const Value('cat_housing'),
            colorValue: const Value(0xFF6366F1),
          ),
          CategoriesCompanion.insert(
            id: 'c8-init-freelance',
            name: 'Freelance',
            type: 'income',
            iconKey: const Value('cat_freelance'),
            colorValue: const Value(0xFF14B8A6),
          ),
          CategoriesCompanion.insert(
            id: 'c9-cashbook-expense',
            name: 'Lending',
            type: 'expense',
            iconKey: const Value('cashbook_lent'),
            colorValue: const Value(0xFF6366F1),
          ),
          CategoriesCompanion.insert(
            id: 'c10-cashbook-income',
            name: 'Borrowing',
            type: 'income',
            iconKey: const Value('cashbook_handcoins'),
            colorValue: const Value(0xFF14B8A6),
          ),
          CategoriesCompanion.insert(
            id: 'c11-subscription-expense',
            name: 'Subscription',
            type: 'expense',
            iconKey: const Value('sub_other'),
            colorValue: const Value(0xFF8B5CF6),
          ),
        ],
        mode: InsertMode.insertOrIgnore,
      );

      b.insertAll(
        accounts,
        [
          AccountsCompanion.insert(
            id: 'a1-init-checking',
            name: 'Main Checking',
            type: 'bank',
            initialBalanceMinor: const Value(0),
            iconKey: const Value('account_bank'),
            colorValue: const Value(0xFF4F46E5),
          ),
        ],
        mode: InsertMode.insertOrIgnore,
      );
    });
  }

  Future<void> _seedCashbookCategories() async {
    await batch((b) {
      b.insertAll(
        categories,
        [
          CategoriesCompanion.insert(
            id: 'c9-cashbook-expense',
            name: 'Lending',
            type: 'expense',
            iconKey: const Value('cashbook_lent'),
            colorValue: const Value(0xFF6366F1),
          ),
          CategoriesCompanion.insert(
            id: 'c10-cashbook-income',
            name: 'Borrowing',
            type: 'income',
            iconKey: const Value('cashbook_handcoins'),
            colorValue: const Value(0xFF14B8A6),
          ),
          CategoriesCompanion.insert(
            id: 'c11-subscription-expense',
            name: 'Subscription',
            type: 'expense',
            iconKey: const Value('sub_other'),
            colorValue: const Value(0xFF8B5CF6),
          ),
        ],
        mode: InsertMode.insertOrIgnore,
      );
    });
  }
}

LazyDatabase _openConnection() {
  return LazyDatabase(() async {
    final dbFolder = await getApplicationDocumentsDirectory();
    final file = File(p.join(dbFolder.path, 'finledger_local.sqlite'));
    return NativeDatabase.createInBackground(file);
  });
}
