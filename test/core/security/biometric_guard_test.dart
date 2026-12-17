import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter_test/flutter_test.dart';

import 'package:finledger/core/security/biometric_guard.dart';

void main() {
  group('BiometricLockNotifier', () {
    test('shouldRequireLock respects disabled and timeout intervals', () {
      final now = DateTime.utc(2026, 12, 16, 12, 0, 0);

      expect(
        BiometricLockNotifier.shouldRequireLock(
          enabled: false,
          timeout: LockTimeout.always,
          lastBackgroundAt: null,
          now: now,
        ),
        isFalse,
      );

      expect(
        BiometricLockNotifier.shouldRequireLock(
          enabled: true,
          timeout: LockTimeout.always,
          lastBackgroundAt: now.subtract(const Duration(seconds: 1)),
          now: now,
        ),
        isTrue,
      );

      expect(
        BiometricLockNotifier.shouldRequireLock(
          enabled: true,
          timeout: LockTimeout.oneHour,
          lastBackgroundAt: now.subtract(const Duration(minutes: 45)),
          now: now,
        ),
        isFalse,
      );
      expect(
        BiometricLockNotifier.shouldRequireLock(
          enabled: true,
          timeout: LockTimeout.oneHour,
          lastBackgroundAt: now.subtract(const Duration(hours: 1)),
          now: now,
        ),
        isTrue,
      );

      expect(
        BiometricLockNotifier.shouldRequireLock(
          enabled: true,
          timeout: LockTimeout.oneDay,
          lastBackgroundAt: now.subtract(const Duration(hours: 23)),
          now: now,
        ),
        isFalse,
      );
      expect(
        BiometricLockNotifier.shouldRequireLock(
          enabled: true,
          timeout: LockTimeout.oneDay,
          lastBackgroundAt: now.subtract(const Duration(hours: 24)),
          now: now,
        ),
        isTrue,
      );
    });

    test('hashPassword is deterministic and distinct per input', () {
      final a1 = BiometricLockNotifier.hashPassword('mySecret123');
      final a2 = BiometricLockNotifier.hashPassword('mySecret123');
      final b = BiometricLockNotifier.hashPassword('otherSecret');

      expect(a1, a2);
      expect(a1, isNot(b));
      expect(a1.length, 32);
    });

    test('LockMethod and LockTimeout serialize and deserialize cleanly', () {
      for (final m in LockMethod.values) {
        expect(LockMethod.fromStorage(m.storageKey), m);
      }
      for (final t in LockTimeout.values) {
        expect(LockTimeout.fromStorage(t.storageKey), t);
      }
    });

    test('LockMethod platformLabel uses Face ID / Passcode wording on iOS', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      try {
        expect(LockMethod.fingerprint.platformLabel, 'Face ID / Touch ID');
        expect(
          LockMethod.deviceBiometricOrPin.platformLabel,
          'Biometrics / Passcode',
        );
        expect(LockMethod.password.platformLabel, 'App Password');
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }

      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      try {
        expect(LockMethod.fingerprint.platformLabel, 'Fingerprint');
        expect(
          LockMethod.deviceBiometricOrPin.platformLabel,
          'Fingerprint / Device PIN',
        );
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  });
}
