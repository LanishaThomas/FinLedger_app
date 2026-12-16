import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/presentation/widgets/bento_card.dart';
import '../../core/presentation/widgets/category_badge.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/currency_formatter.dart';
import '../../data/repository/ledger_providers.dart';
import '../budgeting/bills_screen.dart';
import '../budgeting/savings_screen.dart';
import 'category_manager_screen.dart';
import 'data_security_screen.dart';

/// Top-right User Profile & Global Preferences Action Sheet (SRS Section 4.4).
Future<void> showSettingsSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => const SettingsSheet(),
  );
}

class SettingsSheet extends ConsumerWidget {
  const SettingsSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.finColors;
    final themeMode = ref.watch(themeModeProvider);
    final currency = ref.watch(currencyConfigProvider);

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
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
          const SizedBox(height: 16),

          Row(
            children: [
              CategoryBadge(
                iconKey: 'util_settings',
                baseColor: colors.brandPrimary,
                size: 46,
                iconSize: 22,
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Ledger Preferences',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  Text(
                    'Offline-first local vault',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 18),

          // Category Registry Manager Link
          BentoCard(
            onTap: () {
              Navigator.of(context).pop();
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const CategoryManagerScreen(),
                ),
              );
            },
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            child: Row(
              children: [
                CategoryBadge(
                  iconKey: 'cat_shopping',
                  baseColor: colors.semanticIncome,
                  size: 38,
                  iconSize: 18,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Category Registry',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      Text(
                        'Manage Income & Expense icons and colors',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                Icon(
                  LucideIcons.chevronRight,
                  size: 18,
                  color: colors.textSecondary,
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),

          // Cloud Sync, Backups & Biometric Security Link
          BentoCard(
            onTap: () {
              Navigator.of(context).pop();
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const DataSecurityScreen(),
                ),
              );
            },
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            child: Row(
              children: [
                CategoryBadge(
                  iconKey: 'util_lock',
                  baseColor: colors.brandPrimary,
                  size: 38,
                  iconSize: 18,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Cloud Sync, Backups & Security',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      Text(
                        'Supabase sync, JSON/CSV/PDF exports, biometric lock',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                Icon(
                  LucideIcons.chevronRight,
                  size: 18,
                  color: colors.textSecondary,
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),

          // Subscriptions & Bill Reminders Link
          BentoCard(
            onTap: () {
              Navigator.of(context).pop();
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const BillsScreen(),
                ),
              );
            },
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            child: Row(
              children: [
                CategoryBadge(
                  iconKey: 'util_bell',
                  baseColor: colors.semanticWarning,
                  size: 38,
                  iconSize: 18,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Subscriptions & Bills',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      Text(
                        'Monthly & yearly due date notifications',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                Icon(
                  LucideIcons.chevronRight,
                  size: 18,
                  color: colors.textSecondary,
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),

          // Savings Goals & Daily Reminders Link
          BentoCard(
            onTap: () {
              Navigator.of(context).pop();
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const SavingsScreen(),
                ),
              );
            },
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            child: Row(
              children: [
                CategoryBadge(
                  iconKey: 'util_savings',
                  baseColor: colors.semanticIncome,
                  size: 38,
                  iconSize: 18,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Savings Goals & Planner',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      Text(
                        'Daily savings reminders, targets & analysis',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                Icon(
                  LucideIcons.chevronRight,
                  size: 18,
                  color: colors.textSecondary,
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Theme Mode Switcher
          Text(
            'Appearance',
            style: Theme.of(context).textTheme.labelLarge,
          ),
          const SizedBox(height: 8),
          SegmentedButton<ThemeMode>(
            segments: const [
              ButtonSegment(
                value: ThemeMode.system,
                label: Text('System'),
                icon: Icon(LucideIcons.smartphone, size: 16),
              ),
              ButtonSegment(
                value: ThemeMode.light,
                label: Text('Light'),
                icon: Icon(LucideIcons.sun, size: 16),
              ),
              ButtonSegment(
                value: ThemeMode.dark,
                label: Text('Dark'),
                icon: Icon(LucideIcons.moon, size: 16),
              ),
            ],
            selected: {themeMode},
            onSelectionChanged: (selected) {
              ref
                  .read(themeModeProvider.notifier)
                  .setThemeMode(selected.first);
            },
          ),
          const SizedBox(height: 18),

          // ISO Currency Selector
          Text(
            'Primary Display Currency',
            style: Theme.of(context).textTheme.labelLarge,
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final preset in CurrencyConfig.presets)
                ChoiceChip(
                  selected: currency.code == preset.code,
                  label: Text('${preset.symbol} ${preset.code}'),
                  onSelected: (selected) {
                    if (selected) {
                      ref
                          .read(currencyConfigProvider.notifier)
                          .setCurrency(preset);
                    }
                  },
                ),
            ],
          ),
        ],
      ),
    );
  }
}
