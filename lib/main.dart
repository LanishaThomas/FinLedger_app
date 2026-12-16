import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/network/env_config.dart';
import 'core/security/biometric_guard.dart';
import 'core/theme/app_theme.dart';
import 'core/utils/bill_notification_service.dart';
import 'data/repository/ledger_providers.dart';
import 'features/home/home_shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final envConfig = await EnvConfig.load();
  final notificationService = BillNotificationService();
  await notificationService.initialize();

  if (envConfig.isSupabaseConfigured) {
    await Supabase.initialize(
      url: envConfig.supabaseUrl,
      publishableKey: envConfig.supabaseAnonKey,
    );
  }

  runApp(
    ProviderScope(
      overrides: [
        envConfigProvider.overrideWithValue(envConfig),
        billNotificationServiceProvider.overrideWithValue(notificationService),
      ],
      child: const FinLedgerApp(),
    ),
  );
}

/// Root FinLedger application configured with Material 3 Bento & Glass themes
/// and lifecycle biometric guard.
class FinLedgerApp extends ConsumerWidget {
  const FinLedgerApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(themeModeProvider);

    return MaterialApp(
      title: 'FinLedger',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: themeMode,
      home: const BiometricGuardOverlay(
        child: HomeShell(),
      ),
    );
  }
}
