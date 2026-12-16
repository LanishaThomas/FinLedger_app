import 'package:flutter/services.dart';

/// Environment configuration loaded from `--dart-define` or `.env` asset.
///
/// When Supabase placeholders are unchanged, [isSupabaseConfigured] evaluates
/// to `false` and the application operates in offline-only Guest Mode.
class EnvConfig {
  final String supabaseUrl;
  final String supabaseAnonKey;
  final String googleOAuthRedirectUrl;
  final String privacyPolicyUrl;

  const EnvConfig({
    this.supabaseUrl = '',
    this.supabaseAnonKey = '',
    this.googleOAuthRedirectUrl = 'com.finledger.finledger://login-callback',
    this.privacyPolicyUrl = 'https://finledger.app/privacy',
  });

  bool get isSupabaseConfigured {
    final url = supabaseUrl.trim();
    final key = supabaseAnonKey.trim();
    if (url.isEmpty || key.isEmpty) return false;
    if (url.contains('YOUR_PROJECT_ID') || key.contains('YOUR_SUPABASE')) {
      return false;
    }
    final uri = Uri.tryParse(url);
    return uri != null && (uri.scheme == 'https' || uri.scheme == 'http');
  }

  /// Loads environment values from `String.fromEnvironment` overrides first,
  /// falling back to the bundled `.env` asset if present.
  static Future<EnvConfig> load() async {
    const defineUrl = String.fromEnvironment('SUPABASE_URL');
    const defineKey = String.fromEnvironment('SUPABASE_ANON_KEY');
    const defineRedirect = String.fromEnvironment('GOOGLE_OAUTH_REDIRECT_URL');
    const definePrivacy = String.fromEnvironment('PRIVACY_POLICY_URL');

    final parsed = <String, String>{};
    try {
      final raw = await rootBundle.loadString('.env');
      for (final rawLine in raw.split(RegExp(r'\r?\n'))) {
        final line = rawLine.trim();
        if (line.isEmpty || line.startsWith('#')) continue;
        final eqIndex = line.indexOf('=');
        if (eqIndex <= 0) continue;
        final k = line.substring(0, eqIndex).trim();
        var v = line.substring(eqIndex + 1).trim();
        if ((v.startsWith('"') && v.endsWith('"')) ||
            (v.startsWith("'") && v.endsWith("'"))) {
          v = v.substring(1, v.length - 1);
        }
        parsed[k] = v;
      }
    } catch (_) {
      // Missing .env asset gracefully leaves Guest Mode active.
    }

    return EnvConfig(
      supabaseUrl:
          defineUrl.isNotEmpty ? defineUrl : (parsed['SUPABASE_URL'] ?? ''),
      supabaseAnonKey: defineKey.isNotEmpty
          ? defineKey
          : (parsed['SUPABASE_ANON_KEY'] ?? ''),
      googleOAuthRedirectUrl: defineRedirect.isNotEmpty
          ? defineRedirect
          : (parsed['GOOGLE_OAUTH_REDIRECT_URL'] ??
              'com.finledger.finledger://login-callback'),
      privacyPolicyUrl: definePrivacy.isNotEmpty
          ? definePrivacy
          : (parsed['PRIVACY_POLICY_URL'] ?? 'https://finledger.app/privacy'),
    );
  }
}
