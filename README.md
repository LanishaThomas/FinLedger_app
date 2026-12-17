# FinLedger

**FinLedger** is a modern, offline-first personal finance, multi-account ledger, budgeting, bill reminder, and savings planning mobile application built with Flutter. Designed with a calm, high-contrast **Bento & Glass** aesthetic, it keeps your financial life fast, private, and completely under your control.

---

## Why FinLedger?

- **100% Ad-Free & Zero Trackers** — No banner ads, no interstitials, no third-party ad networks, and zero data monetization or telemetry scripts.
- **Offline-First & Guest Mode Ready** — Works completely offline out of the box with local SQLite storage; no forced sign-up required.
- **Automatic Cloud Sync (Optional)** — Sign in with Google (powered by Supabase) to automatically sync every change across devices in the background with conflict resolution.
- **Penny-Exact Arithmetic** — All monetary values are stored as 64-bit integer minor units (Paise/Cents) and evaluated with a deterministic recursive-descent math parser—no floating-point rounding drift.
- **Calm, High-Contrast UI** — Material 3 **Porcelain & Slate** (Light) and **Obsidian Navy** (Dark) themes, `Plus Jakarta Sans` tabular figures (`tabularFigures`), and consistent zero-emoji vector iconography.
- **Full Data Ownership** — View transactions in an Excel-style spreadsheet directly inside the app, export UTF-8 CSVs and Unicode PDF statements, create/restore JSON cold backups, or permanently delete all local & cloud data in one tap.

---

## Key Features

### 1. Rapid Transaction Entry & Inline Math Keypad
- **Modes:** `Expense`, `Income`, and inter-account `Transfer`.
- **Custom 4×4 Calculator Keypad:** Supports `+`, `-`, `×`, `÷` with standard BODMAS/PEMDAS operator precedence, live equation preview, division-by-zero protection, short-press backspace, long-press clear, and haptic feedback.
- **Rich Metadata:** Date/time picker, 255-character notes, account selector (or dual From/To selectors for transfers), and squircle vector category picker.

### 2. Records Ledger & In-App Excel Spreadsheet View
- **Monthly Feed:** Swipe left/right or tap the `< Month Year >` header picker to jump across months, with an `Expense / Income / Balance` Bento summary strip and daily grouped transaction cards.
- **Instant Search & Filters:** 300ms debounced search across notes, categories, accounts, and amounts, plus multi-select filtering by Account, Category, Type, and Amount Range.
- **In-App Spreadsheet View:** Open the table view right from Records or Settings to inspect transactions in a 2D Excel-style grid (`Monthly`, `Yearly`, or `All Time`) without downloading any file—complete with live totals and tap-to-edit rows.

### 3. Multi-Account Management
- Supports **Bank Account**, **Cash**, **Credit Card**, **Digital Wallet**, and **Savings** archetypes.
- Live SQL-computed balances (`Initial + Income - Expenses + Transfers In - Transfers Out`) with Net Worth aggregation and optional per-account Net Worth exclusion.

### 4. Monthly Budgeting Engine
- Per-category monthly spending limits with animated progress bars:
  - **Indigo (`≤ 80%`)**: Healthy pace
  - **Amber (`80.01% – 99.99%`)**: Approaching limit
  - **Rose (`≥ 100%`)**: Overspent alert
- **Unbudgeted Categories Tray** for one-tap limit setup and **Copy Prev** for idempotent limit cloning from the previous month.

### 5. Subscriptions & Monthly/Yearly Bill Reminders
- Track recurring **Monthly** and **Yearly** bills with **20+ branded vector presets** (Netflix, Spotify, YouTube, Prime, Cloud, AI/SaaS, Wi-Fi, Mobile, Electricity, Water, Gas, Rent, Fitness, Insurance, Loan/EMI, DTH/TV, News, etc.) and smart title auto-matching.
- Requests OS notification permission (`POST_NOTIFICATIONS` on Android 13+) and schedules alerts (`On due day`, `1 day before`, `3 days before`, or `1 week before`) at your preferred time.
- One-tap **Mark Paid** automatically logs the expense transaction and advances the due date & next reminder to the following cycle.

### 6. Savings Goals, Daily Notifications & Saving Plan Generator
- **Daily Savings Alerts:** Schedules daily notifications with a **"Saved Today"** action button.
- **"Saved Today" Quick Transfer:** Pre-fills your fixed default saving amount (editable on transit, with `Default`, `2×`, and `½×` chips) and lets you choose **From Account** → **To Savings Account**, logging a real ledger transfer.
- **Smart Saving Plan:** Set a target amount and optional deadline to automatically calculate required **Daily**, **Weekly**, and **Monthly** saving targets, On-Track / Behind-Pace status, projected completion date, and `25% / 50% / 75% / 100%` milestones.
- **Savings Analysis:** View Monthly Saved, Savings Rate (% of income), Total Savings Balance, Active Saving Days, and a 6-month Savings Trend chart.

### 7. Visual Analytics & Multi-Format Exports
- **Monthly & Yearly Views:** Toggle between Monthly and Full-Year (`Jan–Dec`) analytics, plus `Expenses` / `Income` views.
- **Interactive Charts:** Tap-to-expand `fl_chart` Donut Chart (automatically grouping categories `< 2%` into `Other`), ranked category breakdown bars, and 6-month / 12-month Income vs. Expense velocity bar charts.
- **One-Tap Download:** Export **Monthly or Yearly PDF Financial Statements** (with embedded Unicode `Roboto` fonts for `₹`, `€`, `£`, `¥`, `$`) or **RFC 4180 CSV Spreadsheets** (with UTF-8 BOM for clean Excel rendering).

### 8. Personal Cashbook (Lent & Borrowed Tracking)
- **Always Accessible:** Dedicated **Cashbook** card right on the main Records screen plus a top-bar Cashbook icon with live active-entry badge.
- **Lent & Borrowed Ledgers:** Track money you lent to someone (`To Receive`) or borrowed from someone (`To Pay Back`), with optional due dates and notes.
- **Random Partial Installments:** Record repayments in any partial amount (`Full`, `50%`, `25%`, or custom expression) — automatically subtracted from total principal with running progress bars and full installment history (plus one-tap undo or extra principal top-ups).
- **Optional Account Balance Sync:** Optionally credit/deduct Cashbook entries and installments from any chosen account when money moves.

### 9. Security, Custom Categories & Multi-Currency
- **Configurable App Lock:** Choose **Fingerprint / Face ID**, **App Password** (4+ chars stored as encrypted digest), or **Biometrics / Device PIN & Passcode**, plus lock timing (`Every time app is opened`, `After 30 seconds`, `After 5 minutes`, `After 1 hour`, or `After 1 day`).
- **Category Registry:** Separate Income & Expense tabs, custom vector icons & color swatches, and safe soft-archival or atomic reassignment to `Uncategorized`.
- **Dynamic Currency & Theme:** Switch between `USD ($)`, `INR (₹)`, `EUR (€)`, `GBP (£)`, `JPY (¥)` and `System / Light / Dark` themes.
- **Unified Data Erasure:** Single **Delete All Data** action clears local SQLite storage and—if signed in—cascades deletion of your Supabase cloud profile and records.

---

## Quick Start

### Prerequisites
- Flutter SDK `3.22+` (verified on Flutter `3.47.9` / Dart `3.13.7`)
- Android Studio / Android SDK (`minSdk 26`, `compileSdk 37`) for Android builds
- Xcode 15+ on macOS (`iOS 15.0+` deployment target) for iOS builds

### Setup
1. **Clone the repository and create your local `.env`:**
   ```bash
   cp .env.example .env
   ```
   *(Leave placeholders as-is to run in offline-only Guest Mode, or fill in your Supabase credentials for Google Sign-In & automatic cloud sync.)*

2. **Install dependencies:**
   ```bash
   flutter pub get
   ```

3. **Run tests & analyzer:**
   ```bash
   flutter analyze
   flutter test
   ```

4. **Run on a connected Android/iOS device or build release binaries:**
   ```bash
   flutter run
   flutter build apk --release
   flutter build ipa --release   # On macOS with Xcode & Apple Signing
   ```

---

## Documentation
- For full database schemas, sync pipeline internals, security architecture, and Play Store release instructions, see **[TECHNICAL_README.md](TECHNICAL_README.md)**.
