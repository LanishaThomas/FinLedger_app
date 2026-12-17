import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/presentation/widgets/bento_card.dart';
import '../../core/presentation/widgets/category_badge.dart';
import '../../core/security/biometric_guard.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/date_formatters.dart';
import '../../data/repository/ledger_providers.dart';
import '../records/spreadsheet_view_screen.dart';

/// Cloud Sync (Automatic), Data Portability, Security & Unified Data Erasure
/// screen (`FR-07`, `FR-08`, SRS Section 3.3).
class DataSecurityScreen extends ConsumerStatefulWidget {
  const DataSecurityScreen({super.key});

  @override
  ConsumerState<DataSecurityScreen> createState() => _DataSecurityScreenState();
}

class _DataSecurityScreenState extends ConsumerState<DataSecurityScreen> {
  bool _busy = false;
  DateTime? _storedWatermark;

  @override
  void initState() {
    super.initState();
    _loadWatermark();
  }

  Future<void> _loadWatermark() async {
    final ts = await ref.read(financeRepositoryProvider).getLastSyncedAt();
    if (mounted) {
      setState(() => _storedWatermark = ts);
    }
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  Future<void> _runBusy(Future<void> Function() task) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await task();
    } catch (e) {
      _showSnack('Operation failed: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _signInWithGoogle() async {
    await _runBusy(() async {
      final repo = ref.read(financeRepositoryProvider);
      if (!repo.isCloudReady) {
        _showSnack(
          'Configure SUPABASE_URL and SUPABASE_ANON_KEY in .env to enable cloud sync.',
        );
        return;
      }
      final launched = await repo.syncService.signInWithGoogle();
      if (!launched) {
        _showSnack('Unable to start Google Sign-In flow.');
      }
    });
  }

  Future<String?> _promptPasswordDialog({bool isChange = false}) {
    return showDialog<String>(
      context: context,
      builder: (_) => _PasswordPromptDialog(isChange: isChange),
    );
  }

  Future<void> _toggleAppLock(bool value) async {
    final notifier = ref.read(biometricLockProvider.notifier);
    final current = ref.read(biometricLockProvider);

    if (value && current.method == LockMethod.password && !current.hasPasswordSet) {
      final pwd = await _promptPasswordDialog();
      if (pwd == null) return;
      await notifier.savePassword(pwd);
    }

    final ok = await notifier.setEnabled(value);
    if (!ok && value) {
      _showSnack(
        '${current.method.platformLabel} authentication is unavailable or cancelled.',
      );
    }
  }

  Future<void> _selectLockMethod(LockMethod next) async {
    final notifier = ref.read(biometricLockProvider.notifier);
    final current = ref.read(biometricLockProvider);

    if (next == LockMethod.password && !current.hasPasswordSet) {
      final pwd = await _promptPasswordDialog();
      if (pwd == null) return;
      final ok = await notifier.setMethod(next, newPassword: pwd);
      if (!ok) _showSnack('Could not set password method.');
      return;
    }

    final ok = await notifier.setMethod(next);
    if (!ok) {
      _showSnack('${next.label} is unavailable on this device or cancelled.');
    }
  }

  Future<void> _exportJson() async {
    await _runBusy(() async {
      final saved =
          await ref.read(dataPortabilityServiceProvider).exportJsonBackup();
      _showSnack(
        saved ? 'JSON cold backup exported.' : 'Backup export cancelled.',
      );
    });
  }

  Future<void> _restoreJson() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Restore JSON Backup?'),
        content: const Text(
          'Matching records from the backup file will update or add to your local ledger atomically.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Choose File'),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    await _runBusy(() async {
      final summary = await ref
          .read(dataPortabilityServiceProvider)
          .pickAndRestoreJsonBackup();
      if (summary == null) {
        _showSnack('Restore cancelled.');
        return;
      }
      _showSnack(
        'Restored ${summary.accountsCount} accounts, '
        '${summary.categoriesCount} categories, '
        '${summary.transactionsCount} transactions, '
        '${summary.budgetsCount} budgets.',
      );
    });
  }

  Future<void> _exportCsv() async {
    final m = ref.read(selectedMonthProvider);
    final config = ref.read(currencyConfigProvider);
    await _runBusy(() async {
      final saved =
          await ref.read(dataPortabilityServiceProvider).exportMonthlyCsv(
                year: m.year,
                month: m.month,
                config: config,
              );
      _showSnack(
        saved ? 'Monthly RFC 4180 CSV exported.' : 'CSV export cancelled.',
      );
    });
  }

  Future<void> _exportPdf() async {
    final m = ref.read(selectedMonthProvider);
    final config = ref.read(currencyConfigProvider);
    await _runBusy(() async {
      await ref.read(dataPortabilityServiceProvider).presentMonthlyPdfStatement(
            year: m.year,
            month: m.month,
            config: config,
          );
    });
  }

  Future<void> _confirmDeleteAllData() async {
    final isSignedIn = ref.read(authUserProvider).valueOrNull != null;
    final step1 = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete All Data?'),
        content: Text(
          isSignedIn
              ? 'This will permanently erase all your transactions, accounts, budgets, and categories from this device AND delete your synced cloud account on Supabase. This cannot be undone.'
              : 'This will permanently erase all your transactions, accounts, budgets, and categories on this device and restore default categories. This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: context.finColors.semanticExpense,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Continue'),
          ),
        ],
      ),
    );
    if (step1 != true || !mounted) return;

    final step2 = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Confirm Permanent Deletion'),
        content: const Text(
          'Are you sure you want to permanently delete all FinLedger data?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Keep Data'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: context.finColors.semanticExpense,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete All Data'),
          ),
        ],
      ),
    );
    if (step2 != true) return;

    await _runBusy(() async {
      await ref.read(financeRepositoryProvider).deleteAccountAndAllCloudData();
      if (mounted) {
        setState(() => _storedWatermark = null);
      }
      _showSnack('All FinLedger data has been deleted.');
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.finColors;
    final repo = ref.watch(financeRepositoryProvider);
    final authUser = ref.watch(authUserProvider).valueOrNull;
    final autoSync = ref.watch(autoSyncProvider);
    final lockState = ref.watch(biometricLockProvider);
    final selectedMonth = ref.watch(selectedMonthProvider);
    final lastSynced = autoSync.lastSyncedAt ?? _storedWatermark;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Sync, Backup & Security'),
      ),
      body: Stack(
        children: [
          ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 36),
            children: [
              // 1. Automatic Cloud Sync
              Text(
                'AUTOMATIC CLOUD SYNC',
                style: Theme.of(context).textTheme.labelSmall,
              ),
              const SizedBox(height: 8),
              BentoCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        CategoryBadge(
                          iconKey: 'util_transfer',
                          baseColor: authUser != null
                              ? colors.semanticIncome
                              : colors.semanticTransfer,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                authUser != null
                                    ? (authUser.email ?? 'Signed-In Account')
                                    : 'Guest Mode (Offline-Only)',
                                style: Theme.of(context).textTheme.titleSmall,
                              ),
                              const SizedBox(height: 2),
                              Text(
                                authUser != null
                                    ? (autoSync.isSyncing
                                        ? 'Auto-syncing changes to cloud...'
                                        : autoSync.isOffline
                                            ? 'Offline — changes saved locally & will auto-sync when online'
                                            : autoSync.lastError != null
                                                ? 'Sync issue — check Supabase project URL & network'
                                                : lastSynced != null
                                                    ? 'Auto-sync active • Last synced ${DateFormatters.dateTimeChip(lastSynced)}'
                                                    : 'Auto-sync active')
                                    : (repo.isCloudReady
                                        ? 'Sign in with Google to auto-sync every change'
                                        : 'Update .env Supabase placeholders to enable cloud sync'),
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    if (authUser == null)
                      FilledButton.icon(
                        onPressed: _busy ? null : _signInWithGoogle,
                        icon: const Icon(LucideIcons.logIn, size: 18),
                        label: const Text('Sign in with Google'),
                      )
                    else
                      OutlinedButton.icon(
                        onPressed: _busy
                            ? null
                            : () => _runBusy(
                                  () => repo.syncService.signOut(),
                                ),
                        icon: const Icon(LucideIcons.logOut, size: 16),
                        label: const Text('Sign Out'),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 18),

              // 2. Security & App Lock
              Text(
                'SECURITY & APP LOCK',
                style: Theme.of(context).textTheme.labelSmall,
              ),
              const SizedBox(height: 8),
              BentoCard(
                padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      secondary: CategoryBadge(
                        iconKey: 'util_lock',
                        baseColor: colors.brandPrimary,
                      ),
                      title: const Text('App Lock'),
                      subtitle: Text(
                        lockState.enabled
                            ? '${lockState.method.platformLabel} • ${lockState.timeout.label}'
                            : 'Protect your vault with Biometrics or Password',
                      ),
                      value: lockState.enabled,
                      onChanged: _busy ? null : _toggleAppLock,
                    ),
                    Divider(height: 16, color: colors.strokeSubtle),
                    Text(
                      'Unlock Method',
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final method in LockMethod.values)
                          ChoiceChip(
                            label: Text(method.platformLabel),
                            selected: lockState.method == method,
                            onSelected: _busy
                                ? null
                                : (selected) {
                                    if (selected && lockState.method != method) {
                                      _selectLockMethod(method);
                                    }
                                  },
                          ),
                      ],
                    ),
                    if (lockState.method == LockMethod.password) ...[
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          onPressed: _busy
                              ? null
                              : () async {
                                  final pwd = await _promptPasswordDialog(
                                    isChange: lockState.hasPasswordSet,
                                  );
                                  if (pwd != null) {
                                    await ref
                                        .read(biometricLockProvider.notifier)
                                        .savePassword(pwd);
                                    _showSnack('Vault password updated.');
                                  }
                                },
                          icon: const Icon(LucideIcons.keyRound, size: 15),
                          label: Text(
                            lockState.hasPasswordSet
                                ? 'Change Password'
                                : 'Set Password',
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    Text(
                      'Ask When',
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        color: colors.surfaceCardSubtle,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: colors.strokeSubtle),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<LockTimeout>(
                          isExpanded: true,
                          value: lockState.timeout,
                          items: [
                            for (final t in LockTimeout.values)
                              DropdownMenuItem(
                                value: t,
                                child: Text(t.label),
                              ),
                          ],
                          onChanged: _busy
                              ? null
                              : (val) {
                                  if (val != null) {
                                    ref
                                        .read(biometricLockProvider.notifier)
                                        .setTimeout(val);
                                  }
                                },
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),

              // 3. In-App Spreadsheet & Exports
              Text(
                'SPREADSHEET, BACKUPS & STATEMENTS (${DateFormatters.monthYear(selectedMonth.year, selectedMonth.month).toUpperCase()})',
                style: Theme.of(context).textTheme.labelSmall,
              ),
              const SizedBox(height: 8),
              BentoCard(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    ListTile(
                      leading: CategoryBadge(
                        iconKey: 'cat_investment',
                        baseColor: colors.brandPrimary,
                      ),
                      title: const Text('View Transactions as Spreadsheet'),
                      subtitle: const Text(
                        'Inspect Excel-style table in-app without downloading',
                      ),
                      trailing: const Icon(LucideIcons.table2, size: 18),
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => const SpreadsheetViewScreen(),
                          ),
                        );
                      },
                    ),
                    Divider(height: 1, indent: 68, color: colors.strokeSubtle),
                    ListTile(
                      leading: CategoryBadge(
                        iconKey: 'account_savings',
                        baseColor: colors.brandPrimary,
                      ),
                      title: const Text('Export JSON Cold Backup'),
                      subtitle: const Text('Full ledger snapshot via SAF'),
                      trailing: const Icon(LucideIcons.download, size: 18),
                      onTap: _busy ? null : _exportJson,
                    ),
                    Divider(height: 1, indent: 68, color: colors.strokeSubtle),
                    ListTile(
                      leading: CategoryBadge(
                        iconKey: 'account_wallet',
                        baseColor: colors.semanticTransfer,
                      ),
                      title: const Text('Restore from JSON Backup'),
                      subtitle: const Text('Atomic SQLite import via SAF'),
                      trailing: const Icon(LucideIcons.upload, size: 18),
                      onTap: _busy ? null : _restoreJson,
                    ),
                    Divider(height: 1, indent: 68, color: colors.strokeSubtle),
                    ListTile(
                      leading: CategoryBadge(
                        iconKey: 'cat_investment',
                        baseColor: colors.semanticIncome,
                      ),
                      title: const Text('Export Monthly CSV'),
                      subtitle: const Text('RFC 4180 spreadsheet format'),
                      trailing: const Icon(LucideIcons.fileSpreadsheet, size: 18),
                      onTap: _busy ? null : _exportCsv,
                    ),
                    Divider(height: 1, indent: 68, color: colors.strokeSubtle),
                    ListTile(
                      leading: CategoryBadge(
                        iconKey: 'cat_education',
                        baseColor: colors.semanticExpense,
                      ),
                      title: const Text('Monthly PDF Statement'),
                      subtitle: const Text(
                        'Multi-page summary, category tables & ledger',
                      ),
                      trailing: const Icon(LucideIcons.fileText, size: 18),
                      onTap: _busy ? null : _exportPdf,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),

              // 4. Unified Delete All Data
              Text(
                'DATA ERASURE',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: colors.semanticExpense,
                    ),
              ),
              const SizedBox(height: 8),
              BentoCard(
                padding: EdgeInsets.zero,
                borderColor: colors.semanticExpense.withValues(alpha: 0.35),
                child: ListTile(
                  leading: CategoryBadge(
                    iconKey: 'util_lock',
                    baseColor: colors.semanticExpense,
                  ),
                  title: Text(
                    'Delete All Data',
                    style: TextStyle(
                      color: colors.semanticExpense,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  subtitle: Text(
                    authUser != null
                        ? 'Permanently deletes all local & synced cloud data'
                        : 'Permanently deletes all local data and resets defaults',
                  ),
                  trailing: Icon(
                    LucideIcons.trash2,
                    size: 18,
                    color: colors.semanticExpense,
                  ),
                  onTap: _busy ? null : _confirmDeleteAllData,
                ),
              ),
            ],
          ),
          if (_busy)
            const Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: LinearProgressIndicator(minHeight: 3),
            ),
        ],
      ),
    );
  }
}

class _PasswordPromptDialog extends StatefulWidget {
  final bool isChange;

  const _PasswordPromptDialog({required this.isChange});

  @override
  State<_PasswordPromptDialog> createState() => _PasswordPromptDialogState();
}

class _PasswordPromptDialogState extends State<_PasswordPromptDialog> {
  final TextEditingController _passCtrl = TextEditingController();
  final TextEditingController _confirmCtrl = TextEditingController();
  String? _errorText;

  @override
  void dispose() {
    _passCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    final p1 = _passCtrl.text.trim();
    final p2 = _confirmCtrl.text.trim();
    if (p1.length < 4) {
      setState(() => _errorText = 'Use at least 4 characters.');
      return;
    }
    if (p1 != p2) {
      setState(() => _errorText = 'Passwords do not match.');
      return;
    }
    Navigator.of(context).pop(p1);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(
        widget.isChange ? 'Change Vault Password' : 'Set Vault Password',
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _passCtrl,
            obscureText: true,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'Password (min 4 characters)',
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _confirmCtrl,
            obscureText: true,
            onSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              labelText: 'Confirm Password',
              errorText: _errorText,
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _submit,
          child: const Text('Save Password'),
        ),
      ],
    );
  }
}
