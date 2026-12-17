import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/network/env_config.dart';
import '../../core/utils/uuid_generator.dart';
import '../local/database.dart';

/// Remote delta payload fetched from Supabase PostgreSQL.
class RemoteDeltaPayload {
  final List<Map<String, dynamic>> accounts;
  final List<Map<String, dynamic>> categories;
  final List<Map<String, dynamic>> savingsGoals;
  final List<Map<String, dynamic>> transactions;
  final List<Map<String, dynamic>> budgets;
  final List<Map<String, dynamic>> bills;
  final List<Map<String, dynamic>> billPayments;
  final List<Map<String, dynamic>> cashbookEntries;
  final List<Map<String, dynamic>> cashbookInstallments;

  const RemoteDeltaPayload({
    required this.accounts,
    required this.categories,
    this.savingsGoals = const [],
    required this.transactions,
    required this.budgets,
    this.bills = const [],
    this.billPayments = const [],
    this.cashbookEntries = const [],
    this.cashbookInstallments = const [],
  });

  int get totalCount =>
      accounts.length +
      categories.length +
      savingsGoals.length +
      transactions.length +
      budgets.length +
      bills.length +
      billPayments.length +
      cashbookEntries.length +
      cashbookInstallments.length;
}

/// Supabase authentication, delta sync, and remote account erasure client
/// (`FR-07`, SRS Section 6.3–6.4).
class SupabaseSyncService {
  final SupabaseClient? client;
  final EnvConfig envConfig;

  SupabaseSyncService({
    this.client,
    required this.envConfig,
  });

  bool get isConfigured => client != null && envConfig.isSupabaseConfigured;

  User? get currentUser => client?.auth.currentUser;

  bool get isAuthenticated => currentUser != null;

  Stream<AuthState> get authStateChanges =>
      client?.auth.onAuthStateChange ?? const Stream.empty();

  /// Initiates Google OAuth2 Sign-In via Supabase GoTrue.
  Future<bool> signInWithGoogle() async {
    final activeClient = client;
    if (activeClient == null) return false;
    return activeClient.auth.signInWithOAuth(
      OAuthProvider.google,
      redirectTo: envConfig.googleOAuthRedirectUrl,
    );
  }

  Future<void> signOut() async {
    await client?.auth.signOut();
  }

  /// Pushes modified local rows (`updated_at > watermark`) to Supabase using
  /// foreign-key-safe table ordering.
  Future<int> pushDelta({
    required String userId,
    required List<Account> accounts,
    required List<Category> categories,
    required List<SavingsGoal> savingsGoals,
    required List<Transaction> transactions,
    required List<Budget> budgets,
    required List<Bill> bills,
    required List<BillPayment> billPayments,
    required List<CashbookEntry> cashbookEntries,
    required List<CashbookInstallment> cashbookInstallments,
  }) async {
    final activeClient = client;
    if (activeClient == null) return 0;

    var pushed = 0;

    Future<void> upsertBatch(
      String table,
      List<Map<String, dynamic>> rows,
    ) async {
      if (rows.isEmpty) return;
      await activeClient.from(table).upsert(rows, onConflict: 'id');
      pushed += rows.length;
    }

    await upsertBatch(
      'accounts',
      accounts.map((a) => _accountToRemote(a, userId)).toList(growable: false),
    );
    await upsertBatch(
      'categories',
      categories
          .map((c) => _categoryToRemote(c, userId))
          .toList(growable: false),
    );
    await upsertBatch(
      'savings_goals',
      savingsGoals
          .map((g) => _savingsGoalToRemote(g, userId))
          .toList(growable: false),
    );
    await upsertBatch(
      'transactions',
      transactions
          .map((t) => _transactionToRemote(t, userId))
          .toList(growable: false),
    );
    await upsertBatch(
      'budgets',
      budgets.map((b) => _budgetToRemote(b, userId)).toList(growable: false),
    );
    await upsertBatch(
      'bills',
      bills.map((b) => _billToRemote(b, userId)).toList(growable: false),
    );
    await upsertBatch(
      'bill_payments',
      billPayments
          .map((p) => _billPaymentToRemote(p, userId))
          .toList(growable: false),
    );
    await upsertBatch(
      'cashbook_entries',
      cashbookEntries
          .map((e) => _cashbookEntryToRemote(e, userId))
          .toList(growable: false),
    );
    await upsertBatch(
      'cashbook_installments',
      cashbookInstallments
          .map((i) => _cashbookInstallmentToRemote(i, userId))
          .toList(growable: false),
    );

    return pushed;
  }

  /// Pulls remote delta rows where `updated_at > lastSyncedAt` (or full
  /// snapshot when `lastSyncedAt == null`).
  Future<RemoteDeltaPayload> pullDelta({DateTime? lastSyncedAt}) async {
    final activeClient = client;
    if (activeClient == null) {
      return const RemoteDeltaPayload(
        accounts: [],
        categories: [],
        transactions: [],
        budgets: [],
      );
    }

    final iso = lastSyncedAt?.toUtc().toIso8601String();

    Future<List<Map<String, dynamic>>> fetchTable(String table) async {
      final res = iso == null
          ? await activeClient.from(table).select()
          : await activeClient.from(table).select().gt('updated_at', iso);
      return List<Map<String, dynamic>>.from(res);
    }

    final accountsRes = await fetchTable('accounts');
    final categoriesRes = await fetchTable('categories');
    final goalsRes = await fetchTable('savings_goals');
    final transactionsRes = await fetchTable('transactions');
    final budgetsRes = await fetchTable('budgets');
    final billsRes = await fetchTable('bills');
    final billPaymentsRes = await fetchTable('bill_payments');
    final cbEntriesRes = await fetchTable('cashbook_entries');
    final cbInstallmentsRes = await fetchTable('cashbook_installments');

    return RemoteDeltaPayload(
      accounts: accountsRes,
      categories: categoriesRes,
      savingsGoals: goalsRes,
      transactions: transactionsRes,
      budgets: budgetsRes,
      bills: billsRes,
      billPayments: billPaymentsRes,
      cashbookEntries: cbEntriesRes,
      cashbookInstallments: cbInstallmentsRes,
    );
  }

  /// Executes Phase 2 of account erasure on Supabase (`erase_user_account_and_data`
  /// RPC with cascading table fallback) and clears the local auth session.
  Future<void> deleteRemoteAccountAndData() async {
    final activeClient = client;
    final user = activeClient?.auth.currentUser;
    if (activeClient == null || user == null) return;

    try {
      await activeClient.rpc('erase_user_account_and_data');
    } catch (_) {
      // Fallback: delete user-scoped rows directly under RLS if RPC not deployed.
      for (final table in const [
        'cashbook_installments',
        'cashbook_entries',
        'bill_payments',
        'bills',
        'budgets',
        'transactions',
        'savings_goals',
        'categories',
        'accounts',
      ]) {
        await activeClient.from(table).delete().eq('user_id', user.id);
      }
    } finally {
      await activeClient.auth.signOut();
    }
  }

  Map<String, dynamic> _accountToRemote(Account a, String userId) => {
        'id': UuidGenerator.toCloudUuid(a.id),
        'user_id': userId,
        'name': a.name,
        'type': a.type,
        'currency_code': a.currencyCode,
        'initial_balance_minor': a.initialBalanceMinor,
        'icon_key': a.iconKey,
        'color_value': a.colorValue,
        'is_excluded_from_net_worth': a.isExcludedFromNetWorth,
        'is_archived': a.isArchived,
        'created_at': a.createdAt.toUtc().toIso8601String(),
        'updated_at': a.updatedAt.toUtc().toIso8601String(),
        'is_deleted': a.isDeleted,
      };

  Map<String, dynamic> _categoryToRemote(Category c, String userId) => {
        'id': UuidGenerator.toCloudUuid(c.id),
        'user_id': userId,
        'name': c.name,
        'type': c.type,
        'icon_key': c.iconKey,
        'color_value': c.colorValue,
        'is_archived': c.isArchived,
        'created_at': c.createdAt.toUtc().toIso8601String(),
        'updated_at': c.updatedAt.toUtc().toIso8601String(),
        'is_deleted': c.isDeleted,
      };

  Map<String, dynamic> _transactionToRemote(Transaction t, String userId) => {
        'id': UuidGenerator.toCloudUuid(t.id),
        'user_id': userId,
        'amount_minor': t.amountMinor,
        'type': t.type,
        'account_id': UuidGenerator.toCloudUuid(t.accountId),
        'to_account_id': t.toAccountId != null
            ? UuidGenerator.toCloudUuid(t.toAccountId!)
            : null,
        'category_id': t.categoryId != null
            ? UuidGenerator.toCloudUuid(t.categoryId!)
            : null,
        'goal_id':
            t.goalId != null ? UuidGenerator.toCloudUuid(t.goalId!) : null,
        'timestamp': t.timestamp.toUtc().toIso8601String(),
        'note': t.note,
        'created_at': t.createdAt.toUtc().toIso8601String(),
        'updated_at': t.updatedAt.toUtc().toIso8601String(),
        'is_deleted': t.isDeleted,
      };

  Map<String, dynamic> _budgetToRemote(Budget b, String userId) => {
        'id': UuidGenerator.toCloudUuid(b.id),
        'user_id': userId,
        'category_id': UuidGenerator.toCloudUuid(b.categoryId),
        'limit_amount_minor': b.limitAmountMinor,
        'year_month': b.yearMonth,
        'created_at': b.createdAt.toUtc().toIso8601String(),
        'updated_at': b.updatedAt.toUtc().toIso8601String(),
        'is_deleted': b.isDeleted,
      };

  Map<String, dynamic> _billToRemote(Bill b, String userId) => {
        'id': UuidGenerator.toCloudUuid(b.id),
        'user_id': userId,
        'title': b.title,
        'amount_minor': b.amountMinor,
        'frequency': b.frequency,
        'next_due_date': b.nextDueDate.toUtc().toIso8601String(),
        'reminder_days_before': b.reminderDaysBefore,
        'reminder_hour': b.reminderHour,
        'reminder_minute': b.reminderMinute,
        'account_id': b.accountId != null
            ? UuidGenerator.toCloudUuid(b.accountId!)
            : null,
        'category_id': b.categoryId != null
            ? UuidGenerator.toCloudUuid(b.categoryId!)
            : null,
        'icon_key': b.iconKey,
        'color_value': b.colorValue,
        'is_active': b.isActive,
        'note': b.note,
        'created_at': b.createdAt.toUtc().toIso8601String(),
        'updated_at': b.updatedAt.toUtc().toIso8601String(),
        'is_deleted': b.isDeleted,
      };

  Map<String, dynamic> _savingsGoalToRemote(SavingsGoal g, String userId) => {
        'id': UuidGenerator.toCloudUuid(g.id),
        'user_id': userId,
        'title': g.title,
        'target_amount_minor': g.targetAmountMinor,
        'default_daily_amount_minor': g.defaultDailyAmountMinor,
        'from_account_id': UuidGenerator.toCloudUuid(g.fromAccountId),
        'to_account_id': UuidGenerator.toCloudUuid(g.toAccountId),
        'target_date': g.targetDate?.toUtc().toIso8601String(),
        'reminder_enabled': g.reminderEnabled,
        'reminder_hour': g.reminderHour,
        'reminder_minute': g.reminderMinute,
        'icon_key': g.iconKey,
        'color_value': g.colorValue,
        'created_at': g.createdAt.toUtc().toIso8601String(),
        'updated_at': g.updatedAt.toUtc().toIso8601String(),
        'is_deleted': g.isDeleted,
      };

  Map<String, dynamic> _cashbookEntryToRemote(
    CashbookEntry e,
    String userId,
  ) =>
      {
        'id': UuidGenerator.toCloudUuid(e.id),
        'user_id': userId,
        'person_name': e.personName,
        'direction': e.direction,
        'principal_minor': e.principalMinor,
        'account_id': e.accountId != null
            ? UuidGenerator.toCloudUuid(e.accountId!)
            : null,
        'entry_date': e.entryDate.toUtc().toIso8601String(),
        'due_date': e.dueDate?.toUtc().toIso8601String(),
        'note': e.note,
        'created_at': e.createdAt.toUtc().toIso8601String(),
        'updated_at': e.updatedAt.toUtc().toIso8601String(),
        'is_deleted': e.isDeleted,
      };

  Map<String, dynamic> _cashbookInstallmentToRemote(
    CashbookInstallment i,
    String userId,
  ) =>
      {
        'id': UuidGenerator.toCloudUuid(i.id),
        'user_id': userId,
        'entry_id': UuidGenerator.toCloudUuid(i.entryId),
        'amount_minor': i.amountMinor,
        'kind': i.kind,
        'account_id': i.accountId != null
            ? UuidGenerator.toCloudUuid(i.accountId!)
            : null,
        'timestamp': i.timestamp.toUtc().toIso8601String(),
        'note': i.note,
        'created_at': i.createdAt.toUtc().toIso8601String(),
        'updated_at': i.updatedAt.toUtc().toIso8601String(),
        'is_deleted': i.isDeleted,
      };

  Map<String, dynamic> _billPaymentToRemote(
    BillPayment p,
    String userId,
  ) =>
      {
        'id': UuidGenerator.toCloudUuid(p.id),
        'user_id': userId,
        'bill_id': UuidGenerator.toCloudUuid(p.billId),
        'period_key': p.periodKey,
        'amount_minor': p.amountMinor,
        'account_id': p.accountId != null
            ? UuidGenerator.toCloudUuid(p.accountId!)
            : null,
        'transaction_id': p.transactionId != null
            ? UuidGenerator.toCloudUuid(p.transactionId!)
            : null,
        'paid_at': p.paidAt.toUtc().toIso8601String(),
        'created_at': p.createdAt.toUtc().toIso8601String(),
        'updated_at': p.updatedAt.toUtc().toIso8601String(),
        'is_deleted': p.isDeleted,
      };
}
