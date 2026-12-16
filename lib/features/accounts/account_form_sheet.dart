import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/presentation/widgets/category_badge.dart';
import '../../core/theme/app_icon_registry.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/currency_formatter.dart';
import '../../core/utils/math_evaluator.dart';
import '../../core/utils/uuid_generator.dart';
import '../../data/local/database.dart';
import '../../data/repository/ledger_providers.dart';

/// Opens the Add / Edit Account modal sheet (`FR-03`).
Future<void> showAccountFormSheet(
  BuildContext context, {
  Account? existing,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => AccountFormSheet(existing: existing),
  );
}

class AccountFormSheet extends ConsumerStatefulWidget {
  final Account? existing;

  const AccountFormSheet({super.key, this.existing});

  @override
  ConsumerState<AccountFormSheet> createState() => _AccountFormSheetState();
}

class _AccountFormSheetState extends ConsumerState<AccountFormSheet> {
  static const _archetypes = [
    (key: 'bank', label: 'Bank Account', icon: 'account_bank'),
    (key: 'cash', label: 'Cash', icon: 'account_cash'),
    (key: 'card', label: 'Credit Card', icon: 'account_card'),
    (key: 'wallet', label: 'Digital Wallet', icon: 'account_wallet'),
    (key: 'savings', label: 'Savings', icon: 'account_savings'),
  ];

  static const _palette = [
    0xFF4F46E5,
    0xFF0EA5E9,
    0xFF10B981,
    0xFFF59E0B,
    0xFFF43F5E,
    0xFF8B5CF6,
    0xFF14B8A6,
    0xFF64748B,
  ];

  late final TextEditingController _nameController;
  late final TextEditingController _initialBalanceController;
  late String _type;
  late String _iconKey;
  late int _colorValue;
  late bool _excludeFromNetWorth;
  bool _saving = false;

  bool get _isEditing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    final config = ref.read(currencyConfigProvider);
    _nameController = TextEditingController(text: existing?.name ?? '');
    _initialBalanceController = TextEditingController(
      text: existing != null
          ? CurrencyFormatter.toMajorDecimalString(
              existing.initialBalanceMinor,
              decimalPlaces: config.decimalPlaces,
              decimalSeparator: config.decimalSeparator,
            )
          : '0.00',
    );
    _type = existing?.type ?? 'bank';
    _iconKey = existing?.iconKey ?? 'account_bank';
    _colorValue = existing?.colorValue ?? 0xFF4F46E5;
    _excludeFromNetWorth = existing?.isExcludedFromNetWorth ?? false;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _initialBalanceController.dispose();
    super.dispose();
  }

  Future<void> _save(CurrencyConfig config) async {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter an account name.')),
      );
      return;
    }

    final initialMinor = MathEvaluator.tryEvaluateToMinorUnits(
      _initialBalanceController.text.trim(),
      decimalPlaces: config.decimalPlaces,
      decimalSeparator: config.decimalSeparator,
    );

    if (initialMinor == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter a valid initial balance.')),
      );
      return;
    }

    setState(() => _saving = true);
    try {
      final dao = ref.read(financeDaoProvider);
      await dao.upsertAccount(
        AccountsCompanion(
          id: Value(widget.existing?.id ?? UuidGenerator.v4()),
          name: Value(name.length > 64 ? name.substring(0, 64) : name),
          type: Value(_type),
          currencyCode: Value(config.code),
          initialBalanceMinor: Value(initialMinor),
          iconKey: Value(_iconKey),
          colorValue: Value(_colorValue),
          isExcludedFromNetWorth: Value(_excludeFromNetWorth),
          isArchived: Value(widget.existing?.isArchived ?? false),
          createdAt: widget.existing != null
              ? Value(widget.existing!.createdAt)
              : Value(DateTime.now().toUtc()),
          isDeleted: const Value(false),
        ),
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

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: colors.strokeSubtle,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                CategoryBadge(
                  iconKey: _iconKey,
                  baseColor: Color(_colorValue),
                  size: 46,
                  iconSize: 22,
                ),
                const SizedBox(width: 12),
                Text(
                  _isEditing ? 'Edit Account' : 'New Account',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ],
            ),
            const SizedBox(height: 16),

            TextField(
              controller: _nameController,
              maxLength: 64,
              decoration: const InputDecoration(
                labelText: 'Account Name',
                hintText: 'e.g. Chase Checking, Wallet',
                counterText: '',
              ),
            ),
            const SizedBox(height: 12),

            TextField(
              controller: _initialBalanceController,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
                signed: true,
              ),
              decoration: InputDecoration(
                labelText: 'Initial Balance',
                prefixText: '${config.symbol} ',
              ),
            ),
            const SizedBox(height: 16),

            Text(
              'Account Archetype',
              style: Theme.of(context).textTheme.labelLarge,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final item in _archetypes)
                  ChoiceChip(
                    selected: _type == item.key,
                    label: Text(item.label),
                    onSelected: (selected) {
                      if (!selected) return;
                      setState(() {
                        _type = item.key;
                        if (!_isEditing) {
                          _iconKey = item.icon;
                        }
                      });
                    },
                  ),
              ],
            ),
            const SizedBox(height: 16),

            Text(
              'Vector Icon',
              style: Theme.of(context).textTheme.labelLarge,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final key in AppIconRegistry.accountIconKeys)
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
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 16),

            Text(
              'Accent Swatch',
              style: Theme.of(context).textTheme.labelLarge,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final hex in _palette)
                  GestureDetector(
                    onTap: () => setState(() => _colorValue = hex),
                    child: Container(
                      width: 32,
                      height: 32,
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
                      child: _colorValue == hex
                          ? const Icon(
                              LucideIcons.check,
                              size: 16,
                              color: Colors.white,
                            )
                          : null,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),

            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              title: const Text('Exclude from Net Worth'),
              subtitle: const Text(
                'Hide balance from the total Net Worth header',
              ),
              value: _excludeFromNetWorth,
              onChanged: (v) => setState(() => _excludeFromNetWorth = v),
            ),
            const SizedBox(height: 14),

            FilledButton.icon(
              onPressed: _saving ? null : () => _save(config),
              icon: const Icon(LucideIcons.check, size: 18),
              label: Text(_isEditing ? 'Save Account' : 'Create Account'),
            ),
          ],
        ),
      ),
    );
  }
}
