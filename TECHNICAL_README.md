# FinLedger — Technical Architecture & Engineering Guide

This document describes the technical implementation, architecture, schemas, security model, and build configuration of **FinLedger**.

---

## 1. Architecture Overview

FinLedger follows a **local-first, feature-first Clean Architecture** built on Flutter, Riverpod, Drift (SQLite), and optional Supabase (PostgreSQL + GoTrue).

### Directory Topology

```text
lib/
├── core/
│   ├── network/
│   │   └── env_config.dart                  # --dart-define & .env loader; Guest Mode detection
│   ├── presentation/widgets/
│   │   ├── bento_card.dart                  # 1dp-bordered Bento card container
│   │   ├── category_badge.dart              # RoundedSuperellipseBorder squircle icon badge
│   │   └── month_switcher_bar.dart          # < Month Year > selector + grid picker dialog
│   ├── security/
│   │   └── biometric_guard.dart             # Biometric/Password/PIN lock & lifecycle observer
│   ├── theme/
│   │   ├── app_icon_registry.dart           # Zero-emoji vector icon + subscription brand presets
│   │   └── app_theme.dart                   # Light ("Porcelain & Slate") & Dark ("Obsidian Navy") M3 themes
│   └── utils/
│       ├── bill_notification_service.dart   # Local notifications (bills + daily savings + tap routing)
│       ├── currency_formatter.dart          # Integer minor-unit scaling & ISO 4180 configs
│       ├── data_portability_service.dart    # SAF JSON backup/restore, UTF-8 BOM CSV, embedded-TTF PDF
│       ├── date_formatters.dart             # Localized date & trailing-month helpers
│       ├── math_evaluator.dart              # Deterministic recursive-descent BODMAS expression parser
│       └── uuid_generator.dart              # RFC 4122 UUIDv4 & deterministic cloud seed-ID mapper
├── data/
│   ├── local/
│   │   ├── database.dart                    # Drift SQLite v3 schema, migrations & default seeding
│   │   ├── database.g.dart                  # Generated Drift database code
│   │   ├── finance_dao.dart                 # Reactive streams, SQL balance math, planners & analytics
│   │   └── finance_dao.g.dart               # Generated Drift DAO mixin
│   ├── remote/
│   │   └── supabase_sync_service.dart       # Google OAuth2, delta push/pull, remote erasure RPC
│   └── repository/
│       ├── finance_repository.dart          # LWW conflict resolution, offline detection, unified wipe
│       └── ledger_providers.dart            # Riverpod providers & AutoSyncNotifier
└── features/
    ├── accounts/                            # Multi-account Net Worth & CRUD sheets
    ├── analytics/                           # Monthly/Yearly Donut, cashflow & savings analytics
    ├── budgeting/                           # Monthly budgets, bills/subscriptions, savings & "Saved Today"
    ├── home/                                # 4-tab BottomAppBar shell + center FAB + notification routing
    ├── records/                             # Virtualized ledger, Cashbook (lent/borrowed), filters & Excel view
    ├── settings/                            # Preferences, Category Registry & Sync/Backup/Security screen
    └── transactions/                        # FR-01 modal sheet & 4x4 haptic math keypad
supabase/
└── schema.sql                               # PostgreSQL DDL, RLS policies, sync indexes & erasure RPC
```

---

## 2. Technology Stack

| Layer | Technology | Purpose |
| :--- | :--- | :--- |
| Framework | Flutter (`3.47.9` / Dart `3.13.7`) | Cross-platform native ARM64 UI rendering |
| State Management | `flutter_riverpod` (`^2.5.1`) | Compile-safe reactive DI, stream providers, auto-sync lifecycle |
| Local Database | `drift` (`^2.18.0`) + `sqlite3_flutter_libs` | Type-safe reactive SQLite with schema migrations & ACID transactions |
| Cloud & Auth | `supabase_flutter` (`^2.5.4`) | Google OAuth2 + PostgreSQL RLS delta sync |
| Vector Icons | `lucide_icons_flutter` + `iconsax_flutter` | Deterministic geometric icons (zero OS emojis) |
| Charts | `fl_chart` (`^0.68.0`) | Interactive Donut charts & 6/12-month cashflow bar charts |
| Security | `local_auth` + `flutter_secure_storage` (`^11.2.0`) | BiometricPrompt, device credential fallback & Keystore AES-256 prefs |
| Notifications | `flutter_local_notifications` (`^23.0.0`) + `timezone` | Scheduled bill & daily savings notifications across reboots |
| Portability | `file_picker` (`^13.6.0`), `share_plus` (`^13.3.0`), `csv`, `pdf`, `printing` | SAF JSON cold backup/restore, RFC 4180 CSV & multi-page PDF |

---

## 3. Financial Precision & Math Engine

### Minor-Unit Integer Storage
All monetary amounts are persisted strictly as 64-bit signed integers (`IntColumn` in SQLite / `BIGINT` in PostgreSQL) representing the currency's minor unit (e.g., Cents, Paise; `0` decimal places for JPY).

Scaling to major units occurs **only** at the terminal UI/export layer in [`CurrencyFormatter`](lib/core/utils/currency_formatter.dart) via pure integer division (`~/ 10^decimals`) and modulo (`% 10^decimals`), eliminating IEEE-754 floating-point drift.

### Recursive-Descent Expression Evaluator
[`MathEvaluator`](lib/core/utils/math_evaluator.dart) implements a zero-dependency recursive-descent parser:
- Supports `+`, `-`, `*`/`×`, `/`/`÷`, unary `+`/`-`, parentheses `( )`, and configurable locale decimal separators.
- Enforces standard BODMAS/PEMDAS operator precedence.
- Rejects division by zero (`UnsupportedError`) and malformed syntax/unbalanced parentheses (`FormatException`), returning `null` in `tryEvaluateToMinorUnits` for live keypad previews.

---

## 4. Local Database Schema & Migrations (Drift SQLite v9)

Defined in [`lib/data/local/database.dart`](lib/data/local/database.dart):

| Table | Primary Key | Key Columns |
| :--- | :--- | :--- |
| `Accounts` | `id` (UUIDv4) | `name`, `type`, `currencyCode`, `initialBalanceMinor`, `iconKey`, `colorValue`, `isExcludedFromNetWorth`, `isArchived`, `updatedAt`, `isDeleted` |
| `Categories` | `id` (UUIDv4) | `name`, `type` (`income`/`expense`), `iconKey`, `colorValue`, `isArchived`, `updatedAt`, `isDeleted` |
| `Transactions` | `id` (UUIDv4) | `amountMinor`, `type` (`income`/`expense`/`transfer`), `accountId`, `toAccountId`, `categoryId`, `goalId`, `timestamp`, `note`, `updatedAt`, `isDeleted` |
| `Budgets` | `id` (UUIDv4) | `categoryId`, `limitAmountMinor`, `yearMonth` (`YYYY-MM`), `updatedAt`, `isDeleted` |
| `Bills` | `id` (UUIDv4) | `title`, `amountMinor`, `frequency` (`monthly`/`yearly`), `nextDueDate`, `reminderDaysBefore`, `reminderHour`, `reminderMinute`, `accountId`, `categoryId`, `iconKey`, `colorValue`, `isActive`, `updatedAt`, `isDeleted` |
| `BillPayments` | `id` (UUIDv4) | `billId`, `periodKey` (`YYYY-MM`/`YYYY`), `amountMinor`, `accountId`, `transactionId`, `paidAt`, `updatedAt`, `isDeleted` |
| `SavingsGoals` | `id` (UUIDv4) | `title`, `targetAmountMinor`, `defaultDailyAmountMinor`, `fromAccountId`, `toAccountId`, `targetDate`, `reminderEnabled`, `reminderHour`, `reminderMinute`, `iconKey`, `colorValue`, `updatedAt`, `isDeleted` |
| `CashbookEntries` | `id` (UUIDv4) | `personName`, `direction` (`lent`/`borrowed`), `principalMinor`, `accountId`, `entryDate`, `dueDate`, `note`, `updatedAt`, `isDeleted` |
| `CashbookInstallments` | `id` (UUIDv4) | `entryId`, `amountMinor`, `kind` (`repayment`/`principal_add`), `accountId`, `timestamp`, `note`, `updatedAt`, `isDeleted` |

### Migrations
- `schemaVersion = 9`
- `onUpgrade`:
  - `from < 2`: Creates `bills` table and `idx_bills_next_due`.
  - `from < 3`: Creates `savings_goals` table, adds `goal_id` column to `transactions`, and creates `idx_transactions_goal`.
  - `from < 4`: Creates `cashbook_entries` and `cashbook_installments` tables and `idx_cashbook_installments_entry`.
  - `from < 5`: Seeds Cashbook categories (`c9-cashbook-expense` & `c10-cashbook-income`) and backfills any prior uncategorized Cashbook transactions.
  - `from < 6`: Separates `c9-cashbook-expense` to `Lending` (`expense`) and `c10-cashbook-income` to `Borrowing` (`income`).
  - `from < 7`: Consolidates any duplicate Cashbook rows sharing `(lower(trim(personName)), direction)` into one running ledger per person per direction.
  - `from < 8`: Seeds `Subscription` (`c11-subscription-expense`) category and links paid bill/subscription transactions so Analytics displays `Subscription (<Name>)`.
  - `from < 9`: Creates `bill_payments` table and `idx_bill_payments_bill` for per-month/year paid tickboxes.

### Dynamic Balance & Planning Calculations
- **Account Balance (`FinanceDao.watchAccountsWithBalances`):**
  $$\text{Balance} = \text{initial\_balance\_minor} + \sum\text{Income} - \sum\text{Expenses} + \sum\text{Transfers In} - \sum\text{Transfers Out}$$
- **Saving Plan (`SavingsPlanCalculator.build`):** Computes remaining minor units, days left until `targetDate`, required daily/weekly/monthly targets, pace comparison against `defaultDailyAmountMinor`, projected completion date, and `25% / 50% / 75% / 100%` milestones.
- **Cashbook Remaining Balance (`CashbookEntryWithInstallments`):**
  $$\text{Remaining} = \max\Big(0,\ \text{principal\_minor} + \sum\text{principal\_add} - \sum\text{repayment}\Big)$$

---

## 5. Cloud Sync & Conflict Resolution

### Guest Mode & Configuration
[`EnvConfig.load()`](lib/core/network/env_config.dart) reads `--dart-define` overrides first, then falls back to `.env`. If `SUPABASE_URL` or `SUPABASE_ANON_KEY` still contain placeholders, `isSupabaseConfigured` returns `false` and the app runs offline-only in Guest Mode without initializing Supabase.

### Automatic Delta Sync Pipeline
1. **Local Writes First:** All mutations commit immediately to Drift SQLite with `updatedAt = DateTime.now().toUtc()`. Deletions set `isDeleted = true` (soft-tombstones).
2. **Reactive Triggering:** [`AutoSyncNotifier`](lib/data/repository/ledger_providers.dart) subscribes to `AppDatabase.tableUpdates()` (debounced 800ms) and `HomeShell` triggers `retryNow()` on `AppLifecycleState.resumed`.
3. **Mutex & Loop Guard:** [`FinanceRepository`](lib/data/repository/finance_repository.dart) coalesces concurrent calls via `_inFlightSync` and sets `_isMergingRemote = true` during remote merges so pulled rows do not re-trigger pushes.
4. **Seed ID ↔ UUID Mapping:** [`UuidGenerator.toCloudUuid` / `fromCloudUuid`](lib/core/utils/uuid_generator.dart) maps local non-UUID seed IDs (`a1-init-checking`, `c1-init-food`, etc.) deterministically to RFC 4122 UUIDs so PostgreSQL `UUID` constraints pass cleanly without duplicating default rows across devices.
5. **Last-Write-Wins (LWW):** Remote records overwrite local records when `!existing.updatedAt.toUtc().isAfter(remoteUpdated)` (giving remote precedence on microsecond parity).
6. **Offline Resilience:** `SocketException` / DNS failures (`Failed host lookup`) set `SyncResult(isOffline: true)` cleanly without surfacing raw exceptions.

### PostgreSQL Schema & Row-Level Security
[`supabase/schema.sql`](supabase/schema.sql) defines `accounts`, `categories`, `savings_goals`, `transactions` (including `goal_id`), `budgets`, `bills`, `cashbook_entries`, and `cashbook_installments` with `ENABLE ROW LEVEL SECURITY`, `auth.uid() = user_id` policies, `(user_id, updated_at)` delta indexes, and `public.erase_user_account_and_data()` (`SECURITY DEFINER`) for two-phase account & cloud data erasure across all 8 tables.

---

## 6. Security, Notifications & Data Portability

### App Lock ([`BiometricGuardOverlay`](lib/core/security/biometric_guard.dart))
- **Methods (`LockMethod`):**
  - `fingerprint` (`local_auth` with `biometricOnly: true` — Android Fingerprint / iOS Face ID & Touch ID)
  - `password` (custom vault password hashed with 2048-round dual 64-bit FNV-1a mixing and stored in AES-256 `FlutterSecureStorage` with `KeychainAccessibility.first_unlock_this_device` on iOS)
  - `deviceBiometricOrPin` (`local_auth` with `biometricOnly: false` — Android Device PIN / iOS Device Passcode fallback)
- **Timeouts (`LockTimeout`):** `always` (every open), `30s`, `5m`, `1h`, `1d`, persisted via `finledger_lock_last_bg_at` so cold boots and background resumes enforce the exact elapsed interval.

### Notifications ([`BillNotificationService`](lib/core/utils/bill_notification_service.dart))
- Requests runtime `POST_NOTIFICATIONS` permission on Android 13+ and checks/requests alert, badge, and sound permissions via `IOSFlutterLocalNotificationsPlugin` on iOS.
- Schedules bill alerts (`AndroidScheduleMode.inexactAllowWhileIdle` / iOS `UNCalendarNotificationTrigger`) and daily repeating savings alerts (`matchDateTimeComponents: DateTimeComponents.time`) with an interactive **"Saved Today"** action button on both Android (`AndroidNotificationAction`) and iOS (`DarwinNotificationCategory`).
- Reboot persistence on Android handled via `ScheduledNotificationReceiver` and `ScheduledNotificationBootReceiver` in [`AndroidManifest.xml`](android/app/src/main/AndroidManifest.xml); iOS foreground delivery handled via `UNUserNotificationCenter.current().delegate` in [`AppDelegate.swift`](ios/Runner/AppDelegate.swift).

### Data Portability ([`DataPortabilityService`](lib/core/utils/data_portability_service.dart))
- **JSON Cold Backup/Restore:** Uses Android SAF / iOS Files document picker (`FilePicker.saveFile` / `FilePicker.pickFile`) with OS share sheet fallback (`ShareParams` passing a valid `sharePositionOrigin` rect for iPadOS) and atomic SQLite `restoreBackupSnapshot()`.
- **CSV Export:** RFC 4180 formatting prefixed with a UTF-8 BOM (`0xEF, 0xBB, 0xBF`) and including both numeric `Amount` and symbol-formatted `Formatted Amount` columns so Excel renders `₹`, `€`, `£`, `¥`, `$` cleanly.
- **PDF Statements:** Multi-page `A4` statements embedding [`Roboto-Regular.ttf`](assets/fonts/Roboto-Regular.ttf) and [`Roboto-Bold.ttf`](assets/fonts/Roboto-Bold.ttf) for full offline Unicode currency rendering.

---

## 7. Android & iOS Build, Release Hardening & GitHub Safety

### Android Configuration
- [`build.gradle.kts`](android/app/build.gradle.kts): `minSdk = 26`, `compileSdk = 37`, `multiDexEnabled = true`, `isCoreLibraryDesugaringEnabled = true` (`desugar_jdk_libs:2.1.4`), and release `isMinifyEnabled = true` + `isShrinkResources = true` with [`proguard-rules.pro`](android/app/proguard-rules.pro).
- [`MainActivity.kt`](android/app/src/main/kotlin/com/finledger/finledger/MainActivity.kt): Extends `FlutterFragmentActivity` for `BiometricPrompt`.
- [`AndroidManifest.xml`](android/app/src/main/AndroidManifest.xml): Declares only `INTERNET`, `POST_NOTIFICATIONS`, `RECEIVE_BOOT_COMPLETED`, `USE_BIOMETRIC`, and `USE_FINGERPRINT` (`maxSdkVersion="27"`), avoiding legacy external storage permissions via Android SAF.

### iOS Configuration
- [`project.pbxproj`](ios/Runner.xcodeproj/project.pbxproj): `IPHONEOS_DEPLOYMENT_TARGET = 15.0`, `PRODUCT_BUNDLE_IDENTIFIER = com.finledger.finledger`, `TARGETED_DEVICE_FAMILY = "1,2"` (iPhone & iPad), Swift 5, and `AppIcon` asset catalog populated.
- [`Info.plist`](ios/Runner/Info.plist): Declares `NSFaceIDUsageDescription` for Face ID / Touch ID (`local_auth`), `CFBundleURLTypes` (`com.finledger.finledger://login-callback`) for Supabase Google OAuth2 callback deep links, `UIFileSharingEnabled` / `LSSupportsOpeningDocumentsInPlace` for Files app export/restore, and `ITSAppUsesNonExemptEncryption = false`.
- [`AppDelegate.swift`](ios/Runner/AppDelegate.swift): Configures `UNUserNotificationCenter.current().delegate` for foreground local notification presentation and notification action callbacks on iOS.

### GitHub Repository Hygiene
- `.env`, `.env.*` (except `.env.example`), `*.keystore`, `*.jks`, `key.properties`, `*.sqlite`, `*.db`, `/build/`, `.dart_tool/`, and `.idea/` are excluded in [`.gitignore`](.gitignore) and [`android/.gitignore`](android/.gitignore).
- **Before publishing `.aab` to Google Play Store:** Replace `signingConfigs.getByName("debug")` in [`android/app/build.gradle.kts`](android/app/build.gradle.kts) with your release upload keystore config (kept outside git via `android/key.properties`).

### Build & Verification Commands

```powershell
# 1. Setup local env file
Copy-Item .env.example .env

# 2. Install packages & generate Drift code (if modifying tables/DAOs)
flutter pub get
dart run build_runner build --delete-conflicting-outputs

# 3. Static analysis & unit/widget tests
flutter analyze
flutter test

# 4. Build Android APK or Play Store App Bundle
flutter build apk --release
flutter build appbundle --release
```

> **Windows Note:** Building Flutter plugins on Windows requires Windows **Developer Mode** enabled (`start ms-settings:developers`) for plugin symlinks. If your machine defaults to JDK 27+, point `org.gradle.java.home` in `android/gradle.properties` to JDK 21 (currently configured to `C:/Program Files/Java/jdk-21.0.11`; update or remove that line on macOS/Linux).
