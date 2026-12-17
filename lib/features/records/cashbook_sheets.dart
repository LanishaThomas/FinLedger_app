import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/bill_notification_service.dart';
import '../../core/utils/currency_formatter.dart';
import '../../core/utils/date_formatters.dart';
import '../../core/utils/math_evaluator.dart';
import '../../core/utils/uuid_generator.dart';
import '../../data/local/database.dart';
import '../../data/local/finance_dao.dart';
import '../../data/repository/ledger_providers.dart';

/// Opens the modal bottom sheet to create or edit a Cashbook lending/borrowing
/// record.
Future<void> showCashbookEntryFormSheet(
  BuildContext context, {
  CashbookEntryWithInstallments? existing,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _CashbookEntryFormSheet(existing: existing),
  );
}

/// Opens the modal bottom sheet to record a partial/full installment repayment
/// (subtracted from principal) or add more principal to an existing entry.
Future<void> showCashbookInstallmentSheet(
  BuildContext context, {
  required CashbookEntryWithInstallments item,
  String initialKind = 'repayment',
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _CashbookInstallmentSheet(
      item: item,
      initialKind: initialKind,
    ),
  );
}

class _CashbookEntryFormSheet extends ConsumerStatefulWidget {
  final CashbookEntryWithInstallments? existing;

  const _CashbookEntryFormSheet({this.existing});

  @override
  ConsumerState<_CashbookEntryFormSheet> createState() =>
      _CashbookEntryFormSheetState();
}

class _CashbookEntryFormSheetState
    extends ConsumerState<_CashbookEntryFormSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _personController;
  late final TextEditingController _amountController;
  late final TextEditingController _noteController;

  late String _direction;
  late DateTime _entryDate;
  DateTime? _dueDate;
  bool _recordInAccount = true;
  String? _selectedAccountId;
  bool _saving = false;

  bool get _isEditing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final e = widget.existing?.entry;
    _direction = e?.direction ?? 'lent';
    _entryDate = e?.entryDate.toLocal() ?? DateTime.now();
    _dueDate = e?.dueDate?.toLocal();
    _selectedAccountId = e?.accountId;

    final config = ref.read(currencyConfigProvider);
    _personController = TextEditingController(text: e?.personName ?? '');
    _amountController = TextEditingController(
      text: e != null
          ? CurrencyFormatter.toMajorDecimalString(
              e.principalMinor,
              decimalPlaces: config.decimalPlaces,
              decimalSeparator: config.decimalSeparator,
            )
          : '',
    );
    _noteController = TextEditingController(text: e?.note ?? '');
  }

  @override
  void dispose() {
    _personController.dispose();
    _amountController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _pickEntryDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _entryDate,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked != null && mounted) {
      setState(() {
        _entryDate = DateTime(
          picked.year,
          picked.month,
          picked.day,
          _entryDate.hour,
          _entryDate.minute,
        );
      });
    }
  }

  Future<void> _pickDueDate() async {
    final initial = _dueDate ?? _entryDate.add(const Duration(days: 30));
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked != null && mounted) {
      setState(() => _dueDate = picked);
    }
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false) || _saving) return;

    final config = ref.read(currencyConfigProvider);
    final parsedMinor = MathEvaluator.tryEvaluateToMinorUnits(
      _amountController.text.trim(),
      decimalPlaces: config.decimalPlaces,
      decimalSeparator: config.decimalSeparator,
    );

    if (parsedMinor == null || parsedMinor <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter a valid positive amount.')),
      );
      return;
    }

    if (_recordInAccount && _selectedAccountId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Select an account to update balance.')),
      );
      return;
    }

    setState(() => _saving = true);
    try {
      final dao = ref.read(financeDaoProvider);
      final now = DateTime.now().toUtc();
      final existing = widget.existing?.entry;
      final id = existing?.id ?? UuidGenerator.v4();

      await dao.upsertCashbookEntry(
        CashbookEntriesCompanion(
          id: Value(id),
          personName: Value(_personController.text.trim()),
          direction: Value(_direction),
          principalMinor: Value(parsedMinor),
          accountId: Value(_recordInAccount ? _selectedAccountId : null),
          entryDate: Value(_entryDate.toUtc()),
          dueDate: Value(_dueDate?.toUtc()),
          note: Value(_noteController.text.trim()),
          createdAt: Value(existing?.createdAt ?? now),
          updatedAt: Value(now),
          isDeleted: const Value(false),
        ),
        recordInAccount: !_isEditing && _recordInAccount,
        isEdit: _isEditing,
      );

      final notifications = ref.read(billNotificationServiceProvider);
      if (_dueDate != null) {
        final enabled = await notifications.areNotificationsEnabled();
        if (!enabled) {
          await notifications.requestNotificationPermission();
        }
      }
      await syncCashbookDueReminder(
        dao: dao,
        notifications: notifications,
        config: config,
        personName: _personController.text.trim(),
        direction: _direction,
      );

      if (mounted) Navigator.of(context).pop();
    } on StateError catch (err) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(err.message)),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.finColors;
    final config = ref.watch(currencyConfigProvider);
    final accounts =
        ref.watch(accountsWithBalancesProvider).valueOrNull ?? const [];
    final allCashbook =
        ref.watch(cashbookEntriesProvider).valueOrNull ?? const [];

    final sameDirectionPeople = <String>[
      for (final item in allCashbook)
        if (item.entry.direction == _direction) item.entry.personName.trim(),
    ];
    final typedNorm = _personController.text.trim().toLowerCase();
    final matchesExistingInDir = !_isEditing &&
        typedNorm.isNotEmpty &&
        sameDirectionPeople.any((p) => p.toLowerCase() == typedNorm);

    if (_recordInAccount && _selectedAccountId == null && accounts.isNotEmpty) {
      _selectedAccountId = accounts.first.account.id;
    }

    final isLent = _direction == 'lent';
    final accentColor =
        isLent ? colors.semanticIncome : colors.semanticExpense;

    return _SheetContainer(
      child: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _SheetHeader(
                title: _isEditing ? 'Edit Cashbook Entry' : 'New Cashbook Entry',
                onClose: () => Navigator.of(context).pop(),
              ),
              const SizedBox(height: 16),

              // Lent vs Borrowed segmented switch
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(
                    value: 'lent',
                    icon: Icon(LucideIcons.arrowUpRight, size: 16),
                    label: Text('I Lent Money'),
                  ),
                  ButtonSegment(
                    value: 'borrowed',
                    icon: Icon(LucideIcons.arrowDownLeft, size: 16),
                    label: Text('I Borrowed'),
                  ),
                ],
                selected: {_direction},
                onSelectionChanged: (s) {
                  setState(() => _direction = s.first);
                },
              ),
              const SizedBox(height: 16),

              TextFormField(
                controller: _personController,
                maxLength: 64,
                textCapitalization: TextCapitalization.words,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: isLent ? 'Person (Who owes you)' : 'Person (Who you owe)',
                  hintText: 'e.g. Rahul, Roommate, Landlord',
                  prefixIcon: const Icon(LucideIcons.user, size: 18),
                ),
                validator: (v) {
                  if (v == null || v.trim().isEmpty) {
                    return 'Enter the person name.';
                  }
                  return null;
                },
              ),
              if (!_isEditing && sameDirectionPeople.isNotEmpty) ...[
                const SizedBox(height: 6),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final name in sameDirectionPeople.take(8)) ...[
                        ActionChip(
                          label: Text(name),
                          visualDensity: VisualDensity.compact,
                          onPressed: () {
                            _personController.text = name;
                            setState(() {});
                          },
                        ),
                        const SizedBox(width: 6),
                      ],
                    ],
                  ),
                ),
              ],
              if (matchesExistingInDir) ...[
                const SizedBox(height: 6),
                Text(
                  'Adds (+) directly to ${_personController.text.trim()}\'s existing ${isLent ? 'Lent' : 'Borrowed'} Cashbook.',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: colors.brandPrimary,
                  ),
                ),
              ],
              const SizedBox(height: 10),

              TextFormField(
                controller: _amountController,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                style: AppTheme.tabularCurrency(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: accentColor,
                ),
                decoration: InputDecoration(
                  labelText: _isEditing
                      ? 'Initial Principal Amount (${config.code})'
                      : 'Principal Amount (${config.code})',
                  hintText: 'e.g. 5000 or 2500+1500',
                  prefixText: '${config.symbol} ',
                  prefixIcon: const Icon(LucideIcons.handCoins, size: 18),
                ),
                validator: (v) {
                  final parsed = MathEvaluator.tryEvaluateToMinorUnits(
                    (v ?? '').trim(),
                    decimalPlaces: config.decimalPlaces,
                    decimalSeparator: config.decimalSeparator,
                  );
                  if (parsed == null || parsed <= 0) {
                    return 'Enter a valid amount greater than 0.';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 14),

              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _pickEntryDate,
                      icon: const Icon(LucideIcons.calendar, size: 16),
                      label: Text('Date: ${DateFormatters.shortDate(_entryDate)}'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),

              CashbookDurationSelector(
                anchorDate: _entryDate,
                dueDate: _dueDate,
                onPickCustomDate: _pickDueDate,
                onChanged: (d) => setState(() => _dueDate = d),
              ),
              const SizedBox(height: 12),

              TextFormField(
                controller: _noteController,
                maxLength: 200,
                decoration: const InputDecoration(
                  labelText: 'Note (Optional)',
                  hintText: 'Reason or agreement details',
                  prefixIcon: Icon(LucideIcons.stickyNote, size: 18),
                ),
              ),

              if (!_isEditing && accounts.isNotEmpty) ...[
                const SizedBox(height: 4),
                _AccountSyncSelector(
                  enabled: _recordInAccount,
                  onToggle: (val) {
                    setState(() {
                      _recordInAccount = val;
                      if (val && _selectedAccountId == null) {
                        _selectedAccountId = accounts.first.account.id;
                      }
                    });
                  },
                  subtitle: isLent
                      ? 'Deduct principal from selected account now'
                      : 'Add borrowed amount into selected account now',
                  accounts: accounts,
                  selectedAccountId: _selectedAccountId,
                  onAccountChanged: (id) =>
                      setState(() => _selectedAccountId = id),
                  config: config,
                ),
              ],

              const SizedBox(height: 18),
              FilledButton.icon(
                onPressed: _saving ? null : _save,
                icon: _saving
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(LucideIcons.check, size: 18),
                label: Text(_isEditing ? 'Save Changes' : 'Save Cashbook Entry'),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  backgroundColor: colors.brandPrimary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CashbookInstallmentSheet extends ConsumerStatefulWidget {
  final CashbookEntryWithInstallments item;
  final String initialKind;

  const _CashbookInstallmentSheet({
    required this.item,
    required this.initialKind,
  });

  @override
  ConsumerState<_CashbookInstallmentSheet> createState() =>
      _CashbookInstallmentSheetState();
}

class _CashbookInstallmentSheetState
    extends ConsumerState<_CashbookInstallmentSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _amountController;
  late final TextEditingController _noteController;

  late String _kind;
  DateTime _timestamp = DateTime.now();
  bool _recordInAccount = true;
  String? _selectedAccountId;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _kind = widget.initialKind;
    _selectedAccountId = widget.item.entry.accountId;
    _amountController = TextEditingController();
    _noteController = TextEditingController();
  }

  @override
  void dispose() {
    _amountController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  void _prefillAmount(int minor, CurrencyConfig config) {
    final safeMinor = minor <= 0 ? 0 : minor;
    _amountController.text = CurrencyFormatter.toMajorDecimalString(
      safeMinor,
      decimalPlaces: config.decimalPlaces,
      decimalSeparator: config.decimalSeparator,
    );
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _timestamp,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked != null && mounted) {
      setState(() {
        _timestamp = DateTime(
          picked.year,
          picked.month,
          picked.day,
          _timestamp.hour,
          _timestamp.minute,
        );
      });
    }
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false) || _saving) return;

    final config = ref.read(currencyConfigProvider);
    final parsedMinor = MathEvaluator.tryEvaluateToMinorUnits(
      _amountController.text.trim(),
      decimalPlaces: config.decimalPlaces,
      decimalSeparator: config.decimalSeparator,
    );

    if (parsedMinor == null || parsedMinor <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter a valid positive amount.')),
      );
      return;
    }

    if (_recordInAccount && _selectedAccountId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Select an account to update balance.')),
      );
      return;
    }

    setState(() => _saving = true);
    try {
      final dao = ref.read(financeDaoProvider);
      await dao.recordCashbookInstallment(
        entry: widget.item.entry,
        amountMinor: parsedMinor,
        kind: _kind,
        accountId: _recordInAccount ? _selectedAccountId : null,
        note: _noteController.text.trim(),
        recordInAccount: _recordInAccount,
        timestamp: _timestamp.toUtc(),
      );

      await syncCashbookDueReminder(
        dao: dao,
        notifications: ref.read(billNotificationServiceProvider),
        config: config,
        personName: widget.item.entry.personName,
        direction: widget.item.entry.direction,
      );

      if (mounted) Navigator.of(context).pop();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.finColors;
    final config = ref.watch(currencyConfigProvider);
    final accounts =
        ref.watch(accountsWithBalancesProvider).valueOrNull ?? const [];
    final entry = widget.item.entry;
    final remaining = widget.item.remainingMinor;
    final isLent = entry.direction == 'lent';
    final isRepayment = _kind == 'repayment';

    if (_recordInAccount && _selectedAccountId == null && accounts.isNotEmpty) {
      _selectedAccountId = accounts.first.account.id;
    }

    final parsedInput = MathEvaluator.tryEvaluateToMinorUnits(
      _amountController.text.trim(),
      decimalPlaces: config.decimalPlaces,
      decimalSeparator: config.decimalSeparator,
    );
    final projectedRemaining = isRepayment
        ? (remaining - (parsedInput ?? 0)).clamp(0, 1 << 62)
        : (remaining + (parsedInput ?? 0));

    return _SheetContainer(
      child: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _SheetHeader(
                title: '${entry.personName} • Cashbook Update',
                onClose: () => Navigator.of(context).pop(),
              ),
              const SizedBox(height: 12),

              // Remaining balance callout
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: colors.surfaceCardSubtle,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: colors.strokeSubtle),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isLent ? 'Currently Owed to You' : 'Currently You Owe',
                          style: TextStyle(
                            fontSize: 12,
                            color: colors.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          CurrencyFormatter.format(remaining, config: config),
                          style: AppTheme.tabularCurrency(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: colors.textPrimary,
                          ),
                        ),
                      ],
                    ),
                    if (parsedInput != null && parsedInput > 0)
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            'After Update',
                            style: TextStyle(
                              fontSize: 12,
                              color: colors.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            CurrencyFormatter.format(
                              projectedRemaining,
                              config: config,
                            ),
                            style: AppTheme.tabularCurrency(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              color: projectedRemaining == 0
                                  ? colors.semanticIncome
                                  : colors.brandPrimary,
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // Kind selector: Subtract Installment vs Add Principal
              SegmentedButton<String>(
                segments: [
                  ButtonSegment(
                    value: 'repayment',
                    icon: const Icon(LucideIcons.minusCircle, size: 16),
                    label: Text(isLent ? 'Got Paid Back (-)' : 'Paid Back (-)'),
                  ),
                  const ButtonSegment(
                    value: 'principal_add',
                    icon: Icon(LucideIcons.plusCircle, size: 16),
                    label: Text('Add More (+)'),
                  ),
                ],
                selected: {_kind},
                onSelectionChanged: (s) => setState(() => _kind = s.first),
              ),
              const SizedBox(height: 14),

              TextFormField(
                controller: _amountController,
                onChanged: (_) => setState(() {}),
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                style: AppTheme.tabularCurrency(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  color: isRepayment
                      ? colors.semanticIncome
                      : colors.brandPrimary,
                ),
                decoration: InputDecoration(
                  labelText: isRepayment
                      ? 'Installment Amount (${config.code})'
                      : 'Additional Principal (${config.code})',
                  hintText: 'Enter any partial amount or e.g. 500+250',
                  prefixText: '${config.symbol} ',
                ),
                validator: (v) {
                  final parsed = MathEvaluator.tryEvaluateToMinorUnits(
                    (v ?? '').trim(),
                    decimalPlaces: config.decimalPlaces,
                    decimalSeparator: config.decimalSeparator,
                  );
                  if (parsed == null || parsed <= 0) {
                    return 'Enter a valid amount greater than 0.';
                  }
                  return null;
                },
              ),

              if (isRepayment && remaining > 0) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    ActionChip(
                      label: Text(
                        'Full (${CurrencyFormatter.format(remaining, config: config)})',
                      ),
                      onPressed: () => setState(
                        () => _prefillAmount(remaining, config),
                      ),
                    ),
                    if (remaining >= 200)
                      ActionChip(
                        label: Text(
                          '50% (${CurrencyFormatter.format(remaining ~/ 2, config: config)})',
                        ),
                        onPressed: () => setState(
                          () => _prefillAmount(remaining ~/ 2, config),
                        ),
                      ),
                    if (remaining >= 400)
                      ActionChip(
                        label: Text(
                          '25% (${CurrencyFormatter.format(remaining ~/ 4, config: config)})',
                        ),
                        onPressed: () => setState(
                          () => _prefillAmount(remaining ~/ 4, config),
                        ),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 12),

              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _pickDate,
                      icon: const Icon(LucideIcons.calendar, size: 16),
                      label: Text('Date: ${DateFormatters.shortDate(_timestamp)}'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),

              TextFormField(
                controller: _noteController,
                maxLength: 160,
                decoration: const InputDecoration(
                  labelText: 'Installment Note (Optional)',
                  hintText: 'e.g. UPI partial payment, Cash',
                  prefixIcon: Icon(LucideIcons.stickyNote, size: 18),
                ),
              ),

              if (accounts.isNotEmpty) ...[
                const SizedBox(height: 4),
                _AccountSyncSelector(
                  enabled: _recordInAccount,
                  onToggle: (val) {
                    setState(() {
                      _recordInAccount = val;
                      if (val && _selectedAccountId == null) {
                        _selectedAccountId = accounts.first.account.id;
                      }
                    });
                  },
                  subtitle: _accountToggleSubtitle(isLent, isRepayment),
                  accounts: accounts,
                  selectedAccountId: _selectedAccountId,
                  onAccountChanged: (id) =>
                      setState(() => _selectedAccountId = id),
                  config: config,
                ),
              ],

              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: _saving ? null : _save,
                icon: _saving
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(LucideIcons.check, size: 18),
                label: Text(
                  isRepayment ? 'Subtract Installment' : 'Add to Principal',
                ),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  backgroundColor: colors.brandPrimary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _accountToggleSubtitle(bool isLent, bool isRepayment) {
    if (isRepayment) {
      return isLent
          ? 'Credit repayment into selected account'
          : 'Deduct repayment from selected account';
    }
    return isLent
        ? 'Deduct extra lent amount from selected account'
        : 'Add extra borrowed amount into selected account';
  }
}

class _SheetContainer extends StatelessWidget {
  final Widget child;
  const _SheetContainer({required this.child});

  @override
  Widget build(BuildContext context) {
    final colors = context.finColors;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return Container(
      decoration: BoxDecoration(
        color: colors.surfaceCard,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: EdgeInsets.fromLTRB(20, 16, 20, 20 + bottomInset),
      child: child,
    );
  }
}

class _SheetHeader extends StatelessWidget {
  final String title;
  final VoidCallback onClose;

  const _SheetHeader({required this.title, required this.onClose});

  @override
  Widget build(BuildContext context) {
    final colors = context.finColors;
    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: colors.textPrimary,
            ),
          ),
        ),
        IconButton(
          onPressed: onClose,
          icon: Icon(LucideIcons.x, color: colors.textSecondary, size: 20),
        ),
      ],
    );
  }
}

class _AccountSyncSelector extends StatelessWidget {
  final bool enabled;
  final ValueChanged<bool> onToggle;
  final String subtitle;
  final List<AccountWithBalance> accounts;
  final String? selectedAccountId;
  final ValueChanged<String?> onAccountChanged;
  final CurrencyConfig config;

  const _AccountSyncSelector({
    required this.enabled,
    required this.onToggle,
    required this.subtitle,
    required this.accounts,
    required this.selectedAccountId,
    required this.onAccountChanged,
    required this.config,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.finColors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: colors.surfaceCardSubtle,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.strokeSubtle),
      ),
      child: Column(
        children: [
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: Text(
              'Also update Account Balance',
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: colors.textPrimary,
              ),
            ),
            subtitle: Text(
              subtitle,
              style: TextStyle(fontSize: 11.5, color: colors.textSecondary),
            ),
            value: enabled,
            onChanged: onToggle,
          ),
          if (enabled) ...[
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              initialValue: selectedAccountId,
              decoration: const InputDecoration(
                labelText: 'Select Account',
                isDense: true,
              ),
              items: [
                for (final acc in accounts)
                  DropdownMenuItem(
                    value: acc.account.id,
                    child: Text(
                      '${acc.account.name} (${CurrencyFormatter.format(acc.currentBalanceMinor, config: config)})',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: onAccountChanged,
            ),
            const SizedBox(height: 4),
          ],
        ],
      ),
    );
  }
}

/// Schedules or cancels the OS due-date reminder for the unique
/// `(personName, direction)` Cashbook ledger.
Future<void> syncCashbookDueReminder({
  required FinanceDao dao,
  required BillNotificationService notifications,
  required CurrencyConfig config,
  required String personName,
  required String direction,
}) async {
  final all = await dao.watchCashbookEntries().first;
  final norm = personName.trim().toLowerCase();
  for (final item in all) {
    if (item.entry.direction == direction &&
        item.entry.personName.trim().toLowerCase() == norm) {
      if (item.entry.dueDate != null && !item.isSettled) {
        await notifications.scheduleCashbookDueReminder(
          entry: item.entry,
          remainingMinor: item.remainingMinor,
          config: config,
        );
      } else {
        await notifications.cancelCashbookDueReminder(item.entry.id);
      }
      return;
    }
  }
}

/// Shared duration / due-date quick selector for Cashbook lending & borrowing
/// used in both [CashbookEntryFormSheet] and Home `+` [TransactionModalSheet].
class CashbookDurationSelector extends StatelessWidget {
  final DateTime anchorDate;
  final DateTime? dueDate;
  final VoidCallback onPickCustomDate;
  final ValueChanged<DateTime?> onChanged;

  const CashbookDurationSelector({
    super.key,
    required this.anchorDate,
    required this.dueDate,
    required this.onPickCustomDate,
    required this.onChanged,
  });

  static DateTime _addMonths(DateTime base, int months) {
    final targetMonth = base.month + months;
    final year = base.year + (targetMonth - 1) ~/ 12;
    final month = ((targetMonth - 1) % 12) + 1;
    final lastDay = DateTime(year, month + 1, 0).day;
    final day = base.day > lastDay ? lastDay : base.day;
    return DateTime(year, month, day);
  }

  static bool _sameDay(DateTime? a, DateTime b) {
    if (a == null) return false;
    return a.year == b.year && a.month == b.month && a.day == b.day;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.finColors;
    final d7 = anchorDate.add(const Duration(days: 7));
    final d15 = anchorDate.add(const Duration(days: 15));
    final m1 = _addMonths(anchorDate, 1);
    final m3 = _addMonths(anchorDate, 3);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(LucideIcons.clock, size: 14, color: colors.textSecondary),
            const SizedBox(width: 6),
            Text(
              dueDate == null
                  ? 'Duration / Due Date (Optional)'
                  : 'Due: ${DateFormatters.shortDate(dueDate!)}',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: dueDate == null ? colors.textSecondary : colors.brandPrimary,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _DurationChip(
                label: 'No limit',
                selected: dueDate == null,
                onTap: () => onChanged(null),
              ),
              const SizedBox(width: 6),
              _DurationChip(
                label: '7d',
                selected: _sameDay(dueDate, d7),
                onTap: () => onChanged(d7),
              ),
              const SizedBox(width: 6),
              _DurationChip(
                label: '15d',
                selected: _sameDay(dueDate, d15),
                onTap: () => onChanged(d15),
              ),
              const SizedBox(width: 6),
              _DurationChip(
                label: '1m',
                selected: _sameDay(dueDate, m1),
                onTap: () => onChanged(m1),
              ),
              const SizedBox(width: 6),
              _DurationChip(
                label: '3m',
                selected: _sameDay(dueDate, m3),
                onTap: () => onChanged(m3),
              ),
              const SizedBox(width: 6),
              ActionChip(
                avatar: const Icon(LucideIcons.calendarDays, size: 14),
                label: const Text('Custom'),
                onPressed: onPickCustomDate,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _DurationChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _DurationChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.finColors;
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onTap(),
      visualDensity: VisualDensity.compact,
      selectedColor: colors.brandPrimary.withValues(alpha: 0.14),
      labelStyle: TextStyle(
        fontSize: 12,
        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
        color: selected ? colors.brandPrimary : colors.textPrimary,
      ),
    );
  }
}
