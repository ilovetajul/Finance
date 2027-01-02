# FinanceFlow

A personal finance manager for Android, built with Flutter. It tracks daily income and expenses, keeps a ledger of money you have lent or borrowed (দেনা-পাওনা), shows simple reports, and can back up and restore all of its data. The interface mixes Bengali and English labels and uses the ৳ (Taka) currency symbol.

> Package ID: `com.ilovetajul.financeflow` · App version: `1.0.0+1` · Database schema version: `4` · Backup format version: `3`

---

## Current Status

| Area | Status | Notes |
|---|---|---|
| Core app (transactions, categories, debt ledger, reports, search, profile) | Implemented | See [Features](#features). |
| Local SQLite database (schema v4) with additive migration | Implemented | Integer-poisha columns added through v3 migration; legacy decimal backup format retained. |
| Full backup / restore (local file) | Encrypted format implemented | AES-256-GCM encrypted exports, password-based restore, legacy plaintext v1/v2 import retained; emergency snapshots use a random key in secure storage. CI verification is current source of truth. |
| PIN lock with background lock timeout | Implemented | Salted PBKDF2 hash in secure storage. See [Security](#security). |
| Google Drive backup | Encrypted snapshots implemented | Manual and opt-in daily automatic uploads use encrypted backup envelopes. Auto-backup password is stored only in Android secure storage after explicit opt-in. External Google Cloud OAuth setup is still required. Snapshots are not automatically deleted. |
| PDF export screen | Reachable from Reports | Use the PDF icon in the Reports header to open date-range PDF export. Real-device output still needs verification. |
| Automated tests | Phase 1 and Phase 2 CI verified | Run #32 (Phase 1) and Run #40 (Phase 2) passed Analyze, full test suite, Debug APK and Release APK. Phase 2 also passed size-analysis and split-per-ABI builds. Coverage has not been measured. |
| Release signing | Release keystore configured in CI | Phase-2 Run #40 built and verified release APKs signed with the configured keystore. The new production package/OAuth registration and Play Console App Signing setup remain to be finalized. |
| Phase-1 financial integrity patch | CI PASS | Integer-poisha storage/arithmetic, report/dashboard/date fixes and calculator safety changes passed Analyze, tests and APK builds in Run #32. |
| GitHub Actions verification workflow | Active | Phase-1 Run #32 and Phase-2 Run #40 passed. CI uses read-only repository permissions and does not publish rolling prereleases. |
| APK size | Phase-2 CI measured | Universal Release APK: 8.5 MB; ARM64 split APK: 8.5 MB in Run #40. |

CI note: Phase-1 Run #32 and Phase-2 Run #40 both passed their required verification gates. Phase 2 also passed APK size analysis and split-per-ABI builds. Phase 3 changes the application ID to `com.ilovetajul.financeflow`; Google Cloud Android OAuth registration for this package is an external action. The Actions tab is the source of truth for current results.

### Phase-1 patch status

The Phase-1 financial-integrity patch has passed CI Run #32. It adds integer-poisha storage and arithmetic, fixes monthly report and dashboard calculations, corrects week/date boundaries, and makes calculator division-by-zero return an error.

| Change | What it does | Verification status |
|---|---|---|
| Debt-linked ledger protection | Debt-generated ledger entries remain read-only through the normal transaction UI/provider. | CI tests passed in Run #32. |
| Merge ID-conflict refusal | Merge refuses same-ID records with materially different content before writing. | CI tests passed in Run #32. |
| App Lock fail-closed | Unreadable lock settings keep the app locked and offer retry rather than silently disabling security. | CI tests passed in Run #32. |
| Financial calculations | Monthly reports, dashboard balance, weekly date range and date-filter boundaries are corrected. | CI tests passed in Run #32. |
| Integer-poisha storage | SQLite schema v3 adds integer amount columns while preserving decimal backup compatibility. | Migration tests passed in Run #32. |

Phase 2 additionally introduces Drive snapshots and legacy-restore protection; see [Google Drive and local copies](#google-drive-and-local-copies).

---

## Features

All items below exist in the code. Navigation: the bottom bar has **Home**, **Category**, a central **Add** button, **Reports** and **Backup**. Search, Profile, the debt ledger and the full transaction list are opened from the Home screen.

| Feature | What it does |
|---|---|
| **Home (dashboard)** | Month selector; selected-month balance, income and expense; today and this-week figures; last-month summary; net দেনা-পাওনা card; small stats and recent activity. |
| **Add transaction** | Income or expense, amount, category (only categories of the chosen type), date, optional note (defaults to the category name), and a built-in calculator sheet. |
| **Edit / delete transaction** | Edit uses the same validation as Add. Deleting asks for confirmation. There is no undo. Entries that were generated from a debt transaction (`sourceId` set) are **read-only here**: opening one shows "এই লেনদেনটি দেনা-পাওনা থেকে তৈরি হয়েছে…" and swiping to delete is blocked; change them from the debt section. |
| **Categories** | Separate income and expense tabs. Add, edit (long-press) and delete (with confirmation), with an emoji icon picker. A fresh install is seeded with 14 default categories (5 income, 9 expense). |
| **Search & History** | Filter by type (সব / আয় / খরচ), category and date; shows totals for the filtered results. |
| **All transactions** | Full list, opened from Home. |
| **Reports** | Income, expense, balance and savings rate for the month selected on Home; a spending breakdown pie chart and category details (see the scope note in [Known Limitations](#known-limitations)). |
| **Debt ledger (দেনা-পাওনা)** | People with name, phone and optional photo. Per-person ledger of "gave" (they owe you) and "received" (you owe them) entries, with a running net balance. Every debt principal entry is also recorded in the main ledger and contributes to Balance. Long-press a person to archive them; their debt history and linked main-ledger entries are preserved. Swipe an entry to delete it (with confirmation). |
| **Backup tab** | Password-protected local and Drive backup/restore, plus optional once-a-day encrypted Drive Auto-Backup after explicit opt-in. |
| **Profile** | Name, phone, photo, PIN on/off, and the lock-timeout setting. |
| **PDF export** | Open from the PDF icon in the Reports header; supports date range, preview, share/download and bundled Bengali font. |

Other facts: dark theme only, portrait orientation only, state management with Riverpod, Bengali font (Noto Sans Bengali) bundled for the PDF.

---

## Data architecture

### SQLite database

File `financeflow.db`, schema version **3**, foreign keys enabled (`PRAGMA foreign_keys = ON`) on every connection.

| Table | Columns | Notes |
|---|---|---|
| `transactions` | `id` (PK), `type` (`income`/`expense`), `category`, `amount` (REAL compatibility), `amountPaise` (INTEGER), `note`, `date` (TEXT), `icon`, `sourceId` | `sourceId` links a ledger entry to the debt transaction that created it; `NULL` for ordinary entries. |
| `categories` | `id` (PK), `name`, `icon`, `type`, `position` | Moved here from SharedPreferences in v2. |
| `debt_persons` | `id` (PK), `name`, `phone`, `imagePath` | |
| `debt_transactions` | `id` (PK), `personId` (FK → `debt_persons`, `ON DELETE CASCADE`), `amount` (REAL compatibility), `amountPaise` (INTEGER), `type` (`gave`/`received`), `date`, `note` | Balance for a person = sum(gave) − sum(received), computed from the rows. |
| `app_meta` | `key` (PK), `value` | Migration flags and counters. |

Indexes: `idx_tx_date`, `idx_tx_source`, `idx_debt_tx_person`.

Debt sign convention: positive net = they owe you (পাওনা); negative net = you owe them (দেনা).

### Dates

Dates are stored as **local** ISO-8601 strings with no time-zone suffix (for example `2026-09-30T20:15:00.000`). Backups copy these strings unchanged, so restoring cannot shift a date. Only the backup's own `createdAt` field is UTC.

### Migrations

* **v1 → v2** (`onUpgrade`, additive only): adds `transactions.sourceId`, creates `categories`, `debt_persons`, `debt_transactions`, `app_meta` and the indexes. Existing transaction rows are not modified.
* **v2 → v3** (`onUpgrade`, additive): adds `amountPaise` integer columns to `transactions` and `debt_transactions`, backfilled from the existing decimal `amount` values. Backup format v3 adds encrypted portable profile/debt-person images while retaining v1/v2 restore compatibility.
* **v3 → v4** (`onUpgrade`, additive): adds `debt_persons.isArchived` with a default of `0`. Archiving a person hides them from the active list but preserves every debt transaction and linked main-ledger entry.
* **One-time data copy** (`MigrationService`, run at startup behind a loading/retry screen): copies debt persons, debt transactions and categories that older versions kept in SharedPreferences into SQLite. It validates the data, inserts everything in a single transaction, verifies that every record arrived, and only then records `prefs_migration_v2 = done` in `app_meta`. The old SharedPreferences keys are never deleted. If the migration fails, nothing is marked done and the app shows a retry screen. Debt transactions whose person no longer exists (from an old delete bug) cannot be attached to anyone; they are skipped, left in the old SharedPreferences key, and counted in `app_meta`.
* A fresh install is seeded with the default categories.

### What is stored where

| Store | Contents |
|---|---|
| SQLite | Transactions, categories, debt persons, debt transactions, migration metadata. |
| SharedPreferences | Profile name/phone/photo path, `pin_enabled` flag, lock timeout, wrong-PIN counters, last auto-backup date. |
| Secure storage (Android Keystore-backed) | PIN hash, explicit Auto-Backup password, and per-file random emergency-backup keys. |

Money calculations and new SQLite writes use integer poisha (`amountPaise`). The legacy decimal `amount` column remains for backward compatibility; v2 rows are backfilled during the v3 migration.

---

## Backup & Restore

### Backup file

A single JSON file named like `FinanceFlow_Backup_2026-09-30_2015.json` (local time):

```json
{
  "backupVersion": 3,
  "appName": "FinanceFlow",
  "appVersion": "1.0.0",
  "schemaVersion": 4,
  "createdAt": "2026-09-30T14:15:00.000Z",
  "timezoneOffsetMinutes": 360,
  "database": { "transactions": [], "categories": [] },
  "debt": { "persons": [], "transactions": [] },
  "settings": { "userName": "...", "userPhone": "..." }
}
```

Included: all transactions, categories, debt persons, debt transactions, and profile name/phone.
**Not** included: the PIN, its hash, lock settings, and Google account data. Format v3 includes profile and debt-person photos only when their files are inside the app-managed `financeflow_media/` directory; files are embedded in the encrypted payload, size-limited, and restored under new app-private paths. Older v1/v2 backups without photos remain supported.

New exports use an encrypted JSON envelope: AES-256-GCM with PBKDF2-HMAC-SHA256 (310,000 iterations), a fresh random salt and nonce. The password is supplied by the user and is not embedded in the file. Legacy plaintext v1/v2 backups remain readable for backward compatibility; keep older files private.

### Validation (before anything is changed)

The file is parsed and checked without touching the database: valid JSON object; integer `backupVersion` (a version newer than 3 is refused with a "newer version" message); required collections present; non-empty, unique IDs; valid type values; finite, non-negative numeric amounts; parseable dates; every debt transaction refers to a person in the file; every `sourceId` refers to a debt transaction in the file. An invalid file shows "Backup file is invalid or incomplete. Your current data has not been changed." (in Bengali).

Files written by earlier versions of the app (`{"version": 1|2, "transactions": [...]}`) are recognised and upgraded in memory. They contain no debt data, so restoring one never touches the current debt records.

### Restore

1. The app shows what the file contains and lets you choose **Merge** or **Replace All**. Replace All needs a second explicit confirmation.
2. **Encrypted emergency backup first.** The current data is encrypted with a fresh random key held in Android secure storage, written to app-private `emergency_backups/`, read back and validated. The latest 5 are kept. If this step fails, restore is aborted and nothing changes.
3. **One atomic SQLite transaction** performs the restore. Replace All clears the affected tables (children first) and inserts the backup's rows, then checks the row counts inside the transaction. Any failure rolls the whole transaction back, so the database is left exactly as it was.
4. **Merge** only adds missing records. Records are matched by ID (categories also by type + name). Conflicting financial content is refused atomically. Archive is the one monotonic exception: if either phone has archived a person, Merge keeps that person archived and preserves all their debt and linked ledger history. An older active snapshot cannot silently reactivate an archived person. Icons and device-local photo paths are not compared.
5. After a successful commit the profile name and phone are applied (in merge mode only if currently empty) and all providers are refreshed.

### Google Drive and local copies

* **Local backup** creates a password-encrypted file, writes it to app storage, tries to copy it to `Download/FinanceFlow/` (failure is ignored), and opens the system share sheet.
* **Drive backup** creates a new uniquely named encrypted snapshot in the hidden Drive app-data folder on every upload. Drive Restore paginates the snapshot list and the legacy `financeflow_backup.json` for explicit selection. Optional daily Auto-Backup requires explicit opt-in, a password saved in Android secure storage, silent Google sign-in and non-empty local data. No existing cloud file is overwritten. Snapshots are not automatically deleted. To use multiple phones, upload from one phone and restore/merge the selected snapshot on the other; this is manual backup-based transfer/merge, not live real-time synchronisation.

Limitations are listed in [Known Limitations](#known-limitations).

---

## Security

### How the PIN lock works

* **PIN:** exactly 4 digits.
* **Storage:** the PIN is never stored. A random 16-byte salt and a **PBKDF2-HMAC-SHA256** hash (120,000 iterations for newly set PINs, 32 bytes) are saved as a JSON record under `pin_hash_v1` in `flutter_secure_storage` (Android Keystore-backed). Existing hashes retain the iteration count encoded in their record; changing the PIN writes the stronger new work factor.
* **Verification:** constant-time comparison.
* **Migration from the old version:** older versions stored the PIN in plain text in SharedPreferences (`app_pin`). At startup it is hashed, written to secure storage, read back and verified, and only then is the plain-text copy removed. If secure storage is unavailable, the old PIN keeps working and migration is retried later, so an update cannot lock you out.
* **Wrong-PIN throttling:** after 5 wrong attempts there is a 30-second wait, doubling with each further wrong attempt up to 5 minutes. The counters are saved in SharedPreferences, so restarting the app does not reset them.
* **Disable lock:** the current PIN must be verified before the app lock can be turned off.
* **Android system backup:** disabled at the manifest level so the local financial database is not silently copied by Android Auto Backup. Use FinanceFlow's own backup feature instead.
* **File sharing:** the custom FileProvider exposes only app-private files/cache, not filesystem root or shared storage.
* **Missing or unreadable credential:** if the lock is on but no PIN data exists anywhere (for example after data was restored to a new phone), the lock is switched off with a notice so you are not locked out forever. If secure storage is only temporarily unreadable, you get a retry message and no bypass.
* **Unreadable lock settings (fail closed):** if the lock settings themselves (PIN on/off, timeout) cannot be read, the app is **not** treated as "PIN disabled". It stays locked and shows "নিরাপত্তা সেটিং পড়া যাচ্ছে না" with a retry button (it also retries automatically when the app returns to the foreground). It opens only after the settings are read successfully; if a PIN is then enabled, the normal PIN screen follows. (Covered by Flutter tests and CI Run #32.)

### Locking behaviour

The lock sits above the app's Navigator, so pushed screens, dialogs and bottom sheets are covered too.

| Timeout setting | Behaviour |
|---|---|
| Immediately | Any trip to the background locks the app. |
| 30 seconds / 1 minute / 5 minutes | Locks if the app was in the background at least that long. |
| Never | Background trips never lock; only a fresh app start does. |

* With a PIN on, the app always starts locked.
* Users who had a PIN before the timeout feature existed have no stored choice and get **Never** (the previous behaviour). A newly created PIN defaults to **1 minute**.
* While the app is inactive or in the background, its content is hidden behind a plain cover, and while locked the real screens are removed from painting, touch handling and accessibility. They stay in memory so unsaved input is not lost.
* Time is measured with the wall clock; if the clock is set backwards while the app is away, the app locks.
* A short interruption (for example a system dialog) covers the screen but does not start the timeout.
* Picking a file or photo, or sharing, counts as leaving the app.

### Logging

The general logger (`appLog`) prints only the exception type, and only in debug builds. A separate diagnostic logger (`logDiagnostic`, used for Google sign-in and the Drive token step) also works in release builds and logs only the exception type, the plugin error code and a sanitised message (e-mail addresses and token-like strings removed, truncated); a failed Google sign-in shows that same short description on screen. PINs, amounts, notes, names and backup contents are never passed to either logger. Other raw exception text is not shown to users.

### Security Notes

This is a convenience lock for a personal app, not a hardened security product.

* A 4-digit PIN has only 10,000 possibilities. If someone obtained the hash, PBKDF2 would not stop an offline guess. The protection comes from keeping the hash in Keystore-backed storage and from throttling.
* Throttling runs inside the app and its counters live in SharedPreferences. It does not protect against someone with full control of the device.
* There is no biometric unlock.
* The SQLite database and SharedPreferences remain app-private but are not encrypted at the application layer. New portable backup exports and emergency snapshots are encrypted; older plaintext v1/v2 backup files remain supported for import. The PIN lock guards the app's screens, not the raw database files.
* Screenshots and the recent-apps thumbnail are **not** blocked (no secure-window flag is set). The cover shown when the app leaves the foreground is best-effort; Android may take its snapshot before it is drawn.
* Turning the PIN off from Profile asks for confirmation but does not ask for the PIN.
* Android Auto Backup is not disabled. Only the secure-storage file is excluded from it (`backup_rules.xml`, `data_extraction_rules.xml`), so the database and preferences are not excluded from system backups.

---

## Input & data safety

* **Amount parsing** (`Money.parse`) never throws. It accepts plain numbers, decimals, comma-grouped numbers, a leading ৳, and **Bengali digits** (০–৯). It rejects empty input, negative values, text, exponent notation (`1e5`), NaN and Infinity, zero (unless explicitly allowed), and values above 999,999,999.99. Results are rounded to 2 decimals. Invalid input shows a Bengali message instead of a technical error.
* Add transaction, Edit transaction and the debt-entry form all use this parser. Every debt principal entry is mirrored into the main Income/Expense ledger, so it contributes to the overall Balance. A "gave" entry becomes an Expense; a "received" entry becomes Income.
* **Category vs. type:** in Add, switching Income ↔ Expense clears the selected category, and saving requires a category of the current type that still exists. In Edit, if the type was changed, a new category must be chosen; the old category is never kept silently. Edit applies the same amount rules as Add.
* **Saving guards:** Add, Edit and the debt form ignore repeated taps while a save is running, and save failures show a friendly message.
* **Debt person archive:** long-pressing a person archives them. They disappear from the active list, but all debt transactions and linked main-ledger entries remain intact. The archive marker is included in backups and an archived state wins during cross-device Merge.
* **Linked entries:** a debt entry and its optional ledger entry are created together in one transaction, and deleting the debt entry removes its ledger entry. The ledger entry cannot be edited or deleted on its own: the UI blocks it, and the transaction provider refuses it by checking the **stored** row (so a stale copy cannot bypass the rule).
* **Display formatting:** `Money.format` shows Bangladeshi lakh/crore grouping (for example ৳10,00,000) without changing stored values, but it is currently used only on the debt screens.

---

## Android configuration

Only values found in the project files are listed.

| Item | Value | Where |
|---|---|---|
| Application ID / namespace | `com.ilovetajul.financeflow` | `android/app/build.gradle` |
| App version | `1.0.0+1` | `pubspec.yaml` |
| Flutter | `3.19.0` (stable) | CI workflow |
| Dart SDK constraint | `>=3.2.0 <4.0.0` (Flutter 3.19.0 bundles Dart 3.3.x; CI prints the exact version) | `pubspec.yaml` |
| Java | 17 (JDK used by CI); Java/Kotlin target level 1.8 | CI workflow, `app/build.gradle` |
| Gradle | `7.6.3` | `gradle-wrapper.properties` |
| Android Gradle Plugin | `7.3.0` | `android/settings.gradle` |
| Kotlin | `1.8.10` (declared once, in `settings.gradle`) | `android/settings.gradle` |
| minSdk | the larger of Flutter's default and `21` | `app/build.gradle` |
| compileSdk / targetSdk | taken from the Flutter Gradle plugin | `app/build.gradle` |

Notes:

* `gradlew` and the Gradle wrapper JAR are not committed; the Flutter tool creates them on the first build.
* **Release signing:** GitHub Actions Run #40 confirmed all four signing values were present, built the release APKs with the configured release keystore, and verified that the universal and ABI-split APKs used the same certificate. The keystore itself remains outside the repository. See [`docs/RELEASE_SIGNING.md`](docs/RELEASE_SIGNING.md).
* The app uses Android's document/photo pickers for user-selected files and photos; broad shared-storage permissions are being removed as part of Phase 3.
* The FileProvider exposes only app-private files and cache; it is not exported.

---

## Google Drive backup

**Status:** Drive snapshot transport is implemented and covered by automated service tests. A previous manual sign-in/backup test succeeded with the old placeholder package, but live Google OAuth has not yet been re-tested with the new production package ID. CI cannot validate external Google Cloud OAuth configuration.

What the code does: `GoogleSignIn` requests the scopes `email` and `https://www.googleapis.com/auth/drive.appdata`, then calls the Drive REST API directly (via `package:http`) to create separate snapshots and read the selected backup in the hidden app-data folder. No `clientId` or `serverClientId` is passed.

What you must set up outside the repository:

1. Enable the **Google Drive API** in your Google Cloud project.
2. Configure the OAuth consent screen with the `drive.appdata` scope (in *Testing* status, add your account as a test user).
3. Create an **Android-type OAuth client** for package `com.ilovetajul.financeflow` and the SHA-1 fingerprint of the key that signs the APK you install.

Things to know:

* There is no `google-services.json` in the app: no Google Services plugin or Firebase dependency is used. Native Android Google Sign-In relies on an Android-type OAuth client (package ID + signing-certificate SHA-1), not a Firebase config file.
* CI Run #40 used the configured stable release keystore. Its certificate SHA-1 must be registered on an Android OAuth client for `com.ilovetajul.financeflow` in Google Cloud (see `docs/RELEASE_SIGNING.md`). If Play App Signing is enabled, also register the Play app-signing certificate SHA-1. Changing the application ID means an old `com.example.financeflow` install is a separate app; export a local backup before switching if you need to move its data.
* If sign-in is not configured, local backup and restore still work.

More detail: [`docs/GOOGLE_DRIVE_SETUP.md`](docs/GOOGLE_DRIVE_SETUP.md).

---

## Project structure

```text
.
├── .gitignore                       # keeps signing material out of git
├── .github/workflows/build.yml      # CI: verify + build + size report
├── android/                         # Android project (Gradle files, manifest, resources)
│   ├── app/build.gradle             # incl. release signing (env / key.properties)
│   ├── key.properties.example       # placeholders only
│   ├── app/src/main/kotlin/.../MainActivity.kt by the build
│   ├── app/src/main/AndroidManifest.xml
│   ├── app/src/main/kotlin/com/example/financeflow/MainActivity.kt
│   ├── app/src/main/res/xml/        # backup_rules, data_extraction_rules, file_paths
│   ├── build.gradle
│   ├── settings.gradle              # AGP + Kotlin versions
│   └── gradle/wrapper/gradle-wrapper.properties
├── assets/fonts/                    # Noto Sans Bengali (regular, bold)
├── docs/GOOGLE_DRIVE_SETUP.md
├── docs/RELEASE_SIGNING.md
├── lib/
│   ├── main.dart                    # app entry; lock layer + startup gate
│   ├── app/                         # theme, bootstrap (DB open + migration, retry screen)
│   ├── core/                        # money parsing/formatting, safe logger, app info
│   ├── data/
│   │   ├── local/                   # database_helper (schema v4), migration_service
│   │   ├── backup/                  # backup_service (build, validate, restore)
│   │   └── security/                # pin_service, app_lock_controller, lock_timeout, secret_store
│   ├── domain/                      # models (transaction, debt), default categories
│   └── presentation/
│       ├── debt_linked_guard.dart   # blocks UI edits/deletes of debt-linked ledger entries
│       ├── providers/               # Riverpod providers (transactions, debt, security)
│       └── screens/                 # home, add/edit, categories, reports, search,
│                                    # debt, backup, profile, lock, pdf_export
├── test/                            # unit and widget tests
└── pubspec.yaml
```

---

## Setup

Prerequisites: [Flutter 3.19.0](https://docs.flutter.dev/get-started/install), a JDK 17, and the Android SDK (an emulator or a phone with USB debugging).

```bash
# 1. Get the code
git clone <your-repository-url>
cd <repository-folder>

# 2. Check the toolchain (expect Flutter 3.19.0)
flutter --version

# 3. Install dependencies
flutter pub get

# 4. Static analysis
flutter analyze

# 5. Tests
flutter test

# 6. Run on a connected device or emulator
flutter run

# 7. Build APKs
flutter build apk --debug
flutter build apk --release
flutter build apk --release --split-per-abi   # one smaller APK per CPU type
```

APKs are written to `build/app/outputs/flutter-apk/`.

The database tests use `sqflite_common_ffi`, which needs the SQLite library on the machine running the tests. On Linux: `sudo apt-get install libsqlite3-dev` (CI does this).

---

## Testing & CI

### Automated tests

`flutter test` runs the files in `test/`. The table counts `test(...)` / `testWidgets(...)` **declarations** in the source: **153 declared cases in 9 files**. These are **not** executed or passed results and not a coverage figure, and loops inside a test are not counted separately. Before the Phase-1 patch the suite passed in CI; the tests added or changed by the Phase-1 patch (`debt_linked_transactions_test.dart`, `lock_settings_notifier_test.dart`, and the new cases in `backup_service_test.dart`, `app_lock_controller_test.dart` and `app_lock_widget_test.dart`) have **never been executed**.

| File | Declared cases | What it covers |
|---|---|---|
| `money_test.dart` | 9 | Amount parsing (Bengali digits, commas, empty, invalid, zero, negative, too large, rounding) and Bangladeshi number formatting. |
| `database_test.dart` | 13 | Transaction add/edit/delete; null-note handling; debt balance; foreign key; person archive and history preservation; explicit cascade helper rollback; linked ledger entries; atomic debt + ledger insert; v1 → v2 schema migration; SharedPreferences → SQLite migration (including orphans and corrupt data). |
| `backup_service_test.dart` | 24 | Backup contents and file name; PIN data never exported; validation (garbage, missing parts, bad amounts/dates/types, duplicate IDs, dangling references, newer version); legacy upgrade; Replace and Merge; emergency backup; rollback on failure; date preservation; **Merge ID conflicts** (same ID with same/different content, `sourceId` pointing at a conflicted record, normal merge, Replace unaffected, per-record-type conflicts, cosmetic differences ignored). |
| `pin_service_test.dart` | 34 | PBKDF2 test vectors; hash-only storage; legacy-PIN migration and no-lock-out cases; wrong-attempt throttling; missing/unreadable credential; timeout setting. |
| `app_lock_controller_test.dart` | 30 | Cold start, every timeout at its boundary, clock moved backwards, unlock, setting changes, and the fail-closed state (unreadable settings), including that the controller itself stays locked even if a caller omits the `settingsUnavailable` flag. |
| `app_lock_widget_test.dart` | 17 | Lock screen and content hiding, background/return behaviour, pushed screens staying covered, legacy PIN, credential-missing notice, throttled input, and fail-closed behaviour when the settings cannot be read (retry, automatic retry, failure while the app is open). |
| `lock_settings_notifier_test.dart` | 6 | Lock settings loading: PIN disabled/enabled, read failure flagged (never read as "PIN disabled"), recovery. |
| `debt_linked_transactions_test.dart` | 12 | Debt-linked ledger entries cannot be edited or deleted through the provider (including a stale-copy bypass attempt); ordinary entries still can; deleting a debt entry removes its linked entry; archiving a person preserves linked entries; Edit screen notice and the swipe-delete guard. |
| `app_log_test.dart` | 8 | Privacy-safe error description used for Google sign-in diagnostics (keeps error codes, removes e-mails and tokens, truncates). |
| **Total** | **153** | **Declared cases only; not executed or passed results.** |

Not covered by automated tests: most screens' own logic (dashboard, reports, search, add form, debt UI), the category provider, Google Drive, PDF export, the Gradle release-signing logic, and the CI signing step beyond local simulation.

### GitHub Actions

Workflow: `.github/workflows/build.yml`, job **verify** (Ubuntu). It runs on pushes to `main`, on pull requests, and manually ("Run workflow"). It uses Java 17 (Zulu) and Flutter 3.19.0 (stable).

Before the required steps, **Prepare release signing** writes the keystore from GitHub Secrets when all four exist (nothing is printed; it fails if only some exist; with none, the debug key is used), and **Remove signing material** deletes it at the end.

Required verification steps:

1. Environment versions (Flutter, Dart, Java, Gradle wrapper setting, plugin versions)
2. `flutter pub get`
3. Dependency tree (`flutter pub deps --style=compact`)
4. `flutter analyze`
5. `flutter test` (full suite, with a JSON result file)
6. Debug APK build
7. Release APK build
8. Gradle / Kotlin versions resolved: reads the running Gradle and JVM, the Android Gradle Plugin and Kotlin versions from Gradle output and the built APK, and compares them with 7.6.3 / 17 / 7.3.0 / 1.8.10. It fails if a version differs or cannot be determined.
9. APK package ID: both debug and release APKs must be `com.ilovetajul.financeflow`.

Informational steps (not part of the pass/fail decision): a Kotlin/Gradle log scan; a preserved copy of the universal release APK; a release build with `--analyze-size` (arm64); a release build with `--split-per-abi`; and an **APK size report** written to the run summary.

**Verification status:** Phase-1 Run #32 and Phase-2 Run #40 passed all required CI gates. Phase 3 is changing the package ID and Android toolchain; its new build configuration must pass a fresh CI run before it is considered verified.

How to read a run:

* Most steps use `continue-on-error`, so every step runs and logs are collected. This also means a failed step can look green in the step list. The **Final verification gate** (last step) reads the real outcome of the nine required steps and fails the job if any did not succeed.
* The run's **Summary** page shows a PASS/FAIL table, test totals per file, failed test names, the resolved versions and the size report.
* Artifacts: `verification-logs` (all logs) and `financeflow-release-apks` (universal and per-ABI release APKs). The debug APK is not published as a download.

---

## Known Limitations

**Backup and security**

* The SQLite database and SharedPreferences remain app-private but are not encrypted at the application layer. New portable backup exports and emergency snapshots are encrypted. Older plaintext backup files remain supported for restore.
* Emergency backups live in the app's private storage and no screen shows or exports them.
* Restore atomicity covers the SQLite database. The profile name/phone are applied after it commits; a failure there is ignored.
* Merge cannot recognise duplicates that have different IDs but the same content. Because ID conflicts are refused for the whole merge, a category renamed on one side (same ID, different name) also blocks a Merge; use Replace All in that case.
* Format v3 encrypted portable backups include profile and debt-person images from the managed media directory; images outside that directory are intentionally omitted.
* Drive snapshots are retained without automatic cleanup and consume Drive storage. Older app versions cannot see the new snapshots and may still overwrite the old fixed-name backup. The automatic backup only runs when already signed in. No backup format or database schema changes are required.
* The PIN is 4 digits, there is no biometric unlock, screenshots are not blocked, and turning the PIN off does not ask for it.
* The manifest still contains legacy storage permissions and the FileProvider path configuration needs a separate security review. Unused Android video/audio media permissions have been removed.
* Release builds use the debug signing key until the release-signing secrets are configured (see above).

**Data and UI**

* Amounts are floating-point `REAL` values (rounded to 2 decimals on input), not integer minor units.
* Lakh/crore formatting is used only on the debt screens; other screens format amounts themselves.
* Reports: the totals and savings rate follow the month selected on Home, but the spending breakdown and category details use **all** expense transactions.
* The Home screen shows a single net debt figure, not separate receivable and payable totals.
* PDF export is linked from Reports; PDF layout and Bengali glyph rendering still need physical-device checks.
* Debt entries can be deleted but there is no screen to edit them. Debt entries created by older versions with the main-ledger option are not linked to their ledger entry (no `sourceId`), so deleting them does not remove it, and those older ledger entries are **not** protected from editing or deleting.
* Archiving has confirmation; archived people are hidden from the active list. A dedicated archive-management/unarchive screen is not yet implemented.
* The theme refers to a `Syne` font family that is not bundled, so the platform default font is used.
* Single currency (৳), dark theme only, portrait only; text is hard-coded (no localization framework).

**Phase-1 patch: remaining risks**

* Older ledger entries created before `sourceId` existed cannot be identified as debt-generated, so they are **not** protected and remain editable and deletable like normal transactions.
* Merge ID-conflict refusal is intentionally strict: any conflict refuses the whole merge (for example a category renamed on one side blocks it; use Replace All). Duplicates with different IDs but identical content are still not recognised.
* The fail-closed App Lock behaviour has not yet been executed by Flutter tests or CI. If the settings stay unreadable, the app stays locked by design.
* The release-signing configuration has not been verified by an actual Gradle build, and no production keystore exists yet.
* Google Drive was verified manually before the Phase-1 patch; the Phase-1 changes have not been regression-tested against it.

**Project housekeeping**

* Declared in `pubspec.yaml` but not imported anywhere in `lib/` or `test/`: `hive_flutter`, `flutter_animate`, `intl`, `printing`, `cupertino_icons`. Nothing has been removed yet.
* `lib/presentation/screens/dashboard/all_transactions_screen.dart` is not referenced; the app uses `screens/all_transactions/all_transactions_screen.dart`. That unused duplicate was not given the debt-linked guard, so its swipe-delete remains **unguarded at UI level** (the provider would still refuse, which would break that list's swipe if it were ever wired in).
* The unused non-atomic `TransactionNotifier.restoreAll` / `DatabaseHelper.deleteAll` path has been removed; backup restoration must use `BackupService.restore` (validated and atomic).
* `AppInfo.version` (used in backup files) is a constant that must be kept in sync with `pubspec.yaml` by hand.

---

## Development Status

**Completed** (present in the repository)

* SQLite schema v2 and migration (additive v1 → v2, plus a verified, retryable SharedPreferences → SQLite data migration)
* Backup/restore (versioned JSON, validation, Replace/Merge, emergency backup, atomic restore)
* PIN security (salted hash in secure storage, legacy PIN migration, wrong-PIN throttling)
* App Lock (background lock with configurable timeout, privacy cover)
* Google Drive snapshot transport and encrypted manual/opt-in automatic backup implementation
* Encrypted portable backup and encrypted device-local emergency snapshot implementation
* PDF export navigation from Reports
* Google Drive manual verification (connect, upload and use, on a CI-built APK, before the Phase-1 patch)
* CI infrastructure (GitHub Actions verify/build/size workflow; a previous run passed the required checks)
* APK size measurement (previous CI run; see [APK size](#apk-size))
* Debt person deletion without orphan records; linked ledger entries; safe amount parsing and category/type validation on Add and Edit
* Android project files (Gradle, manifest, resources, launcher icons) committed
* Automated tests: 9 files, 153 **declared** cases (not executed results)
* Phase-1 code changes (written; see below)

**Phase-1 status: implemented in code, awaiting actual CI verification**

* Debt-linked ledger entries protected from independent edit/delete
* Merge refuses ID conflicts (atomic, with a clear message)
* App Lock fails closed when the security settings cannot be read
* Release-signing support through GitHub Secrets / `key.properties` (no keystore in the repository)
* `flutter analyze`, `flutter test` and the Android build have **not been run** on these changes

**Not started**

* **Step 5: UX improvements** (from the original upgrade plan: undo for deleted transactions, clearer loading and empty states, consistent currency formatting on every screen)
* **Step 6: advanced / optional features** (recurring transactions, payment methods, accounts/wallets, monthly summary with custom date ranges, separate receivable/payable totals on Home)
* Other not implemented: editing of debt entries; linking the PDF export screen into the navigation

**Production preparation still pending**

* Create a stable production release keystore
* Configure the four GitHub Secrets
* Run CI with real release signing
* Register the release SHA-1 in Google Cloud
* Eventually prepare a Play Store AAB

---

## APK size

Measured sizes from a **previous CI run** (before the Phase-1 patch). They are **not** measurements of the current Phase-1 patch, which has not been built or measured. Figures were supplied by the maintainer from that run's size report; 1 MB = 1,000,000 bytes, 1 MiB = 1,048,576 bytes.

| APK | Size (bytes) | MB | MiB |
|---|---|---|---|
| Universal/Fat Release APK | 23,445,584 | 23.45 | 22.36 |
| ARM64 Release APK (`--split-per-abi`) | 8,899,892 | 8.90 | 8.49 |
| ARMv7 Release APK (`--split-per-abi`) | 8,485,956 | 8.49 | 8.09 |
| x86_64 Release APK (`--split-per-abi`) | 9,049,732 | 9.05 | 8.63 |
| ARM64 Release APK (`--analyze-size` build) | 8,899,947 | 8.90 | 8.49 |
| Debug APK | 154,490,865 | 154.49 | 147.33 |

The debug APK is far larger than any release APK by nature; that is not a release-size problem. The CI workflow builds the universal and per-ABI release APKs and writes an "APK size report" to each run's Summary page, so newer measurements will appear there; none have been recorded for the current patch.

---

## License

The repository does not contain a license file.
