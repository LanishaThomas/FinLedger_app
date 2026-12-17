import 'dart:math';

/// RFC 4122 Version 4 UUID generator backed by `Random.secure()`.
class UuidGenerator {
  UuidGenerator._();

  static final Random _random = Random.secure();

  /// Generates a lowercase UUIDv4 string (`xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx`).
  static String v4() {
    final bytes = List<int>.generate(16, (_) => _random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40; // Version 4
    bytes[8] = (bytes[8] & 0x3f) | 0x80; // Variant 10

    final hex = bytes
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join();

    return '${hex.substring(0, 8)}-'
        '${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-'
        '${hex.substring(16, 20)}-'
        '${hex.substring(20, 32)}';
  }

  static final RegExp _uuidRegex = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );

  static const Map<String, String> _seedToUuid = {
    'a1-init-checking': '00000000-0000-4000-8000-00000000a001',
    'c0-uncategorized-expense': '00000000-0000-4000-8000-00000000c000',
    'c0-uncategorized-income': '00000000-0000-4000-8000-00000000c001',
    'c1-init-food': '00000000-0000-4000-8000-00000000c101',
    'c2-init-groceries': '00000000-0000-4000-8000-00000000c102',
    'c3-init-salary': '00000000-0000-4000-8000-00000000c103',
    'c4-init-transport': '00000000-0000-4000-8000-00000000c104',
    'c5-init-utilities': '00000000-0000-4000-8000-00000000c105',
    'c6-init-entertainment': '00000000-0000-4000-8000-00000000c106',
    'c7-init-housing': '00000000-0000-4000-8000-00000000c107',
    'c8-init-freelance': '00000000-0000-4000-8000-00000000c108',
    'c9-cashbook-expense': '00000000-0000-4000-8000-00000000c109',
    'c10-cashbook-income': '00000000-0000-4000-8000-00000000c110',
    'c11-subscription-expense': '00000000-0000-4000-8000-00000000c111',
  };

  static final Map<String, String> _uuidToSeed = {
    for (final entry in _seedToUuid.entries) entry.value: entry.key,
  };

  /// Converts local seed IDs into PostgreSQL-compatible UUID strings while
  /// passing through existing UUIDv4 values untouched.
  static String toCloudUuid(String localId) {
    if (_uuidRegex.hasMatch(localId)) return localId.toLowerCase();
    final mapped = _seedToUuid[localId];
    if (mapped != null) return mapped;

    // Deterministic 128-bit FNV-1a-derived UUID fallback for arbitrary strings.
    var h1 = 0x811c9dc5;
    var h2 = 0x9e3779b9;
    for (final code in localId.codeUnits) {
      h1 = ((h1 ^ code) * 0x01000193) & 0xffffffff;
      h2 = ((h2 + code) * 0x85ebca6b) & 0xffffffff;
    }
    final partA = h1.toRadixString(16).padLeft(8, '0');
    final partB = (h2 >> 16).toRadixString(16).padLeft(4, '0');
    final partC = '4${(h2 & 0x0fff).toRadixString(16).padLeft(3, '0')}';
    final partD =
        '8${((h1 ^ h2) & 0x0fff).toRadixString(16).padLeft(3, '0')}';
    final partE =
        '${h1.toRadixString(16).padLeft(8, '0')}${(h2 & 0xffff).toRadixString(16).padLeft(4, '0')}';
    return '$partA-$partB-$partC-$partD-$partE';
  }

  /// Restores local seed IDs when pulling mapped cloud UUIDs back into SQLite.
  static String fromCloudUuid(String cloudUuid) {
    final normalized = cloudUuid.toLowerCase();
    return _uuidToSeed[normalized] ?? normalized;
  }
}
