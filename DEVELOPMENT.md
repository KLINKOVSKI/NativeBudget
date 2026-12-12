# NativeBudget development

Reference: Finance PWA v4.1. Target: native SwiftUI on iPhone, Xcode 27 Actions with unsigned IPA, Windows/Sideloadly, offline use. Keep financial data and signing material outside this public repository.

## Architecture

- `App/` contains the four SwiftUI tabs and native editors. `Shared/BudgetCore.swift`, `FinanceBackup.swift` and `SchedulePattern.swift` are Foundation-only and run in the CI test executable.
- SwiftData keeps the ledger, exclusions, recurrence and source backup in the existing `Budget.store`. The app and payment intent use the App Group when available and fall back to private Application Support. The widget opens shared storage only. Do not change bundle, team or group identifiers during an install without testing migration.
- CSV import keeps signed source rows and occurrence-count IDs. Native edits stay on materialized entries. The original CSV is archived for reset and interoperable export. Legacy IDs are checked to keep old edits and exclusions from duplicating purchases.
- JSON import merges ledger records without overwriting existing native transactions and loads the backup's planning and appearance settings. Export preserves PWA state fields and reflects native ledger, planning and schedule edits in the PWA envelope. Selected-file data is processed locally.

## Feature checklist

| Area | Implemented in source | Remaining parity or verification |
| --- | --- | --- |
| Wallet CSV | Files and paste review, localized dates and amounts, row repair and skip counts, cumulative deduplication, signed refunds, exclusions, reset, sign setting | Test on iPhone with the actual cumulative file and preserve user edits through upgrade. Old absolute-value rows are not silently rewritten on reimport. |
| Backup and CSV export | Version-3 envelope and state-only input, embedded CSV, overrides and splits, native ledger export, schema-compatible planning and recurrence fields | Verify Files import/export and SwiftData migration on device. Test mixed pre-existing native/PWA data beyond synthetic fixtures. |
| Budget and Tracking | Custom period chooser, refreshed header and tab bar, salary schedule, allowance, group targets and icons, searchable group manager with a visual group editor, settlement and ring breakdown. | Complete allocation editor, compact scrolling header and metric drilldowns shown in the recordings. |
| Calendar and Forecast | Custom-period Calendar with recorded and scheduled markers, a legend, separate day totals, a Today shortcut, and year navigation with period drill-down. Forecast shows cumulative net and recorded net for the selected period. | Group-specific calendar artwork from the PWA reference and iPhone checks for custom periods, VoiceOver, and Dynamic Type. |
| Recurrence | Two-step editor with category tiles, interval units, date bounds, and weekday or month filters. Calendar lists expense, income, savings and investment schedules and seeds new rules from the selected date. Occurrence details show date, type, category and amount, with actions to record or edit the schedule. | Verify recording, pause and resume, and reopening schedules on iPhone. Dedicated account-to-account transfer schedules still depend on account and transfer management. |
| Activity | Three-step entry, searchable preset and custom categories, history, search and filters, merchant rules, notes, subcategories, split editing, reset and exclusion. | Trip linking during entry. Verify gestures, Dynamic Type and Files provider behavior on iPhone. |
| Goals and stats | Goals, wishlist, reimbursements, loans, projections, trip date/tag tracking, category, merchant, weekly and monthly views | Match detailed PWA goal and reporting interactions. Hierarchical Sankey still uses the existing simplified native diagram. |
| Appearance and icon | Original wallet art, asset metadata, theme settings, native haptics, ring and forecast interaction | Rendered SwiftUI comparison across orientations and Dynamic Type. |
| Apple Pay | Preconfigured Record Budget Payment action, in-app setup for iOS 27 and earlier, optional card/date/ID, local EUR ledger with merchant rules, and CSV import. | Verify discovery in the Sideloadly build, the Wallet trigger on a real tap and card/amount values. A shareable iOS 27 automation template needs to be authored and exported from Shortcuts after the action is available. No deduplication across the two ingestion routes. FinanceKit requires an approved entitlement and eligible App Store distribution. |
| Widgets | Home and Lock Screen widget uses current custom period with shared signing. | Check widget refresh on iPhone. Free-account private storage cannot be read by an extension. |
| Legacy settings | Account, transfer, and portfolio fields retained for backup compatibility as in v4.1 | A dedicated Wealth tab appears in the recordings. Account and transfer management remain inactive in the Finance PWA reference. |

## Verification

- Baseline `96530ee`, Actions run #4 (`48911972266`), passed on Xcode 27.1 and uploaded an unsigned IPA. Its log reports unassigned icon artwork. Asset metadata is now present in source.
- This revision passed Foundation core checks on Linux Swift 6.2.1 with warnings treated as errors. Coverage includes CSV repair, skipped rows, signatures, corrections, legacy IDs, backup round trip, splits, inherited targets, recurrence dates, amortization and projection.
- The original PWA loaded a Swift-generated backup and reported the expected edited purchase, correction, manual entry, theme and start day. Its JavaScript schedule, Chromium browser integration and portrait/landscape layout tests passed.
- Swift syntax parsing, project source references, plist/asset metadata and diff whitespace checks passed. Xcode type-check, simulator rendering, device storage and signing checks are pending. GitHub returned HTTP 403 on branch creation and the browser had no signed-in account.
- Recording-driven update: all seven Foundation test groups and Swift syntax checks passed. On-device checks pending for the date range, recurring controls, Shortcuts discovery, iOS 27 setup steps and live Wallet capture.
- GitHub Actions run #5 (`48918144914`) passed on Xcode 27.1 for `2fc3b0f`, the Apple Pay revision. The new UI changes build on that revision.
- The UI revision passed all eight Foundation test groups and Swift syntax parsing. The new tests cover headerless semicolon-separated Wallet rows with a leading blank line and decimal commas, plus preset, imported, and previously used categories. Xcode build and on-device UI and Files tests are pending.
- The Calendar and recurring payments source passed the Foundation core suite and the unsigned iPhone app and widget build on Xcode 27. The verification run used a separate branch with a temporary push trigger and produced an unsigned IPA. The feature branch uses the existing workflow configuration. [GitHub Actions run](https://github.com/KLINKOVSKI/NativeBudget/actions/runs/48988372799)
- The Calendar and recurrence changes are limited to SwiftUI. The Apple Pay Shortcut, semicolon-separated Budget.csv import, SwiftData schema, occurrence identifiers, and backup format retain the existing implementations. iPhone interaction and migration checks remain pending.
