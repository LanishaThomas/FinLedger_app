import 'package:flutter/widgets.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Preset metadata for real subscription services and recurring bills.
class SubscriptionIconPreset {
  final String iconKey;
  final String label;
  final int colorValue;
  final List<String> keywords;

  const SubscriptionIconPreset({
    required this.iconKey,
    required this.label,
    required this.colorValue,
    required this.keywords,
  });
}

/// Deterministic vector icon registry replacing all OS emojis across FinLedger.
///
/// Maps string icon keys stored in SQLite/PostgreSQL to consistent geometric
/// vector [IconData] from `lucide_icons_flutter` and `iconsax_flutter`.
class AppIconRegistry {
  AppIconRegistry._();

  static final Map<String, IconData> _registry = {
    // Account Types
    'account_bank': Iconsax.bank_copy,
    'account_cash': Iconsax.money_copy,
    'account_card': Iconsax.card_copy,
    'account_wallet': Iconsax.wallet_3_copy,
    'account_savings': Iconsax.safe_home_copy,

    // Expense Categories
    'cat_food': LucideIcons.utensils,
    'cat_groceries': LucideIcons.shoppingCart,
    'cat_transport': LucideIcons.car,
    'cat_housing': LucideIcons.home,
    'cat_utilities': LucideIcons.zap,
    'cat_entertainment': LucideIcons.film,
    'cat_health': LucideIcons.heartPulse,
    'cat_education': LucideIcons.graduationCap,
    'cat_shopping': LucideIcons.shoppingBag,
    'cat_travel': LucideIcons.plane,

    // Income Categories
    'cat_salary': Iconsax.moneys_copy,
    'cat_freelance': Iconsax.briefcase_copy,
    'cat_investment': Iconsax.chart_2_copy,
    'cat_gift': Iconsax.gift_copy,
    'cat_refund': Iconsax.money_recive_copy,

    // Subscription & Recurring Bill Presets
    'sub_netflix': LucideIcons.clapperboard,
    'sub_spotify': LucideIcons.music,
    'sub_youtube': LucideIcons.play,
    'sub_prime': LucideIcons.package,
    'sub_icloud': LucideIcons.cloud,
    'sub_ai': LucideIcons.sparkles,
    'sub_gaming': LucideIcons.gamepad2,
    'sub_apple': LucideIcons.headphones,
    'sub_wifi': LucideIcons.wifi,
    'sub_mobile': LucideIcons.smartphone,
    'sub_power': LucideIcons.zap,
    'sub_water': LucideIcons.droplets,
    'sub_gas': LucideIcons.flame,
    'sub_rent': LucideIcons.home,
    'sub_gym': LucideIcons.dumbbell,
    'sub_insurance': LucideIcons.shieldCheck,
    'sub_emi': LucideIcons.creditCard,
    'sub_news': LucideIcons.newspaper,
    'sub_tv': LucideIcons.tv,
    'sub_other': LucideIcons.repeat,

    // Savings & Goal Icons
    'util_savings': LucideIcons.piggyBank,
    'util_laptop': LucideIcons.laptop,
    'util_travel': LucideIcons.plane,
    'util_car': LucideIcons.car,
    'util_home': LucideIcons.home,
    'util_repeat': LucideIcons.repeat,

    // System Utilities
    'util_transfer': LucideIcons.arrowRightLeft,
    'util_search': LucideIcons.search,
    'util_filter': LucideIcons.slidersHorizontal,
    'util_settings': LucideIcons.settings,
    'util_lock': LucideIcons.lock,
    'util_bell': LucideIcons.bellRing,
    'util_cashbook': LucideIcons.bookOpen,
    'cashbook_lent': LucideIcons.arrowUpRight,
    'cashbook_borrowed': LucideIcons.arrowDownLeft,
    'cashbook_handcoins': LucideIcons.handCoins,
  };

  /// Real subscription & bill presets with brand colors and keyword matching.
  static const List<SubscriptionIconPreset> subscriptionPresets = [
    SubscriptionIconPreset(
      iconKey: 'sub_netflix',
      label: 'Netflix',
      colorValue: 0xFFE50914,
      keywords: ['netflix', 'hotstar', 'hulu', 'disney', 'ott', 'cinema'],
    ),
    SubscriptionIconPreset(
      iconKey: 'sub_spotify',
      label: 'Spotify',
      colorValue: 0xFF1DB954,
      keywords: ['spotify', 'jiosaavn', 'gaana', 'wynk', 'music'],
    ),
    SubscriptionIconPreset(
      iconKey: 'sub_youtube',
      label: 'YouTube',
      colorValue: 0xFFFF0000,
      keywords: ['youtube', 'yt'],
    ),
    SubscriptionIconPreset(
      iconKey: 'sub_prime',
      label: 'Prime',
      colorValue: 0xFF00A8E1,
      keywords: ['prime', 'amazon'],
    ),
    SubscriptionIconPreset(
      iconKey: 'sub_icloud',
      label: 'Cloud',
      colorValue: 0xFF0EA5E9,
      keywords: ['icloud', 'google one', 'drive', 'dropbox', 'onedrive', 'cloud'],
    ),
    SubscriptionIconPreset(
      iconKey: 'sub_ai',
      label: 'AI / SaaS',
      colorValue: 0xFF10A37F,
      keywords: ['chatgpt', 'openai', 'claude', 'gemini', 'notion', 'adobe'],
    ),
    SubscriptionIconPreset(
      iconKey: 'sub_apple',
      label: 'Apple',
      colorValue: 0xFF475569,
      keywords: ['apple', 'itunes'],
    ),
    SubscriptionIconPreset(
      iconKey: 'sub_gaming',
      label: 'Gaming',
      colorValue: 0xFF7C3AED,
      keywords: ['playstation', 'psn', 'xbox', 'steam', 'game'],
    ),
    SubscriptionIconPreset(
      iconKey: 'sub_wifi',
      label: 'Wi-Fi',
      colorValue: 0xFF0284C7,
      keywords: ['wifi', 'broadband', 'fiber', 'internet', 'act', 'jiofiber'],
    ),
    SubscriptionIconPreset(
      iconKey: 'sub_mobile',
      label: 'Mobile',
      colorValue: 0xFF6366F1,
      keywords: ['mobile', 'phone', 'recharge', 'airtel', 'jio', 'vi', 'sim'],
    ),
    SubscriptionIconPreset(
      iconKey: 'sub_power',
      label: 'Power',
      colorValue: 0xFFF59E0B,
      keywords: ['electric', 'electricity', 'power', 'bescom', 'eb'],
    ),
    SubscriptionIconPreset(
      iconKey: 'sub_water',
      label: 'Water',
      colorValue: 0xFF06B6D4,
      keywords: ['water'],
    ),
    SubscriptionIconPreset(
      iconKey: 'sub_gas',
      label: 'Gas',
      colorValue: 0xFFFB923C,
      keywords: ['gas', 'lpg', 'cylinder'],
    ),
    SubscriptionIconPreset(
      iconKey: 'sub_rent',
      label: 'Rent',
      colorValue: 0xFF8B5CF6,
      keywords: ['rent', 'house', 'apartment', 'maintenance', 'society'],
    ),
    SubscriptionIconPreset(
      iconKey: 'sub_gym',
      label: 'Fitness',
      colorValue: 0xFF10B981,
      keywords: ['gym', 'cult', 'fitness', 'yoga'],
    ),
    SubscriptionIconPreset(
      iconKey: 'sub_insurance',
      label: 'Insurance',
      colorValue: 0xFF14B8A6,
      keywords: ['insurance', 'lic', 'health', 'term', 'policy'],
    ),
    SubscriptionIconPreset(
      iconKey: 'sub_emi',
      label: 'Loan/EMI',
      colorValue: 0xFFF43F5E,
      keywords: ['emi', 'loan', 'mortgage', 'card'],
    ),
    SubscriptionIconPreset(
      iconKey: 'sub_tv',
      label: 'DTH/TV',
      colorValue: 0xFFEC4899,
      keywords: ['dth', 'tataplay', 'dish', 'cable', 'tv'],
    ),
    SubscriptionIconPreset(
      iconKey: 'sub_news',
      label: 'News',
      colorValue: 0xFF64748B,
      keywords: ['news', 'paper', 'times', 'magazine', 'substack'],
    ),
    SubscriptionIconPreset(
      iconKey: 'sub_other',
      label: 'Other',
      colorValue: 0xFF4F46E5,
      keywords: [],
    ),
  ];

  /// Suggests a matching [SubscriptionIconPreset] based on [title], or `null`
  /// if no keyword matches.
  static SubscriptionIconPreset? suggestSubscriptionPreset(String title) {
    final lower = title.trim().toLowerCase();
    if (lower.isEmpty) return null;
    for (final preset in subscriptionPresets) {
      for (final kw in preset.keywords) {
        if (lower.contains(kw)) return preset;
      }
    }
    return null;
  }

  /// All registered account icon keys for account creation/editing pickers.
  static const List<String> accountIconKeys = [
    'account_bank',
    'account_cash',
    'account_card',
    'account_wallet',
    'account_savings',
  ];

  /// All registered expense category icon keys.
  static const List<String> expenseCategoryIconKeys = [
    'cat_food',
    'cat_groceries',
    'cat_transport',
    'cat_housing',
    'cat_utilities',
    'cat_entertainment',
    'cat_health',
    'cat_education',
    'cat_shopping',
    'cat_travel',
  ];

  /// All registered income category icon keys.
  static const List<String> incomeCategoryIconKeys = [
    'cat_salary',
    'cat_freelance',
    'cat_investment',
    'cat_gift',
    'cat_refund',
  ];

  /// Savings goal icon keys.
  static const List<String> savingsIconKeys = [
    'util_savings',
    'account_savings',
    'util_home',
    'util_car',
    'util_travel',
    'util_laptop',
    'cat_education',
    'cat_health',
  ];

  /// Resolves a stored icon key to a vector [IconData], returning [fallback]
  /// when the key is null or unknown.
  static IconData resolve(
    String? key, {
    IconData fallback = LucideIcons.circleHelp,
  }) {
    if (key == null) return fallback;
    return _registry[key] ?? fallback;
  }

  /// Checks whether [key] exists in the vector icon registry.
  static bool contains(String key) => _registry.containsKey(key);
}
