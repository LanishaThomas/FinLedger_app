import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/network/env_config.dart';
import '../../core/utils/bill_notification_service.dart';
import '../../core/utils/currency_formatter.dart';
import '../../core/utils/data_portability_service.dart';
import '../../core/utils/date_formatters.dart';
import '../local/database.dart';
import '../local/finance_dao.dart';
import '../remote/supabase_sync_service.dart';
import 'finance_repository.dart';

const _prefCurrencyKey = 'finledger_currency_code';
const _prefThemeModeKey = 'finledger_theme_mode';

/// Singleton Drift local SQLite database provider.
final appDatabaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(db.close);
  return db;
});

/// Reactive Finance DAO provider.
final financeDaoProvider = Provider<FinanceDao>((ref) {
  return ref.watch(appDatabaseProvider).financeDao;
});

/// Encrypted preference storage provider (gracefully degrades in tests).
final securePrefsStorageProvider = Provider<FlutterSecureStorage>((ref) {
  return const FlutterSecureStorage(
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.first_unlock_this_device,
    ),
  );
});

/// Loaded `.env` / `--dart-define` runtime configuration.
final envConfigProvider = Provider<EnvConfig>((ref) {
  return const EnvConfig();
});

/// Optional initialized [SupabaseClient] (`null` in Guest / unconfigured mode).
final supabaseClientProvider = Provider<SupabaseClient?>((ref) {
  final env = ref.watch(envConfigProvider);
  if (!env.isSupabaseConfigured) return null;
  try {
    return Supabase.instance.client;
  } catch (_) {
    return null;
  }
});

final supabaseSyncServiceProvider = Provider<SupabaseSyncService>((ref) {
  return SupabaseSyncService(
    client: ref.watch(supabaseClientProvider),
    envConfig: ref.watch(envConfigProvider),
  );
});

final financeRepositoryProvider = Provider<FinanceRepository>((ref) {
  return FinanceRepository(
    dao: ref.watch(financeDaoProvider),
    syncService: ref.watch(supabaseSyncServiceProvider),
    secureStorage: ref.watch(securePrefsStorageProvider),
  );
});

final dataPortabilityServiceProvider = Provider<DataPortabilityService>((ref) {
  return DataPortabilityService(dao: ref.watch(financeDaoProvider));
});

final billNotificationServiceProvider = Provider<BillNotificationService>((ref) {
  return BillNotificationService();
});

/// Streams Supabase auth state changes (`null` in Guest Mode).
final authUserProvider = StreamProvider<User?>((ref) async* {
  final sync = ref.watch(supabaseSyncServiceProvider);
  yield sync.currentUser;
  await for (final state in sync.authStateChanges) {
    yield state.session?.user;
  }
});

/// Active ISO currency presentation config.
class CurrencyConfigNotifier extends Notifier<CurrencyConfig> {
  @override
  CurrencyConfig build() {
    _loadSaved();
    return CurrencyConfig.usd;
  }

  Future<void> _loadSaved() async {
    try {
      final code = await ref
          .read(securePrefsStorageProvider)
          .read(key: _prefCurrencyKey);
      if (code != null && code.isNotEmpty) {
        state = CurrencyConfig.byCode(code);
      }
    } catch (_) {
      // Ignore missing platform channel in unit/widget tests.
    }
  }

  Future<void> setCurrency(CurrencyConfig config) async {
    state = config;
    try {
      await ref
          .read(securePrefsStorageProvider)
          .write(key: _prefCurrencyKey, value: config.code);
    } catch (_) {
      // Ignore missing platform channel in unit/widget tests.
    }
  }
}

final currencyConfigProvider =
    NotifierProvider<CurrencyConfigNotifier, CurrencyConfig>(
  CurrencyConfigNotifier.new,
);

/// Active theme mode (`system`, `light`, `dark`).
class ThemeModeNotifier extends Notifier<ThemeMode> {
  @override
  ThemeMode build() {
    _loadSaved();
    return ThemeMode.system;
  }

  Future<void> _loadSaved() async {
    try {
      final raw = await ref
          .read(securePrefsStorageProvider)
          .read(key: _prefThemeModeKey);
      if (raw != null) {
        state = switch (raw) {
          'light' => ThemeMode.light,
          'dark' => ThemeMode.dark,
          _ => ThemeMode.system,
        };
      }
    } catch (_) {
      // Ignore missing platform channel in unit/widget tests.
    }
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    state = mode;
    try {
      await ref
          .read(securePrefsStorageProvider)
          .write(key: _prefThemeModeKey, value: mode.name);
    } catch (_) {
      // Ignore missing platform channel in unit/widget tests.
    }
  }
}

final themeModeProvider = NotifierProvider<ThemeModeNotifier, ThemeMode>(
  ThemeModeNotifier.new,
);

/// Active calendar month `(year, month)` shared across Records, Budgets, and
/// Analytics views.
class SelectedMonthNotifier extends Notifier<({int year, int month})> {
  @override
  ({int year, int month}) build() {
    final now = DateTime.now();
    return (year: now.year, month: now.month);
  }

  void setMonth(int year, int month) {
    state = (year: year, month: month);
  }

  void previousMonth() {
    state = DateFormatters.previousMonth(state.year, state.month);
  }

  void nextMonth() {
    state = DateFormatters.nextMonth(state.year, state.month);
  }
}

final selectedMonthProvider =
    NotifierProvider<SelectedMonthNotifier, ({int year, int month})>(
  SelectedMonthNotifier.new,
);

/// Active Records Ledger filter state.
class TransactionFilterNotifier extends Notifier<TransactionFilter> {
  @override
  TransactionFilter build() => const TransactionFilter();

  void setSearchQuery(String query) {
    state = state.copyWith(searchQuery: query);
  }

  void applyFilter(TransactionFilter filter) {
    state = filter;
  }

  void clearAll() {
    state = const TransactionFilter();
  }
}

final transactionFilterProvider =
    NotifierProvider<TransactionFilterNotifier, TransactionFilter>(
  TransactionFilterNotifier.new,
);

// -----------------------------------------------------------------------------
// Reactive Data Stream Providers
// -----------------------------------------------------------------------------

final accountsWithBalancesProvider =
    StreamProvider<List<AccountWithBalance>>((ref) {
  return ref
      .watch(financeDaoProvider)
      .watchAccountsWithBalances(includeArchived: false);
});

final allAccountsWithBalancesProvider =
    StreamProvider<List<AccountWithBalance>>((ref) {
  return ref
      .watch(financeDaoProvider)
      .watchAccountsWithBalances(includeArchived: true);
});

final netWorthMinorProvider = StreamProvider<int>((ref) {
  return ref.watch(financeDaoProvider).watchNetWorthMinor();
});

final categoriesByTypeProvider =
    StreamProvider.family<List<Category>, String?>((ref, type) {
  return ref
      .watch(financeDaoProvider)
      .watchCategories(type: type, includeArchived: false);
});

final allCategoriesByTypeProvider =
    StreamProvider.family<List<Category>, String>((ref, type) {
  return ref
      .watch(financeDaoProvider)
      .watchCategories(type: type, includeArchived: true);
});

final monthlySummaryProvider = StreamProvider<MonthlySummary>((ref) {
  final m = ref.watch(selectedMonthProvider);
  return ref
      .watch(financeDaoProvider)
      .watchMonthlySummary(year: m.year, month: m.month);
});

final monthlyGroupedTransactionsProvider =
    StreamProvider<List<DailyTransactionGroup>>((ref) {
  final m = ref.watch(selectedMonthProvider);
  final filter = ref.watch(transactionFilterProvider);
  return ref.watch(financeDaoProvider).watchMonthlyGroupedTransactions(
        year: m.year,
        month: m.month,
        filter: filter,
      );
});

final monthlyBudgetsProvider = StreamProvider<List<BudgetProgress>>((ref) {
  final m = ref.watch(selectedMonthProvider);
  return ref
      .watch(financeDaoProvider)
      .watchMonthlyBudgets(year: m.year, month: m.month);
});

final unbudgetedCategoriesProvider =
    StreamProvider<List<UnbudgetedCategory>>((ref) {
  final m = ref.watch(selectedMonthProvider);
  return ref
      .watch(financeDaoProvider)
      .watchUnbudgetedExpenseCategories(year: m.year, month: m.month);
});

final categoryBreakdownProvider =
    StreamProvider.family<List<CategorySpendBreakdown>, String>((ref, type) {
  final m = ref.watch(selectedMonthProvider);
  return ref.watch(financeDaoProvider).watchCategorySpendingBreakdown(
        year: m.year,
        month: m.month,
        type: type,
      );
});

final trailingCashflowProvider =
    StreamProvider<List<MonthlyCashflowPoint>>((ref) {
  final m = ref.watch(selectedMonthProvider);
  return ref
      .watch(financeDaoProvider)
      .watchTrailingSixMonthCashflow(endYear: m.year, endMonth: m.month);
});

final yearlyCategoryBreakdownProvider =
    StreamProvider.family<List<CategorySpendBreakdown>, String>((ref, type) {
  final m = ref.watch(selectedMonthProvider);
  return ref
      .watch(financeDaoProvider)
      .watchYearlyCategoryBreakdown(year: m.year, type: type);
});

final yearlyCashflowProvider =
    StreamProvider<List<MonthlyCashflowPoint>>((ref) {
  final m = ref.watch(selectedMonthProvider);
  return ref.watch(financeDaoProvider).watchYearlyCashflow(m.year);
});

final billsProvider = StreamProvider<List<BillWithDetails>>((ref) {
  return ref.watch(financeDaoProvider).watchBills();
});

/// Count of active bills due within the next 7 days (including overdue).
final dueSoonBillsCountProvider = Provider<int>((ref) {
  final bills = ref.watch(billsProvider).valueOrNull ?? const [];
  return bills
      .where((b) => b.bill.isActive && b.daysUntilDue() <= 7)
      .length;
});

final savingsGoalsProvider =
    StreamProvider<List<SavingsGoalWithProgress>>((ref) {
  return ref.watch(financeDaoProvider).watchSavingsGoalsWithProgress();
});

final savingsAnalyticsProvider =
    StreamProvider<SavingsAnalyticsSummary>((ref) {
  final m = ref.watch(selectedMonthProvider);
  return ref
      .watch(financeDaoProvider)
      .watchSavingsAnalytics(endYear: m.year, endMonth: m.month);
});

/// Reactive stream of active Cashbook lending & borrowing entries with
/// nested repayment/top-up installments.
final cashbookEntriesProvider =
    StreamProvider<List<CashbookEntryWithInstallments>>((ref) {
  return ref.watch(financeDaoProvider).watchCashbookEntries();
});

/// Aggregated Cashbook totals (To Receive, To Pay, Net, Active Count) derived
/// from [cashbookEntriesProvider].
final cashbookSummaryProvider = Provider<CashbookSummary>((ref) {
  final entries = ref.watch(cashbookEntriesProvider).valueOrNull ?? const [];
  var toReceive = 0;
  var toPay = 0;
  var active = 0;
  for (final item in entries) {
    final rem = item.remainingMinor;
    if (rem <= 0) continue;
    active++;
    if (item.entry.direction == 'lent') {
      toReceive += rem;
    } else {
      toPay += rem;
    }
  }
  return CashbookSummary(
    toReceiveMinor: toReceive,
    toPayMinor: toPay,
    activeCount: active,
  );
});

/// Snapshot of automatic cloud synchronization status.
class AutoSyncStatus {
  final bool isSyncing;
  final bool isOffline;
  final DateTime? lastSyncedAt;
  final String? lastError;

  const AutoSyncStatus({
    this.isSyncing = false,
    this.isOffline = false,
    this.lastSyncedAt,
    this.lastError,
  });

  AutoSyncStatus copyWith({
    bool? isSyncing,
    bool? isOffline,
    DateTime? Function()? lastSyncedAt,
    String? Function()? lastError,
  }) {
    return AutoSyncStatus(
      isSyncing: isSyncing ?? this.isSyncing,
      isOffline: isOffline ?? this.isOffline,
      lastSyncedAt: lastSyncedAt != null ? lastSyncedAt() : this.lastSyncedAt,
      lastError: lastError != null ? lastError() : this.lastError,
    );
  }
}

/// Automatically triggers delta sync when the user signs in, when app resumes,
/// and whenever any local Drift table is mutated while authenticated.
class AutoSyncNotifier extends Notifier<AutoSyncStatus> {
  StreamSubscription<dynamic>? _tableSub;
  Timer? _debounce;

  @override
  AutoSyncStatus build() {
    final db = ref.watch(appDatabaseProvider);
    final repo = ref.watch(financeRepositoryProvider);
    final authUser = ref.watch(authUserProvider).valueOrNull;

    _tableSub?.cancel();
    _debounce?.cancel();

    ref.onDispose(() {
      _tableSub?.cancel();
      _debounce?.cancel();
    });

    if (authUser == null || !repo.isCloudReady) {
      return const AutoSyncStatus();
    }

    // Listen for any local SQLite mutation and schedule a debounced auto-sync.
    _tableSub = db.tableUpdates().listen((_) {
      if (repo.isMergingRemote) return;
      _debounce?.cancel();
      _debounce = Timer(const Duration(milliseconds: 800), () {
        _runSync(repo);
      });
    });

    // Trigger initial sync (migrating Guest Mode records if no watermark yet).
    Future.microtask(() async {
      final watermark = await repo.getLastSyncedAt();
      await _runSync(repo, isGuestMigration: watermark == null);
    });

    return const AutoSyncStatus(isSyncing: true);
  }

  /// Retries automatic sync if authenticated (e.g., on network/app resume).
  Future<void> retryNow() async {
    final repo = ref.read(financeRepositoryProvider);
    if (!repo.isAuthenticated || !repo.isCloudReady) return;
    final watermark = await repo.getLastSyncedAt();
    await _runSync(repo, isGuestMigration: watermark == null);
  }

  Future<void> _runSync(
    FinanceRepository repo, {
    bool isGuestMigration = false,
  }) async {
    state = state.copyWith(
      isSyncing: true,
      isOffline: false,
      lastError: () => null,
    );
    final result = await repo.syncNow(isGuestMigration: isGuestMigration);
    if (result.isOffline) {
      state = state.copyWith(
        isSyncing: false,
        isOffline: true,
        lastError: () => null,
      );
    } else if (result.isSuccess) {
      state = state.copyWith(
        isSyncing: false,
        isOffline: false,
        lastSyncedAt: () => result.syncedAt ?? state.lastSyncedAt,
        lastError: () => null,
      );
    } else {
      state = state.copyWith(
        isSyncing: false,
        isOffline: false,
        lastError: () => result.errorMessage,
      );
    }
  }
}

final autoSyncProvider = NotifierProvider<AutoSyncNotifier, AutoSyncStatus>(
  AutoSyncNotifier.new,
);
