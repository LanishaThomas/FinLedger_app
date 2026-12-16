import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/network/env_config.dart';
import '../../core/utils/uuid_generator.dart';
import '../local/database.dart';

/// Remote delta payload fetched from Supabase PostgreSQL.
class RemoteDeltaPayload {
  final List<Map<String, dynamic>> accounts;
  final List<Map<String, dynamic>> categories;
  final List<Map<String, dynamic>> transactions;
  final List<Map<String, dynamic>> budgets;

  const RemoteDeltaPayload({
    required this.accounts,
    required this.categories,
    required this.transactions,
    required this.budgets,
  });

  int get totalCount =>
      accounts.length +
      categories.length +
      transactions.length +
      budgets.length;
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
  /// foreign-key-safe table ordering (`accounts` & `categories` before
  /// `transactions` & `budgets`).
  Future<int> pushDelta({
    required String userId,
    required List<Account> accounts,
    required List<Category> categories,
    required List<Transaction> transactions,
    required List<Budget> budgets,
  }) async {
    final activeClient = client;
    if (activeClient == null) return 0;

    var pushed = 0;

    if (accounts.isNotEmpty) {
      final rows = accounts
          .map((a) => _accountToRemote(a, userId))
          .toList(growable: false);
      await activeClient.from('accounts').upsert(rows, onConflict: 'id');
      pushed += rows.length;
    }

    if (categories.isNotEmpty) {
      final rows = categories
          .map((c) => _categoryToRemote(c, userId))
          .toList(growable: false);
      await activeClient.from('categories').upsert(rows, onConflict: 'id');
      pushed += rows.length;
    }

    if (transactions.isNotEmpty) {
      final rows = transactions
          .map((t) => _transactionToRemote(t, userId))
          .toList(growable: false);
      await activeClient.from('transactions').upsert(rows, onConflict: 'id');
      pushed += rows.length;
    }

    if (budgets.isNotEmpty) {
      final rows = budgets
          .map((b) => _budgetToRemote(b, userId))
          .toList(growable: false);
      await activeClient.from('budgets').upsert(rows, onConflict: 'id');
      pushed += rows.length;
    }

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

    final accountsRes = iso == null
        ? await activeClient.from('accounts').select()
        : await activeClient.from('accounts').select().gt('updated_at', iso);

    final categoriesRes = iso == null
        ? await activeClient.from('categories').select()
        : await activeClient.from('categories').select().gt('updated_at', iso);

    final transactionsRes = iso == null
        ? await activeClient.from('transactions').select()
        : await activeClient
            .from('transactions')
            .select()
            .gt('updated_at', iso);

    final budgetsRes = iso == null
        ? await activeClient.from('budgets').select()
        : await activeClient.from('budgets').select().gt('updated_at', iso);

    return RemoteDeltaPayload(
      accounts: List<Map<String, dynamic>>.from(accountsRes),
      categories: List<Map<String, dynamic>>.from(categoriesRes),
      transactions: List<Map<String, dynamic>>.from(transactionsRes),
      budgets: List<Map<String, dynamic>>.from(budgetsRes),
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
      await activeClient.from('budgets').delete().eq('user_id', user.id);
      await activeClient.from('transactions').delete().eq('user_id', user.id);
      await activeClient.from('categories').delete().eq('user_id', user.id);
      await activeClient.from('accounts').delete().eq('user_id', user.id);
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
}
