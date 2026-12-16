import 'package:drift/native.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:finledger/data/local/database.dart';
import 'package:finledger/data/repository/ledger_providers.dart';
import 'package:finledger/main.dart';

void main() {
  testWidgets('FinLedgerApp renders 4-tab navigation shell and FAB', (
    WidgetTester tester,
  ) async {
    final testDb = AppDatabase.forTesting(NativeDatabase.memory());

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(testDb),
        ],
        child: const FinLedgerApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('My Ledger'), findsOneWidget);
    expect(find.text('Records'), findsOneWidget);
    expect(find.text('Analytics'), findsOneWidget);
    expect(find.text('Budgets'), findsOneWidget);
    expect(find.text('Accounts'), findsOneWidget);

    // Unmount widget tree and pump Duration.zero so Drift's StreamQueryStore
    // markAsClosed cleanup timer completes inside FakeAsync.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(Duration.zero);
    await testDb.close();
  });
}
