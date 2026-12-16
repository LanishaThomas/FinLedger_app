import 'package:flutter_test/flutter_test.dart';

import 'package:finledger/core/network/env_config.dart';
import 'package:finledger/core/utils/uuid_generator.dart';

void main() {
  test('EnvConfig treats placeholder values as unconfigured Guest Mode', () {
    const placeholder = EnvConfig(
      supabaseUrl: 'https://YOUR_PROJECT_ID.supabase.co',
      supabaseAnonKey: 'YOUR_SUPABASE_ANON_KEY',
    );
    expect(placeholder.isSupabaseConfigured, isFalse);

    const configured = EnvConfig(
      supabaseUrl: 'https://abcdefg.supabase.co',
      supabaseAnonKey: 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.test',
    );
    expect(configured.isSupabaseConfigured, isTrue);
  });

  test('UuidGenerator maps local seed IDs to valid UUIDs bidirectionally', () {
    final cloud = UuidGenerator.toCloudUuid('c1-init-food');
    expect(cloud, '00000000-0000-4000-8000-00000000c101');
    expect(UuidGenerator.fromCloudUuid(cloud), 'c1-init-food');

    final v4 = UuidGenerator.v4();
    expect(UuidGenerator.toCloudUuid(v4), v4);
    expect(UuidGenerator.fromCloudUuid(v4), v4);
  });
}
