# NativeBudget development

Reference: Finance PWA v4.1. Target: native SwiftUI on iPhone, Xcode 27 Actions with unsigned IPA, Windows/Sideloadly, offline use. Keep financial data and signing material outside this public repository.

## Visual and interaction references

The user's Kakeibo screen recordings in the chats “NativeBudget Update” and “Recreate Kakeibo iOS App” are the primary design reference. Keep NativeBudget's own artwork and palette. Prefer direct controls inside the relevant card over generic settings menus. Preserve quick entry for routine transactions. These observations describe target behavior, including work still pending.

- Dec 9, 11:20:20 PM, 00:15–00:38. Budget shows category icons around the ring and a percentage in the center. Tracking puts the remaining amount in the center, with recorded, upcoming and remaining amounts below. Forecast marks today on the chart. The same clip shows Stats and Projection at 00:45–00:52.
- Dec 10, 2:05:39 AM, 00:08–00:15. The Calendar header collapses to the month on scroll. Selecting a day reveals its net, an add action and icon-led transactions inline. Recurring actions sit below the day details.
- Dec 10, 2:00:05 AM, 00:01–00:10. Categories form a scrollable three-column grid with colored icons, a selected checkmark and a persistent bottom action.
- Dec 10, 2:00:58 AM, 00:04–00:28. Starting a recurring expense from Groceries carries the category forward. Frequency choices lead to a month and day grid, optional date bounds and a confirmation showing when the first payment is due.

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
| Calendar and Forecast | Month/year navigation, Today, recorded and scheduled markers and legend, selected-day totals, cumulative net and date selection. | Large text can truncate the header and controls. Negative forecast balances use the positive color. Verify on device. |
| Recurrence | Two-step editor with recent merchant and category suggestions. Calendar supports all four types, occurrence details, editing, pause and recording. | Dedicated transfer schedules and on-device verification. |
| Activity | Single-screen entry, optional details, four Kakeibo category shortcuts, repeat from History, merchant suggestions and bulk categorization within the selected period. Search, filters, merchant rules, split editing, reset and exclusion. | Trip linking during entry, split-aware filters and on-device testing of the new editor and review sheet. |
| Goals and stats | Goals, wishlist, reimbursements, loans, projections, trip date/tag tracking, category, merchant, weekly and monthly views | Match detailed PWA goal and reporting interactions. Hierarchical Sankey still uses the existing simplified native diagram. |
| Appearance and icon | Original wallet art, asset metadata, theme settings, native haptics, ring and forecast interaction | Rendered SwiftUI comparison across orientations and Dynamic Type. |
| Apple Pay | Preconfigured Record Budget Payment action, in-app setup for iOS 27 and earlier, optional card/date/ID, local EUR ledger with merchant rules, and CSV import. | Verify discovery in the Sideloadly build, the Wallet trigger on a real tap and card/amount values. A shareable iOS 27 automation template needs to be authored and exported from Shortcuts after the action is available. No deduplication across the two ingestion routes. FinanceKit requires an approved entitlement and eligible App Store distribution. |
| Widgets | Home and Lock Screen widget uses current custom period with shared signing. | Check widget refresh on iPhone. Free-account private storage cannot be read by an extension. |
| Legacy settings | Account, transfer, and portfolio fields retained for backup compatibility as in v4.1 | A dedicated Wealth tab appears in the recordings. Account and transfer management remain inactive in the Finance PWA reference. |

## Entry and category behavior

- New transactions accept an amount and either a category or a name. A missing name uses the selected category. The four shortcuts save ordinary categories, so they work with the existing group editor and backup format.
- New entries and schedules suggest an expense rule first, then a single consistent category for the same merchant and type. Explicit choices win. History stays on device. A long press in Activity opens Repeat transaction with the selected period's default date and a separate save step.
- Activity groups uncategorized, unsplit expenses for the current period. Users can expand a merchant to inspect individual payments. Applying choices updates the selected rows in one save. Generic Apple Pay and Correction labels stay separate. Batch choices do not create merchant rules.

## Verification

- [Tracking direction build](https://github.com/KLINKOVSKI/NativeBudget/actions/runs/48998422041) passed core tests, app and widget compilation, and unsigned IPA packaging. Purchase and Refund determine the sign of manual expenses. Tracking lists credits for review. CSV sign changes require confirmation for existing expense rows and reverse their split amounts too. Verified €1,000 income with a €100 purchase (€900 left) or refund (€1,100 left) for manual entries and both CSV conventions. Verify the correction UI on device. Existing credits require review because a signed amount alone cannot distinguish a real refund from an incorrectly imported purchase.

- [Quick entry and merchant review build](https://github.com/KLINKOVSKI/NativeBudget/actions/runs/48997596435) passed the Foundation suite, unsigned app and widget build, and IPA packaging. New checks cover merchant matching, transaction types, conflicting categories, split exclusion, recents and rule precedence. Device interaction tests are pending.

- Baseline `96530ee`, Actions run #4 (`48911972266`), passed on Xcode 27.1 and uploaded an unsigned IPA. Its log reports unassigned icon artwork. Asset metadata is now present in source.
- This revision passed Foundation core checks on Linux Swift 6.2.1 with warnings treated as errors. Coverage includes CSV repair, skipped rows, signatures, corrections, legacy IDs, backup round trip, splits, inherited targets, recurrence dates, amortization and projection.
- The original PWA loaded a Swift-generated backup and reported the expected edited purchase, correction, manual entry, theme and start day. Its JavaScript schedule, Chromium browser integration and portrait/landscape layout tests passed.
- Swift syntax parsing, project source references, plist/asset metadata and diff whitespace checks passed. Xcode type-check, simulator rendering, device storage and signing checks are pending. GitHub returned HTTP 403 on branch creation and the browser had no signed-in account.
- Recording-driven update: all seven Foundation test groups and Swift syntax checks passed. On-device checks pending for the date range, recurring controls, Shortcuts discovery, iOS 27 setup steps and live Wallet capture.
- GitHub Actions run #5 (`48918144914`) passed on Xcode 27.1 for `2fc3b0f`, the Apple Pay revision. The new UI changes build on that revision.
- The UI revision passed all eight Foundation test groups and Swift syntax parsing. The new tests cover headerless semicolon-separated Wallet rows with a leading blank line and decimal commas, plus preset, imported, and previously used categories. Xcode build and on-device UI and Files tests are pending.
