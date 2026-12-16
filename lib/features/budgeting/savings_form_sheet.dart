import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/presentation/widgets/bento_card.dart';
import '../../core/presentation/widgets/category_badge.dart';
import '../../core/theme/app_icon_registry.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/currency_formatter.dart';
import '../../core/utils/date_formatters.dart';
import '../../core/utils/math_evaluator.dart';
import '../../core/utils/uuid_generator.dart';
import '../../data/local/database.dart';
import '../../data/local/finance_dao.dart';
import '../../data/repository/ledger_providers.dart';

/// Opens the Add / Edit Savings Goal & Daily Reminder modal sheet.
Future<void> showSavingsFormSheet(
  BuildContext context, {
  SavingsGoalWithProgress? existing,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => SavingsFormSheet(existing: existing),
  );
}

class SavingsFormSheet extends ConsumerStatefulWidget {
  final SavingsGoalWithProgress? existing;

  const SavingsFormSheet({super.key, this.existing});

  @override
  ConsumerState<SavingsFormSheet> createState() => _SavingsFormSheetState();
}

class _SavingsFormSheetState extends ConsumerState<SavingsFormSheet> {
  static const _swatches = [
    0xFF10B981,
    0xFF0EA5E9,
    0xFF4F46E5,
    0xFF8B5CF6,
    0xFFF59E0B,
    0xFFF43F5E,
  ];

  late final TextEditingController _titleController;
  late final TextEditingController _targetController;
  late final TextEditingController _dailyController;

  DateTime? _targetDate;
  String? _fromAccountId;
  String? _toAccountId;
  bool _reminderEnabled = true;
  late TimeOfDay _reminderTime;
  late String _iconKey;
  late int _colorValue;
  bool _saving = false;

  bool get _isEditing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final g = widget.existing?.goal;
    final config = ref.read(currencyConfigProvider);

    _titleController = TextEditingController(text: g?.title ?? '');
    _targetController = TextEditingController(
      text: g != null
          ? CurrencyFormatter.toMajorDecimalString(
              g.targetAmountMinor,
              decimalPlaces: config.decimalPlaces,
              decimalSeparator: config.decimalSeparator,
            )
          : '',
    );
    _dailyController = TextEditingController(
      text: g != null
          ? CurrencyFormatter.toMajorDecimalString(
              g.defaultDailyAmountMinor,
              decimalPlaces: config.decimalPlaces,
              decimalSeparator: config.decimalSeparator,
            )
          : '',
    );
    _targetDate = g?.targetDate?.toLocal();
    _fromAccountId = g?.fromAccountId;
    _toAccountId = g?.toAccountId;
    _reminderEnabled = g?.reminderEnabled ?? true;
    _reminderTime = TimeOfDay(
      hour: g?.reminderHour ?? 20,
      minute: g?.reminderMinute ?? 0,
    );
    _iconKey = g?.iconKey ?? 'util_savings';
    _colorValue = g?.colorValue ?? 0xFF10B981;
  }

  @override
  void dispose() {
    _titleController.dispose();
    _targetController.dispose();
    _dailyController.dispose();
    super.dispose();
  }

  Future<void> _pickDeadline() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _targetDate ?? now.add(const Duration(days: 90)),
      firstDate: now,
      lastDate: DateTime(2100),
    );
    if (picked != null && mounted) {
      setState(() => _targetDate = picked);
    }
  }

  Future<void> _pickReminderTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _reminderTime,
    );
    if (picked != null && mounted) {
      setState(() => _reminderTime = picked);
    }
  }

  Future<void> _quickCreateSavingsAccount(CurrencyConfig config) async {
    final dao = ref.read(financeDaoProvider);
    final newId = UuidGenerator.v4();
    await dao.upsertAccount(
      AccountsCompanion.insert(
        id: newId,
        name: 'Savings Vault',
        type: 'savings',
        currencyCode: Value(config.code),
        initialBalanceMinor: const Value(0),
        iconKey: const Value('account_savings'),
        colorValue: const Value(0xFF10B981),
      ),
    );
    if (mounted) {
      setState(() => _toAccountId = newId);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Created "Savings Vault" account.')),
      );
    }
  }

  Future<void> _save({
    required CurrencyConfig config,
    required List<AccountWithBalance> accounts,
  }) async {
    final title = _titleController.text.trim();
    if (title.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter a savings goal title.')),
      );
      return;
    }

    final targetMinor = MathEvaluator.tryEvaluateToMinorUnits(
      _targetController.text.trim(),
      decimalPlaces: config.decimalPlaces,
      decimalSeparator: config.decimalSeparator,
    );
    final dailyMinor = MathEvaluator.tryEvaluateToMinorUnits(
      _dailyController.text.trim(),
      decimalPlaces: config.decimalPlaces,
      decimalSeparator: config.decimalSeparator,
    );

    if (targetMinor == null || targetMinor <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter a valid target saving amount.')),
      );
      return;
    }
    if (dailyMinor == null || dailyMinor <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Enter a valid default daily saving amount.'),
        ),
      );
      return;
    }

    final fromId = _fromAccountId;
    final toId = _toAccountId;
    if (fromId == null || toId == null || fromId == toId) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Select two distinct accounts (From Account and To Savings Account).',
          ),
        ),
      );
      return;
    }

    setState(() => _saving = true);
    try {
      final dao = ref.read(financeDaoProvider);
      final notifier = ref.read(billNotificationServiceProvider);

      var granted = true;
      if (_reminderEnabled) {
        final alreadyEnabled = await notifier.areNotificationsEnabled();
        if (!alreadyEnabled) {
          granted = await notifier.requestNotificationPermission();
        }
      }

      final goalId = widget.existing?.goal.id ?? UuidGenerator.v4();
      final now = DateTime.now().toUtc();
      final targetUtc = _targetDate != null
          ? DateTime(
              _targetDate!.year,
              _targetDate!.month,
              _targetDate!.day,
            ).toUtc()
          : null;

      await dao.upsertSavingsGoal(
        SavingsGoalsCompanion(
          id: Value(goalId),
          title: Value(title.length > 64 ? title.substring(0, 64) : title),
          targetAmountMinor: Value(targetMinor),
          defaultDailyAmountMinor: Value(dailyMinor),
          fromAccountId: Value(fromId),
          toAccountId: Value(toId),
          targetDate: Value(targetUtc),
          reminderEnabled: Value(_reminderEnabled),
          reminderHour: Value(_reminderTime.hour),
          reminderMinute: Value(_reminderTime.minute),
          iconKey: Value(_iconKey),
          colorValue: Value(_colorValue),
          createdAt: _isEditing
              ? Value(widget.existing!.goal.createdAt)
              : Value(now),
          isDeleted: const Value(false),
        ),
      );

      final savedGoal = SavingsGoal(
        id: goalId,
        title: title.length > 64 ? title.substring(0, 64) : title,
        targetAmountMinor: targetMinor,
        defaultDailyAmountMinor: dailyMinor,
        fromAccountId: fromId,
        toAccountId: toId,
        targetDate: targetUtc,
        reminderEnabled: _reminderEnabled,
        reminderHour: _reminderTime.hour,
        reminderMinute: _reminderTime.minute,
        iconKey: _iconKey,
        colorValue: _colorValue,
        createdAt: _isEditing ? widget.existing!.goal.createdAt : now,
        updatedAt: now,
        isDeleted: false,
      );

      if (_reminderEnabled) {
        await notifier.scheduleDailySavingsReminder(savedGoal, config);
      } else {
        await notifier.cancelSavingsReminder(goalId);
      }

      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.of(context).pop();

      if (_reminderEnabled && !granted) {
        messenger.showSnackBar(
          const SnackBar(
            content: Text(
              'Savings goal saved. Allow notification permission for daily alerts.',
            ),
          ),
        );
      } else if (_reminderEnabled) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              'Daily reminder scheduled at ${_reminderTime.format(context)}.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _deleteGoal() async {
    final g = widget.existing?.goal;
    if (g == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete "${g.title}"?'),
        content: const Text(
          'Your past transfer transactions stay in the ledger, while this goal and reminder are removed.',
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
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      await ref.read(financeDaoProvider).softDeleteSavingsGoal(g.id);
      await ref.read(billNotificationServiceProvider).cancelSavingsReminder(g.id);
      if (mounted) Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.finColors;
    final config = ref.watch(currencyConfigProvider);
    final accounts =
        ref.watch(accountsWithBalancesProvider).valueOrNull ?? const [];

    final savingsAccounts =
        accounts.where((a) => a.account.type == 'savings').toList();

    final effectiveFrom = accounts.any((a) => a.account.id == _fromAccountId)
        ? _fromAccountId
        : (accounts.isNotEmpty ? accounts.first.account.id : null);

    final effectiveTo = accounts.any((a) => a.account.id == _toAccountId)
        ? _toAccountId
        : (savingsAccounts.isNotEmpty
            ? savingsAccounts.first.account.id
            : (accounts.length > 1
                ? accounts
                    .firstWhere(
                      (a) => a.account.id != effectiveFrom,
                      orElse: () => accounts.first,
                    )
                    .account
                    .id
                : null));

    final targetMinor = MathEvaluator.tryEvaluateToMinorUnits(
      _targetController.text.trim(),
      decimalPlaces: config.decimalPlaces,
      decimalSeparator: config.decimalSeparator,
    );
    final dailyMinor = MathEvaluator.tryEvaluateToMinorUnits(
          _dailyController.text.trim(),
          decimalPlaces: config.decimalPlaces,
          decimalSeparator: config.decimalSeparator,
        ) ??
        0;

    final planPreview = (targetMinor != null && targetMinor > 0 && _targetDate != null)
        ? SavingsPlanCalculator.build(
            targetAmountMinor: targetMinor,
            savedAmountMinor: widget.existing?.savedMinor ?? 0,
            defaultDailyAmountMinor: dailyMinor,
            targetDate: _targetDate,
          )
        : null;

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const SizedBox(width: 40),
                Expanded(
                  child: Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: colors.strokeSubtle,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                ),
                if (_isEditing)
                  IconButton(
                    tooltip: 'Delete goal',
                    onPressed: _deleteGoal,
                    icon: Icon(
                      LucideIcons.trash2,
                      size: 18,
                      color: colors.semanticExpense,
                    ),
                  )
                else
                  const SizedBox(width: 40),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              _isEditing ? 'Edit Savings Goal' : 'New Savings Goal & Plan',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 14),

            TextField(
              controller: _titleController,
              maxLength: 64,
              decoration: const InputDecoration(
                labelText: 'Goal Title',
                hintText: 'e.g. Emergency Fund, Europe Trip, Laptop',
                counterText: '',
              ),
            ),
            const SizedBox(height: 12),

            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _targetController,
                    onChanged: (_) => setState(() {}),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      labelText: 'Target Amount',
                      prefixText: '${config.symbol} ',
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: _pickDeadline,
                    child: InputDecorator(
                      decoration: InputDecoration(
                        labelText: 'Deadline (optional)',
                        suffixIcon: _targetDate != null
                            ? IconButton(
                                icon: const Icon(LucideIcons.x, size: 15),
                                onPressed: () =>
                                    setState(() => _targetDate = null),
                              )
                            : const Icon(LucideIcons.calendar, size: 16),
                      ),
                      child: Text(
                        _targetDate != null
                            ? DateFormatters.shortDate(_targetDate!)
                            : 'Select date',
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // Live Saving Plan Suggestion Box when Target + Deadline are set
            if (planPreview != null) ...[
              BentoCard(
                padding: const EdgeInsets.all(12),
                backgroundColor: colors.semanticIncome.withValues(alpha: 0.08),
                borderColor: colors.semanticIncome.withValues(alpha: 0.3),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'SUGGESTED SAVING PLAN (${planPreview.daysRemaining}d)',
                          style: Theme.of(context)
                              .textTheme
                              .labelSmall
                              ?.copyWith(color: colors.semanticIncome),
                        ),
                        TextButton(
                          onPressed: () {
                            _dailyController.text =
                                CurrencyFormatter.toMajorDecimalString(
                              planPreview.requiredDailyMinor,
                              decimalPlaces: config.decimalPlaces,
                              decimalSeparator: config.decimalSeparator,
                            );
                            setState(() {});
                          },
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          child: const Text('Use Daily'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Daily: ${CurrencyFormatter.format(planPreview.requiredDailyMinor, config: config)} • '
                      'Weekly: ${CurrencyFormatter.format(planPreview.requiredWeeklyMinor, config: config)} • '
                      'Monthly: ${CurrencyFormatter.format(planPreview.requiredMonthlyMinor, config: config)}',
                      style: AppTheme.tabularCurrency(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: colors.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],

            TextField(
              controller: _dailyController,
              onChanged: (_) => setState(() {}),
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: 'Fixed Default Saving Amount',
                prefixText: '${config.symbol} ',
                helperText:
                    'Pre-filled on "Saved Today" (can be changed on transit)',
              ),
            ),
            const SizedBox(height: 14),

            // Source & Savings Destination Accounts
            if (accounts.length < 2) ...[
              BentoCard(
                padding: const EdgeInsets.all(12),
                backgroundColor: colors.semanticWarning.withValues(alpha: 0.1),
                borderColor: colors.semanticWarning.withValues(alpha: 0.35),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'A second (Savings) account is needed to transfer savings into.',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: () => _quickCreateSavingsAccount(config),
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        minimumSize: Size.zero,
                      ),
                      child: const Text('Create Vault'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],

            DropdownButtonFormField<String>(
              initialValue: effectiveFrom,
              decoration: const InputDecoration(
                labelText: 'Default Transfer From Account',
              ),
              items: [
                for (final acc in accounts)
                  DropdownMenuItem(
                    value: acc.account.id,
                    child: Text(acc.account.name),
                  ),
              ],
              onChanged: (v) => setState(() => _fromAccountId = v),
            ),
            const SizedBox(height: 12),

            DropdownButtonFormField<String>(
              initialValue: effectiveTo,
              decoration: const InputDecoration(
                labelText: 'Default Transfer To Savings Account',
              ),
              items: [
                for (final acc in accounts)
                  DropdownMenuItem(
                    value: acc.account.id,
                    child: Text('${acc.account.name} (${acc.account.type})'),
                  ),
              ],
              onChanged: (v) => setState(() => _toAccountId = v),
            ),
            const SizedBox(height: 14),

            // Icon & Color
            Text('Goal Icon', style: Theme.of(context).textTheme.labelLarge),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final key in AppIconRegistry.savingsIconKeys)
                  GestureDetector(
                    onTap: () => setState(() => _iconKey = key),
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: _iconKey == key
                              ? Color(_colorValue)
                              : Colors.transparent,
                          width: 2,
                        ),
                      ),
                      child: CategoryBadge(
                        iconKey: key,
                        baseColor: Color(_colorValue),
                        size: 36,
                        iconSize: 18,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 10,
              children: [
                for (final hex in _swatches)
                  GestureDetector(
                    onTap: () => setState(() => _colorValue = hex),
                    child: Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: Color(hex),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: _colorValue == hex
                              ? colors.textPrimary
                              : Colors.transparent,
                          width: 2.5,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),

            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              title: const Text('Daily Savings Notification'),
              subtitle: Text(
                _reminderEnabled
                    ? 'Remind every day at ${_reminderTime.format(context)}'
                    : 'Reminder disabled',
              ),
              value: _reminderEnabled,
              onChanged: (v) => setState(() => _reminderEnabled = v),
            ),
            if (_reminderEnabled)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: _pickReminderTime,
                  icon: const Icon(LucideIcons.clock, size: 16),
                  label: Text('Reminder Time: ${_reminderTime.format(context)}'),
                ),
              ),
            const SizedBox(height: 14),

            FilledButton.icon(
              onPressed: _saving
                  ? null
                  : () {
                      _fromAccountId ??= effectiveFrom;
                      _toAccountId ??= effectiveTo;
                      _save(config: config, accounts: accounts);
                    },
              style: FilledButton.styleFrom(
                backgroundColor: colors.semanticIncome,
              ),
              icon: const Icon(LucideIcons.check, size: 18),
              label: Text(_isEditing ? 'Save Goal' : 'Create Goal & Plan'),
            ),
          ],
        ),
      ),
    );
  }
}
