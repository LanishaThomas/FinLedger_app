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
      final localTransactions =
          await dao.fetchTransactionsUpdatedAfter(watermark);
      final localBudgets = await dao.fetchBudgetsUpdatedAfter(watermark);

      // 2. Pull remote delta rows modified after watermark.
      final remote = await syncService.pullDelta(lastSyncedAt: watermark);

      // 3. Push local delta upstream first (or resolve conflicts on merge).
      final pushed = await syncService.pushDelta(
        userId: user.id,
        accounts: localAccounts,
        categories: localCategories,
        transactions: localTransactions,
        budgets: localBudgets,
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

      for (final row in remote.transactions) {
        final localId = UuidGenerator.fromCloudUuid(row['id'] as String);
        final remoteUpdated =
            DateTime.parse(row['updated_at'] as String).toUtc();
        final existing = await dao.getTransactionById(localId);

        if (existing == null ||
            !existing.updatedAt.toUtc().isAfter(remoteUpdated)) {
          final rawToAcc = row['to_account_id'] as String?;
          final rawCat = row['category_id'] as String?;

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
