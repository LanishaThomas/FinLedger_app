import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/presentation/widgets/category_badge.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/currency_formatter.dart';
import '../../core/utils/date_formatters.dart';
import '../../core/utils/math_evaluator.dart';
import '../../core/utils/uuid_generator.dart';
import '../../data/local/database.dart';
import '../../data/local/finance_dao.dart';
import '../../data/repository/ledger_providers.dart';
import 'math_keypad.dart';

/// Opens the Add/Edit Transaction & Inline Calculator Modal Sheet (`FR-01`).
Future<void> showTransactionModalSheet(
  BuildContext context, {
  TransactionWithDetails? initial,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => TransactionModalSheet(initial: initial),
  );
}

class TransactionModalSheet extends ConsumerStatefulWidget {
  final TransactionWithDetails? initial;

  const TransactionModalSheet({super.key, this.initial});

  @override
  ConsumerState<TransactionModalSheet> createState() =>
      _TransactionModalSheetState();
}

class _TransactionModalSheetState extends ConsumerState<TransactionModalSheet> {
  static const _operators = {'+', '-', '×', '÷'};

  late String _type; // 'expense', 'income', 'transfer'
  late String _expression;
  late DateTime _timestamp;
  late TextEditingController _noteController;

  String? _selectedAccountId;
  String? _selectedToAccountId;
  String? _selectedCategoryId;
  bool _saving = false;

  bool get _isEditing => widget.initial != null;

  @override
  void initState() {
    super.initState();
    final initialTx = widget.initial?.transaction;
    _type = initialTx?.type ?? 'expense';
    _timestamp = initialTx?.timestamp.toLocal() ?? DateTime.now();
    _selectedAccountId = initialTx?.accountId;
    _selectedToAccountId = initialTx?.toAccountId;
    _selectedCategoryId = initialTx?.categoryId;
    _noteController = TextEditingController(text: initialTx?.note ?? '');

    if (initialTx != null) {
      final config = ref.read(currencyConfigProvider);
      _expression = CurrencyFormatter.toMajorDecimalString(
        initialTx.amountMinor,
        decimalPlaces: config.decimalPlaces,
        decimalSeparator: config.decimalSeparator,
      );
    } else {
      _expression = '';
    }
  }

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  ({int? amountMinor, String? error}) _evaluate(CurrencyConfig config) {
    if (_expression.trim().isEmpty) {
      return (amountMinor: 0, error: null);
    }
    try {
      final value = MathEvaluator.evaluateToMinorUnits(
        _expression,
        decimalPlaces: config.decimalPlaces,
        decimalSeparator: config.decimalSeparator,
      );
      return (amountMinor: value, error: null);
    } on UnsupportedError {
      return (amountMinor: null, error: 'Cannot divide by zero');
    } on FormatException {
      return (amountMinor: null, error: 'Complete expression to evaluate');
    }
  }

  void _onKeypadInput(String token, CurrencyConfig config) {
    setState(() {
      if (_operators.contains(token)) {
        if (_expression.isEmpty) {
          if (token == '-') {
            _expression = '-';
          }
          return;
        }
        final last = _expression[_expression.length - 1];
        if (_operators.contains(last)) {
          _expression =
              _expression.substring(0, _expression.length - 1) + token;
          return;
        }
        _expression += token;
        return;
      }

      if (token == config.decimalSeparator) {
        if (config.decimalPlaces == 0) return;
        // Prevent duplicate decimal separators inside the current number token.
        final currentSegment = _expression.split(RegExp(r'[+\-×÷]')).last;
        if (currentSegment.contains(token)) return;
        if (currentSegment.isEmpty) {
          _expression += '0$token';
          return;
        }
      }

      if (_expression == '0' && token != config.decimalSeparator) {
        _expression = token;
      } else {
        _expression += token;
      }
    });
  }

  void _onBackspace() {
    if (_expression.isEmpty) return;
    setState(() {
      _expression = _expression.substring(0, _expression.length - 1);
    });
  }

  void _onClear() {
    if (_expression.isEmpty) return;
    setState(() => _expression = '');
  }

  Future<void> _pickDateTime() async {
    final pickedDate = await showDatePicker(
      context: context,
      initialDate: _timestamp,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (pickedDate == null || !mounted) return;

    final pickedTime = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_timestamp),
    );

    if (!mounted) return;
    setState(() {
      _timestamp = DateTime(
        pickedDate.year,
        pickedDate.month,
        pickedDate.day,
        pickedTime?.hour ?? _timestamp.hour,
        pickedTime?.minute ?? _timestamp.minute,
      );
    });
  }

  Future<void> _save({
    required int amountMinor,
    required List<AccountWithBalance> accounts,
    required List<Category> categories,
  }) async {
    final accountId =
        _selectedAccountId ?? (accounts.isNotEmpty ? accounts.first.account.id : null);
    if (accountId == null) return;

    String? toAccountId;
    String? categoryId;

    if (_type == 'transfer') {
      toAccountId = _selectedToAccountId;
      if (toAccountId == null || toAccountId == accountId) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Select two distinct accounts for a transfer.'),
          ),
        );
        return;
      }
    } else {
      categoryId = _selectedCategoryId ??
          (categories.isNotEmpty ? categories.first.id : null);
    }

    setState(() => _saving = true);
    try {
      final dao = ref.read(financeDaoProvider);
      final id = widget.initial?.transaction.id ?? UuidGenerator.v4();
      final note = _noteController.text.trim();

      await dao.upsertTransaction(
        TransactionsCompanion(
          id: Value(id),
          amountMinor: Value(amountMinor),
          type: Value(_type),
          accountId: Value(accountId),
          toAccountId: Value(toAccountId),
          categoryId: Value(categoryId),
          timestamp: Value(_timestamp.toUtc()),
          note: Value(note.length > 255 ? note.substring(0, 255) : note),
          createdAt: _isEditing
              ? Value(widget.initial!.transaction.createdAt)
              : Value(DateTime.now().toUtc()),
          isDeleted: const Value(false),
        ),
      );

      HapticFeedback.mediumImpact();
      if (mounted) Navigator.of(context).pop();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _deleteExisting() async {
    final tx = widget.initial?.transaction;
    if (tx == null) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Transaction?'),
        content: const Text(
          'This record will be removed from your ledger and account balances.',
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
      await ref.read(financeDaoProvider).softDeleteTransaction(tx.id);
      if (mounted) Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.finColors;
    final config = ref.watch(currencyConfigProvider);
    final accountsAsync = ref.watch(accountsWithBalancesProvider);
    final categoriesAsync = _type == 'transfer'
        ? const AsyncValue<List<Category>>.data([])
        : ref.watch(categoriesByTypeProvider(_type));

    final accounts = accountsAsync.valueOrNull ?? const <AccountWithBalance>[];
    final categories = categoriesAsync.valueOrNull ?? const <Category>[];

    // Resolve default selections cleanly without mutating state during build.
    final effectiveAccountId =
        _selectedAccountId ?? (accounts.isNotEmpty ? accounts.first.account.id : null);
    final effectiveToAccountId = _selectedToAccountId ??
        (accounts.length > 1
            ? accounts
                .firstWhere(
                  (a) => a.account.id != effectiveAccountId,
                  orElse: () => accounts.first,
                )
                .account
                .id
            : null);
    final effectiveCategoryId = categories.any((c) => c.id == _selectedCategoryId)
        ? _selectedCategoryId
        : (categories.isNotEmpty ? categories.first.id : null);

    final eval = _evaluate(config);
    final evaluatedMinor = eval.amountMinor;
    final hasEquation = _operators.any(_expression.contains);

    final modeColor = switch (_type) {
      'income' => colors.semanticIncome,
      'transfer' => colors.semanticTransfer,
      _ => colors.semanticExpense,
    };

    final canSubmit = !_saving &&
        eval.error == null &&
        evaluatedMinor != null &&
        evaluatedMinor > 0 &&
        effectiveAccountId != null &&
        (_type != 'transfer' ||
            (effectiveToAccountId != null &&
                effectiveToAccountId != effectiveAccountId));

    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Drag handle + optional delete button when editing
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
                    tooltip: 'Delete transaction',
                    onPressed: _deleteExisting,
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

            // Segmented Entry Mode Switch (Expense / Income / Transfer)
            _ModeSegmentedControl(
              selectedType: _type,
              onChanged: (nextType) {
                setState(() {
                  _type = nextType;
                  _selectedCategoryId = null;
                });
              },
            ),
            const SizedBox(height: 14),

            // Amount Readout & Live Equation Preview
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              decoration: BoxDecoration(
                color: colors.surfaceCardSubtle,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: eval.error != null
                      ? colors.semanticExpense
                      : colors.strokeSubtle,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        hasEquation ? _expression : 'Amount (${config.code})',
                        style: AppTheme.tabularCurrency(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: colors.textSecondary,
                        ),
                      ),
                      if (eval.error != null)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              LucideIcons.circleAlert,
                              size: 14,
                              color: colors.semanticExpense,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              eval.error!,
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(color: colors.semanticExpense),
                            ),
                          ],
                        ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: Text(
                      evaluatedMinor != null
                          ? CurrencyFormatter.format(
                              evaluatedMinor,
                              config: config,
                            )
                          : _expression,
                      style: AppTheme.tabularCurrency(
                        fontSize: 34,
                        fontWeight: FontWeight.w700,
                        color: eval.error != null ? colors.textSecondary : modeColor,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // Account Picker (or Dual From/To Account Picker for Transfers)
            if (_type == 'transfer') ...[
              Row(
                children: [
                  Expanded(
                    child: _AccountDropdownField(
                      label: 'From Account',
                      accounts: accounts,
                      selectedId: effectiveAccountId,
                      onChanged: (val) =>
                          setState(() => _selectedAccountId = val),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Icon(
                      LucideIcons.arrowRight,
                      size: 18,
                      color: colors.semanticTransfer,
                    ),
                  ),
                  Expanded(
                    child: _AccountDropdownField(
                      label: 'To Account',
                      accounts: accounts,
                      selectedId: effectiveToAccountId,
                      onChanged: (val) =>
                          setState(() => _selectedToAccountId = val),
                    ),
                  ),
                ],
              ),
              if (accounts.length < 2)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    'Add a second account in the Accounts tab to record transfers.',
                    style: Theme.of(context)
                        .textTheme
                        .bodySmall
                        ?.copyWith(color: colors.semanticWarning),
                  ),
                ),
            ] else ...[
              Row(
                children: [
                  Expanded(
                    child: _AccountDropdownField(
                      label: 'Account',
                      accounts: accounts,
                      selectedId: effectiveAccountId,
                      onChanged: (val) =>
                          setState(() => _selectedAccountId = val),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _DateTimeSelectorButton(
                      timestamp: _timestamp,
                      onTap: _pickDateTime,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // Squircle Category Grid Picker
              Text(
                'Category',
                style: Theme.of(context).textTheme.labelMedium,
              ),
              const SizedBox(height: 8),
              SizedBox(
                height: 82,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: categories.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 10),
                  itemBuilder: (context, index) {
                    final cat = categories[index];
                    final isSelected = cat.id == effectiveCategoryId;
                    final catColor = Color(cat.colorValue);
                    return GestureDetector(
                      onTap: () => setState(() => _selectedCategoryId = cat.id),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        width: 78,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: isSelected
                              ? catColor.withValues(alpha: 0.14)
                              : colors.surfaceCardSubtle,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: isSelected ? catColor : colors.strokeSubtle,
                            width: isSelected ? 1.5 : 1,
                          ),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            CategoryBadge(
                              iconKey: cat.iconKey,
                              baseColor: catColor,
                              size: 36,
                              iconSize: 18,
                            ),
                            const SizedBox(height: 6),
                            Text(
                              cat.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: Theme.of(context)
                                  .textTheme
                                  .labelSmall
                                  ?.copyWith(
                                    color: isSelected
                                        ? colors.textPrimary
                                        : colors.textSecondary,
                                    fontWeight: isSelected
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                  ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],

            if (_type == 'transfer') ...[
              const SizedBox(height: 10),
              _DateTimeSelectorButton(
                timestamp: _timestamp,
                onTap: _pickDateTime,
              ),
            ],
            const SizedBox(height: 10),

            // Note Field (max 255 chars)
            TextField(
              controller: _noteController,
              maxLength: 255,
              textInputAction: TextInputAction.done,
              decoration: InputDecoration(
                hintText: 'Add a note (merchant, memo...)',
                counterText: '',
                prefixIcon: Icon(
                  LucideIcons.fileText,
                  size: 18,
                  color: colors.textSecondary,
                ),
              ),
            ),
            const SizedBox(height: 12),

            // Custom 4x4 Math Keypad
            MathKeypad(
              decimalSeparator: config.decimalSeparator,
              onInput: (token) => _onKeypadInput(token, config),
              onBackspace: _onBackspace,
              onClear: _onClear,
            ),
            const SizedBox(height: 12),

            // Submit Button
            FilledButton.icon(
              onPressed: canSubmit
                  ? () {
                      _selectedAccountId ??= effectiveAccountId;
                      _selectedToAccountId ??= effectiveToAccountId;
                      _selectedCategoryId ??= effectiveCategoryId;
                      _save(
                        amountMinor: evaluatedMinor,
                        accounts: accounts,
                        categories: categories,
                      );
                    }
                  : null,
              style: FilledButton.styleFrom(
                backgroundColor: modeColor,
                disabledBackgroundColor: colors.strokeSubtle,
              ),
              icon: _saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(LucideIcons.check, size: 18),
              label: Text(_isEditing ? 'Update Record' : 'Save Record'),
            ),
          ],
        ),
      ),
    );
  }
}

class _ModeSegmentedControl extends StatelessWidget {
  final String selectedType;
  final ValueChanged<String> onChanged;

  const _ModeSegmentedControl({
    required this.selectedType,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.finColors;
    final options = [
      (key: 'expense', label: 'Expense', color: colors.semanticExpense),
      (key: 'income', label: 'Income', color: colors.semanticIncome),
      (key: 'transfer', label: 'Transfer', color: colors.semanticTransfer),
    ];

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: colors.surfaceCardSubtle,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.strokeSubtle),
      ),
      child: Row(
        children: [
          for (final opt in options)
            Expanded(
              child: GestureDetector(
                onTap: () => onChanged(opt.key),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  padding: const EdgeInsets.symmetric(vertical: 9),
                  decoration: BoxDecoration(
                    color: selectedType == opt.key
                        ? colors.surfaceCard
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(10),
                    border: selectedType == opt.key
                        ? Border.all(
                            color: opt.color.withValues(alpha: 0.4),
                          )
                        : null,
                  ),
                  child: Center(
                    child: Text(
                      opt.label,
                      style: Theme.of(context).textTheme.labelLarge?.copyWith(
                            color: selectedType == opt.key
                                ? opt.color
                                : colors.textSecondary,
                          ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _AccountDropdownField extends StatelessWidget {
  final String label;
  final List<AccountWithBalance> accounts;
  final String? selectedId;
  final ValueChanged<String?> onChanged;

  const _AccountDropdownField({
    required this.label,
    required this.accounts,
    required this.selectedId,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.finColors;
    final validSelected =
        accounts.any((a) => a.account.id == selectedId) ? selectedId : null;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(
        color: colors.surfaceCardSubtle,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.strokeSubtle),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          isExpanded: true,
          value: validSelected,
          hint: Text(label, style: Theme.of(context).textTheme.bodySmall),
          icon: Icon(
            LucideIcons.chevronDown,
            size: 16,
            color: colors.textSecondary,
          ),
          items: accounts
              .map(
                (item) => DropdownMenuItem<String>(
                  value: item.account.id,
                  child: Row(
                    children: [
                      CategoryBadge(
                        iconKey: item.account.iconKey,
                        baseColor: Color(item.account.colorValue),
                        size: 26,
                        iconSize: 13,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          item.account.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                      ),
                    ],
                  ),
                ),
              )
              .toList(growable: false),
          onChanged: onChanged,
        ),
      ),
    );
  }
}

class _DateTimeSelectorButton extends StatelessWidget {
  final DateTime timestamp;
  final VoidCallback onTap;

  const _DateTimeSelectorButton({
    required this.timestamp,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.finColors;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Container(
        height: 56,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: colors.surfaceCardSubtle,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: colors.strokeSubtle),
        ),
        child: Row(
          children: [
            Icon(LucideIcons.clock, size: 16, color: colors.brandPrimary),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                DateFormatters.dateTimeChip(timestamp),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.w500,
                    ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
