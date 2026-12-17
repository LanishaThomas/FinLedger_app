import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../core/utils/uuid_generator.dart';
import '../local/database.dart';
import '../local/finance_dao.dart';
import '../remote/supabase_sync_service.dart';

/// Result of a delta synchronization pass.
class SyncResult {
  final int pushedCount;
  final int pulledCount;
  final DateTime? syncedAt;
  final bool skippedGuestOrOffline;
  final bool isOffline;
  final String? errorMessage;

  const SyncResult({
    this.pushedCount = 0,
    this.pulledCount = 0,
    this.syncedAt,
    this.skippedGuestOrOffline = false,
    this.isOffline = false,
    this.errorMessage,
  });

  bool get isSuccess => errorMessage == null && !isOffline;
}

/// Unified repository coordinating offline-first Drift SQLite storage with
/// Supabase delta synchronization and Last-Write-Wins conflict resolution
/// (SRS Section 6.4).
class FinanceRepository {
  final FinanceDao dao;
  final SupabaseSyncService syncService;
  final FlutterSecureStorage secureStorage;

  static const _watermarkPrefix = 'finledger_last_synced_at_';

  Future<SyncResult>? _inFlightSync;
  bool _isMergingRemote = false;

  FinanceRepository({
    required this.dao,
    required this.syncService,
    required this.secureStorage,
  });

  bool get isCloudReady => syncService.isConfigured;
  bool get isAuthenticated => syncService.isAuthenticated;
  bool get isMergingRemote => _isMergingRemote;
  String? get userEmail => syncService.currentUser?.email;

  Future<DateTime?> getLastSyncedAt() async {
    final uid = syncService.currentUser?.id;
    if (uid == null) return null;
    try {
      final raw = await secureStorage.read(key: '$_watermarkPrefix$uid');
      if (raw == null || raw.isEmpty) return null;
      return DateTime.tryParse(raw)?.toUtc();
    } catch (_) {
      return null;
    }
  }

  Future<void> _setLastSyncedAt(String uid, DateTime timestamp) async {
    try {
      await secureStorage.write(
        key: '$_watermarkPrefix$uid',
        value: timestamp.toUtc().toIso8601String(),
      );
    } catch (_) {
      // Ignore missing platform channel in tests.
    }
  }

  /// Executes bidirectional delta sync with Last-Write-Wins conflict
  /// resolution (remote takes precedence on microsecond parity).
  ///
  /// When [isGuestMigration] is true (e.g., right after upgrading from Guest
  /// Mode to an authenticated account), all local records are uploaded.
  Future<SyncResult> syncNow({bool isGuestMigration = false}) {
    final existing = _inFlightSync;
    if (existing != null) return existing;

    final future = _performSync(isGuestMigration: isGuestMigration);
    _inFlightSync = future;
    return future.whenComplete(() {
      if (identical(_inFlightSync, future)) {
        _inFlightSync = null;
      }
    });
  }

  Future<SyncResult> _performSync({required bool isGuestMigration}) async {
    final user = syncService.currentUser;
    if (!syncService.isConfigured || user == null) {
      return const SyncResult(skippedGuestOrOffline: true);
    }

    try {
      final watermark = isGuestMigration ? null : await getLastSyncedAt();

      // 1. Collect local delta rows modified after watermark.
      final localAccounts = await dao.fetchAccountsUpdatedAfter(watermark);
      final localCategories = await dao.fetchCategoriesUpdatedAfter(watermark);
      final localSavingsGoals =
          await dao.fetchSavingsGoalsUpdatedAfter(watermark);
      final localTransactions =
          await dao.fetchTransactionsUpdatedAfter(watermark);
      final localBudgets = await dao.fetchBudgetsUpdatedAfter(watermark);
      final localBills = await dao.fetchBillsUpdatedAfter(watermark);
      final localBillPayments =
          await dao.fetchBillPaymentsUpdatedAfter(watermark);
      final localCashbookEntries =
          await dao.fetchCashbookEntriesUpdatedAfter(watermark);
      final localCashbookInstallments =
          await dao.fetchCashbookInstallmentsUpdatedAfter(watermark);

      // 2. Pull remote delta rows modified after watermark.
      final remote = await syncService.pullDelta(lastSyncedAt: watermark);

      // 3. Push local delta upstream first (or resolve conflicts on merge).
      final pushed = await syncService.pushDelta(
        userId: user.id,
        accounts: localAccounts,
        categories: localCategories,
        savingsGoals: localSavingsGoals,
        transactions: localTransactions,
        budgets: localBudgets,
        bills: localBills,
        billPayments: localBillPayments,
        cashbookEntries: localCashbookEntries,
        cashbookInstallments: localCashbookInstallments,
      );

      // 4. Merge remote delta locally using Last-Write-Wins (>= gives remote
      //    precedence on microsecond parity per SRS Section 6.4).
      _isMergingRemote = true;
      final int pulled;
      try {
        pulled = await _mergeRemoteDelta(remote);
      } finally {
        _isMergingRemote = false;
      }

      final syncCompletedAt = DateTime.now().toUtc();
      await _setLastSyncedAt(user.id, syncCompletedAt);

      return SyncResult(
        pushedCount: pushed,
        pulledCount: pulled,
        syncedAt: syncCompletedAt,
      );
    } catch (e) {
      if (_isNetworkError(e)) {
        return const SyncResult(isOffline: true);
      }
      return SyncResult(errorMessage: e.toString());
    }
  }

  bool _isNetworkError(Object error) {
    if (error is SocketException) return true;
    final msg = error.toString().toLowerCase();
    return msg.contains('socketexception') ||
        msg.contains('failed host lookup') ||
        msg.contains('network is unreachable') ||
        msg.contains('connection refused') ||
        msg.contains('connection reset') ||
        msg.contains('timed out');
  }

  Future<int> _mergeRemoteDelta(RemoteDeltaPayload remote) async {
    var merged = 0;

    await dao.attachedDatabase.transaction(() async {
      for (final row in remote.accounts) {
        final localId = UuidGenerator.fromCloudUuid(row['id'] as String);
        final remoteUpdated =
            DateTime.parse(row['updated_at'] as String).toUtc();
        final existing = await dao.getAccountById(localId);

        if (existing == null ||
            !existing.updatedAt.toUtc().isAfter(remoteUpdated)) {
          await dao.upsertRawAccount(
            AccountsCompanion(
              id: Value(localId),
              name: Value(row['name'] as String),
              type: Value(row['type'] as String),
              currencyCode: Value(row['currency_code'] as String? ?? 'USD'),
              initialBalanceMinor: Value(
                (row['initial_balance_minor'] as num).toInt(),
              ),
              iconKey: Value(row['icon_key'] as String? ?? 'account_bank'),
              colorValue: Value((row['color_value'] as num).toInt()),
              isExcludedFromNetWorth: Value(
                row['is_excluded_from_net_worth'] as bool? ?? false,
              ),
              isArchived: Value(row['is_archived'] as bool? ?? false),
              createdAt: Value(
                DateTime.parse(row['created_at'] as String).toUtc(),
              ),
              updatedAt: Value(remoteUpdated),
              isDeleted: Value(row['is_deleted'] as bool? ?? false),
            ),
          );
          merged++;
        }
      }

      for (final row in remote.categories) {
        final localId = UuidGenerator.fromCloudUuid(row['id'] as String);
        final remoteUpdated =
            DateTime.parse(row['updated_at'] as String).toUtc();
        final existing = await dao.getCategoryById(localId);

        if (existing == null ||
            !existing.updatedAt.toUtc().isAfter(remoteUpdated)) {
          await dao.upsertRawCategory(
            CategoriesCompanion(
              id: Value(localId),
              name: Value(row['name'] as String),
              type: Value(row['type'] as String),
              iconKey: Value(row['icon_key'] as String? ?? 'cat_shopping'),
              colorValue: Value((row['color_value'] as num).toInt()),
              isArchived: Value(row['is_archived'] as bool? ?? false),
              createdAt: Value(
                DateTime.parse(row['created_at'] as String).toUtc(),
              ),
              updatedAt: Value(remoteUpdated),
              isDeleted: Value(row['is_deleted'] as bool? ?? false),
            ),
          );
          merged++;
        }
      }

      for (final row in remote.savingsGoals) {
        final localId = UuidGenerator.fromCloudUuid(row['id'] as String);
        final remoteUpdated =
            DateTime.parse(row['updated_at'] as String).toUtc();
        final existing = await dao.getSavingsGoalById(localId);

        if (existing == null ||
            !existing.updatedAt.toUtc().isAfter(remoteUpdated)) {
          final rawTargetDate = row['target_date'] as String?;
          await dao.upsertRawSavingsGoal(
            SavingsGoalsCompanion(
              id: Value(localId),
              title: Value(row['title'] as String),
              targetAmountMinor: Value(
                (row['target_amount_minor'] as num).toInt(),
              ),
              defaultDailyAmountMinor: Value(
                (row['default_daily_amount_minor'] as num).toInt(),
              ),
              fromAccountId: Value(
                UuidGenerator.fromCloudUuid(row['from_account_id'] as String),
              ),
              toAccountId: Value(
                UuidGenerator.fromCloudUuid(row['to_account_id'] as String),
              ),
              targetDate: Value(
                rawTargetDate != null
                    ? DateTime.parse(rawTargetDate).toUtc()
                    : null,
              ),
              reminderEnabled: Value(row['reminder_enabled'] as bool? ?? true),
              reminderHour:
                  Value((row['reminder_hour'] as num?)?.toInt() ?? 20),
              reminderMinute:
                  Value((row['reminder_minute'] as num?)?.toInt() ?? 0),
              iconKey: Value(row['icon_key'] as String? ?? 'util_savings'),
              colorValue: Value(
                (row['color_value'] as num?)?.toInt() ?? 0xFF10B981,
              ),
              createdAt: Value(
                DateTime.parse(row['created_at'] as String).toUtc(),
              ),
              updatedAt: Value(remoteUpdated),
              isDeleted: Value(row['is_deleted'] as bool? ?? false),
            ),
          );
          merged++;
        }
      }

      for (final row in remote.transactions) {
        final localId = UuidGenerator.fromCloudUuid(row['id'] as String);
        final remoteUpdated =
            DateTime.parse(row['updated_at'] as String).toUtc();
        final existing = await dao.getTransactionById(localId);

        if (existing == null ||
            !existing.updatedAt.toUtc().isAfter(remoteUpdated)) {
          final rawToAcc = row['to_account_id'] as String?;
          final rawCat = row['category_id'] as String?;
          final rawGoal = row['goal_id'] as String?;

          await dao.upsertRawTransaction(
            TransactionsCompanion(
              id: Value(localId),
              amountMinor: Value((row['amount_minor'] as num).toInt()),
              type: Value(row['type'] as String),
              accountId: Value(
                UuidGenerator.fromCloudUuid(row['account_id'] as String),
              ),
              toAccountId: Value(
                rawToAcc != null ? UuidGenerator.fromCloudUuid(rawToAcc) : null,
              ),
              categoryId: Value(
                rawCat != null ? UuidGenerator.fromCloudUuid(rawCat) : null,
              ),
              goalId: Value(
                rawGoal != null ? UuidGenerator.fromCloudUuid(rawGoal) : null,
              ),
              timestamp: Value(
                DateTime.parse(row['timestamp'] as String).toUtc(),
              ),
              note: Value(row['note'] as String? ?? ''),
              createdAt: Value(
                DateTime.parse(row['created_at'] as String).toUtc(),
              ),
              updatedAt: Value(remoteUpdated),
              isDeleted: Value(row['is_deleted'] as bool? ?? false),
            ),
          );
          merged++;
        }
      }

      for (final row in remote.budgets) {
        final localId = UuidGenerator.fromCloudUuid(row['id'] as String);
        final remoteUpdated =
            DateTime.parse(row['updated_at'] as String).toUtc();
        final existing = await dao.getBudgetById(localId);

        if (existing == null ||
            !existing.updatedAt.toUtc().isAfter(remoteUpdated)) {
          await dao.upsertRawBudget(
            BudgetsCompanion(
              id: Value(localId),
              categoryId: Value(
                UuidGenerator.fromCloudUuid(row['category_id'] as String),
              ),
              limitAmountMinor: Value(
                (row['limit_amount_minor'] as num).toInt(),
              ),
              yearMonth: Value(row['year_month'] as String),
              createdAt: Value(
                DateTime.parse(row['created_at'] as String).toUtc(),
              ),
              updatedAt: Value(remoteUpdated),
              isDeleted: Value(row['is_deleted'] as bool? ?? false),
            ),
          );
          merged++;
        }
      }

      for (final row in remote.bills) {
        final localId = UuidGenerator.fromCloudUuid(row['id'] as String);
        final remoteUpdated =
            DateTime.parse(row['updated_at'] as String).toUtc();
        final existing = await dao.getBillById(localId);

        if (existing == null ||
            !existing.updatedAt.toUtc().isAfter(remoteUpdated)) {
          final rawAcc = row['account_id'] as String?;
          final rawCat = row['category_id'] as String?;

          await dao.upsertRawBill(
            BillsCompanion(
              id: Value(localId),
              title: Value(row['title'] as String),
              amountMinor: Value((row['amount_minor'] as num).toInt()),
              frequency: Value(row['frequency'] as String),
              nextDueDate: Value(
                DateTime.parse(row['next_due_date'] as String).toUtc(),
              ),
              reminderDaysBefore: Value(
                (row['reminder_days_before'] as num?)?.toInt() ?? 1,
              ),
              reminderHour:
                  Value((row['reminder_hour'] as num?)?.toInt() ?? 9),
              reminderMinute:
                  Value((row['reminder_minute'] as num?)?.toInt() ?? 0),
              accountId: Value(
                rawAcc != null ? UuidGenerator.fromCloudUuid(rawAcc) : null,
              ),
              categoryId: Value(
                rawCat != null ? UuidGenerator.fromCloudUuid(rawCat) : null,
              ),
              iconKey: Value(row['icon_key'] as String? ?? 'cat_utilities'),
              colorValue: Value(
                (row['color_value'] as num?)?.toInt() ?? 0xFF4F46E5,
              ),
              isActive: Value(row['is_active'] as bool? ?? true),
              note: Value(row['note'] as String? ?? ''),
              createdAt: Value(
                DateTime.parse(row['created_at'] as String).toUtc(),
              ),
              updatedAt: Value(remoteUpdated),
              isDeleted: Value(row['is_deleted'] as bool? ?? false),
            ),
          );
          merged++;
        }
      }

      for (final row in remote.billPayments) {
        final localId = UuidGenerator.fromCloudUuid(row['id'] as String);
        final remoteUpdated =
            DateTime.parse(row['updated_at'] as String).toUtc();
        final existing = await dao.getBillPaymentById(localId);

        if (existing == null ||
            !existing.updatedAt.toUtc().isAfter(remoteUpdated)) {
          final rawAcc = row['account_id'] as String?;
          final rawTx = row['transaction_id'] as String?;

          await dao.upsertRawBillPayment(
            BillPaymentsCompanion(
              id: Value(localId),
              billId: Value(
                UuidGenerator.fromCloudUuid(row['bill_id'] as String),
              ),
              periodKey: Value(row['period_key'] as String),
              amountMinor: Value((row['amount_minor'] as num).toInt()),
              accountId: Value(
                rawAcc != null ? UuidGenerator.fromCloudUuid(rawAcc) : null,
              ),
              transactionId: Value(
                rawTx != null ? UuidGenerator.fromCloudUuid(rawTx) : null,
              ),
              paidAt: Value(
                DateTime.parse(row['paid_at'] as String).toUtc(),
              ),
              createdAt: Value(
                DateTime.parse(row['created_at'] as String).toUtc(),
              ),
              updatedAt: Value(remoteUpdated),
              isDeleted: Value(row['is_deleted'] as bool? ?? false),
            ),
          );
          merged++;
        }
      }

      for (final row in remote.cashbookEntries) {
        final localId = UuidGenerator.fromCloudUuid(row['id'] as String);
        final remoteUpdated =
            DateTime.parse(row['updated_at'] as String).toUtc();
        final existing = await dao.getCashbookEntryById(localId);

        if (existing == null ||
            !existing.updatedAt.toUtc().isAfter(remoteUpdated)) {
          final rawAcc = row['account_id'] as String?;
          final rawDueDate = row['due_date'] as String?;

          await dao.upsertRawCashbookEntry(
            CashbookEntriesCompanion(
              id: Value(localId),
              personName: Value(row['person_name'] as String),
              direction: Value(row['direction'] as String),
              principalMinor: Value((row['principal_minor'] as num).toInt()),
              accountId: Value(
                rawAcc != null ? UuidGenerator.fromCloudUuid(rawAcc) : null,
              ),
              entryDate: Value(
                DateTime.parse(row['entry_date'] as String).toUtc(),
              ),
              dueDate: Value(
                rawDueDate != null
                    ? DateTime.parse(rawDueDate).toUtc()
                    : null,
              ),
              note: Value(row['note'] as String? ?? ''),
              createdAt: Value(
                DateTime.parse(row['created_at'] as String).toUtc(),
              ),
              updatedAt: Value(remoteUpdated),
              isDeleted: Value(row['is_deleted'] as bool? ?? false),
            ),
          );
          merged++;
        }
      }

      for (final row in remote.cashbookInstallments) {
        final localId = UuidGenerator.fromCloudUuid(row['id'] as String);
        final remoteUpdated =
            DateTime.parse(row['updated_at'] as String).toUtc();
        final existing = await dao.getCashbookInstallmentById(localId);

        if (existing == null ||
            !existing.updatedAt.toUtc().isAfter(remoteUpdated)) {
          final rawAcc = row['account_id'] as String?;

          await dao.upsertRawCashbookInstallment(
            CashbookInstallmentsCompanion(
              id: Value(localId),
              entryId: Value(
                UuidGenerator.fromCloudUuid(row['entry_id'] as String),
              ),
              amountMinor: Value((row['amount_minor'] as num).toInt()),
              kind: Value(row['kind'] as String? ?? 'repayment'),
              accountId: Value(
                rawAcc != null ? UuidGenerator.fromCloudUuid(rawAcc) : null,
              ),
              timestamp: Value(
                DateTime.parse(row['timestamp'] as String).toUtc(),
              ),
              note: Value(row['note'] as String? ?? ''),
              createdAt: Value(
                DateTime.parse(row['created_at'] as String).toUtc(),
              ),
              updatedAt: Value(remoteUpdated),
              isDeleted: Value(row['is_deleted'] as bool? ?? false),
            ),
          );
          merged++;
        }
      }
    });

    return merged;
  }

  /// Local-only "Delete & Reset All Data": wipes SQLite and re-seeds defaults.
  Future<void> resetLocalDataOnly() async {
    await dao.wipeAllLocalData(reseedDefaults: true);
  }

  /// Play Store two-phase "Delete Account & All Cloud Data" (SRS FR-07 & 3.3):
  /// 1. Local SQLite wipe & watermark purge
  /// 2. Authenticated Supabase cascading deletion of remote user records.
  Future<void> deleteAccountAndAllCloudData() async {
    final uid = syncService.currentUser?.id;
    await dao.wipeAllLocalData(reseedDefaults: true);

    if (uid != null) {
      try {
        await secureStorage.delete(key: '$_watermarkPrefix$uid');
      } catch (_) {}
    }

    if (syncService.isAuthenticated) {
      await syncService.deleteRemoteAccountAndData();
    }
  }
}
