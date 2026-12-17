import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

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

/// Opens the Add / Edit Subscription & Bill Reminder modal sheet.
Future<void> showBillFormSheet(
  BuildContext context, {
  BillWithDetails? existing,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => BillFormSheet(existing: existing),
  );
}

class BillFormSheet extends ConsumerStatefulWidget {
  final BillWithDetails? existing;

  const BillFormSheet({super.key, this.existing});

  @override
  ConsumerState<BillFormSheet> createState() => _BillFormSheetState();
}

class _BillFormSheetState extends ConsumerState<BillFormSheet> {
  static const _reminderDayOptions = [
    (0, 'On due day'),
    (1, '1 day before'),
    (3, '3 days before'),
    (7, '1 week before'),
  ];

  late final TextEditingController _titleController;
  late final TextEditingController _amountController;
  late final TextEditingController _noteController;

  late String _frequency; // 'monthly' or 'yearly'
  late DateTime _lastPaidDate;
  late int _reminderDaysBefore;
  late TimeOfDay _reminderTime;
  String? _selectedCategoryId;
  String? _selectedAccountId;
  late String _selectedIconKey;
  late int _selectedColorValue;
  bool _isActive = true;
  bool _saving = false;

  bool get _isEditing => widget.existing != null;

  DateTime get _computedNextDueDate => BillDateHelper.nextDueFromLastPaid(
        _lastPaidDate,
        _frequency,
        hour: _reminderTime.hour,
        minute: _reminderTime.minute,
      );

  SubscriptionIconPreset? get _selectedPreset {
    for (final p in AppIconRegistry.subscriptionPresets) {
      if (p.iconKey == _selectedIconKey) return p;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    final b = widget.existing?.bill;
    final config = ref.read(currencyConfigProvider);

    _frequency = b?.frequency ?? 'monthly';
    _selectedIconKey = b?.iconKey ?? 'sub_netflix';
    _selectedColorValue = b?.colorValue ?? 0xFFE50914;
    final defaultTitle = _selectedPreset?.label ?? 'Netflix';

    _titleController = TextEditingController(text: b?.title ?? defaultTitle);
    _amountController = TextEditingController(
      text: b != null
          ? CurrencyFormatter.toMajorDecimalString(
              b.amountMinor,
              decimalPlaces: config.decimalPlaces,
              decimalSeparator: config.decimalSeparator,
            )
          : '',
    );
    _noteController = TextEditingController(text: b?.note ?? '');

    _lastPaidDate = b != null
        ? BillDateHelper.previousCycleDate(b.nextDueDate.toLocal(), _frequency)
        : DateTime.now();
    _reminderDaysBefore = b?.reminderDaysBefore ?? 1;
    _reminderTime = TimeOfDay(
      hour: b?.reminderHour ?? 9,
      minute: b?.reminderMinute ?? 0,
    );
    _selectedCategoryId = b?.categoryId;
    _selectedAccountId = b?.accountId;
    _isActive = b?.isActive ?? true;
  }

  @override
  void dispose() {
    _titleController.dispose();
    _amountController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _pickLastPaidDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _lastPaidDate,
      firstDate: DateTime(2015),
      lastDate: DateTime(2100),
    );
    if (picked != null && mounted) {
      setState(() => _lastPaidDate = picked);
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

  Future<void> _save({
    required CurrencyConfig config,
    required List<Category> categories,
    required List<AccountWithBalance> accounts,
  }) async {
    final title = _titleController.text.trim();
    if (title.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter a subscription or bill name.')),
      );
      return;
    }

    final amountMinor = MathEvaluator.tryEvaluateToMinorUnits(
      _amountController.text.trim(),
      decimalPlaces: config.decimalPlaces,
      decimalSeparator: config.decimalSeparator,
    );
    if (amountMinor == null || amountMinor <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter a valid amount greater than zero.')),
      );
      return;
    }

    setState(() => _saving = true);
    try {
      final dao = ref.read(financeDaoProvider);
      final notifier = ref.read(billNotificationServiceProvider);

      // Ask OS notification permission when creating/activating a reminder.
      var granted = true;
      if (_isActive) {
        final alreadyEnabled = await notifier.areNotificationsEnabled();
        if (!alreadyEnabled) {
          granted = await notifier.requestNotificationPermission();
        }
      }

      final catId = _selectedCategoryId ??
          (categories.isNotEmpty ? categories.first.id : null);
      final accId = _selectedAccountId ??
          (accounts.isNotEmpty ? accounts.first.account.id : null);

      final billId = widget.existing?.bill.id ?? UuidGenerator.v4();
      final now = DateTime.now().toUtc();
      final dueUtc = _computedNextDueDate.toUtc();

      final companion = BillsCompanion(
        id: Value(billId),
        title: Value(title.length > 64 ? title.substring(0, 64) : title),
        amountMinor: Value(amountMinor),
        frequency: Value(_frequency),
        nextDueDate: Value(dueUtc),
        reminderDaysBefore: Value(_reminderDaysBefore),
        reminderHour: Value(_reminderTime.hour),
        reminderMinute: Value(_reminderTime.minute),
        accountId: Value(accId),
        categoryId: Value(catId),
        iconKey: Value(_selectedIconKey),
        colorValue: Value(_selectedColorValue),
        isActive: Value(_isActive),
        note: Value(_noteController.text.trim()),
        createdAt: _isEditing
            ? Value(widget.existing!.bill.createdAt)
            : Value(now),
        isDeleted: const Value(false),
      );

      await dao.upsertBill(companion);

      final savedBill = Bill(
        id: billId,
        title: title.length > 64 ? title.substring(0, 64) : title,
        amountMinor: amountMinor,
        frequency: _frequency,
        nextDueDate: dueUtc,
        reminderDaysBefore: _reminderDaysBefore,
        reminderHour: _reminderTime.hour,
        reminderMinute: _reminderTime.minute,
        accountId: accId,
        categoryId: catId,
        iconKey: _selectedIconKey,
        colorValue: _selectedColorValue,
        isActive: _isActive,
        note: _noteController.text.trim(),
        createdAt: _isEditing ? widget.existing!.bill.createdAt : now,
        updatedAt: now,
        isDeleted: false,
      );

      DateTime? scheduledAt;
      if (_isActive) {
        scheduledAt = await notifier.scheduleBillReminder(savedBill, config);
      } else {
        await notifier.cancelBillReminder(billId);
      }

      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.of(context).pop();

      if (_isActive && !granted) {
        messenger.showSnackBar(
          const SnackBar(
            content: Text(
              'Bill saved. Enable notification permission to receive alerts.',
            ),
          ),
        );
      } else if (scheduledAt != null) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              'Reminder scheduled for ${DateFormatters.dateTimeChip(scheduledAt)}.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _deleteBill() async {
    final bill = widget.existing?.bill;
    if (bill == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete "${bill.title}"?'),
        content: const Text('This recurring reminder will be removed.'),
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
      await ref.read(financeDaoProvider).softDeleteBill(bill.id);
      await ref.read(billNotificationServiceProvider).cancelBillReminder(bill.id);
      if (mounted) Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.finColors;
    final config = ref.watch(currencyConfigProvider);
    final categories =
        ref.watch(categoriesByTypeProvider('expense')).valueOrNull ?? const [];
    final accounts =
        ref.watch(accountsWithBalancesProvider).valueOrNull ?? const [];

    final effectiveCategoryId =
        categories.any((c) => c.id == _selectedCategoryId)
            ? _selectedCategoryId
            : (categories.isNotEmpty ? categories.first.id : null);
    final effectiveAccountId =
        accounts.any((a) => a.account.id == _selectedAccountId)
            ? _selectedAccountId
            : (accounts.isNotEmpty ? accounts.first.account.id : null);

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
                    tooltip: 'Delete bill',
                    onPressed: _deleteBill,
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
              _isEditing ? 'Edit Bill / Subscription' : 'New Bill Reminder',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 14),

            // Monthly / Yearly Frequency Switch
            Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: colors.surfaceCardSubtle,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: colors.strokeSubtle),
              ),
              child: Row(
                children: [
                  for (final opt in [
                    ('monthly', 'Monthly Bill'),
                    ('yearly', 'Yearly Bill'),
                  ])
                    Expanded(
                      child: GestureDetector(
                        onTap: () => setState(() => _frequency = opt.$1),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 160),
                          padding: const EdgeInsets.symmetric(vertical: 9),
                          decoration: BoxDecoration(
                            color: _frequency == opt.$1
                                ? colors.surfaceCard
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(10),
                            border: _frequency == opt.$1
                                ? Border.all(
                                    color: colors.brandPrimary
                                        .withValues(alpha: 0.4),
                                  )
                                : null,
                          ),
                          child: Center(
                            child: Text(
                              opt.$2,
                              style: Theme.of(context)
                                  .textTheme
                                  .labelLarge
                                  ?.copyWith(
                                    color: _frequency == opt.$1
                                        ? colors.brandPrimary
                                        : colors.textSecondary,
                                  ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // Service / Bill Icon Presets (Icon Name sets title automatically,
            // except "Other" which lets the user enter any custom name).
            Text(
              'Choose Subscription / Bill Icon',
              style: Theme.of(context).textTheme.labelLarge,
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 82,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: AppIconRegistry.subscriptionPresets.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  final preset = AppIconRegistry.subscriptionPresets[index];
                  final isSelected = _selectedIconKey == preset.iconKey;
                  final presetColor = Color(preset.colorValue);
                  return GestureDetector(
                    onTap: () {
                      setState(() {
                        final wasCustom = _selectedIconKey == 'sub_other';
                        _selectedIconKey = preset.iconKey;
                        _selectedColorValue = preset.colorValue;
                        if (preset.iconKey == 'sub_other') {
                          if (!wasCustom &&
                              AppIconRegistry.subscriptionPresets.any(
                                (p) =>
                                    p.iconKey != 'sub_other' &&
                                    p.label == _titleController.text.trim(),
                              )) {
                            _titleController.clear();
                          }
                        } else {
                          _titleController.text = preset.label;
                        }
                      });
                    },
                    child: Container(
                      width: 72,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: isSelected
                            ? presetColor.withValues(alpha: 0.14)
                            : colors.surfaceCardSubtle,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: isSelected ? presetColor : colors.strokeSubtle,
                          width: isSelected ? 1.5 : 1,
                        ),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          CategoryBadge(
                            iconKey: preset.iconKey,
                            baseColor: presetColor,
                            size: 34,
                            iconSize: 17,
                          ),
                          const SizedBox(height: 5),
                          Text(
                            preset.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context)
                                .textTheme
                                .labelSmall
                                ?.copyWith(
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
            const SizedBox(height: 12),

            // Always editable name field: auto-filled from chosen icon preset,
            // cleared when picking "Other", and customizable anytime.
            TextField(
              controller: _titleController,
              maxLength: 64,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                labelText: _selectedIconKey == 'sub_other'
                    ? 'Custom Bill / Subscription Name'
                    : 'Subscription / Bill Name (editable)',
                hintText: _selectedIconKey == 'sub_other'
                    ? 'Enter name of your choice (e.g. Society Maintenance)'
                    : 'Auto-filled from icon; edit if needed',
                counterText: '',
                prefixIcon: Padding(
                  padding: const EdgeInsets.all(6),
                  child: CategoryBadge(
                    iconKey: _selectedIconKey,
                    baseColor: Color(_selectedColorValue),
                    size: 32,
                    iconSize: 16,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),

            TextField(
              controller: _amountController,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: 'Amount',
                prefixText: '${config.symbol} ',
                hintText: 'e.g. 499.00',
              ),
            ),
            const SizedBox(height: 12),

            // Last Paid Date (Date Paid Before) & Alert Time
            Row(
              children: [
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: _pickLastPaidDate,
                    child: InputDecorator(
                      decoration: const InputDecoration(
                        labelText: 'Date Paid Before',
                        prefixIcon: Icon(LucideIcons.calendar, size: 17),
                      ),
                      child: Text(
                        DateFormatters.shortDate(_lastPaidDate),
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: _pickReminderTime,
                    child: InputDecorator(
                      decoration: const InputDecoration(
                        labelText: 'Alert Time',
                        prefixIcon: Icon(LucideIcons.clock, size: 17),
                      ),
                      child: Text(
                        _reminderTime.format(context),
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),

            // Live Next Due & Repeating Schedule Preview
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: colors.brandPrimary.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: colors.brandPrimary.withValues(alpha: 0.25),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    LucideIcons.repeat,
                    size: 16,
                    color: colors.brandPrimary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Next due: ${DateFormatters.shortDate(_computedNextDueDate)} • '
                      'Repeats ${_frequency == 'yearly' ? 'every year' : 'every month'}',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // Remind Before Chips
            Text(
              'Notify Me',
              style: Theme.of(context).textTheme.labelLarge,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final opt in _reminderDayOptions)
                  ChoiceChip(
                    label: Text(opt.$2),
                    selected: _reminderDaysBefore == opt.$1,
                    onSelected: (sel) {
                      if (sel) setState(() => _reminderDaysBefore = opt.$1);
                    },
                  ),
              ],
            ),
            const SizedBox(height: 14),

            // Category & Account Dropdowns
            if (categories.isNotEmpty) ...[
              DropdownButtonFormField<String>(
                initialValue: effectiveCategoryId,
                decoration: const InputDecoration(labelText: 'Category'),
                items: [
                  for (final cat in categories)
                    DropdownMenuItem(
                      value: cat.id,
                      child: Row(
                        children: [
                          CategoryBadge(
                            iconKey: cat.iconKey,
                            baseColor: Color(cat.colorValue),
                            size: 24,
                            iconSize: 12,
                          ),
                          const SizedBox(width: 8),
                          Text(cat.name),
                        ],
                      ),
                    ),
                ],
                onChanged: (v) => setState(() => _selectedCategoryId = v),
              ),
              const SizedBox(height: 12),
            ],

            if (accounts.isNotEmpty) ...[
              DropdownButtonFormField<String>(
                initialValue: effectiveAccountId,
                decoration: const InputDecoration(
                  labelText: 'Default Payment Account',
                ),
                items: [
                  for (final acc in accounts)
                    DropdownMenuItem(
                      value: acc.account.id,
                      child: Text(acc.account.name),
                    ),
                ],
                onChanged: (v) => setState(() => _selectedAccountId = v),
              ),
              const SizedBox(height: 12),
            ],

            TextField(
              controller: _noteController,
              maxLength: 255,
              decoration: const InputDecoration(
                labelText: 'Note (optional)',
                counterText: '',
              ),
            ),
            const SizedBox(height: 8),

            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              title: const Text('Reminder Active'),
              subtitle: const Text('Send notification before due date'),
              value: _isActive,
              onChanged: (v) => setState(() => _isActive = v),
            ),
            const SizedBox(height: 12),

            FilledButton.icon(
              onPressed: _saving
                  ? null
                  : () => _save(
                        config: config,
                        categories: categories,
                        accounts: accounts,
                      ),
              icon: const Icon(LucideIcons.bellRing, size: 18),
              label: Text(
                _isEditing ? 'Update Reminder' : 'Save & Schedule Reminder',
              ),
            ),
          ],
        ),
      ),
    );
  }
}
