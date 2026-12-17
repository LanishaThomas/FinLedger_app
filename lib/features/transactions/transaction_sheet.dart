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
import '../budgeting/bill_form_sheet.dart';
import '../records/cashbook_sheets.dart';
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
  final TextEditingController _personController = TextEditingController();
  final TextEditingController _customSubController = TextEditingController();

  String? _selectedAccountId;
  String? _selectedToAccountId;
  String? _selectedCategoryId;
  DateTime? _cashbookDueDate;
  String? _selectedBillId;
  String? _selectedBillPeriodKey;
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
    _personController.dispose();
    _customSubController.dispose();
    super.dispose();
  }

  bool _isCashbookCategory(Category? cat, String type) {
    if (_isEditing || type == 'transfer' || cat == null) return false;
    final lower = cat.name.trim().toLowerCase();
    if (type == 'expense') {
      return cat.id == 'c9-cashbook-expense' || lower == 'lending';
    }
    return cat.id == 'c10-cashbook-income' || lower == 'borrowing';
  }

  bool _isSubscriptionCategory(Category? cat, String type) {
    if (_isEditing || type != 'expense' || cat == null) return false;
    final lower = cat.name.trim().toLowerCase();
    return cat.id == 'c11-subscription-expense' || lower == 'subscription';
  }

  String _defaultPeriodForBill(BillWithDetails item) {
    final b = item.bill;
    final dueLocal = b.nextDueDate.toLocal();
    if (b.frequency == 'yearly') {
      final candidate = '${dueLocal.year}';
      if (!item.isPeriodPaid(candidate)) return candidate;
      final nowYear = DateTime.now().year;
      for (final y in [nowYear, nowYear + 1, nowYear - 1, nowYear + 2]) {
        if (!item.isPeriodPaid('$y')) return '$y';
      }
      return candidate;
    }
    final dueKey = DateFormatters.yearMonthKey(dueLocal.year, dueLocal.month);
    if (!item.isPeriodPaid(dueKey)) return dueKey;
    final now = DateTime.now();
    final nowKey = DateFormatters.yearMonthKey(now.year, now.month);
    if (!item.isPeriodPaid(nowKey)) return nowKey;
    for (var m = 1; m <= 12; m++) {
      final k = DateFormatters.yearMonthKey(now.year, m);
      if (!item.isPeriodPaid(k)) return k;
    }
    return dueKey;
  }

  Future<void> _pickCashbookDueDate() async {
    final initial =
        _cashbookDueDate ?? _timestamp.add(const Duration(days: 30));
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked != null && mounted) {
      setState(() => _cashbookDueDate = picked);
    }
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
    required List<BillWithDetails> bills,
  }) async {
    final accountId =
        _selectedAccountId ?? (accounts.isNotEmpty ? accounts.first.account.id : null);
    if (accountId == null) return;

    String? toAccountId;
    String? categoryId;
    Category? chosenCategory;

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
      if (categoryId != null) {
        for (final c in categories) {
          if (c.id == categoryId) {
            chosenCategory = c;
            break;
          }
        }
      }
    }

    final isCashbook = _isCashbookCategory(chosenCategory, _type);
    final isSubscription = _isSubscriptionCategory(chosenCategory, _type);
    final personName = _personController.text.trim();
    if (isCashbook && personName.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Enter the person name for Cashbook & Analytics.'),
        ),
      );
      return;
    }

    BillWithDetails? chosenBill;
    if (isSubscription &&
        _selectedBillId != null &&
        _selectedBillId != '__custom__') {
      for (final b in bills) {
        if (b.bill.id == _selectedBillId) {
          chosenBill = b;
          break;
        }
      }
    }

    final customSubName = _customSubController.text.trim();
    if (isSubscription && chosenBill == null && customSubName.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Select a subscription or enter a subscription name.',
          ),
        ),
      );
      return;
    }

    if (chosenBill != null) {
      final pKey = _selectedBillPeriodKey ?? _defaultPeriodForBill(chosenBill);
      if (chosenBill.isPeriodPaid(pKey)) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '"${chosenBill.bill.title}" is already marked paid for $pKey. Pick another month/year.',
            ),
          ),
        );
        return;
      }
    }

    setState(() => _saving = true);
    try {
      final dao = ref.read(financeDaoProvider);
      final note = _noteController.text.trim();

      if (isCashbook) {
        final now = DateTime.now().toUtc();
        final direction = _type == 'expense' ? 'lent' : 'borrowed';
        await dao.upsertCashbookEntry(
          CashbookEntriesCompanion(
            id: Value(UuidGenerator.v4()),
            personName: Value(personName),
            direction: Value(direction),
            principalMinor: Value(amountMinor),
            accountId: Value(accountId),
            entryDate: Value(_timestamp.toUtc()),
            dueDate: Value(_cashbookDueDate?.toUtc()),
            note: Value(note),
            createdAt: Value(now),
            updatedAt: Value(now),
            isDeleted: const Value(false),
          ),
          recordInAccount: true,
        );

        final notifications = ref.read(billNotificationServiceProvider);
        if (_cashbookDueDate != null) {
          final enabled = await notifications.areNotificationsEnabled();
          if (!enabled) {
            await notifications.requestNotificationPermission();
          }
        }
        await syncCashbookDueReminder(
          dao: dao,
          notifications: notifications,
          config: ref.read(currencyConfigProvider),
          personName: personName,
          direction: direction,
        );
      } else if (isSubscription && chosenBill != null) {
        final periodKey =
            _selectedBillPeriodKey ?? _defaultPeriodForBill(chosenBill);
        final nextDue = await dao.setBillPeriodPaid(
          item: chosenBill,
          periodKey: periodKey,
          isPaid: true,
          deductAsExpense: true,
          accountId: accountId,
          amountMinor: amountMinor,
        );
        if (nextDue != null) {
          await ref.read(billNotificationServiceProvider).scheduleBillReminder(
                chosenBill.bill.copyWith(nextDueDate: nextDue.toUtc()),
                ref.read(currencyConfigProvider),
              );
        }
      } else if (isSubscription) {
        final subCatId = await dao.ensureSubscriptionCategory();
        final fullNote = note.isNotEmpty
            ? 'Subscription: $customSubName • $note'
            : 'Subscription: $customSubName';
        await dao.upsertTransaction(
          TransactionsCompanion(
            id: Value(UuidGenerator.v4()),
            amountMinor: Value(amountMinor),
            type: const Value('expense'),
            accountId: Value(accountId),
            categoryId: Value(subCatId),
            timestamp: Value(_timestamp.toUtc()),
            note: Value(
              fullNote.length > 255 ? fullNote.substring(0, 255) : fullNote,
            ),
            createdAt: Value(DateTime.now().toUtc()),
            isDeleted: const Value(false),
          ),
        );
      } else {
        final id = widget.initial?.transaction.id ?? UuidGenerator.v4();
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
      }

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
    Category? effectiveCategory;
    for (final c in categories) {
      if (c.id == effectiveCategoryId) {
        effectiveCategory = c;
        break;
      }
    }
    final isCashbookSelected = _isCashbookCategory(effectiveCategory, _type);
    final isSubscriptionSelected =
        _isSubscriptionCategory(effectiveCategory, _type);
    final bills = ref.watch(billsProvider).valueOrNull ?? const <BillWithDetails>[];
    final cashbookEntries =
        ref.watch(cashbookEntriesProvider).valueOrNull ?? const [];
    final cashbookDirection = _type == 'expense' ? 'lent' : 'borrowed';
    final knownPeople = <String>[
      for (final e in cashbookEntries)
        if (e.entry.direction == cashbookDirection)
          e.entry.personName.trim(),
    ];
    final typedNorm = _personController.text.trim().toLowerCase();
    final matchesExisting = isCashbookSelected &&
        typedNorm.isNotEmpty &&
        knownPeople.any((p) => p.toLowerCase() == typedNorm);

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
                      onTap: () {
                        setState(() {
                          _selectedCategoryId = cat.id;
                          if (_isSubscriptionCategory(cat, _type) &&
                              _selectedBillId == null &&
                              bills.isNotEmpty) {
                            final firstBill = bills.first;
                            _selectedBillId = firstBill.bill.id;
                            _selectedBillPeriodKey =
                                _defaultPeriodForBill(firstBill);
                            if (_expression.trim().isEmpty) {
                              _expression =
                                  CurrencyFormatter.toMajorDecimalString(
                                firstBill.bill.amountMinor,
                                decimalPlaces: config.decimalPlaces,
                                decimalSeparator: config.decimalSeparator,
                              );
                            }
                            if (firstBill.bill.accountId != null &&
                                accounts.any((a) =>
                                    a.account.id == firstBill.bill.accountId)) {
                              _selectedAccountId = firstBill.bill.accountId;
                            }
                          }
                        });
                      },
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

            if (isCashbookSelected) ...[
              const SizedBox(height: 12),
              _CashbookInlineDetailsCard(
                isLending: _type == 'expense',
                matchesExisting: matchesExisting,
                personController: _personController,
                knownPeople: knownPeople,
                anchorDate: _timestamp,
                dueDate: _cashbookDueDate,
                onPickCustomDate: _pickCashbookDueDate,
                onDueDateChanged: (d) => setState(() => _cashbookDueDate = d),
                onPersonChanged: () => setState(() {}),
              ),
            ],

            if (isSubscriptionSelected) ...[
              const SizedBox(height: 12),
              _SubscriptionInlinePickerCard(
                bills: bills,
                selectedBillId: _selectedBillId ??
                    (bills.isNotEmpty ? bills.first.bill.id : '__custom__'),
                selectedPeriodKey: _selectedBillPeriodKey,
                customSubController: _customSubController,
                config: config,
                onSelectBill: (billItem) {
                  setState(() {
                    if (billItem == null) {
                      _selectedBillId = '__custom__';
                      _selectedBillPeriodKey = null;
                    } else {
                      _selectedBillId = billItem.bill.id;
                      _selectedBillPeriodKey = _defaultPeriodForBill(billItem);
                      _expression = CurrencyFormatter.toMajorDecimalString(
                        billItem.bill.amountMinor,
                        decimalPlaces: config.decimalPlaces,
                        decimalSeparator: config.decimalSeparator,
                      );
                      if (billItem.bill.accountId != null &&
                          accounts.any(
                              (a) => a.account.id == billItem.bill.accountId)) {
                        _selectedAccountId = billItem.bill.accountId;
                      }
                    }
                  });
                },
                onSelectPeriod: (key) =>
                    setState(() => _selectedBillPeriodKey = key),
                onCreateNewSubscription: () => showBillFormSheet(context),
                onCustomChanged: () => setState(() {}),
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
                      if (isSubscriptionSelected &&
                          _selectedBillId == null &&
                          bills.isNotEmpty) {
                        _selectedBillId = bills.first.bill.id;
                        _selectedBillPeriodKey ??=
                            _defaultPeriodForBill(bills.first);
                      }
                      _save(
                        amountMinor: evaluatedMinor,
                        accounts: accounts,
                        categories: categories,
                        bills: bills,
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

class _CashbookInlineDetailsCard extends StatelessWidget {
  final bool isLending;
  final bool matchesExisting;
  final TextEditingController personController;
  final List<String> knownPeople;
  final DateTime anchorDate;
  final DateTime? dueDate;
  final VoidCallback onPickCustomDate;
  final ValueChanged<DateTime?> onDueDateChanged;
  final VoidCallback onPersonChanged;

  const _CashbookInlineDetailsCard({
    required this.isLending,
    required this.matchesExisting,
    required this.personController,
    required this.knownPeople,
    required this.anchorDate,
    required this.dueDate,
    required this.onPickCustomDate,
    required this.onDueDateChanged,
    required this.onPersonChanged,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.finColors;
    final accent = isLending ? colors.brandPrimary : colors.semanticIncome;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: accent.withValues(alpha: 0.28)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(LucideIcons.bookOpen, size: 15, color: accent),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  isLending
                      ? 'Cashbook Details • Saves to Cashbook & Lending'
                      : 'Cashbook Details • Saves to Cashbook & Borrowing',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: accent,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          TextField(
            controller: personController,
            maxLength: 64,
            textCapitalization: TextCapitalization.words,
            onChanged: (_) => onPersonChanged(),
            decoration: InputDecoration(
              labelText: isLending
                  ? 'Person Name (Who owes you) *'
                  : 'Person Name (Who you owe) *',
              hintText: 'e.g. Rahul, Anita',
              counterText: '',
              isDense: true,
              prefixIcon: const Icon(LucideIcons.user, size: 17),
            ),
          ),
          if (knownPeople.isNotEmpty) ...[
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final name in knownPeople.take(8)) ...[
                    ActionChip(
                      label: Text(name),
                      visualDensity: VisualDensity.compact,
                      onPressed: () {
                        personController.text = name;
                        onPersonChanged();
                      },
                    ),
                    const SizedBox(width: 6),
                  ],
                ],
              ),
            ),
          ],
          if (matchesExisting) ...[
            const SizedBox(height: 6),
            Text(
              'Adds (+) directly to ${personController.text.trim()}\'s existing ${isLending ? 'Lent' : 'Borrowed'} Cashbook.',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: accent,
              ),
            ),
          ],
          const SizedBox(height: 10),
          CashbookDurationSelector(
            anchorDate: anchorDate,
            dueDate: dueDate,
            onPickCustomDate: onPickCustomDate,
            onChanged: onDueDateChanged,
          ),
        ],
      ),
    );
  }
}

class _SubscriptionInlinePickerCard extends StatelessWidget {
  static const _monthNames = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  final List<BillWithDetails> bills;
  final String selectedBillId;
  final String? selectedPeriodKey;
  final TextEditingController customSubController;
  final CurrencyConfig config;
  final ValueChanged<BillWithDetails?> onSelectBill;
  final ValueChanged<String> onSelectPeriod;
  final VoidCallback onCreateNewSubscription;
  final VoidCallback onCustomChanged;

  const _SubscriptionInlinePickerCard({
    required this.bills,
    required this.selectedBillId,
    required this.selectedPeriodKey,
    required this.customSubController,
    required this.config,
    required this.onSelectBill,
    required this.onSelectPeriod,
    required this.onCreateNewSubscription,
    required this.onCustomChanged,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.finColors;
    const accent = Color(0xFF8B5CF6);

    BillWithDetails? selectedBill;
    for (final b in bills) {
      if (b.bill.id == selectedBillId) {
        selectedBill = b;
        break;
      }
    }
    final isCustom = selectedBill == null || selectedBillId == '__custom__';
    final nowYear = DateTime.now().year;

    final effectivePeriod = selectedBill != null
        ? (selectedPeriodKey ??
            (selectedBill.bill.frequency == 'yearly'
                ? '${selectedBill.bill.nextDueDate.toLocal().year}'
                : DateFormatters.yearMonthKey(
                    selectedBill.bill.nextDueDate.toLocal().year,
                    selectedBill.bill.nextDueDate.toLocal().month,
                  )))
        : null;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: accent.withValues(alpha: 0.28)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(LucideIcons.repeat, size: 15, color: accent),
              const SizedBox(width: 6),
              const Expanded(
                child: Text(
                  'Choose Subscription to Pay',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: accent,
                  ),
                ),
              ),
              TextButton.icon(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                onPressed: onCreateNewSubscription,
                icon: const Icon(LucideIcons.plus, size: 14),
                label: const Text('New Bill'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 76,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (final item in bills) ...[
                  _SubBillOptionChip(
                    title: item.bill.title,
                    amountText: CurrencyFormatter.format(
                      item.bill.amountMinor,
                      config: config,
                    ),
                    iconKey: item.bill.iconKey,
                    baseColor: Color(item.bill.colorValue),
                    selected: selectedBill?.bill.id == item.bill.id,
                    onTap: () => onSelectBill(item),
                  ),
                  const SizedBox(width: 8),
                ],
                _SubBillOptionChip(
                  title: 'Other',
                  amountText: 'Custom name',
                  iconKey: 'sub_other',
                  baseColor: accent,
                  selected: isCustom,
                  onTap: () => onSelectBill(null),
                ),
              ],
            ),
          ),
          if (selectedBill != null) ...[
            const SizedBox(height: 10),
            Builder(
              builder: (_) {
                final displayYear =
                    int.tryParse((effectivePeriod ?? '').split('-').first) ??
                        nowYear;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      selectedBill!.bill.frequency == 'yearly'
                          ? 'Paying for Year'
                          : 'Paying for Month ($displayYear)',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: colors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          if (selectedBill.bill.frequency == 'yearly')
                            for (final yr in [
                              nowYear - 1,
                              nowYear,
                              nowYear + 1,
                              nowYear + 2,
                            ]) ...[
                              _PeriodOptionPill(
                                label: '$yr',
                                paid: selectedBill.isPeriodPaid('$yr'),
                                selected: effectivePeriod == '$yr',
                                onTap: () => onSelectPeriod('$yr'),
                              ),
                              const SizedBox(width: 6),
                            ]
                          else
                            for (var m = 1; m <= 12; m++) ...[
                              _PeriodOptionPill(
                                label: _monthNames[m - 1],
                                paid: selectedBill.isPeriodPaid(
                                  DateFormatters.yearMonthKey(displayYear, m),
                                ),
                                selected: effectivePeriod ==
                                    DateFormatters.yearMonthKey(displayYear, m),
                                onTap: () => onSelectPeriod(
                                  DateFormatters.yearMonthKey(displayYear, m),
                                ),
                              ),
                              const SizedBox(width: 6),
                            ],
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ] else ...[
            const SizedBox(height: 10),
            TextField(
              controller: customSubController,
              maxLength: 64,
              textCapitalization: TextCapitalization.words,
              onChanged: (_) => onCustomChanged(),
              decoration: const InputDecoration(
                labelText: 'Subscription Name *',
                hintText: 'e.g. Netflix, Spotify, Gym',
                counterText: '',
                isDense: true,
                prefixIcon: Icon(LucideIcons.receipt, size: 17),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SubBillOptionChip extends StatelessWidget {
  final String title;
  final String amountText;
  final String iconKey;
  final Color baseColor;
  final bool selected;
  final VoidCallback onTap;

  const _SubBillOptionChip({
    required this.title,
    required this.amountText,
    required this.iconKey,
    required this.baseColor,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.finColors;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 112,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: selected
              ? baseColor.withValues(alpha: 0.14)
              : colors.surfaceCard,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? baseColor : colors.strokeSubtle,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Row(
              children: [
                CategoryBadge(
                  iconKey: iconKey,
                  baseColor: baseColor,
                  size: 26,
                  iconSize: 13,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: colors.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              amountText,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTheme.tabularCurrency(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: selected ? baseColor : colors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PeriodOptionPill extends StatelessWidget {
  final String label;
  final bool paid;
  final bool selected;
  final VoidCallback onTap;

  const _PeriodOptionPill({
    required this.label,
    required this.paid,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.finColors;
    final activeColor = paid ? colors.semanticIncome : const Color(0xFF8B5CF6);
    return ChoiceChip(
      label: Text(paid ? '$label ✓' : label),
      selected: selected,
      onSelected: (_) => onTap(),
      visualDensity: VisualDensity.compact,
      selectedColor: activeColor.withValues(alpha: 0.16),
      labelStyle: TextStyle(
        fontSize: 11.5,
        fontWeight: selected || paid ? FontWeight.w700 : FontWeight.w500,
        color: selected || paid ? activeColor : colors.textPrimary,
      ),
    );
  }
}
