import 'dart:math' as math;

import 'package:drift/drift.dart';

import '../../core/utils/currency_formatter.dart';
import '../../core/utils/date_formatters.dart';
import '../../core/utils/uuid_generator.dart';
import 'database.dart';

part 'finance_dao.g.dart';

/// Account paired with its dynamically aggregated SQL balance in minor units.
class AccountWithBalance {
  final Account account;
  final int currentBalanceMinor;

  const AccountWithBalance({
    required this.account,
    required this.currentBalanceMinor,
  });
}

/// Joined transaction view model containing category and account metadata.
class TransactionWithDetails {
  final Transaction transaction;
  final Account account;
  final Account? destinationAccount;
  final Category? category;

  const TransactionWithDetails({
    required this.transaction,
    required this.account,
    this.destinationAccount,
    this.category,
  });

  /// Net signed impact on total income/expense flow (transfers are neutral: 0).
  int get netFlowMinor {
    switch (transaction.type) {
      case 'income':
        return transaction.amountMinor;
      case 'expense':
        return -transaction.amountMinor;
      default:
        return 0;
    }
  }
}

/// Localized calendar-day grouping of transactions with computed daily net.
class DailyTransactionGroup {
  final DateTime date;
  final int netMinor;
  final List<TransactionWithDetails> items;

  const DailyTransactionGroup({
    required this.date,
    required this.netMinor,
    required this.items,
  });
}

/// Monthly aggregate totals for the Records Ledger summary strip.
class MonthlySummary {
  final int incomeMinor;
  final int expenseMinor;

  const MonthlySummary({
    required this.incomeMinor,
    required this.expenseMinor,
  });

  int get netBalanceMinor => incomeMinor - expenseMinor;
}

/// Category spending / income breakdown item for Analytics & Budgets.
class CategorySpendBreakdown {
  final Category? category;
  final int totalMinor;
  final double percentage;
  final String? subtitleDetail;

  const CategorySpendBreakdown({
    required this.category,
    required this.totalMinor,
    required this.percentage,
    this.subtitleDetail,
  });

  /// Display title shown in Analytics & PDF reports, appending any Cashbook
  /// counterparty name in brackets (e.g. `Lending (Rahul)`).
  String get displayLabel {
    final base = category?.name ?? 'Uncategorized';
    if (subtitleDetail != null && subtitleDetail!.isNotEmpty) {
      return '$base ($subtitleDetail)';
    }
    return base;
  }
}

/// Monthly budget limit paired with category metadata and live monthly spend.
class BudgetProgress {
  final Budget budget;
  final Category category;
  final int spentMinor;

  const BudgetProgress({
    required this.budget,
    required this.category,
    required this.spentMinor,
  });

  int get remainingMinor => budget.limitAmountMinor - spentMinor;

  double get ratio => budget.limitAmountMinor > 0
      ? (spentMinor / budget.limitAmountMinor)
      : (spentMinor > 0 ? 1.0 : 0.0);

  double get percentage => ratio * 100.0;
}

/// Expense category lacking a budget limit for the selected month.
class UnbudgetedCategory {
  final Category category;
  final int spentMinor;

  const UnbudgetedCategory({
    required this.category,
    required this.spentMinor,
  });
}

/// Single calendar month cashflow point for the 6-month velocity bar chart.
class MonthlyCashflowPoint {
  final int year;
  final int month;
  final int incomeMinor;
  final int expenseMinor;

  const MonthlyCashflowPoint({
    required this.year,
    required this.month,
    required this.incomeMinor,
    required this.expenseMinor,
  });
}

/// Recurring subscription or bill paired with optional category, account, and
/// per-month/year paid ticks keyed by period (`YYYY-MM` or `YYYY`).
class BillWithDetails {
  final Bill bill;
  final Category? category;
  final Account? account;
  final Map<String, BillPayment> paymentsByPeriod;

  const BillWithDetails({
    required this.bill,
    this.category,
    this.account,
    this.paymentsByPeriod = const {},
  });

  bool isPeriodPaid(String periodKey) =>
      paymentsByPeriod.containsKey(periodKey);

  /// Calendar days remaining until due date (negative when overdue).
  int daysUntilDue([DateTime? now]) {
    final ref = now ?? DateTime.now();
    final today = DateTime(ref.year, ref.month, ref.day);
    final dueLocal = bill.nextDueDate.toLocal();
    final due = DateTime(dueLocal.year, dueLocal.month, dueLocal.day);
    return due.difference(today).inDays;
  }

  /// Monthly-normalized minor-unit cost (`yearly` divided by 12).
  int get monthlyEquivalentMinor => bill.frequency == 'yearly'
      ? (bill.amountMinor / 12).round()
      : bill.amountMinor;
}

/// Date math helper for advancing monthly and yearly recurring bills.
class BillDateHelper {
  BillDateHelper._();

  /// Advances [current] by 1 month or 1 year, clamping day-of-month to the
  /// target month's length (e.g., Jan 31 -> Feb 28/29).
  static DateTime advanceDueDate(DateTime current, String frequency) {
    final local = current.toLocal();
    final targetYear = frequency == 'yearly'
        ? local.year + 1
        : (local.month == 12 ? local.year + 1 : local.year);
    final targetMonth = frequency == 'yearly'
        ? local.month
        : (local.month == 12 ? 1 : local.month + 1);

    final daysInTargetMonth = DateTime(targetYear, targetMonth + 1, 0).day;
    final clampedDay =
        local.day > daysInTargetMonth ? daysInTargetMonth : local.day;

    return DateTime(
      targetYear,
      targetMonth,
      clampedDay,
      local.hour,
      local.minute,
    );
  }

  /// Steps back one monthly or yearly cycle from [due].
  static DateTime previousCycleDate(DateTime due, String frequency) {
    final local = due.toLocal();
    final targetYear = frequency == 'yearly'
        ? local.year - 1
        : (local.month == 1 ? local.year - 1 : local.year);
    final targetMonth = frequency == 'yearly'
        ? local.month
        : (local.month == 1 ? 12 : local.month - 1);

    final daysInTargetMonth = DateTime(targetYear, targetMonth + 1, 0).day;
    final clampedDay =
        local.day > daysInTargetMonth ? daysInTargetMonth : local.day;

    return DateTime(
      targetYear,
      targetMonth,
      clampedDay,
      local.hour,
      local.minute,
    );
  }

  /// Given the date the user last paid a bill ([lastPaidLocal]), computes the
  /// upcoming due date (`+1 month` or `+1 year`, advancing until >= today).
  static DateTime nextDueFromLastPaid(
    DateTime lastPaidLocal,
    String frequency, {
    int hour = 9,
    int minute = 0,
    DateTime? now,
  }) {
    final ref = now ?? DateTime.now();
    final todayStart = DateTime(ref.year, ref.month, ref.day);
    var candidate = advanceDueDate(
      DateTime(
        lastPaidLocal.year,
        lastPaidLocal.month,
        lastPaidLocal.day,
        hour,
        minute,
      ),
      frequency,
    );
    while (DateTime(candidate.year, candidate.month, candidate.day)
        .isBefore(todayStart)) {
      candidate = advanceDueDate(candidate, frequency);
    }
    return candidate;
  }
}

/// Savings goal paired with source/destination accounts and live contribution totals.
class SavingsGoalWithProgress {
  final SavingsGoal goal;
  final Account fromAccount;
  final Account toAccount;
  final int savedMinor;
  final int contributionCount;
  final bool savedToday;

  const SavingsGoalWithProgress({
    required this.goal,
    required this.fromAccount,
    required this.toAccount,
    required this.savedMinor,
    required this.contributionCount,
    required this.savedToday,
  });

  int get remainingMinor => math.max(0, goal.targetAmountMinor - savedMinor);

  double get progressRatio => goal.targetAmountMinor > 0
      ? (savedMinor / goal.targetAmountMinor).clamp(0.0, 1.0)
      : 0.0;
}

/// Computed saving plan metrics when a target amount and deadline are set.
class SavingsPlan {
  final int remainingMinor;
  final int daysRemaining;
  final int requiredDailyMinor;
  final int requiredWeeklyMinor;
  final int requiredMonthlyMinor;
  final bool isOnTrack;
  final DateTime? projectedCompletionDate;
  final List<({int percent, int targetMinor, DateTime date})> milestones;

  const SavingsPlan({
    required this.remainingMinor,
    required this.daysRemaining,
    required this.requiredDailyMinor,
    required this.requiredWeeklyMinor,
    required this.requiredMonthlyMinor,
    required this.isOnTrack,
    required this.projectedCompletionDate,
    required this.milestones,
  });
}

/// Pure deterministic planner turning a savings target + deadline into daily,
/// weekly, and monthly saving schedules & milestone checkpoints.
class SavingsPlanCalculator {
  SavingsPlanCalculator._();

  static SavingsPlan build({
    required int targetAmountMinor,
    required int savedAmountMinor,
    required int defaultDailyAmountMinor,
    required DateTime? targetDate,
    DateTime? now,
  }) {
    final ref = now ?? DateTime.now();
    final today = DateTime(ref.year, ref.month, ref.day);
    final remaining = math.max(0, targetAmountMinor - savedAmountMinor);

    final int daysLeft;
    if (targetDate == null) {
      daysLeft = defaultDailyAmountMinor > 0
          ? math.max(1, (remaining / defaultDailyAmountMinor).ceil())
          : 30;
    } else {
      final dueLocal = targetDate.toLocal();
      final dueDay = DateTime(dueLocal.year, dueLocal.month, dueLocal.day);
      daysLeft = math.max(1, dueDay.difference(today).inDays);
    }

    final reqDaily = remaining == 0 ? 0 : (remaining / daysLeft).ceil();
    final weeks = math.max(1.0, daysLeft / 7.0);
    final months = math.max(1.0, daysLeft / 30.4375);
    final reqWeekly = remaining == 0 ? 0 : (remaining / weeks).ceil();
    final reqMonthly = remaining == 0 ? 0 : (remaining / months).ceil();

    final isOnTrack =
        remaining == 0 || defaultDailyAmountMinor >= reqDaily;

    final DateTime? projected = remaining == 0
        ? today
        : (defaultDailyAmountMinor > 0
            ? today.add(
                Duration(days: (remaining / defaultDailyAmountMinor).ceil()),
              )
            : null);

    final milestones = <({int percent, int targetMinor, DateTime date})>[];
    if (targetAmountMinor > 0 && remaining > 0) {
      for (final pct in const [25, 50, 75, 100]) {
        final thresholdMinor = ((targetAmountMinor * pct) / 100).round();
        final neededFromNow = math.max(0, thresholdMinor - savedAmountMinor);
        final daysToMilestone = reqDaily > 0
            ? (neededFromNow / reqDaily).ceil()
            : 0;
        milestones.add((
          percent: pct,
          targetMinor: thresholdMinor,
          date: today.add(Duration(days: daysToMilestone)),
        ));
      }
    }

    return SavingsPlan(
      remainingMinor: remaining,
      daysRemaining: daysLeft,
      requiredDailyMinor: reqDaily,
      requiredWeeklyMinor: reqWeekly,
      requiredMonthlyMinor: reqMonthly,
      isOnTrack: isOnTrack,
      projectedCompletionDate: projected,
      milestones: milestones,
    );
  }
}

/// Monthly savings transfer point for the 6-month savings analytics chart.
class MonthlySavingsPoint {
  final int year;
  final int month;
  final int savedMinor;

  const MonthlySavingsPoint({
    required this.year,
    required this.month,
    required this.savedMinor,
  });
}

/// Aggregate savings analytics for the active month & trailing 6 months.
class SavingsAnalyticsSummary {
  final int totalSavingsAccountsBalanceMinor;
  final int totalGoalSavedMinor;
  final int totalGoalTargetMinor;
  final int monthlySavedMinor;
  final int monthlyIncomeMinor;
  final double savingsRatePercent;
  final int daysSavedThisMonth;
  final List<MonthlySavingsPoint> trailingSixMonths;

  const SavingsAnalyticsSummary({
    required this.totalSavingsAccountsBalanceMinor,
    required this.totalGoalSavedMinor,
    required this.totalGoalTargetMinor,
    required this.monthlySavedMinor,
    required this.monthlyIncomeMinor,
    required this.savingsRatePercent,
    required this.daysSavedThisMonth,
    required this.trailingSixMonths,
  });
}

/// Cashbook lent/borrowed entry paired with its partial installment history.
class CashbookEntryWithInstallments {
  final CashbookEntry entry;
  final List<CashbookInstallment> installments;

  const CashbookEntryWithInstallments({
    required this.entry,
    required this.installments,
  });

  int get additionalPrincipalMinor {
    var sum = 0;
    for (final inst in installments) {
      if (inst.kind == 'principal_add') {
        sum += inst.amountMinor;
      }
    }
    return sum;
  }

  int get totalPrincipalMinor => entry.principalMinor + additionalPrincipalMinor;

  int get totalPaidMinor {
    var sum = 0;
    for (final inst in installments) {
      if (inst.kind == 'repayment') {
        sum += inst.amountMinor;
      }
    }
    return sum;
  }

  int get remainingMinor =>
      math.max(0, totalPrincipalMinor - totalPaidMinor);

  bool get isSettled => remainingMinor <= 0;

  double get progressRatio => totalPrincipalMinor > 0
      ? (totalPaidMinor / totalPrincipalMinor).clamp(0.0, 1.0)
      : 1.0;
}

/// Summary totals across all active Cashbook entries.
class CashbookSummary {
  final int toReceiveMinor;
  final int toPayMinor;
  final int activeCount;

  const CashbookSummary({
    required this.toReceiveMinor,
    required this.toPayMinor,
    required this.activeCount,
  });

  int get netPositionMinor => toReceiveMinor - toPayMinor;
}

/// Multi-criteria filter configuration for the Records Ledger feed.
class TransactionFilter {
  final String searchQuery;
  final Set<String> accountIds;
  final Set<String> categoryIds;
  final Set<String> types;
  final int? minAmountMinor;
  final int? maxAmountMinor;

  const TransactionFilter({
    this.searchQuery = '',
    this.accountIds = const {},
    this.categoryIds = const {},
    this.types = const {},
    this.minAmountMinor,
    this.maxAmountMinor,
  });

  bool get isActive =>
      searchQuery.trim().isNotEmpty ||
      accountIds.isNotEmpty ||
      categoryIds.isNotEmpty ||
      types.isNotEmpty ||
      minAmountMinor != null ||
      maxAmountMinor != null;

  TransactionFilter copyWith({
    String? searchQuery,
    Set<String>? accountIds,
    Set<String>? categoryIds,
    Set<String>? types,
    int? Function()? minAmountMinor,
    int? Function()? maxAmountMinor,
  }) {
    return TransactionFilter(
      searchQuery: searchQuery ?? this.searchQuery,
      accountIds: accountIds ?? this.accountIds,
      categoryIds: categoryIds ?? this.categoryIds,
      types: types ?? this.types,
      minAmountMinor:
          minAmountMinor != null ? minAmountMinor() : this.minAmountMinor,
      maxAmountMinor:
          maxAmountMinor != null ? maxAmountMinor() : this.maxAmountMinor,
    );
  }
}

@DriftAccessor(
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
)
class FinanceDao extends DatabaseAccessor<AppDatabase> with _$FinanceDaoMixin {
  FinanceDao(super.db);

  // ---------------------------------------------------------------------------
  // Reactive Account & Balance Queries (FR-03)
  // ---------------------------------------------------------------------------

  /// Watches all non-deleted accounts along with their live SQL balance:
  /// `Initial + Sum(Income) - Sum(Expense) + Sum(Transfers In) - Sum(Transfers Out)`.
  Stream<List<AccountWithBalance>> watchAccountsWithBalances({
    bool includeArchived = false,
  }) {
    return customSelect(
      '''
      SELECT
        a.*,
        a.initial_balance_minor
        + COALESCE((
            SELECT SUM(t.amount_minor)
            FROM transactions t
            WHERE t.account_id = a.id
              AND t.type = 'income'
              AND t.is_deleted = 0
          ), 0)
        - COALESCE((
            SELECT SUM(t.amount_minor)
            FROM transactions t
            WHERE t.account_id = a.id
              AND t.type = 'expense'
              AND t.is_deleted = 0
          ), 0)
        + COALESCE((
            SELECT SUM(t.amount_minor)
            FROM transactions t
            WHERE t.to_account_id = a.id
              AND t.type = 'transfer'
              AND t.is_deleted = 0
          ), 0)
        - COALESCE((
            SELECT SUM(t.amount_minor)
            FROM transactions t
            WHERE t.account_id = a.id
              AND t.type = 'transfer'
              AND t.is_deleted = 0
          ), 0) AS current_balance_minor
      FROM accounts a
      WHERE a.is_deleted = 0
        AND (? = 1 OR a.is_archived = 0)
      ORDER BY a.created_at ASC, a.name ASC
      ''',
      variables: [Variable.withInt(includeArchived ? 1 : 0)],
      readsFrom: {accounts, transactions},
    ).watch().map((rows) {
      return rows.map((row) {
        final account = accounts.map(row.data);
        final balance = row.read<int>('current_balance_minor');
        return AccountWithBalance(
          account: account,
          currentBalanceMinor: balance,
        );
      }).toList(growable: false);
    });
  }

  /// Watches the aggregated Net Worth (minor units) of all non-archived,
  /// non-excluded accounts.
  Stream<int> watchNetWorthMinor() {
    return watchAccountsWithBalances(includeArchived: false).map((list) {
      var total = 0;
      for (final item in list) {
        if (!item.account.isExcludedFromNetWorth) {
          total += item.currentBalanceMinor;
        }
      }
      return total;
    });
  }

  Future<int> countTransactionsForAccount(String accountId) async {
    final query = selectOnly(transactions)
      ..addColumns([transactions.id.count()])
      ..where(
        transactions.isDeleted.equals(false) &
            (transactions.accountId.equals(accountId) |
                transactions.toAccountId.equals(accountId)),
      );
    final row = await query.getSingle();
    return row.read(transactions.id.count()) ?? 0;
  }

  // ---------------------------------------------------------------------------
  // Reactive Category Queries (FR-06)
  // ---------------------------------------------------------------------------

  /// Watches all non-deleted categories, optionally filtered by [type]
  /// (`'income'` or `'expense'`) and archival state.
  Stream<List<Category>> watchCategories({
    String? type,
    bool includeArchived = false,
  }) {
    final query = select(categories)
      ..where((c) {
        Expression<bool> predicate = c.isDeleted.equals(false);
        if (!includeArchived) {
          predicate = predicate & c.isArchived.equals(false);
        }
        if (type != null) {
          predicate = predicate & c.type.equals(type);
        }
        return predicate;
      })
      ..orderBy([(c) => OrderingTerm.asc(c.name)]);
    return query.watch();
  }

  Future<int> countTransactionsForCategory(String categoryId) async {
    final query = selectOnly(transactions)
      ..addColumns([transactions.id.count()])
      ..where(
        transactions.isDeleted.equals(false) &
            transactions.categoryId.equals(categoryId),
      );
    final row = await query.getSingle();
    return row.read(transactions.id.count()) ?? 0;
  }

  Future<String> _ensureSystemCategory({
    required String id,
    required String name,
    required String type,
    required String iconKey,
    required int colorValue,
  }) async {
    final existing = await (select(categories)
          ..where((c) => c.id.equals(id)))
        .getSingleOrNull();

    final now = DateTime.now().toUtc();
    if (existing == null) {
      await into(categories).insert(
        CategoriesCompanion.insert(
          id: id,
          name: name,
          type: type,
          iconKey: Value(iconKey),
          colorValue: Value(colorValue),
          createdAt: Value(now),
          updatedAt: Value(now),
        ),
      );
    } else if (existing.isDeleted ||
        existing.isArchived ||
        existing.name != name) {
      await (update(categories)..where((c) => c.id.equals(id))).write(
        CategoriesCompanion(
          name: Value(name),
          isDeleted: const Value(false),
          isArchived: const Value(false),
          updatedAt: Value(now),
        ),
      );
    }
    return id;
  }

  /// Ensures an "Uncategorized" bucket exists for [type] (`'expense'` or
  /// `'income'`) and returns its ID.
  Future<String> ensureUncategorizedCategory(String type) {
    final isIncome = type == 'income';
    return _ensureSystemCategory(
      id: isIncome ? 'c0-uncategorized-income' : 'c0-uncategorized-expense',
      name: 'Uncategorized',
      type: type,
      iconKey: 'cat_shopping',
      colorValue: 0xFF64748B,
    );
  }

  /// Ensures `Lending` (`'expense'`) or `Borrowing` (`'income'`) exists so
  /// Cashbook account movements never fall back to Uncategorized in Analytics.
  Future<String> ensureCashbookCategory(String type) {
    final isIncome = type == 'income';
    return _ensureSystemCategory(
      id: isIncome ? 'c10-cashbook-income' : 'c9-cashbook-expense',
      name: isIncome ? 'Borrowing' : 'Lending',
      type: isIncome ? 'income' : 'expense',
      iconKey: isIncome ? 'cashbook_handcoins' : 'cashbook_lent',
      colorValue: isIncome ? 0xFF14B8A6 : 0xFF6366F1,
    );
  }

  /// Ensures `Subscription` (`'expense'`) exists so manually paid monthly and
  /// yearly bills appear under `Subscription (<Name>)` in Analytics.
  Future<String> ensureSubscriptionCategory() {
    return _ensureSystemCategory(
      id: 'c11-subscription-expense',
      name: 'Subscription',
      type: 'expense',
      iconKey: 'sub_other',
      colorValue: 0xFF8B5CF6,
    );
  }

  /// Atomically reassigns all non-deleted transactions from [fromCategoryId]
  /// to an "Uncategorized" bucket of the same [type] and soft-deletes the
  /// source category and its budgets.
  Future<void> reassignToUncategorizedAndDelete({
    required String fromCategoryId,
    required String type,
  }) async {
    await transaction(() async {
      final targetId = await ensureUncategorizedCategory(type);
      final now = DateTime.now().toUtc();

      await (update(transactions)
            ..where(
              (t) =>
                  t.categoryId.equals(fromCategoryId) &
                  t.isDeleted.equals(false),
            ))
          .write(
        TransactionsCompanion(
          categoryId: Value(targetId),
          updatedAt: Value(now),
        ),
      );

      await (update(budgets)
            ..where(
              (b) =>
                  b.categoryId.equals(fromCategoryId) &
                  b.isDeleted.equals(false),
            ))
          .write(
        BudgetsCompanion(
          isDeleted: const Value(true),
          updatedAt: Value(now),
        ),
      );

      await (update(categories)..where((c) => c.id.equals(fromCategoryId)))
          .write(
        CategoriesCompanion(
          isDeleted: const Value(true),
          updatedAt: Value(now),
        ),
      );
    });
  }

  // ---------------------------------------------------------------------------
  // Reactive Records Ledger, Search & Grouping (FR-02)
  // ---------------------------------------------------------------------------

  /// Watches monthly transactions matching [year], [month], and optional [filter].
  Stream<List<TransactionWithDetails>> watchMonthlyTransactions({
    required int year,
    required int month,
    TransactionFilter filter = const TransactionFilter(),
  }) {
    final monthStart = DateTime(year, month, 1);
    final monthEnd = DateTime(year, month + 1, 1);

    final srcAccount = alias(accounts, 'src_acc');
    final dstAccount = alias(accounts, 'dst_acc');

    final query = select(transactions).join([
      innerJoin(srcAccount, srcAccount.id.equalsExp(transactions.accountId)),
      leftOuterJoin(
        dstAccount,
        dstAccount.id.equalsExp(transactions.toAccountId),
      ),
      leftOuterJoin(
        categories,
        categories.id.equalsExp(transactions.categoryId),
      ),
    ]);

    query.where(
      transactions.isDeleted.equals(false) &
          transactions.timestamp.isBiggerOrEqualValue(monthStart) &
          transactions.timestamp.isSmallerThanValue(monthEnd),
    );

    if (filter.accountIds.isNotEmpty) {
      query.where(
        transactions.accountId.isIn(filter.accountIds) |
            transactions.toAccountId.isIn(filter.accountIds),
      );
    }

    if (filter.categoryIds.isNotEmpty) {
      query.where(transactions.categoryId.isIn(filter.categoryIds));
    }

    if (filter.types.isNotEmpty) {
      query.where(transactions.type.isIn(filter.types));
    }

    if (filter.minAmountMinor != null) {
      query.where(
        transactions.amountMinor.isBiggerOrEqualValue(filter.minAmountMinor!),
      );
    }

    if (filter.maxAmountMinor != null) {
      query.where(
        transactions.amountMinor.isSmallerOrEqualValue(filter.maxAmountMinor!),
      );
    }

    query.orderBy([
      OrderingTerm.desc(transactions.timestamp),
      OrderingTerm.desc(transactions.createdAt),
    ]);

    final normalizedSearch = filter.searchQuery.trim().toLowerCase();

    return query.watch().map((rows) {
      final results = <TransactionWithDetails>[];
      for (final row in rows) {
        final tx = row.readTable(transactions);
        final src = row.readTable(srcAccount);
        final dst = row.readTableOrNull(dstAccount);
        final cat = row.readTableOrNull(categories);

        if (normalizedSearch.isNotEmpty) {
          final majorAmount = CurrencyFormatter.toMajorDecimalString(
            tx.amountMinor,
          ).toLowerCase();
          final matchesNote = tx.note.toLowerCase().contains(normalizedSearch);
          final matchesCategory =
              cat?.name.toLowerCase().contains(normalizedSearch) ?? false;
          final matchesAccount =
              src.name.toLowerCase().contains(normalizedSearch) ||
                  (dst?.name.toLowerCase().contains(normalizedSearch) ?? false);
          final matchesAmount = majorAmount.contains(normalizedSearch) ||
              tx.amountMinor.toString().contains(normalizedSearch);

          if (!matchesNote &&
              !matchesCategory &&
              !matchesAccount &&
              !matchesAmount) {
            continue;
          }
        }

        results.add(
          TransactionWithDetails(
            transaction: tx,
            account: src,
            destinationAccount: dst,
            category: cat,
          ),
        );
      }
      return results;
    });
  }

  /// Watches monthly transactions grouped by localized calendar day with
  /// computed daily net totals.
  Stream<List<DailyTransactionGroup>> watchMonthlyGroupedTransactions({
    required int year,
    required int month,
    TransactionFilter filter = const TransactionFilter(),
  }) {
    return watchMonthlyTransactions(
      year: year,
      month: month,
      filter: filter,
    ).map((items) {
      final grouped = <DateTime, List<TransactionWithDetails>>{};
      for (final item in items) {
        final localTs = item.transaction.timestamp.toLocal();
        final dayKey = DateTime(localTs.year, localTs.month, localTs.day);
        grouped.putIfAbsent(dayKey, () => []).add(item);
      }

      final sortedDays = grouped.keys.toList()
        ..sort((a, b) => b.compareTo(a));

      return sortedDays.map((day) {
        final dayItems = grouped[day]!;
        var dailyNet = 0;
        for (final item in dayItems) {
          dailyNet += item.netFlowMinor;
        }
        return DailyTransactionGroup(
          date: day,
          netMinor: dailyNet,
          items: dayItems,
        );
      }).toList(growable: false);
    });
  }

  /// Watches aggregate monthly Income, Expense, and Net Balance (minor units).
  Stream<MonthlySummary> watchMonthlySummary({
    required int year,
    required int month,
  }) {
    final monthStart = DateTime(year, month, 1);
    final monthEnd = DateTime(year, month + 1, 1);

    final query = select(transactions)
      ..where(
        (t) =>
            t.isDeleted.equals(false) &
            t.timestamp.isBiggerOrEqualValue(monthStart) &
            t.timestamp.isSmallerThanValue(monthEnd) &
            t.type.isIn(const ['income', 'expense']),
      );

    return query.watch().map((rows) {
      var income = 0;
      var expense = 0;
      for (final row in rows) {
        if (row.type == 'income') {
          income += row.amountMinor;
        } else if (row.type == 'expense') {
          expense += row.amountMinor;
        }
      }
      return MonthlySummary(incomeMinor: income, expenseMinor: expense);
    });
  }

  // ---------------------------------------------------------------------------
  // Analytics Queries (FR-05)
  // ---------------------------------------------------------------------------

  static String? _extractPrefixedDetail(String note, List<String> prefixes) {
    for (final prefix in prefixes) {
      if (note.startsWith(prefix)) {
        var rest = note.substring(prefix.length);
        final sepIdx = rest.indexOf(' • ');
        if (sepIdx >= 0) {
          rest = rest.substring(0, sepIdx);
        }
        final value = rest.trim();
        if (value.isNotEmpty) return value;
      }
    }
    return null;
  }

  static String? _extractBreakdownDetail(Category? cat, String note) {
    if (cat == null) return null;
    if (cat.id == 'c9-cashbook-expense' || cat.id == 'c10-cashbook-income') {
      return _extractPrefixedDetail(note, const [
        'Cashbook lent to ',
        'Cashbook borrowed from ',
        'Cashbook: Received back from ',
        'Cashbook: Repaid to ',
        'Cashbook: Lent more to ',
        'Cashbook: Borrowed more from ',
      ]);
    }
    if (cat.id == 'c11-subscription-expense') {
      return _extractPrefixedDetail(note, const [
        'Subscription: ',
        'Bill paid: ',
      ]);
    }
    return null;
  }

  /// Watches ranked category spending (or income) breakdowns for `[start, end)`.
  Stream<List<CategorySpendBreakdown>> watchCategoryBreakdownInRange({
    required DateTime start,
    required DateTime end,
    String type = 'expense',
  }) {
    final query = select(transactions).join([
      leftOuterJoin(
        categories,
        categories.id.equalsExp(transactions.categoryId),
      ),
    ])
      ..where(
        transactions.isDeleted.equals(false) &
            transactions.type.equals(type) &
            transactions.timestamp.isBiggerOrEqualValue(start) &
            transactions.timestamp.isSmallerThanValue(end),
      );

    return query.watch().map((rows) {
      final totalsByKey = <String, int>{};
      final categoryByKey = <String, Category?>{};
      final detailByKey = <String, String?>{};
      var grandTotal = 0;

      for (final row in rows) {
        final tx = row.readTable(transactions);
        final cat = row.readTableOrNull(categories);
        final detail = _extractBreakdownDetail(cat, tx.note);
        final baseKey = cat?.id ?? '__uncategorized__';
        final key = detail != null ? '$baseKey::$detail' : baseKey;
        categoryByKey[key] = cat;
        detailByKey[key] = detail;
        totalsByKey[key] = (totalsByKey[key] ?? 0) + tx.amountMinor;
        grandTotal += tx.amountMinor;
      }

      final entries = totalsByKey.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));

      return entries.map((entry) {
        final pct = grandTotal > 0 ? (entry.value / grandTotal) * 100.0 : 0.0;
        return CategorySpendBreakdown(
          category: categoryByKey[entry.key],
          totalMinor: entry.value,
          percentage: pct,
          subtitleDetail: detailByKey[entry.key],
        );
      }).toList(growable: false);
    });
  }

  /// Watches ranked category spending (or income) breakdowns for a given month.
  Stream<List<CategorySpendBreakdown>> watchCategorySpendingBreakdown({
    required int year,
    required int month,
    String type = 'expense',
  }) {
    final monthStart = DateTime(year, month, 1);
    final monthEnd = DateTime(year, month + 1, 1);
    return watchCategoryBreakdownInRange(
      start: monthStart,
      end: monthEnd,
      type: type,
    );
  }

  /// Watches ranked category spending (or income) breakdowns for a full year.
  Stream<List<CategorySpendBreakdown>> watchYearlyCategoryBreakdown({
    required int year,
    String type = 'expense',
  }) {
    return watchCategoryBreakdownInRange(
      start: DateTime(year, 1, 1),
      end: DateTime(year + 1, 1, 1),
      type: type,
    );
  }

  /// Watches monthly Income vs. Expense cashflow across an explicit list of
  /// `(year, month)` buckets.
  Stream<List<MonthlyCashflowPoint>> _watchCashflowForMonths(
    List<({int year, int month})> months,
  ) {
    final rangeStart = DateTime(months.first.year, months.first.month, 1);
    final last = months.last;
    final rangeEnd = DateTime(last.year, last.month + 1, 1);

    final query = select(transactions)
      ..where(
        (t) =>
            t.isDeleted.equals(false) &
            t.timestamp.isBiggerOrEqualValue(rangeStart) &
            t.timestamp.isSmallerThanValue(rangeEnd) &
            t.type.isIn(const ['income', 'expense']),
      );

    return query.watch().map((rows) {
      final incomeMap = <String, int>{};
      final expenseMap = <String, int>{};

      for (final tx in rows) {
        final local = tx.timestamp.toLocal();
        final key = DateFormatters.yearMonthKey(local.year, local.month);
        if (tx.type == 'income') {
          incomeMap[key] = (incomeMap[key] ?? 0) + tx.amountMinor;
        } else if (tx.type == 'expense') {
          expenseMap[key] = (expenseMap[key] ?? 0) + tx.amountMinor;
        }
      }

      return months.map((m) {
        final key = DateFormatters.yearMonthKey(m.year, m.month);
        return MonthlyCashflowPoint(
          year: m.year,
          month: m.month,
          incomeMinor: incomeMap[key] ?? 0,
          expenseMinor: expenseMap[key] ?? 0,
        );
      }).toList(growable: false);
    });
  }

  /// Watches trailing 6 calendar months of Income vs. Expense totals ending at
  /// `(endYear, endMonth)`.
  Stream<List<MonthlyCashflowPoint>> watchTrailingSixMonthCashflow({
    required int endYear,
    required int endMonth,
  }) {
    final months = DateFormatters.trailingMonths(endYear, endMonth, count: 6);
    return _watchCashflowForMonths(months);
  }

  /// Watches Jan–Dec Income vs. Expense totals for [year].
  Stream<List<MonthlyCashflowPoint>> watchYearlyCashflow(int year) {
    final months = [
      for (var m = 1; m <= 12; m++) (year: year, month: m),
    ];
    return _watchCashflowForMonths(months);
  }

  /// Watches joined transactions across an arbitrary date range `[start, end)`
  /// for the in-app spreadsheet viewer.
  Stream<List<TransactionWithDetails>> watchTransactionsInRange({
    required DateTime start,
    required DateTime end,
  }) {
    final srcAccount = alias(accounts, 'sheet_src_acc');
    final dstAccount = alias(accounts, 'sheet_dst_acc');

    final query = select(transactions).join([
      innerJoin(srcAccount, srcAccount.id.equalsExp(transactions.accountId)),
      leftOuterJoin(
        dstAccount,
        dstAccount.id.equalsExp(transactions.toAccountId),
      ),
      leftOuterJoin(
        categories,
        categories.id.equalsExp(transactions.categoryId),
      ),
    ])
      ..where(
        transactions.isDeleted.equals(false) &
            transactions.timestamp.isBiggerOrEqualValue(start) &
            transactions.timestamp.isSmallerThanValue(end),
      )
      ..orderBy([
        OrderingTerm.desc(transactions.timestamp),
        OrderingTerm.desc(transactions.createdAt),
      ]);

    return query.watch().map((rows) {
      return rows
          .map(
            (row) => TransactionWithDetails(
              transaction: row.readTable(transactions),
              account: row.readTable(srcAccount),
              destinationAccount: row.readTableOrNull(dstAccount),
              category: row.readTableOrNull(categories),
            ),
          )
          .toList(growable: false);
    });
  }

  /// Watches aggregate Income & Expense totals for `[start, end)`.
  Stream<MonthlySummary> watchSummaryInRange({
    required DateTime start,
    required DateTime end,
  }) {
    final query = select(transactions)
      ..where(
        (t) =>
            t.isDeleted.equals(false) &
            t.timestamp.isBiggerOrEqualValue(start) &
            t.timestamp.isSmallerThanValue(end) &
            t.type.isIn(const ['income', 'expense']),
      );

    return query.watch().map((rows) {
      var income = 0;
      var expense = 0;
      for (final row in rows) {
        if (row.type == 'income') {
          income += row.amountMinor;
        } else if (row.type == 'expense') {
          expense += row.amountMinor;
        }
      }
      return MonthlySummary(incomeMinor: income, expenseMinor: expense);
    });
  }

  // ---------------------------------------------------------------------------
  // Monthly Budgeting Engine Queries (FR-04)
  // ---------------------------------------------------------------------------

  /// Watches budgeted categories for [year]/[month] alongside live spend.
  Stream<List<BudgetProgress>> watchMonthlyBudgets({
    required int year,
    required int month,
  }) {
    final ym = DateFormatters.yearMonthKey(year, month);
    final monthStart = DateTime(year, month, 1);
    final monthEnd = DateTime(year, month + 1, 1);

    return customSelect(
      '''
      SELECT
        b.id AS b_id,
        b.category_id AS b_category_id,
        b.limit_amount_minor AS b_limit_amount_minor,
        b.year_month AS b_year_month,
        b.created_at AS b_created_at,
        b.updated_at AS b_updated_at,
        b.is_deleted AS b_is_deleted,
        c.id AS c_id,
        c.name AS c_name,
        c.type AS c_type,
        c.icon_key AS c_icon_key,
        c.color_value AS c_color_value,
        c.is_archived AS c_is_archived,
        c.created_at AS c_created_at,
        c.updated_at AS c_updated_at,
        c.is_deleted AS c_is_deleted,
        COALESCE((
          SELECT SUM(t.amount_minor)
          FROM transactions t
          WHERE t.category_id = b.category_id
            AND t.type = 'expense'
            AND t.is_deleted = 0
            AND t.timestamp >= ?
            AND t.timestamp < ?
        ), 0) AS spent_minor
      FROM budgets b
      INNER JOIN categories c ON c.id = b.category_id
      WHERE b.year_month = ?
        AND b.is_deleted = 0
        AND c.is_deleted = 0
      ORDER BY spent_minor DESC, c.name ASC
      ''',
      variables: [
        Variable.withDateTime(monthStart),
        Variable.withDateTime(monthEnd),
        Variable.withString(ym),
      ],
      readsFrom: {budgets, categories, transactions},
    ).watch().map((rows) {
      return rows.map((row) {
        final budget = Budget(
          id: row.read<String>('b_id'),
          categoryId: row.read<String>('b_category_id'),
          limitAmountMinor: row.read<int>('b_limit_amount_minor'),
          yearMonth: row.read<String>('b_year_month'),
          createdAt: row.read<DateTime>('b_created_at'),
          updatedAt: row.read<DateTime>('b_updated_at'),
          isDeleted: row.read<bool>('b_is_deleted'),
        );
        final category = Category(
          id: row.read<String>('c_id'),
          name: row.read<String>('c_name'),
          type: row.read<String>('c_type'),
          iconKey: row.read<String>('c_icon_key'),
          colorValue: row.read<int>('c_color_value'),
          isArchived: row.read<bool>('c_is_archived'),
          createdAt: row.read<DateTime>('c_created_at'),
          updatedAt: row.read<DateTime>('c_updated_at'),
          isDeleted: row.read<bool>('c_is_deleted'),
        );
        final spent = row.read<int>('spent_minor');
        return BudgetProgress(
          budget: budget,
          category: category,
          spentMinor: spent,
        );
      }).toList(growable: false);
    });
  }

  /// Watches active expense categories lacking a budget in [year]/[month].
  Stream<List<UnbudgetedCategory>> watchUnbudgetedExpenseCategories({
    required int year,
    required int month,
  }) {
    final ym = DateFormatters.yearMonthKey(year, month);
    final monthStart = DateTime(year, month, 1);
    final monthEnd = DateTime(year, month + 1, 1);

    return customSelect(
      '''
      SELECT
        c.*,
        COALESCE((
          SELECT SUM(t.amount_minor)
          FROM transactions t
          WHERE t.category_id = c.id
            AND t.type = 'expense'
            AND t.is_deleted = 0
            AND t.timestamp >= ?
            AND t.timestamp < ?
        ), 0) AS spent_minor
      FROM categories c
      WHERE c.is_deleted = 0
        AND c.is_archived = 0
        AND c.type = 'expense'
        AND NOT EXISTS (
          SELECT 1
          FROM budgets b
          WHERE b.category_id = c.id
            AND b.year_month = ?
            AND b.is_deleted = 0
        )
      ORDER BY spent_minor DESC, c.name ASC
      ''',
      variables: [
        Variable.withDateTime(monthStart),
        Variable.withDateTime(monthEnd),
        Variable.withString(ym),
      ],
      readsFrom: {categories, budgets, transactions},
    ).watch().map((rows) {
      return rows.map((row) {
        final category = categories.map(row.data);
        final spent = row.read<int>('spent_minor');
        return UnbudgetedCategory(category: category, spentMinor: spent);
      }).toList(growable: false);
    });
  }

  /// Creates or updates the active monthly budget for [categoryId] + [yearMonth].
  Future<void> upsertMonthlyBudget({
    required String categoryId,
    required int limitAmountMinor,
    required String yearMonth,
    String? existingId,
  }) async {
    final now = DateTime.now().toUtc();
    if (existingId != null) {
      await (update(budgets)..where((b) => b.id.equals(existingId))).write(
        BudgetsCompanion(
          limitAmountMinor: Value(limitAmountMinor),
          updatedAt: Value(now),
        ),
      );
      return;
    }

    final existing = await (select(budgets)
          ..where(
            (b) =>
                b.categoryId.equals(categoryId) &
                b.yearMonth.equals(yearMonth) &
                b.isDeleted.equals(false),
          ))
        .getSingleOrNull();

    if (existing != null) {
      await (update(budgets)..where((b) => b.id.equals(existing.id))).write(
        BudgetsCompanion(
          limitAmountMinor: Value(limitAmountMinor),
          updatedAt: Value(now),
        ),
      );
      return;
    }

    await into(budgets).insert(
      BudgetsCompanion.insert(
        id: UuidGenerator.v4(),
        categoryId: categoryId,
        limitAmountMinor: limitAmountMinor,
        yearMonth: yearMonth,
        createdAt: Value(now),
        updatedAt: Value(now),
      ),
    );
  }

  Future<void> softDeleteBudget(String budgetId) {
    final now = DateTime.now().toUtc();
    return (update(budgets)..where((b) => b.id.equals(budgetId))).write(
      BudgetsCompanion(
        isDeleted: const Value(true),
        updatedAt: Value(now),
      ),
    );
  }

  /// Idempotently copies active budgets from the previous calendar month into
  /// [year]/[month] for categories that do not yet have a limit assigned.
  Future<int> copyBudgetsFromPreviousMonth({
    required int year,
    required int month,
  }) async {
    final prev = DateFormatters.previousMonth(year, month);
    final prevYm = DateFormatters.yearMonthKey(prev.year, prev.month);
    final targetYm = DateFormatters.yearMonthKey(year, month);

    return transaction(() async {
      final prevBudgets = await (select(budgets)
            ..where(
              (b) => b.yearMonth.equals(prevYm) & b.isDeleted.equals(false),
            ))
          .get();

      if (prevBudgets.isEmpty) return 0;

      final existingTarget = await (select(budgets)
            ..where(
              (b) => b.yearMonth.equals(targetYm) & b.isDeleted.equals(false),
            ))
          .get();

      final existingCategoryIds =
          existingTarget.map((b) => b.categoryId).toSet();
      final now = DateTime.now().toUtc();

      var insertedCount = 0;
      await batch((b) {
        for (final prevBudget in prevBudgets) {
          if (existingCategoryIds.contains(prevBudget.categoryId)) {
            continue;
          }
          insertedCount++;
          b.insert(
            budgets,
            BudgetsCompanion.insert(
              id: UuidGenerator.v4(),
              categoryId: prevBudget.categoryId,
              limitAmountMinor: prevBudget.limitAmountMinor,
              yearMonth: targetYm,
              createdAt: Value(now),
              updatedAt: Value(now),
            ),
          );
        }
      });
      return insertedCount;
    });
  }

  // ---------------------------------------------------------------------------
  // Local-First Mutations (Deterministic UTC `updatedAt` & Soft-Tombstones)
  // ---------------------------------------------------------------------------

  Future<void> upsertAccount(AccountsCompanion entry) {
    final now = DateTime.now().toUtc();
    return into(accounts).insertOnConflictUpdate(
      entry.copyWith(updatedAt: Value(now)),
    );
  }

  Future<void> setAccountArchived(String accountId, {required bool archived}) {
    final now = DateTime.now().toUtc();
    return (update(accounts)..where((a) => a.id.equals(accountId))).write(
      AccountsCompanion(
        isArchived: Value(archived),
        updatedAt: Value(now),
      ),
    );
  }

  Future<void> softDeleteAccount(String accountId) {
    final now = DateTime.now().toUtc();
    return (update(accounts)..where((a) => a.id.equals(accountId))).write(
      AccountsCompanion(
        isDeleted: const Value(true),
        updatedAt: Value(now),
      ),
    );
  }

  Future<void> upsertCategory(CategoriesCompanion entry) {
    final now = DateTime.now().toUtc();
    return into(categories).insertOnConflictUpdate(
      entry.copyWith(updatedAt: Value(now)),
    );
  }

  Future<void> setCategoryArchived(
    String categoryId, {
    required bool archived,
  }) {
    final now = DateTime.now().toUtc();
    return (update(categories)..where((c) => c.id.equals(categoryId))).write(
      CategoriesCompanion(
        isArchived: Value(archived),
        updatedAt: Value(now),
      ),
    );
  }

  Future<void> softDeleteCategory(String categoryId) {
    final now = DateTime.now().toUtc();
    return (update(categories)..where((c) => c.id.equals(categoryId))).write(
      CategoriesCompanion(
        isDeleted: const Value(true),
        updatedAt: Value(now),
      ),
    );
  }

  Future<void> upsertTransaction(TransactionsCompanion entry) {
    final now = DateTime.now().toUtc();
    return into(transactions).insertOnConflictUpdate(
      entry.copyWith(updatedAt: Value(now)),
    );
  }

  Future<void> softDeleteTransaction(String transactionId) {
    final now = DateTime.now().toUtc();
    return (update(transactions)..where((t) => t.id.equals(transactionId)))
        .write(
      TransactionsCompanion(
        isDeleted: const Value(true),
        updatedAt: Value(now),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Delta Sync, Backup/Restore, Export & Wipe Primitives (FR-07 / Section 3.3)
  // ---------------------------------------------------------------------------

  Future<List<Account>> fetchAccountsUpdatedAfter(DateTime? watermark) {
    final query = select(accounts);
    if (watermark != null) {
      query.where((a) => a.updatedAt.isBiggerThanValue(watermark));
    }
    return query.get();
  }

  Future<List<Category>> fetchCategoriesUpdatedAfter(DateTime? watermark) {
    final query = select(categories);
    if (watermark != null) {
      query.where((c) => c.updatedAt.isBiggerThanValue(watermark));
    }
    return query.get();
  }

  Future<List<Transaction>> fetchTransactionsUpdatedAfter(DateTime? watermark) {
    final query = select(transactions);
    if (watermark != null) {
      query.where((t) => t.updatedAt.isBiggerThanValue(watermark));
    }
    return query.get();
  }

  Future<List<Budget>> fetchBudgetsUpdatedAfter(DateTime? watermark) {
    final query = select(budgets);
    if (watermark != null) {
      query.where((b) => b.updatedAt.isBiggerThanValue(watermark));
    }
    return query.get();
  }

  Future<List<Bill>> fetchBillsUpdatedAfter(DateTime? watermark) {
    final query = select(bills);
    if (watermark != null) {
      query.where((b) => b.updatedAt.isBiggerThanValue(watermark));
    }
    return query.get();
  }

  Future<List<BillPayment>> fetchBillPaymentsUpdatedAfter(DateTime? watermark) {
    final query = select(billPayments);
    if (watermark != null) {
      query.where((p) => p.updatedAt.isBiggerThanValue(watermark));
    }
    return query.get();
  }

  Future<List<SavingsGoal>> fetchSavingsGoalsUpdatedAfter(DateTime? watermark) {
    final query = select(savingsGoals);
    if (watermark != null) {
      query.where((g) => g.updatedAt.isBiggerThanValue(watermark));
    }
    return query.get();
  }

  Future<List<CashbookEntry>> fetchCashbookEntriesUpdatedAfter(
    DateTime? watermark,
  ) {
    final query = select(cashbookEntries);
    if (watermark != null) {
      query.where((e) => e.updatedAt.isBiggerThanValue(watermark));
    }
    return query.get();
  }

  Future<List<CashbookInstallment>> fetchCashbookInstallmentsUpdatedAfter(
    DateTime? watermark,
  ) {
    final query = select(cashbookInstallments);
    if (watermark != null) {
      query.where((i) => i.updatedAt.isBiggerThanValue(watermark));
    }
    return query.get();
  }

  Future<Account?> getAccountById(String id) =>
      (select(accounts)..where((a) => a.id.equals(id))).getSingleOrNull();

  Future<Category?> getCategoryById(String id) =>
      (select(categories)..where((c) => c.id.equals(id))).getSingleOrNull();

  Future<Transaction?> getTransactionById(String id) =>
      (select(transactions)..where((t) => t.id.equals(id))).getSingleOrNull();

  Future<Budget?> getBudgetById(String id) =>
      (select(budgets)..where((b) => b.id.equals(id))).getSingleOrNull();

  Future<Bill?> getBillById(String id) =>
      (select(bills)..where((b) => b.id.equals(id))).getSingleOrNull();

  Future<BillPayment?> getBillPaymentById(String id) =>
      (select(billPayments)..where((p) => p.id.equals(id))).getSingleOrNull();

  Future<SavingsGoal?> getSavingsGoalById(String id) =>
      (select(savingsGoals)..where((g) => g.id.equals(id))).getSingleOrNull();

  Future<CashbookEntry?> getCashbookEntryById(String id) =>
      (select(cashbookEntries)..where((e) => e.id.equals(id)))
          .getSingleOrNull();

  Future<CashbookInstallment?> getCashbookInstallmentById(String id) =>
      (select(cashbookInstallments)..where((i) => i.id.equals(id)))
          .getSingleOrNull();

  Future<void> upsertRawAccount(AccountsCompanion entry) =>
      into(accounts).insertOnConflictUpdate(entry);

  Future<void> upsertRawCategory(CategoriesCompanion entry) =>
      into(categories).insertOnConflictUpdate(entry);

  Future<void> upsertRawTransaction(TransactionsCompanion entry) =>
      into(transactions).insertOnConflictUpdate(entry);

  Future<void> upsertRawBudget(BudgetsCompanion entry) =>
      into(budgets).insertOnConflictUpdate(entry);

  Future<void> upsertRawBill(BillsCompanion entry) =>
      into(bills).insertOnConflictUpdate(entry);

  Future<void> upsertRawBillPayment(BillPaymentsCompanion entry) =>
      into(billPayments).insertOnConflictUpdate(entry);

  Future<void> upsertRawSavingsGoal(SavingsGoalsCompanion entry) =>
      into(savingsGoals).insertOnConflictUpdate(entry);

  Future<void> upsertRawCashbookEntry(CashbookEntriesCompanion entry) =>
      into(cashbookEntries).insertOnConflictUpdate(entry);

  Future<void> upsertRawCashbookInstallment(
    CashbookInstallmentsCompanion entry,
  ) =>
      into(cashbookInstallments).insertOnConflictUpdate(entry);

  /// Fetches full joined transactions within `[start, end)` for CSV/PDF export.
  Future<List<TransactionWithDetails>> fetchTransactionsInRange({
    required DateTime start,
    required DateTime end,
  }) async {
    final srcAccount = alias(accounts, 'exp_src_acc');
    final dstAccount = alias(accounts, 'exp_dst_acc');

    final query = select(transactions).join([
      innerJoin(srcAccount, srcAccount.id.equalsExp(transactions.accountId)),
      leftOuterJoin(
        dstAccount,
        dstAccount.id.equalsExp(transactions.toAccountId),
      ),
      leftOuterJoin(
        categories,
        categories.id.equalsExp(transactions.categoryId),
      ),
    ])
      ..where(
        transactions.isDeleted.equals(false) &
            transactions.timestamp.isBiggerOrEqualValue(start) &
            transactions.timestamp.isSmallerThanValue(end),
      )
      ..orderBy([
        OrderingTerm.desc(transactions.timestamp),
        OrderingTerm.desc(transactions.createdAt),
      ]);

    final rows = await query.get();
    return rows
        .map(
          (row) => TransactionWithDetails(
            transaction: row.readTable(transactions),
            account: row.readTable(srcAccount),
            destinationAccount: row.readTableOrNull(dstAccount),
            category: row.readTableOrNull(categories),
          ),
        )
        .toList(growable: false);
  }

  /// Fetches all non-deleted records across all tables for JSON Cold Backup.
  Future<({
    List<Account> accounts,
    List<Category> categories,
    List<Transaction> transactions,
    List<Budget> budgets,
    List<Bill> bills,
    List<BillPayment> billPayments,
    List<SavingsGoal> savingsGoals,
    List<CashbookEntry> cashbookEntries,
    List<CashbookInstallment> cashbookInstallments,
  })> fetchBackupSnapshot() async {
    final accs = await (select(accounts)
          ..where((a) => a.isDeleted.equals(false)))
        .get();
    final cats = await (select(categories)
          ..where((c) => c.isDeleted.equals(false)))
        .get();
    final goals = await (select(savingsGoals)
          ..where((g) => g.isDeleted.equals(false)))
        .get();
    final txs = await (select(transactions)
          ..where((t) => t.isDeleted.equals(false)))
        .get();
    final bgs = await (select(budgets)
          ..where((b) => b.isDeleted.equals(false)))
        .get();
    final bls = await (select(bills)
          ..where((b) => b.isDeleted.equals(false)))
        .get();
    final bp = await (select(billPayments)
          ..where((p) => p.isDeleted.equals(false)))
        .get();
    final cbEntries = await (select(cashbookEntries)
          ..where((e) => e.isDeleted.equals(false)))
        .get();
    final cbInstallments = await (select(cashbookInstallments)
          ..where((i) => i.isDeleted.equals(false)))
        .get();

    return (
      accounts: accs,
      categories: cats,
      transactions: txs,
      budgets: bgs,
      bills: bls,
      billPayments: bp,
      savingsGoals: goals,
      cashbookEntries: cbEntries,
      cashbookInstallments: cbInstallments,
    );
  }

  /// Atomically restores a validated JSON backup snapshot into SQLite.
  Future<void> restoreBackupSnapshot({
    required List<AccountsCompanion> accountsList,
    required List<CategoriesCompanion> categoriesList,
    required List<TransactionsCompanion> transactionsList,
    required List<BudgetsCompanion> budgetsList,
    List<BillsCompanion> billsList = const [],
    List<BillPaymentsCompanion> billPaymentsList = const [],
    List<SavingsGoalsCompanion> savingsGoalsList = const [],
    List<CashbookEntriesCompanion> cashbookEntriesList = const [],
    List<CashbookInstallmentsCompanion> cashbookInstallmentsList = const [],
  }) async {
    await transaction(() async {
      await batch((b) {
        b.insertAll(
          accounts,
          accountsList,
          mode: InsertMode.insertOrReplace,
        );
        b.insertAll(
          categories,
          categoriesList,
          mode: InsertMode.insertOrReplace,
        );
        if (savingsGoalsList.isNotEmpty) {
          b.insertAll(
            savingsGoals,
            savingsGoalsList,
            mode: InsertMode.insertOrReplace,
          );
        }
        b.insertAll(
          transactions,
          transactionsList,
          mode: InsertMode.insertOrReplace,
        );
        b.insertAll(
          budgets,
          budgetsList,
          mode: InsertMode.insertOrReplace,
        );
        if (billsList.isNotEmpty) {
          b.insertAll(
            bills,
            billsList,
            mode: InsertMode.insertOrReplace,
          );
        }
        if (billPaymentsList.isNotEmpty) {
          b.insertAll(
            billPayments,
            billPaymentsList,
            mode: InsertMode.insertOrReplace,
          );
        }
        if (cashbookEntriesList.isNotEmpty) {
          b.insertAll(
            cashbookEntries,
            cashbookEntriesList,
            mode: InsertMode.insertOrReplace,
          );
        }
        if (cashbookInstallmentsList.isNotEmpty) {
          b.insertAll(
            cashbookInstallments,
            cashbookInstallmentsList,
            mode: InsertMode.insertOrReplace,
          );
        }
      });
    });
  }

  /// Atomically wipes all local tables and optionally re-seeds defaults.
  Future<void> wipeAllLocalData({bool reseedDefaults = true}) async {
    await transaction(() async {
      await delete(cashbookInstallments).go();
      await delete(cashbookEntries).go();
      await delete(billPayments).go();
      await delete(bills).go();
      await delete(budgets).go();
      await delete(transactions).go();
      await delete(savingsGoals).go();
      await delete(categories).go();
      await delete(accounts).go();
    });
    if (reseedDefaults) {
      await attachedDatabase.seedDefaults();
    }
  }

  // ---------------------------------------------------------------------------
  // Subscriptions & Recurring Bills Queries & Mutations
  // ---------------------------------------------------------------------------

  Stream<List<BillWithDetails>> watchBills({bool activeOnly = false}) {
    return customSelect(
      'SELECT 1',
      readsFrom: {bills, billPayments, categories, accounts},
    ).watch().asyncMap((_) async {
      final rows = await (select(bills).join([
        leftOuterJoin(categories, categories.id.equalsExp(bills.categoryId)),
        leftOuterJoin(accounts, accounts.id.equalsExp(bills.accountId)),
      ])
            ..where(
              activeOnly
                  ? bills.isDeleted.equals(false) & bills.isActive.equals(true)
                  : bills.isDeleted.equals(false),
            )
            ..orderBy([
              OrderingTerm.desc(bills.isActive),
              OrderingTerm.asc(bills.nextDueDate),
              OrderingTerm.asc(bills.title),
            ]))
          .get();

      final allPayments = await (select(billPayments)
            ..where((p) => p.isDeleted.equals(false)))
          .get();
      final byBill = <String, Map<String, BillPayment>>{};
      for (final p in allPayments) {
        byBill.putIfAbsent(p.billId, () => {})[p.periodKey] = p;
      }

      return rows
          .map((row) {
            final b = row.readTable(bills);
            return BillWithDetails(
              bill: b,
              category: row.readTableOrNull(categories),
              account: row.readTableOrNull(accounts),
              paymentsByPeriod: byBill[b.id] ?? const {},
            );
          })
          .toList(growable: false);
    });
  }

  /// Toggles paid state for a specific [periodKey] (`'YYYY-MM'` for monthly
  /// bills or `'YYYY'` for yearly bills). When [deductAsExpense] is `true`,
  /// records or removes the linked `Subscription` expense transaction.
  Future<DateTime?> setBillPeriodPaid({
    required BillWithDetails item,
    required String periodKey,
    required bool isPaid,
    bool deductAsExpense = true,
    String? accountId,
    int? amountMinor,
  }) async {
    final bill = item.bill;
    final nowUtc = DateTime.now().toUtc();
    DateTime? updatedNextDue;

    await transaction(() async {
      final existing = await (select(billPayments)
            ..where(
              (p) =>
                  p.billId.equals(bill.id) &
                  p.periodKey.equals(periodKey) &
                  p.isDeleted.equals(false),
            ))
          .get();

      if (!isPaid) {
        for (final p in existing) {
          await (update(billPayments)..where((row) => row.id.equals(p.id)))
              .write(
            BillPaymentsCompanion(
              isDeleted: const Value(true),
              updatedAt: Value(nowUtc),
            ),
          );
          if (p.transactionId != null) {
            await (update(transactions)
                  ..where((t) => t.id.equals(p.transactionId!)))
                .write(
              TransactionsCompanion(
                isDeleted: const Value(true),
                updatedAt: Value(nowUtc),
              ),
            );
          }
        }
        return;
      }

      if (existing.isNotEmpty) return;

      final paidAmount = amountMinor ?? bill.amountMinor;
      String? effectiveAccountId = accountId ?? bill.accountId;
      if (deductAsExpense && effectiveAccountId == null) {
        final fallbackAcc = await (select(accounts)
              ..where(
                (a) => a.isDeleted.equals(false) & a.isArchived.equals(false),
              )
              ..limit(1))
            .getSingleOrNull();
        effectiveAccountId = fallbackAcc?.id;
      }

      String? createdTxId;
      if (deductAsExpense && effectiveAccountId != null) {
        createdTxId = UuidGenerator.v4();
        final subCatId = await ensureSubscriptionCategory();
        await into(transactions).insert(
          TransactionsCompanion.insert(
            id: createdTxId,
            amountMinor: paidAmount,
            type: 'expense',
            accountId: effectiveAccountId,
            categoryId: Value(subCatId),
            timestamp: nowUtc,
            note: Value('Subscription: ${bill.title} • $periodKey'),
            createdAt: Value(nowUtc),
            updatedAt: Value(nowUtc),
          ),
        );
      }

      await into(billPayments).insert(
        BillPaymentsCompanion.insert(
          id: UuidGenerator.v4(),
          billId: bill.id,
          periodKey: periodKey,
          amountMinor: paidAmount,
          accountId: Value(effectiveAccountId),
          transactionId: Value(createdTxId),
          paidAt: nowUtc,
          createdAt: Value(nowUtc),
          updatedAt: Value(nowUtc),
        ),
      );

      final dueLocal = bill.nextDueDate.toLocal();
      final duePeriodKey = bill.frequency == 'yearly'
          ? '${dueLocal.year}'
          : DateFormatters.yearMonthKey(dueLocal.year, dueLocal.month);
      if (periodKey == duePeriodKey) {
        updatedNextDue = BillDateHelper.advanceDueDate(
          bill.nextDueDate,
          bill.frequency,
        );
        await (update(bills)..where((b) => b.id.equals(bill.id))).write(
          BillsCompanion(
            nextDueDate: Value(updatedNextDue!.toUtc()),
            updatedAt: Value(nowUtc),
          ),
        );
      }
    });

    return updatedNextDue;
  }

  Future<void> upsertBill(BillsCompanion entry) {
    final now = DateTime.now().toUtc();
    return into(bills).insertOnConflictUpdate(
      entry.copyWith(updatedAt: Value(now)),
    );
  }

  Future<void> toggleBillActive(String billId, {required bool isActive}) {
    final now = DateTime.now().toUtc();
    return (update(bills)..where((b) => b.id.equals(billId))).write(
      BillsCompanion(
        isActive: Value(isActive),
        updatedAt: Value(now),
      ),
    );
  }

  Future<void> softDeleteBill(String billId) {
    final now = DateTime.now().toUtc();
    return (update(bills)..where((b) => b.id.equals(billId))).write(
      BillsCompanion(
        isDeleted: const Value(true),
        isActive: const Value(false),
        updatedAt: Value(now),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Savings Goals, Today Saved Transfers & Savings Analytics
  // ---------------------------------------------------------------------------

  Stream<List<SavingsGoalWithProgress>> watchSavingsGoalsWithProgress() {
    final now = DateTime.now();
    final todayStart = DateTime(now.year, now.month, now.day);
    final tomorrowStart = todayStart.add(const Duration(days: 1));

    return customSelect(
      '''
      SELECT
        g.*,
        COALESCE((
          SELECT SUM(t.amount_minor)
          FROM transactions t
          WHERE t.goal_id = g.id
            AND t.is_deleted = 0
        ), 0) AS saved_minor,
        COALESCE((
          SELECT COUNT(*)
          FROM transactions t
          WHERE t.goal_id = g.id
            AND t.is_deleted = 0
        ), 0) AS contribution_count,
        COALESCE((
          SELECT COUNT(*)
          FROM transactions t
          WHERE t.goal_id = g.id
            AND t.is_deleted = 0
            AND t.timestamp >= ?
            AND t.timestamp < ?
        ), 0) AS today_count
      FROM savings_goals g
      WHERE g.is_deleted = 0
      ORDER BY g.created_at DESC, g.title ASC
      ''',
      variables: [
        Variable.withDateTime(todayStart),
        Variable.withDateTime(tomorrowStart),
      ],
      readsFrom: {savingsGoals, transactions, accounts},
    ).watch().asyncMap((rows) async {
      final accList = await select(accounts).get();
      final accById = {for (final a in accList) a.id: a};
      final results = <SavingsGoalWithProgress>[];

      for (final row in rows) {
        final goal = savingsGoals.map(row.data);
        final fromAcc = accById[goal.fromAccountId];
        final toAcc = accById[goal.toAccountId];
        if (fromAcc == null || toAcc == null) continue;

        results.add(
          SavingsGoalWithProgress(
            goal: goal,
            fromAccount: fromAcc,
            toAccount: toAcc,
            savedMinor: row.read<int>('saved_minor'),
            contributionCount: row.read<int>('contribution_count'),
            savedToday: row.read<int>('today_count') > 0,
          ),
        );
      }
      return results;
    });
  }

  Future<SavingsGoalWithProgress?> getSavingsGoalWithProgress(
    String goalId,
  ) async {
    final list = await watchSavingsGoalsWithProgress().first;
    for (final item in list) {
      if (item.goal.id == goalId) return item;
    }
    return null;
  }

  Future<void> upsertSavingsGoal(SavingsGoalsCompanion entry) {
    final now = DateTime.now().toUtc();
    return into(savingsGoals).insertOnConflictUpdate(
      entry.copyWith(updatedAt: Value(now)),
    );
  }

  Future<void> softDeleteSavingsGoal(String goalId) {
    final now = DateTime.now().toUtc();
    return (update(savingsGoals)..where((g) => g.id.equals(goalId))).write(
      SavingsGoalsCompanion(
        isDeleted: const Value(true),
        reminderEnabled: const Value(false),
        updatedAt: Value(now),
      ),
    );
  }

  /// Logs a "Today Saved" transfer from [fromAccountId] to [toAccountId]
  /// linked to [goalId], atomically updating both account balances & goal progress.
  Future<void> recordSavingsContribution({
    required String goalId,
    required String goalTitle,
    required int amountMinor,
    required String fromAccountId,
    required String toAccountId,
    String? note,
  }) async {
    final nowUtc = DateTime.now().toUtc();
    await into(transactions).insert(
      TransactionsCompanion.insert(
        id: UuidGenerator.v4(),
        amountMinor: amountMinor,
        type: 'transfer',
        accountId: fromAccountId,
        toAccountId: Value(toAccountId),
        goalId: Value(goalId),
        timestamp: nowUtc,
        note: Value(
          (note != null && note.trim().isNotEmpty)
              ? note.trim()
              : 'Saved: $goalTitle',
        ),
        createdAt: Value(nowUtc),
        updatedAt: Value(nowUtc),
      ),
    );
  }

  /// Watches monthly & 6-month savings rate and contribution analytics.
  Stream<SavingsAnalyticsSummary> watchSavingsAnalytics({
    required int endYear,
    required int endMonth,
  }) {
    final months = DateFormatters.trailingMonths(endYear, endMonth, count: 6);
    final rangeStart = DateTime(months.first.year, months.first.month, 1);
    final rangeEnd = DateTime(endYear, endMonth + 1, 1);
    final activeMonthStart = DateTime(endYear, endMonth, 1);

    return customSelect(
      '''
      SELECT 1
      ''',
      readsFrom: {accounts, savingsGoals, transactions},
    ).watch().asyncMap((_) async {
      final accBalances = await watchAccountsWithBalances().first;
      var savingsAccountsBalance = 0;
      final savingsAccIds = <String>{};
      for (final item in accBalances) {
        if (item.account.type == 'savings') {
          savingsAccountsBalance += item.currentBalanceMinor;
          savingsAccIds.add(item.account.id);
        }
      }

      final goals = await watchSavingsGoalsWithProgress().first;
      var totalGoalSaved = 0;
      var totalGoalTarget = 0;
      for (final g in goals) {
        totalGoalSaved += g.savedMinor;
        totalGoalTarget += g.goal.targetAmountMinor;
      }

      final txs = await (select(transactions)
            ..where(
              (t) =>
                  t.isDeleted.equals(false) &
                  t.timestamp.isBiggerOrEqualValue(rangeStart) &
                  t.timestamp.isSmallerThanValue(rangeEnd),
            ))
          .get();

      final monthlySavedMap = <String, int>{};
      var activeMonthSaved = 0;
      var activeMonthIncome = 0;
      final activeSavedDays = <String>{};

      for (final tx in txs) {
        final local = tx.timestamp.toLocal();
        final ym = DateFormatters.yearMonthKey(local.year, local.month);
        final inActiveMonth =
            !local.isBefore(activeMonthStart) && local.isBefore(rangeEnd);

        if (tx.type == 'income' && inActiveMonth) {
          activeMonthIncome += tx.amountMinor;
        }

        final isSavingsTx = tx.goalId != null ||
            (tx.type == 'transfer' &&
                tx.toAccountId != null &&
                savingsAccIds.contains(tx.toAccountId));

        if (isSavingsTx) {
          monthlySavedMap[ym] = (monthlySavedMap[ym] ?? 0) + tx.amountMinor;
          if (inActiveMonth) {
            activeMonthSaved += tx.amountMinor;
            activeSavedDays.add('${local.year}-${local.month}-${local.day}');
          }
        }
      }

      final rate = activeMonthIncome > 0
          ? (activeMonthSaved / activeMonthIncome) * 100.0
          : 0.0;

      final trend = months
          .map(
            (m) => MonthlySavingsPoint(
              year: m.year,
              month: m.month,
              savedMinor:
                  monthlySavedMap[DateFormatters.yearMonthKey(m.year, m.month)] ??
                      0,
            ),
          )
          .toList(growable: false);

      return SavingsAnalyticsSummary(
        totalSavingsAccountsBalanceMinor: savingsAccountsBalance,
        totalGoalSavedMinor: totalGoalSaved,
        totalGoalTargetMinor: totalGoalTarget,
        monthlySavedMinor: activeMonthSaved,
        monthlyIncomeMinor: activeMonthIncome,
        savingsRatePercent: rate,
        daysSavedThisMonth: activeSavedDays.length,
        trailingSixMonths: trend,
      );
    });
  }

  // ---------------------------------------------------------------------------
  // Cashbook (Lent / Borrowed Ledger & Partial Installments)
  // ---------------------------------------------------------------------------

  Stream<List<CashbookEntryWithInstallments>> watchCashbookEntries() {
    return customSelect(
      'SELECT 1',
      readsFrom: {cashbookEntries, cashbookInstallments},
    ).watch().asyncMap((_) async {
      final entries = await (select(cashbookEntries)
            ..where((e) => e.isDeleted.equals(false))
            ..orderBy([
              (e) => OrderingTerm.desc(e.entryDate),
              (e) => OrderingTerm.desc(e.createdAt),
            ]))
          .get();

      final allInst = await (select(cashbookInstallments)
            ..where((i) => i.isDeleted.equals(false))
            ..orderBy([
              (i) => OrderingTerm.desc(i.timestamp),
              (i) => OrderingTerm.desc(i.createdAt),
            ]))
          .get();

      final byEntry = <String, List<CashbookInstallment>>{};
      for (final inst in allInst) {
        byEntry.putIfAbsent(inst.entryId, () => []).add(inst);
      }

      final result = entries
          .map(
            (e) => CashbookEntryWithInstallments(
              entry: e,
              installments: byEntry[e.id] ?? const [],
            ),
          )
          .toList();

      // Active unsettled records first, then settled records.
      result.sort((a, b) {
        if (a.isSettled != b.isSettled) {
          return a.isSettled ? 1 : -1;
        }
        return b.entry.entryDate.compareTo(a.entry.entryDate);
      });

      return result;
    });
  }

  Future<void> upsertCashbookEntry(
    CashbookEntriesCompanion entry, {
    bool recordInAccount = false,
    bool isEdit = false,
  }) async {
    final nowUtc = DateTime.now().toUtc();
    final entryId = entry.id.value;
    final cleanName = entry.personName.value.trim();
    final normalizedName = cleanName.toLowerCase();
    final direction = entry.direction.value;
    final accId = entry.accountId.present ? entry.accountId.value : null;
    final amount = entry.principalMinor.value;
    final ts =
        entry.entryDate.present ? entry.entryDate.value.toUtc() : nowUtc;
    final extraNote = entry.note.present ? entry.note.value.trim() : '';

    await transaction(() async {
      final existingSameDir = await (select(cashbookEntries)
            ..where(
              (e) => e.isDeleted.equals(false) & e.direction.equals(direction),
            ))
          .get();

      CashbookEntry? matchedOther;
      for (final candidate in existingSameDir) {
        if (candidate.id != entryId &&
            candidate.personName.trim().toLowerCase() == normalizedName) {
          matchedOther = candidate;
          break;
        }
      }

      if (matchedOther != null) {
        if (isEdit) {
          final dirLabel = direction == 'lent' ? 'Lent' : 'Borrowed';
          throw StateError(
            '"$cleanName" already exists in $dirLabel. Use + or - inside "$cleanName"\'s Cashbook instead.',
          );
        }

        // Person already exists in this direction -> add (+) into their
        // running Cashbook instead of creating a duplicate card.
        await recordCashbookInstallment(
          entry: matchedOther,
          amountMinor: amount,
          kind: 'principal_add',
          accountId: accId,
          note: extraNote,
          recordInAccount: recordInAccount,
          timestamp: ts,
        );

        if (entry.dueDate.present && entry.dueDate.value != null) {
          await (update(cashbookEntries)
                ..where((e) => e.id.equals(matchedOther!.id)))
              .write(
            CashbookEntriesCompanion(
              dueDate: Value(entry.dueDate.value?.toUtc()),
              updatedAt: Value(nowUtc),
            ),
          );
        }
        return;
      }

      await into(cashbookEntries).insertOnConflictUpdate(
        entry.copyWith(
          personName: Value(cleanName),
          updatedAt: Value(nowUtc),
        ),
      );

      if (!isEdit && recordInAccount && accId != null) {
        final txType = direction == 'lent' ? 'expense' : 'income';
        final catId = await ensureCashbookCategory(txType);
        final baseNote = direction == 'lent'
            ? 'Cashbook lent to $cleanName'
            : 'Cashbook borrowed from $cleanName';
        final fullNote =
            extraNote.isNotEmpty ? '$baseNote • $extraNote' : baseNote;

        await into(transactions).insert(
          TransactionsCompanion.insert(
            id: UuidGenerator.v4(),
            amountMinor: amount,
            type: txType,
            accountId: accId,
            categoryId: Value(catId),
            timestamp: ts,
            note: Value(
              fullNote.length > 255 ? fullNote.substring(0, 255) : fullNote,
            ),
            createdAt: Value(nowUtc),
            updatedAt: Value(nowUtc),
          ),
        );
      }
    });
  }

  /// Records a partial/random installment repayment (subtracting from
  /// remaining principal) or additional principal top-up on [entry].
  Future<void> recordCashbookInstallment({
    required CashbookEntry entry,
    required int amountMinor,
    String kind = 'repayment', // 'repayment' | 'principal_add'
    String? accountId,
    String note = '',
    bool recordInAccount = false,
    DateTime? timestamp,
  }) async {
    final nowUtc = DateTime.now().toUtc();
    final effectiveTs = (timestamp ?? nowUtc).toUtc();

    await transaction(() async {
      await into(cashbookInstallments).insert(
        CashbookInstallmentsCompanion.insert(
          id: UuidGenerator.v4(),
          entryId: entry.id,
          amountMinor: amountMinor,
          kind: Value(kind),
          accountId: Value(accountId),
          timestamp: effectiveTs,
          note: Value(note.trim()),
          createdAt: Value(nowUtc),
          updatedAt: Value(nowUtc),
        ),
      );

      await (update(cashbookEntries)..where((e) => e.id.equals(entry.id)))
          .write(CashbookEntriesCompanion(updatedAt: Value(nowUtc)));

      if (recordInAccount && accountId != null) {
        // If we lent money & received repayment -> money comes IN ('income').
        // If we borrowed money & paid repayment -> money goes OUT ('expense').
        // Reversed for 'principal_add'.
        final isInflow = entry.direction == 'lent'
            ? (kind == 'repayment')
            : (kind != 'repayment');

        final verb = kind == 'repayment'
            ? (entry.direction == 'lent' ? 'Received back from' : 'Repaid to')
            : (entry.direction == 'lent' ? 'Lent more to' : 'Borrowed more from');
        final txType = isInflow ? 'income' : 'expense';
        final catId = await ensureCashbookCategory(txType);
        final extraNote = note.trim();
        final baseNote = 'Cashbook: $verb ${entry.personName}';
        final fullNote =
            extraNote.isNotEmpty ? '$baseNote • $extraNote' : baseNote;

        await into(transactions).insert(
          TransactionsCompanion.insert(
            id: UuidGenerator.v4(),
            amountMinor: amountMinor,
            type: txType,
            accountId: accountId,
            categoryId: Value(catId),
            timestamp: effectiveTs,
            note: Value(
              fullNote.length > 255 ? fullNote.substring(0, 255) : fullNote,
            ),
            createdAt: Value(nowUtc),
            updatedAt: Value(nowUtc),
          ),
        );
      }
    });
  }

  /// Merges any duplicate Cashbook rows that share `(lower(trim(personName)), direction)`
  /// into the earliest entry so each person appears at most once in Lent and once
  /// in Borrowed.
  Future<void> consolidateDuplicateCashbookEntries() async {
    final nowUtc = DateTime.now().toUtc();
    await transaction(() async {
      final active = await (select(cashbookEntries)
            ..where((e) => e.isDeleted.equals(false))
            ..orderBy([
              (e) => OrderingTerm.asc(e.createdAt),
              (e) => OrderingTerm.asc(e.entryDate),
            ]))
          .get();

      final grouped = <String, List<CashbookEntry>>{};
      for (final e in active) {
        final key = '${e.direction}::${e.personName.trim().toLowerCase()}';
        grouped.putIfAbsent(key, () => []).add(e);
      }

      for (final group in grouped.values) {
        if (group.length <= 1) continue;
        final primary = group.first;
        for (var idx = 1; idx < group.length; idx++) {
          final dup = group[idx];

          await (update(cashbookInstallments)
                ..where(
                  (i) => i.entryId.equals(dup.id) & i.isDeleted.equals(false),
                ))
              .write(
            CashbookInstallmentsCompanion(
              entryId: Value(primary.id),
              updatedAt: Value(nowUtc),
            ),
          );

          await into(cashbookInstallments).insert(
            CashbookInstallmentsCompanion.insert(
              id: UuidGenerator.v4(),
              entryId: primary.id,
              amountMinor: dup.principalMinor,
              kind: const Value('principal_add'),
              accountId: Value(dup.accountId),
              timestamp: dup.entryDate.toUtc(),
              note: Value(dup.note.trim()),
              createdAt: Value(nowUtc),
              updatedAt: Value(nowUtc),
            ),
          );

          await (update(cashbookEntries)..where((e) => e.id.equals(dup.id)))
              .write(
            CashbookEntriesCompanion(
              isDeleted: const Value(true),
              updatedAt: Value(nowUtc),
            ),
          );
        }

        await (update(cashbookEntries)..where((e) => e.id.equals(primary.id)))
            .write(CashbookEntriesCompanion(updatedAt: Value(nowUtc)));
      }
    });
  }

  Future<void> softDeleteCashbookInstallment(String installmentId) {
    final nowUtc = DateTime.now().toUtc();
    return (update(cashbookInstallments)
          ..where((i) => i.id.equals(installmentId)))
        .write(
      CashbookInstallmentsCompanion(
        isDeleted: const Value(true),
        updatedAt: Value(nowUtc),
      ),
    );
  }

  Future<void> softDeleteCashbookEntry(String entryId) async {
    final nowUtc = DateTime.now().toUtc();
    await transaction(() async {
      await (update(cashbookInstallments)
            ..where((i) => i.entryId.equals(entryId)))
          .write(
        CashbookInstallmentsCompanion(
          isDeleted: const Value(true),
          updatedAt: Value(nowUtc),
        ),
      );
      await (update(cashbookEntries)..where((e) => e.id.equals(entryId))).write(
        CashbookEntriesCompanion(
          isDeleted: const Value(true),
          updatedAt: Value(nowUtc),
        ),
      );
    });
  }
}
