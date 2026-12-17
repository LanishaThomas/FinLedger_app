import 'dart:convert';

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../data/repository/ledger_providers.dart';
import '../presentation/widgets/bento_card.dart';
import '../presentation/widgets/category_badge.dart';
import '../theme/app_theme.dart';

const _prefLockEnabledKey = 'finledger_biometric_lock_enabled';
const _prefLockMethodKey = 'finledger_lock_method';
const _prefLockTimeoutKey = 'finledger_lock_timeout';
const _prefPasswordHashKey = 'finledger_lock_password_hash';
const _prefLastBackgroundAtKey = 'finledger_lock_last_bg_at';

/// Authentication mechanism used to unlock the FinLedger vault.
enum LockMethod {
  fingerprint('fingerprint', 'Fingerprint'),
  password('password', 'App Password'),
  deviceBiometricOrPin('device_pin', 'Fingerprint / Device PIN');

  final String storageKey;
  final String label;

  const LockMethod(this.storageKey, this.label);

  /// User-facing label tailored to Apple (Face ID / Touch ID & Passcode) vs
  /// Android/other platforms.
  String get platformLabel {
    final isApple = defaultTargetPlatform == TargetPlatform.iOS ||
        defaultTargetPlatform == TargetPlatform.macOS;
    if (!isApple) return label;
    return switch (this) {
      LockMethod.fingerprint => 'Face ID / Touch ID',
      LockMethod.password => 'App Password',
      LockMethod.deviceBiometricOrPin => 'Biometrics / Passcode',
    };
  }

  static LockMethod fromStorage(String? raw) {
    for (final m in LockMethod.values) {
      if (m.storageKey == raw) return m;
    }
    return LockMethod.fingerprint;
  }
}

/// Grace interval after which returning to FinLedger requires re-authentication.
enum LockTimeout {
  always('always', 'Every time app is opened', Duration.zero),
  thirtySeconds('30s', 'After 30 seconds', Duration(seconds: 30)),
  fiveMinutes('5m', 'After 5 minutes', Duration(minutes: 5)),
  oneHour('1h', 'After 1 hour', Duration(hours: 1)),
  oneDay('1d', 'After 1 day', Duration(days: 1));

  final String storageKey;
  final String label;
  final Duration duration;

  const LockTimeout(this.storageKey, this.label, this.duration);

  static LockTimeout fromStorage(String? raw) {
    for (final t in LockTimeout.values) {
      if (t.storageKey == raw) return t;
    }
    return LockTimeout.thirtySeconds;
  }
}

/// App lock state (`FR-08`).
class BiometricLockState {
  final bool enabled;
  final LockMethod method;
  final LockTimeout timeout;
  final bool hasPasswordSet;
  final bool locked;
  final bool isAuthenticating;
  final bool initialized;

  const BiometricLockState({
    this.enabled = false,
    this.method = LockMethod.fingerprint,
    this.timeout = LockTimeout.thirtySeconds,
    this.hasPasswordSet = false,
    this.locked = false,
    this.isAuthenticating = false,
    this.initialized = false,
  });

  BiometricLockState copyWith({
    bool? enabled,
    LockMethod? method,
    LockTimeout? timeout,
    bool? hasPasswordSet,
    bool? locked,
    bool? isAuthenticating,
    bool? initialized,
  }) {
    return BiometricLockState(
      enabled: enabled ?? this.enabled,
      method: method ?? this.method,
      timeout: timeout ?? this.timeout,
      hasPasswordSet: hasPasswordSet ?? this.hasPasswordSet,
      locked: locked ?? this.locked,
      isAuthenticating: isAuthenticating ?? this.isAuthenticating,
      initialized: initialized ?? this.initialized,
    );
  }
}

/// Evaluates lock timeouts and enforces fingerprint/password authentication
/// on cold boot and app resume.
class BiometricLockNotifier extends Notifier<BiometricLockState> {
  final LocalAuthentication _localAuth = LocalAuthentication();
  DateTime? _pausedAt;

  FlutterSecureStorage get _storage => ref.read(securePrefsStorageProvider);

  @override
  BiometricLockState build() {
    _loadPreferences();
    return const BiometricLockState();
  }

  /// Pure helper for determining whether an app launch or resume requires lock.
  static bool shouldRequireLock({
    required bool enabled,
    required LockTimeout timeout,
    required DateTime? lastBackgroundAt,
    required DateTime now,
  }) {
    if (!enabled) return false;
    if (timeout == LockTimeout.always) return true;
    if (lastBackgroundAt == null) return true;
    return now.difference(lastBackgroundAt) >= timeout.duration;
  }

  /// Deterministic password digest stored inside Keystore/Keychain AES-256
  /// encrypted `FlutterSecureStorage`.
  static String hashPassword(String password) {
    final bytes = utf8.encode('finledger:vault:v1:$password');
    // 64-bit FNV-1a dual-pass mixing into 128-bit hex digest.
    var h1 = 0xcbf29ce484222325;
    var h2 = 0x84222325cbf29ce4;
    for (var round = 0; round < 2048; round++) {
      for (final b in bytes) {
        h1 ^= (b + round) & 0xff;
        h1 = (h1 * 0x100000001b3) & 0x7fffffffffffffff;
        h2 ^= (h1 ^ b) & 0xff;
        h2 = (h2 * 0x100000001b3) & 0x7fffffffffffffff;
      }
    }
    return '${h1.toRadixString(16).padLeft(16, '0')}'
        '${h2.toRadixString(16).padLeft(16, '0')}';
  }

  Future<void> _loadPreferences() async {
    try {
      final enabledRaw = await _storage.read(key: _prefLockEnabledKey);
      final methodRaw = await _storage.read(key: _prefLockMethodKey);
      final timeoutRaw = await _storage.read(key: _prefLockTimeoutKey);
      final passwordHash = await _storage.read(key: _prefPasswordHashKey);
      final lastBgRaw = await _storage.read(key: _prefLastBackgroundAtKey);

      final enabled = enabledRaw == 'true';
      final method = LockMethod.fromStorage(methodRaw);
      final timeout = LockTimeout.fromStorage(timeoutRaw);
      final hasPassword = passwordHash != null && passwordHash.isNotEmpty;
      final lastBg =
          lastBgRaw != null ? DateTime.tryParse(lastBgRaw)?.toUtc() : null;

      final lockOnLaunch = shouldRequireLock(
        enabled: enabled,
        timeout: timeout,
        lastBackgroundAt: lastBg,
        now: DateTime.now().toUtc(),
      );

      state = state.copyWith(
        enabled: enabled,
        method: method,
        timeout: timeout,
        hasPasswordSet: hasPassword,
        locked: lockOnLaunch,
        initialized: true,
      );

      if (lockOnLaunch && method != LockMethod.password) {
        await authenticateBiometric();
      }
    } catch (_) {
      state = state.copyWith(initialized: true);
    }
  }

  Future<bool> isBiometricAvailable({bool biometricOnly = true}) async {
    try {
      final supported = await _localAuth.isDeviceSupported();
      if (!supported) return false;
      if (!biometricOnly) return true;
      final canCheck = await _localAuth.canCheckBiometrics;
      final enrolled = await _localAuth.getAvailableBiometrics();
      return canCheck && enrolled.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  /// Enables or disables App Lock. Returns `true` when updated cleanly.
  Future<bool> setEnabled(bool enable) async {
    if (enable) {
      if (state.method == LockMethod.password) {
        if (!state.hasPasswordSet) return false;
      } else {
        final biometricOnly = state.method == LockMethod.fingerprint;
        final available =
            await isBiometricAvailable(biometricOnly: biometricOnly);
        if (!available) return false;
        final verified = await authenticateBiometric(
          biometricOnly: biometricOnly,
          reason: biometricOnly
              ? 'Verify ${state.method.platformLabel} to enable App Lock'
              : 'Verify biometrics or device passcode to enable App Lock',
        );
        if (!verified) return false;
      }
    }

    await _writePref(_prefLockEnabledKey, enable.toString());
    await _writePref(
      _prefLastBackgroundAtKey,
      DateTime.now().toUtc().toIso8601String(),
    );

    state = state.copyWith(enabled: enable, locked: false);
    return true;
  }

  /// Updates the active [LockMethod]. When switching to [LockMethod.password],
  /// pass [newPassword] if setting or replacing the vault password.
  Future<bool> setMethod(LockMethod nextMethod, {String? newPassword}) async {
    if (nextMethod == LockMethod.password) {
      if (newPassword != null && newPassword.trim().length >= 4) {
        await _writePref(
          _prefPasswordHashKey,
          hashPassword(newPassword.trim()),
        );
      } else if (!state.hasPasswordSet) {
        return false;
      }
      await _writePref(_prefLockMethodKey, nextMethod.storageKey);
      state = state.copyWith(
        method: nextMethod,
        hasPasswordSet: true,
      );
      return true;
    }

    final biometricOnly = nextMethod == LockMethod.fingerprint;
    final available = await isBiometricAvailable(biometricOnly: biometricOnly);
    if (!available) return false;

    if (state.enabled) {
      final verified = await authenticateBiometric(
        biometricOnly: biometricOnly,
        reason: biometricOnly
            ? 'Verify ${nextMethod.platformLabel} to use biometric lock'
            : 'Verify biometrics or device passcode',
      );
      if (!verified) return false;
    }

    await _writePref(_prefLockMethodKey, nextMethod.storageKey);
    state = state.copyWith(method: nextMethod);
    return true;
  }

  /// Saves or updates the custom App Password (minimum 4 characters).
  Future<bool> savePassword(String password) async {
    final trimmed = password.trim();
    if (trimmed.length < 4) return false;
    await _writePref(_prefPasswordHashKey, hashPassword(trimmed));
    state = state.copyWith(hasPasswordSet: true);
    return true;
  }

  Future<void> setTimeout(LockTimeout nextTimeout) async {
    await _writePref(_prefLockTimeoutKey, nextTimeout.storageKey);
    state = state.copyWith(timeout: nextTimeout);
  }

  void onAppPaused() {
    if (!state.enabled || state.isAuthenticating) return;
    final now = DateTime.now().toUtc();
    _pausedAt ??= now;
    _writePref(_prefLastBackgroundAtKey, _pausedAt!.toIso8601String());
  }

  Future<void> onAppResumed() async {
    if (!state.enabled || state.isAuthenticating) return;
    final pausedAt = _pausedAt;
    _pausedAt = null;
    if (pausedAt == null) return;

    final mustLock = shouldRequireLock(
      enabled: state.enabled,
      timeout: state.timeout,
      lastBackgroundAt: pausedAt,
      now: DateTime.now().toUtc(),
    );

    if (mustLock) {
      state = state.copyWith(locked: true);
      if (state.method != LockMethod.password) {
        await authenticateBiometric();
      }
    }
  }

  Future<bool> verifyPassword(String input) async {
    try {
      final stored = await _storage.read(key: _prefPasswordHashKey);
      if (stored == null || stored.isEmpty) return false;
      final matches = stored == hashPassword(input.trim());
      if (matches) {
        _pausedAt = null;
        await _writePref(
          _prefLastBackgroundAtKey,
          DateTime.now().toUtc().toIso8601String(),
        );
        state = state.copyWith(locked: false);
      }
      return matches;
    } catch (_) {
      return false;
    }
  }

  Future<bool> authenticateBiometric({
    bool? biometricOnly,
    String reason = 'Unlock your FinLedger vault',
  }) async {
    if (state.isAuthenticating) return false;
    final useBiometricOnly =
        biometricOnly ?? (state.method == LockMethod.fingerprint);

    state = state.copyWith(isAuthenticating: true);
    try {
      final success = await _localAuth.authenticate(
        localizedReason: reason,
        options: AuthenticationOptions(
          biometricOnly: useBiometricOnly,
          stickyAuth: true,
        ),
      );
      if (success) {
        _pausedAt = null;
        await _writePref(
          _prefLastBackgroundAtKey,
          DateTime.now().toUtc().toIso8601String(),
        );
      }
      state = state.copyWith(
        locked: !success && state.enabled,
        isAuthenticating: false,
      );
      return success;
    } catch (_) {
      state = state.copyWith(isAuthenticating: false);
      return false;
    }
  }

  Future<void> _writePref(String key, String value) async {
    try {
      await _storage.write(key: key, value: value);
    } catch (_) {
      // Ignore missing platform channel in unit/widget tests.
    }
  }
}

final biometricLockProvider =
    NotifierProvider<BiometricLockNotifier, BiometricLockState>(
  BiometricLockNotifier.new,
);

/// Root lifecycle observer & lock screen overlay protecting [child] with the
/// configured Fingerprint, Password, or Biometric/Device PIN lock (`FR-08`).
class BiometricGuardOverlay extends ConsumerStatefulWidget {
  final Widget child;

  const BiometricGuardOverlay({super.key, required this.child});

  @override
  ConsumerState<BiometricGuardOverlay> createState() =>
      _BiometricGuardOverlayState();
}

class _BiometricGuardOverlayState extends ConsumerState<BiometricGuardOverlay>
    with WidgetsBindingObserver {
  final TextEditingController _passwordController = TextEditingController();
  bool _obscurePassword = true;
  String? _passwordError;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _passwordController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final notifier = ref.read(biometricLockProvider.notifier);
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      notifier.onAppPaused();
    } else if (state == AppLifecycleState.resumed) {
      notifier.onAppResumed();
    }
  }

  Future<void> _submitPassword() async {
    final ok = await ref
        .read(biometricLockProvider.notifier)
        .verifyPassword(_passwordController.text);
    if (!mounted) return;
    if (ok) {
      _passwordController.clear();
      setState(() => _passwordError = null);
    } else {
      setState(() => _passwordError = 'Incorrect password. Please try again.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final lockState = ref.watch(biometricLockProvider);
    final colors = context.finColors;
    final isPasswordMode = lockState.method == LockMethod.password;

    return Stack(
      children: [
        widget.child,
        if (lockState.locked)
          Positioned.fill(
            child: Material(
              color: colors.surfaceCanvas,
              child: SafeArea(
                child: Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(24),
                    child: BentoCard(
                      padding: const EdgeInsets.all(28),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Center(
                            child: CategoryBadge(
                              iconKey: 'util_lock',
                              baseColor: colors.brandPrimary,
                              size: 64,
                              iconSize: 30,
                            ),
                          ),
                          const SizedBox(height: 18),
                          Text(
                            'FinLedger Locked',
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            isPasswordMode
                                ? 'Enter your FinLedger vault password to continue.'
                                : 'Authenticate with ${lockState.method.platformLabel.toLowerCase()} to view your ledger.',
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          const SizedBox(height: 20),
                          if (isPasswordMode) ...[
                            TextField(
                              controller: _passwordController,
                              obscureText: _obscurePassword,
                              onSubmitted: (_) => _submitPassword(),
                              decoration: InputDecoration(
                                labelText: 'Vault Password',
                                errorText: _passwordError,
                                prefixIcon: const Icon(LucideIcons.lock, size: 18),
                                suffixIcon: IconButton(
                                  onPressed: () => setState(
                                    () => _obscurePassword = !_obscurePassword,
                                  ),
                                  icon: Icon(
                                    _obscurePassword
                                        ? LucideIcons.eye
                                        : LucideIcons.eyeOff,
                                    size: 18,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 16),
                            FilledButton.icon(
                              onPressed: _submitPassword,
                              icon: const Icon(LucideIcons.lockOpen, size: 18),
                              label: const Text('Unlock Vault'),
                            ),
                          ] else
                            FilledButton.icon(
                              onPressed: lockState.isAuthenticating
                                  ? null
                                  : () => ref
                                      .read(biometricLockProvider.notifier)
                                      .authenticateBiometric(),
                              icon: const Icon(
                                LucideIcons.fingerprintPattern,
                                size: 18,
                              ),
                              label: Text(
                                lockState.method == LockMethod.fingerprint
                                    ? 'Unlock with ${lockState.method.platformLabel}'
                                    : 'Unlock Vault',
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
