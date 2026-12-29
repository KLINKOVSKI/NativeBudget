# NativeBudget development

Reference: Finance PWA v4.1. Target: native SwiftUI on iPhone, Xcode 27 Actions with unsigned IPA, Windows/Sideloadly, offline use. Keep financial data and signing material outside this public repository.

## Visual and interaction references

The user's Kakeibo screen recordings in the chats “NativeBudget Update” and “Recreate Kakeibo iOS App” are the primary design reference. Keep NativeBudget's own artwork and palette. Prefer direct controls inside the relevant card over generic settings menus. Preserve quick entry for routine transactions. These observations describe target behavior, including work still pending.

- Dec 9, 11:20:20 PM, 00:15–00:38. Budget shows category icons around the ring and a percentage in the center. Tracking puts the remaining amount in the center, with recorded, upcoming and remaining amounts below. Forecast marks today on the chart. The same clip shows Stats and Projection at 00:45–00:52.
- Dec 10, 2:05:39 AM, 00:08–00:15. The Calendar header collapses to the month on scroll. Selecting a day reveals its net, an add action and icon-led transactions inline. Recurring actions sit below the day details.
- Dec 10, 2:00:05 AM, 00:01–00:10. Categories form a scrollable three-column grid with colored icons, a selected checkmark and a persistent bottom action.
- Dec 10, 2:00:58 AM, 00:04–00:28. Starting a recurring expense from Groceries carries the category forward. Frequency choices lead to a month and day grid, optional date bounds and a confirmation showing when the first payment is due.

### Android reference walkthrough, 2026-12-12

Observed in Kakeibo on the emulator with a test ledger. These are reference behaviors, not changes to the Swift app.

- Setup asks for currency, salary and common costs one at a time. Each amount updates the remaining ring before confirmation. Fixed bills offer a day grid. Flexible categories offer weekly weekdays or a monthly allowance. Keep all steps skippable and guard percentages when income is zero. The reference displayed NaN when every step was skipped.
- Activity starts with the amount. Selecting a merchant suggestion filled the category and moved the checked tile to the front. The last screen grouped reimbursement, pay later, date, trip and recurrence under optional details. A transaction without an assigned account affected spending while leaving account balances unchanged.
- Budget shows planned allocation and the savings percentage. Tracking behaved like planned spending minus recorded and outstanding expenses, with income progress separate. A test purchase reduced remaining by its amount. Confirming one scheduled item moved it from upcoming to recorded and preserved the forecast closing balance. The cash-flow calculation uses expected income. Keep it separate from the Tracking spending limit.
- Calendar shows cash, pending expenses and upcoming income separately. A selected date expands in place with the day's net, an add action and individual entries. Recurring expenses, income and transfers remain accessible below. An occurrence opens its own detail screen with editable account, date and recurrence. The monthly editor pairs month selection with a day grid and optional bounds.
- Keep monthly limits independent of occurrence amounts. After assigning cash and confirming a daily item, the reference showed the daily amount as the monthly limit. Restoring the category budget preserved the daily rule and recovered the original Tracking remainder. Test this case, short months, rounding and duplicate confirmation in NativeBudget.
- Wealth and Forecast switch from sample data to account balances after manual cash setup. A net-worth goal reflected the new balance. Forecast flagged the first negative day. Stats separated income and expenses. Loan setup and data controls were inspected only. No paid plan was started. Native iPhone behavior and parity remain unverified.

## Architecture

- `App/` contains the five SwiftUI tabs and native editors. `Shared/BudgetCore.swift`, `FinanceBackup.swift` and `SchedulePattern.swift` are Foundation-only and run in the CI test executable.
- SwiftData keeps the ledger, exclusions, recurrence and source backup in the existing `Budget.store`. The app and payment intent use the App Group when available and fall back to private Application Support. The widget reads a separate summary and never opens the ledger. Do not change bundle, team or group identifiers during an install without testing migration.
- CSV import keeps signed source rows and occurrence-count IDs. Native edits stay on materialized entries. The original CSV is archived for reset and interoperable export. Legacy IDs are checked to keep old edits and exclusions from duplicating purchases.
- JSON import merges ledger records without overwriting existing native transactions and loads the backup's planning and appearance settings. Export preserves PWA state fields and reflects native ledger, planning and schedule edits in the PWA envelope. Selected-file data is processed locally.

## Feature checklist

| Area | Implemented in source | Remaining parity or verification |
| --- | --- | --- |
| Wallet CSV | Files and paste review, localized dates and amounts, row repair and skip counts, cumulative deduplication, signed refunds, exclusions, reset, sign setting | Test on iPhone with the actual cumulative file and preserve user edits through upgrade. Old absolute-value rows are not silently rewritten on reimport. |
| Backup and CSV export | Version-3 envelope and state-only input, embedded CSV, overrides and splits, native ledger export, schema-compatible planning and recurrence fields | Verify Files import/export and SwiftData migration on device. Test mixed pre-existing native/PWA data beyond synthetic fixtures. |
| Budget and Tracking | Custom period chooser, refreshed header and tab bar, salary schedule, allowance, group targets and icons, searchable group manager with a visual group editor, settlement and ring breakdown. | Verify compact header, allocation editor and group drilldowns on device. |
| Calendar and Forecast | Month/year navigation, Today, recorded and scheduled markers and legend, selected-day totals, cumulative net and date selection. | Large text can truncate the header and controls. Verify on device. |
| Recurrence | Two-step editor with recent merchant and category suggestions. Calendar supports all four types, occurrence details, editing, pause and recording. | Dedicated transfer schedules and on-device verification. |
| Activity | Amount-first entry, merchant suggestions, category grid, optional account and details, repeat from History, merchant suggestions and bulk categorization within the selected period. Search, filters, merchant rules, split editing, reset and exclusion. | Trip linking during entry and on-device testing of the new editor and review sheet. |
| Goals and stats | Goals, wishlist, reimbursements, loans, projections, trip date/tag tracking, category, merchant, weekly and monthly views | Match detailed PWA goal and reporting interactions. Sankey routes income through spending, saving and available branches to individual destinations. |
| Appearance and icon | Original wallet art, asset metadata, theme settings, native haptics, ring and forecast interaction | Rendered SwiftUI comparison across orientations and Dynamic Type. |
| Apple Pay | Preconfigured Record Budget Payment action, in-app setup for iOS 27 and earlier, optional card/date/ID, local EUR ledger with merchant rules, and CSV import. | Verify discovery in the Sideloadly build, the Wallet trigger on a real tap and card/amount values. A shareable iOS 27 automation template needs to be authored and exported from Shortcuts after the action is available. No deduplication across the two ingestion routes. FinanceKit requires an approved entitlement and eligible App Store distribution. |
| Widgets | Small and Wide show spending vs limits and open Tracking. Large keeps Expense and Income. Totals require a shared App Group or Keychain access group. | Check the receipt under Settings → Storage after re-signing and adding the widget on iPhone. |
| Wealth | Manual balances, transfers, account allocation and history, linked goals | Verify legacy balances and account assignments after backup restore. |

## Entry and category behavior

- New transactions accept an amount and either a category or a name. A missing name uses the selected category. The selected category appears first in the grid.
- New entries and schedules suggest an expense rule first, then a single consistent category for the same merchant and type. Explicit choices win. History stays on device. The repeat arrow in Activity opens Repeat transaction with the selected period's default date and a separate save step.
- Activity groups uncategorized, unsplit expenses for the current period. Users can expand a merchant to inspect individual payments. Applying choices updates the selected rows in one save. Generic Apple Pay and Correction labels stay separate. Batch choices do not create merchant rules.

## December 12 implementation

- Tracking shows the spending amount left after net purchases and pending expenses. Without an expense plan, it uses expected income less savings commitments. The large widget leads with Tracking and labels the separate posted balance as recorded net. Stats switches between expenses and income.
- Budget has a monthly amounts sheet with optional starter groups and a live allocation preview. Blank fields preserve existing targets. Merchant suggestions prioritize rules and history, then use exact local examples for expenses. Activity filters and group subtotals respect split categories.
- Calendar shows scheduled income, outflows and combined day net. Add a schedule directly from a day or group. The editor previews the next due date within a year and uses a day grid. Forecast marks today and warns about negative period net from zero.
- Remaining work includes testing Dynamic Type, navigation, calendar selection, group defaults and schedule confirmation on an iPhone. Account-backed Wealth, transfers and goal integration remain outside this revision. No SwiftData model, backup format, Wallet Shortcut or semicolon CSV changes.

## Motion and chart interactions

- The month stays visible while the Calendar, Budget and Forecast selector scrolls with the page. Swipe horizontally on the month to change periods or on the selector to change pages. Tab and schedule steps slide. The active controls use a moving highlight.
- Budget and Stats rings sweep in. Budget group icons are placed around the ring with overlapping icons omitted and all groups retained in the chip row. Forecast and Stats bars animate on entry. Drag across the bars or projection curve to read individual values.
- Reduce Motion skips custom sliding, scaling and chart entrances. On iPhone verify direction changes, scrolling and chart selection, larger text, and returning from sheets with Reduce Motion both on and off. No amount, recurrence or persistence changes in this UI pass.

## December 13 reference pass

- Wealth, Goals, Activity, Budget and Stats follow the Android walkthrough. Wealth opens first. Enter a starting balance for the first day of the selected month. Everyday and Credit make up cash. Savings, investments, property and loans also count toward net worth. Enter debt as negative.
- Account assignments are optional on new, edited and confirmed recurring transactions. Unassigned purchases affect spending only. Transfers change balances without adding spending. Account and transfer rows use the existing backup document. The optional nativeType and nativeNetWorth fields support account groups and linked goals.
- Goals, loans and projections are inline. Activity has cash tiles, three quick actions, and filtered totals that count only the selected split. Initial monthly setup has a live remaining ring. Calendar and Forecast use cash when available. Stats offers seven days, a period, a year or all transactions.
- Still pending on iPhone are gesture timing, keyboard and VoiceOver checks, backup round trips with real data and compact layouts. The chart artwork and onboarding are native interpretations. Transfer history editing, recurring transfers, pay-later and trip assignment during entry remain gaps. Forecast assumes pending items affect cash until recorded. Check assigned and unassigned confirmations separately.

## Second account follow-up

- Activity used to hide non-cash accounts even when created from that screen. Both account grids now list all groups. Only Everyday and Credit feed the cash header.
- Account saves reuse a draft ID on retry and read the row through a fresh SwiftData context before dismissing. A confirmation identifies the saved account. Regression coverage creates, serializes, reloads and edits two accounts. Verify both tabs and relaunch on device.

## Custom controls and tap targets

- Replaced system picker menus, segmented pickers, date fields, steppers, form lists and context menus with themed controls. Keep text editing, accessibility behavior, file access and destructive confirmations native. The shared controls live in App/BudgetControls.swift.
- Buttons use rectangular hit regions and at least 44 points of height. Seven-column grids use the available column width to avoid overlapping neighbors. Tab targets cover their entire column. Text entry includes the padded area. Activity repeat and schedule pause, resume and delete are visible actions.
- Verify edge taps and scrolling with one hand on iPhone. Exercise the month and year grids, transfer date limit, large text, VoiceOver, merchant rule ordering and keyboard dismissal. The layout follows the reference walkthrough. Pixel-level and on-device parity remain unverified.

## December 13 app-wide controls and motion review

- Audited SwiftUI actions throughout App. Full-width secondary actions use BudgetAction with a visible background and icon. Save, Edit, Cancel and Done use BudgetTool with accessible names. Navigation, month stepping, disclosures, filter types, recurring actions, dates and repeat-transaction controls have visible tap targets. System confirmation dialogs, alerts, document pickers and accessibility-only controls retain platform behavior.
- Compared the five Android tabs and recorded transitions for Budget, Calendar, Forecast, Tracking, Goals, Loans, Projection, Wealth, expense account selection, card/list switching and scheduled payments. Inspected the transfer sequence, account type, optional description, opening balance, transaction filters, Settings and My data. No purchase, destructive action or live transfer was made.
- Account cards snap horizontally. List and card selections advance with one tap. Transfer order is source, amount, destination, then an explicit review before saving. Adding an account includes skippable description suggestions. Goals defaults to expanded details, uses a fade between sections, and editor titles move with their pages. Preserved native artwork, the existing ledger, CSV import, Apple Pay Shortcut and backup schema.
- [Initial interaction recording](https://github.com/KLINKOVSKI/NativeBudget/actions/runs/49166389215) covered account selection and setup around 00:50–01:48, Calendar and Forecast around 02:12–02:32, goals and wealth around 02:46–03:02, and scheduled-payment details around 04:27–04:44. The monthly schedule exceeded the nested sheet width despite passing taps. Stacked month and day grids now replace the wide layout. The simulator suite checks the bounds of the first and last day buttons in the first row. The card transition captures Reduce Motion outside its sendable closure.
- Remaining checks include smaller iPhones, large accessibility text, physical swipe feel, VoiceOver, payment automation, external file pickers and destructive confirmations. Reference-only sign-in, paid screens, bank artwork, native sheet transitions and all variations of user data are outside the verified comparison. Exact animation timing is unverified.

## December 13 Income Stats and simulator gestures

- Checked Kakeibo's monthly Expense and Income switches, annual axis, empty state, selected day, and Housing slice on the Android emulator. Its totals count while bars grow. NativeBudget now animates the displayed total and average together, with exact accessibility amounts and a Reduce Motion fallback. Month and year navigation show neighboring periods. Annual Stats includes empty months. Year and All use a monthly average, counting elapsed calendar months through the current month for an active period.
- Stats defaults to the latest populated bucket. In the [first simulator run](https://github.com/KLINKOVSKI/NativeBudget/actions/runs/49141318364) and [repeat](https://github.com/KLINKOVSKI/NativeBudget/actions/runs/49142503691), a tap between income bars failed to change the selected transaction. The new touch layer uses actual bar centers, snaps Stats to visible values, and handles horizontal drags while allowing vertical scrolling. The wheel shows a nonblocking amount and share summary.
- Trips, Money flow and Cash forecast are full-width buttons with icons and press feedback. Related entry points for imports, reimbursements, wishlist and group detail use the same control.
- The shared scheme now includes simulator UI tests. The synthetic paid fixture contains a €3,700 salary, €150 bonus and separate €11.29 expense. The empty fixture only has planned income. Verification pushes capture key previews and the interaction recording. Manual workflow runs include the extended preview set. The tests do not change the real ledger, backup format, CSV handling or Apple Pay workflow.
- Remaining checks include physical finger accuracy and scroll feel, accessibility sizes, VoiceOver, Reduce Motion on device and additional screen transitions. Simulator video timing depends on runner load. Reference tutorials, trip covers and detailed category popovers remain different.

## December 13 cross-platform screen review

Reference checks covered all five Android tabs, account details and creation, transfers, expense account and amount steps, scheduled payment details, filters, goals, loans, projection, monthly and yearly Calendar, Budget, Tracking, period selection, Forecast, Stats bar detail, Settings and My data. The reference account was already signed in. No new financial records, purchases, account changes or destructive actions were made. The original iOS simulator pass captured 23 states, with Calendar, Wealth and plan captured too early to judge fully.

| Area | Updates | Still different or unverified |
| --- | --- | --- |
| Activity, accounts and transfers | Income now points down and right (↘) by request. A tap selects the account and advances immediately. The shared card/list preference persists, and Unassigned stays available. Touch areas stay large. Edit account shows its balance. Custom dates, groups and transfers are filterable. | No bank catalogue or linking. Scheduled items are not assigned automatically. Pay later, reimbursement and recurrence remain separate workflows. |
| Wealth and Goals | Account type totals, add controls, illustrated account rows, change percentage, loan prompt, illustrated projection with separate income and expense assumptions and signed monthly surplus. | Original artwork and native editors. The reference uses photos and more detailed loan and goal setup. |
| Budget, Calendar and Forecast | Shorter controls, adjacent month labels, expense and free percentages, striped scheduled balances, colored day selection with today outlined separately, date badges, yearly proportion bars, transfer shortcut, fixed period actions, custom scheduled payment labels. | Calendar keeps the assigned cash model and native inline detail. Forecast retains native chart math. Money flow is the existing NativeBudget Sankey. |
| Stats | Monthly default, elapsed days for the current period, group, category and trip filters, filtered split totals and selected bar detail with relative values. Trip lookup reads settings.trips and falls back to the legacy top level. | Reference tips and trip example covers are absent. The default comparison uses a full preceding period. |
| Settings and data | Full-height settings, clearer trip and loan actions and improved sheet controls. Backup envelope, SwiftData schema, Apple Pay Shortcut and semicolon Budget.csv import remain intact. | No subscription, profile, sign-out, language or notification services. The initial setup walkthrough, paid screens and external system prompts were not replayed. |

Preview data lives in an in-memory simulator container and process defaults. The installation and relaunch test uses a separate persistent simulator store. Still check device gesture feel, large text, dark mode, VoiceOver, recording and backing up real-world schedules, and transitions between nested editors. Neither static previews nor source review establish exact animation timing or complete screen parity.

## December 13 wheel and money flow interaction pass

- Budget and Tracking share one circular tap surface. The visible ring spans roughly 68–95 points from the center. Selection starts at 52 points and extends to 106 in Tracking and 129 in Budget. The outer icon targets take priority past the colored ring. Slice taps and category chips toggle the same selection. The center shows the selected amount and label. Tap it to clear or, with no selection, open Money flow. Vertical scrolling remains a scroll gesture.
- The Sankey now uses the same scale at both ends of every ribbon. The first stage groups spending, savings and available funds. The second stage fans out into budget groups with label spacing independent of ribbon thickness. The source distinguishes net credits and funding gaps. Tracking uses expected income and recorded spending and contributions, excluding pending expenses. This differs from the Tracking wheel’s spending allowance.
- Simulator-only chart previews use temporary defaults. The workflow captures Budget and the expanded flow on a single-screen iPhone before running the populated-store launch checks. No changes to stored data, import, Shortcuts, or backup formats.

## December 13 follow-up on launch with existing data

The 14:35 crash report's binary UUID matched the Release IPA from run 49108764502. About 1.6 seconds into launch, the main thread hit a stack guard during SwiftUI layout with 3,890 frames and a repeated sequence 338 levels deep. That build had passed clean-store checks. Its release packaging and earlier layout changes did not resolve the phone crash. The report contains no source line identifying the offending row.

- Each scheduled row previously attached two sheets inside a repeated view. Activity, Calendar, Budget, Forecast and group detail now use one selection and presentation per lazy list. Editing a schedule is presented from the selected detail only. Payment dates, storage, Apple Pay, CSV and backup formats are unchanged.
- Simulator-only launch arguments create 400 recorded expenses and 14 daily schedules on an empty test store. The check requires Activity to observe all 400 entries and at least 392 pending occurrences. It removes the readiness marker before relaunch and checks for a new marker without reseeding. This is synthetic coverage. Recheck the affected phone with its existing store and exercise confirmation and schedule editing from group detail.
- Keep the installed app and update in place using the same signing identity and bundle identifier. Do not include device reports or personal backups in Git.

## December 13 launch investigation and interaction updates (previous build)

The previous walkthrough IPA was reported to close immediately on a physical iPhone. The user confirmed that deleting and reinstalling restored launch. The supplied iPhone report later confirmed a main-thread stack overflow during SwiftUI layout (EXC_BAD_ACCESS, excessive recursion). It includes repeated ModifiedElements and a resolved button style. The precise triggering row or modifier is unknown. Avoid deleting the installed app or replacing its private store. For an update, keep the original signing identity and installed bundle identifier. Capture the newest NativeBudget .ips report if it still closes.

- Split the root presentation chain and tab content into smaller SwiftUI values. Package an optimized Release executable to remove the old dependency on preview and debug dylibs. Removed the outer lazy stack around Activity, gave each transaction one concrete row, and used plain press feedback on repeated rows, cards and tab buttons while retaining full tap targets. The shared animated style applies effects to a single container. The report identifies a layout crash and does not implicate signing. Retest with populated data before considering it resolved.
- Wealth groups accounts by type with a preset add button. Descriptions and visibility use optional native fields in the existing account dictionaries. Hidden accounts stay in totals and Wealth. The graph switches between net worth and change. Wealth allocation and Stats use animated area tiles with a full list below.
- Stats compares recorded income or expense against the full preceding week, budget month or year. Expense groups use split categories and include signed refunds. The map shows positive totals only in Stats. Projection adds an inflation adjustment, a dashed zero-return comparison and a two-percentage-point range.
- Scheduled details can book a payment or income today using the original occurrence ID. The next scheduled date is unchanged. Month and day grids sit side by side where space permits. Optional expense details show trips matching the date and can append a trip’s existing notes filter.
- Still open after this pass: verify launch over an existing installation, account edits, duplicate prevention after backup restore, narrow screens, large text, chart gestures and transition timing on iPhone. The reference uses photos, bank logos, a different loan editor, separate income and expense assumptions, and more direct pay-later, recurring and reimbursement flows. Introductory tips, setup and settings still differ. No exact visual or motion match has been verified. Apple Pay, semicolon CSV and the SwiftData schema are unchanged.

## December 13 live emulator comparison (prior build)

On the Groceries detail screen, €350 less €31.29 posted shows €318.71 before outstanding payments. NativeBudget also retains the after-schedule figure. The Android comparison used the signed-in emulator and the iOS source. It was not a side-by-side iPhone test. No new reference transactions or accounts were saved.

| Reference screen | Changes in NativeBudget | Still different or unverified |
| --- | --- | --- |
| Wealth | Gold header, eye for the header amount, All range, change since start, green curve, allocation above accounts | Original illustrations replace photos. Allocation uses stacked blocks. Grouped account sections, chart modes and account hiding remain different. |
| Goals, Loans, Projection | Taller goal covers, Details toggle with monthly estimate, loan empty state, page titles | Projection assumptions and loan editor are native. No photo library or inflation range. |
| Activity | Total wealth, quick actions, account-first entry with card/list options, prominent amount, three-column categories, search, filter sheet, overdue confirmations before upcoming and recorded items | Filters use existing monthly periods. Transfer setup, pay later, reimbursements, trips and recurring entry shortcuts still differ. |
| Accounts | Name suggestions, account type tiles and opening balance steps, retained verified save | Local EUR only. No bank logo catalogue, separate description or bank linking. |
| Budget, Calendar, Forecast | Expand or collapse a selected day, color net activity, cash and yearly strips, two-color plan summary, status dots, weekday and month grids, pending detail, period save/cancel and tappable group transactions | Month and day controls are separate. Future confirmations still use the scheduled date. Kakeibo offered receipt today on a future salary. Forecast uses the current assigned-account model. |
| Stats | Monday through Sunday, week/year stepping, daily average, income color, empty state and bar transaction detail | Category ring remains. No reference tutorial, group treemap or comparison with last period. |
| Settings | Reviewed My Kakeibo and My data. Kept local controls, Shortcut and backup paths. | No account, notification or privacy settings were changed. No deletion or paid actions tested. |

Retest transitions, chart touches, optional accounts, scheduled posting, narrow screens and accessibility on iPhone. The prior account and guided-entry notes describe earlier builds. Activity now opens first and shows total wealth. Calendar still separates cash. Transfers let users choose source and destination and add an account mid-flow.

Live cash forecast starts at assigned balances and includes outstanding occurrences from today forward. Overdue unconfirmed items stay in Activity and Tracking. With €88.71 cash on December 13, €11.29 daily and €3,700 income December 27, the first negative day is December 20 at −€1.61 and December 31 closes at €3,574.20. The account-free view retains the existing period net calculation.

## December 14 widget sharing

- The app publishes current and next period totals on launch, foreground, changes to planning preferences and ledger saves. The same occurrence logic excludes posted payments in Tracking and the widget. Both use the period containing today, even before a custom monthly start day.
- Shared installs include the five leading categories in the App Group summary. Private installs use a device-only Keychain item. The category widget update adds the displayed labels, limits and theme to the numeric totals and dates. No ledger rows, merchant fields or backup documents enter that item. A UUID receipt tracks whether the reader saw this version. Refresh widget requests a new receipt. After both periods expire the widget offers shortcuts until the app publishes again.
- The optional NativeBudget-widget IPA has ad hoc signatures with a placeholder Keychain prefix. The final signer needs to replace the prefix and authorize the same default Keychain group on both targets. The standard unsigned IPA remains available. Keep the app identifier, signing account and widget extension when updating. Do not delete the existing private store.
- Outstanding device checks include signing with Sideloadly, receipt after a real timeline refresh, Home and Lock Screen links, and updating after a Shortcut purchase. The simulator checks the summary in the app process and cannot prove sharing between separately signed processes.

## Configurable small and wide widgets

- Settings → Widgets has independent Small and Wide previews using the same SwiftUI layout and six theme palettes as the widgets. The app publishes theme changes. WidgetKit controls update timing, and iOS tinting may alter the appearance.
- Up to four expense groups can be shown in order. Tap to replace a row, group it into Other or exclude it entirely. Hold and drag visible rows to order them. Save applies both sizes. Before customisation each size ranks active rows by posted spending then target. After customisation new rows go into Other. Choices are local preferences, separate from finance backups.
- The total includes posted expenses net of refunds, including splits. Other adds both spending and inherited limits for the remaining included rows. Exclusions affect just that size. The limit uses the actual group target, without forecast adjustments or unassigned reserves. No limit displays a dash. Amber starts at 80% and red means over budget.
- The user confirmed that the previous signed build displayed totals and actions on iPhone after trying both IPAs. Which signing variant was installed last remains unknown. Check category readability on physical widgets, theme refresh, and a purchase from the Shortcut after updating in place.

## Spending group category amounts

- Group details show spent / allocated for each category with a positive limit. Use the selected period’s inherited item target, or the group target when the group covers just one category. In the absence of an individual limit, use the sum of posted and pending recurring commitments. A shared multi-category budget stays at group level. Rows without a limit or commitment show spending alone with an explanation.
- The display change leaves ledger, backup, payment import and widget calculations unchanged. Confirm against the user's existing Housing setup on iPhone. The simulator used fictional category allocations.

## Direct category allocation editing

- Tap the full category row in a group to edit its monthly allocation. The editor shows spending and previews the revised group amount before saving. Cancel discards the draft. Saving uses the selected period and existing inheritance rules. It changes neither posted entries nor recurring payment amounts.
- Shared budgets consume unassigned funds first. Fully allocated groups follow the change to their category amounts. Existing native backup adjustments count as unassigned funds. A single-category group uses its whole target. Saving an ungrouped category creates its budget group. Check existing personal groups and widget refresh on the signed device.

## Amount formatting

- Use Money.format for displayed cents, Money.currency for euro values and Money.compact for widget amounts. Use a regular space between groups of three integer digits, even for four-digit values. Keep local decimal separators and currency placement. Editable values, stored amounts, CSV, Shortcuts and backups retain their existing formats.

## Reopening after time in the background

- The user reported another failure on reopening. Reloading the existing app restored access before any code changes. No new device report was available. The cause remains unknown. Do not attribute this to signing or the old December 13 stack overflow without new evidence. Preserve the installed app and export a Finance JSON backup while it opens.
- Replaced the overlapping launch and foreground widget refreshes with a cancellable task after activation. Skip repeat ledger reads for a successfully published budget window in the same process. Changes to entries, rules, plans, appearance and widget preferences still publish directly. Retry failed publications and recalculate after a period change. Avoid reading receipt status on every activation outside Settings.
- The simulator now checks three short background cycles after populated launch and relaunch, before the longer UI suite. Require the same process ID and a fresh marker verifying totals each time. Extended suspension, physical device memory pressure and sideloaded signatures remain untested.

## Verification

- [Foreground verification](https://github.com/KLINKOVSKI/NativeBudget/actions/runs/52524786864) passed all 18 core groups, nine UI tests, populated launch and relaunch with 400 entries and at least 392 scheduled payments, and all three foreground cycles. Verified the widget IPA artifact digest and both executables. Used Xcode 26.6 for this run after Xcode 27 runner delays. Only the runner labels differ from the workflow on main. This does not establish the cause of the phone failure.

- [Spaced amounts build](https://github.com/KLINKOVSKI/NativeBudget/actions/runs/49300225823) passed after retrying the queued jobs. All 18 core groups including French, German and US formatting, nine UI tests, populated launch and relaunch, app and widget compilation passed. Verified the downloaded IPA artifact digest and both executables.

- [Allocation editor build](https://github.com/KLINKOVSKI/NativeBudget/actions/runs/49289452429) passed 17 core groups and Release packaging. The simulator job passed on retry after a hosted runner allocation failure. All nine UI tests passed, including off-centre Mortgage editing, a €1,715 Housing total after saving €1,625, and cancellation preserving the €90 Building charges allocation. Inspected both editor and saved screenshots. Verified populated launch and relaunch, artifact digest, and app and widget executables.

- [Housing detail build](https://github.com/KLINKOVSKI/NativeBudget/actions/runs/49266734277) passed 16 core groups, 9 UI tests, Release packaging and both populated launch checks. Reviewed the Housing screenshot showing €0 / €1,570 for Mortgage and €0 / €90 for Building charges. Tests also cover paid recurring amounts, inherited limits, split expenses and refunds. Verified the widget IPA artifact checksum and both executables.

- [Category widget build](https://github.com/KLINKOVSKI/NativeBudget/actions/runs/49260455862) passed 15 core groups, 8 UI tests, iPhone and widget Release packaging and simulator launch and relaunch with 400 transactions and at least 392 scheduled items. The UI test saved a Small exclusion while keeping Wide independent and reopened the editor. Reviewed both in-app previews in Cream, including all five rows. The Small selector was captured during its press animation. Verified the widget IPA artifact digest and both executables. Other theme palettes use the same view but were not visually inspected on device.

- [Widget sharing build](https://github.com/KLINKOVSKI/NativeBudget/actions/runs/49176713895) passed all 14 core test groups and the Release app and extension build. Both IPA artifact digests and executables were verified. The optional IPA passed the matching Keychain entitlement check before re-signing. All seven simulator UI tests passed. The in-app summary matched Tracking on launch and relaunch with 400 entries and at least 392 scheduled payments.

- [App-wide interaction build](https://github.com/KLINKOVSKI/NativeBudget/actions/runs/49169204651) passed all 13 core groups and 7 UI tests on iPhone 17. Verified the Release app and widget executables inside the unsigned IPA, and launch and relaunch with 400 transactions and at least 392 scheduled items. Reviewed 52 simulator captures covering 50 distinct states. The corrected monthly schedule header, month grid and day grid fit the screen. Wealth and Tracking were captured during transitions. The Swift build logs no longer show a concurrency warning for the card picker.

- [Income Stats and gestures](https://github.com/KLINKOVSKI/NativeBudget/actions/runs/49143682076) passed all 13 core groups, the Release iPhone and widget builds, and all three XCUITests on iPhone 17. Verified empty income, €3,850 total, Salary tap and Bonus drag, year/month switching, return to expenses, off-center Trips, Money flow and Cash forecast taps, ring and outer icon selection, center reset and Tracking. Populated launch and relaunch passed with 400 entries and at least 392 scheduled payments. This resolves the blank Income Stats capture from the earlier run. Reviewed the simulator recording at 00:51–00:52 (Income count and chart), 01:31–01:32 (Trips sheet) and 02:02–02:04 (Tracking switch and completed ring). The Tracking screenshot was captured mid-animation.

- [Screen comparison build](https://github.com/KLINKOVSKI/NativeBudget/actions/runs/49138281970) passed all 13 core test groups, built the Release app and widget, and produced a verified unsigned IPA. On the iPhone 17 simulator, Activity loaded with 400 transactions and at least 392 scheduled payments and reopened with the same store. Both processes stayed alive through the 12-second checks.
- Reviewed [initial captures](https://github.com/KLINKOVSKI/NativeBudget/actions/runs/49136025194) and corrected Calendar contrast, projection text, payment singular and empty income statistics. The final Activity capture confirms ↘ for Add Income. The final gallery includes 32 of 33 captures. Stats income was blank in the final capture and needs a live recheck. Check touch reliability and animation timing on an iPhone.

- [Wheel and Sankey verification](https://github.com/KLINKOVSKI/NativeBudget/actions/runs/49113096462) passed the core tests including inner and outer wheel taps, narrow sectors, icon priority, credits, gaps and 999:1 ribbon proportions. Release device build, artifact digest, app and widget checks and populated iPhone 17 simulator launch and relaunch passed. Inspected the Budget and expanded Money flow previews with €3,700 planned, €2,182 expenses, €800 savings and €718 unallocated. The €12 ribbon remained visible and labels aligned. Physical tap responsiveness, screen reader, large text and dark appearance remain to verify. An earlier simulator run failed to choose between two displays on iPhone Duo, so preview capture uses a single-screen device.

- [Populated launch and Release build](https://github.com/KLINKOVSKI/NativeBudget/actions/runs/49110581828) passed core tests, unsigned device packaging and both 12-second Activity checks with the populated simulator store. Verified the artifact digest, app and widget binaries, and absence of debug dylibs. Device executable UUID `D3C6ECE4-395C-3EFF-96D3-20360E1108A1`. No physical-device confirmation yet.

- [December 13 Release build](https://github.com/KLINKOVSKI/NativeBudget/actions/runs/49108764502) passed the core tests, including account visibility, inflation and early salary backup across a year boundary. Verified the downloaded ZIP digest, both IPA executables and the absence of debug and preview dylibs. IPA SHA-256 `B373F6AEF046BE80C2FEF3F781E44D5D4EF1F3AE6DF880792770C50C723E2CE4`.
- [iPhone simulator check](https://github.com/KLINKOVSKI/NativeBudget/actions/runs/49108973908) used the same app sources. Release stayed alive for 12 seconds on a clean installation and another 12 after termination and relaunch with that store. No populated ledger, physical signing, gestures or visual parity tested. An earlier combined workflow timed out before reporting launch. Manual workflow runs now include this separate simulator job. Push builds package independently.

- [Live walkthrough build](https://github.com/KLINKOVSKI/NativeBudget/actions/runs/49097640441) passed core tests, including the December 13 cash forecast regression, Xcode compilation and unsigned app and widget packaging. Verified the downloaded archive digest and both executable paths. No iPhone runtime or touch tests were performed. The emulator was left on Activity.

- [Custom controls build](https://github.com/KLINKOVSKI/NativeBudget/actions/runs/49095082136) passed the Foundation tests, Xcode app and widget compilation and unsigned packaging. Verified the ZIP digest and both IPA executables. The source audit found no remaining system picker, menu, context menu, stepper, list or form declarations in App. Physical touch behavior has not been verified.

- [Second account build](https://github.com/KLINKOVSKI/NativeBudget/actions/runs/49094005657) passed core tests including the two-account backup round trip, Xcode app and widget compilation, and unsigned IPA packaging. Verified archive digest and both executables. The original phone symptom has not been reproduced on device.

- [Five-tab build](https://github.com/KLINKOVSKI/NativeBudget/actions/runs/49093078798) passed the core suite, Xcode app and widget build, and unsigned IPA packaging. New tests cover account opening dates, unassigned purchases, transfers, future income, refunds, split filters and zero-amount validation. Verified the downloaded ZIP against the GitHub SHA-256 digest and checked both executables inside the IPA. Sideloading and iPhone interaction checks remain pending.

- [Interactive charts and navigation build](https://github.com/KLINKOVSKI/NativeBudget/actions/runs/49017854552) passed core tests, Xcode compilation and unsigned IPA packaging. Verified the artifact checksum and both app and widget binaries. The motion and layout still need iPhone testing.

- [December 12 spending and setup build](https://github.com/KLINKOVSKI/NativeBudget/actions/runs/49016830461) passed the Foundation tests and Xcode 27.1 unsigned app and widget build. The verified ZIP contained the IPA with both executables. New checks cover the spending limit, scheduled settlement, income independence, refunds, split categories and first-use suggestions. Sideloading and iPhone interaction tests remain pending.

- [Tracking direction build](https://github.com/KLINKOVSKI/NativeBudget/actions/runs/48998422041) passed core tests, app and widget compilation, and unsigned IPA packaging. Purchase and Refund determine the sign of manual expenses. Tracking lists credits for review. CSV sign changes require confirmation for existing expense rows and reverse their split amounts too. Verified €1,000 income with a €100 purchase (€900 left) or refund (€1,100 left) for manual entries and both CSV conventions. Verify the correction UI on device. Existing credits require review because a signed amount alone cannot distinguish a real refund from an incorrectly imported purchase.

- [Quick entry and merchant review build](https://github.com/KLINKOVSKI/NativeBudget/actions/runs/48997596435) passed the Foundation suite, unsigned app and widget build, and IPA packaging. New checks cover merchant matching, transaction types, conflicting categories, split exclusion, recents and rule precedence. Device interaction tests are pending.

- Baseline `96530ee`, Actions run #4 (`48911972266`), passed on Xcode 27.1 and uploaded an unsigned IPA. Its log reports unassigned icon artwork. Asset metadata is now present in source.
- This revision passed Foundation core checks on Linux Swift 6.2.1 with warnings treated as errors. Coverage includes CSV repair, skipped rows, signatures, corrections, legacy IDs, backup round trip, splits, inherited targets, recurrence dates, amortization and projection.
- The original PWA loaded a Swift-generated backup and reported the expected edited purchase, correction, manual entry, theme and start day. Its JavaScript schedule, Chromium browser integration and portrait/landscape layout tests passed.
- Swift syntax parsing, project source references, plist/asset metadata and diff whitespace checks passed. Xcode type-check, simulator rendering, device storage and signing checks are pending. GitHub returned HTTP 403 on branch creation and the browser had no signed-in account.
- Recording-driven update: all seven Foundation test groups and Swift syntax checks passed. On-device checks pending for the date range, recurring controls, Shortcuts discovery, iOS 27 setup steps and live Wallet capture.
- GitHub Actions run #5 (`48918144914`) passed on Xcode 27.1 for `2fc3b0f`, the Apple Pay revision. The new UI changes build on that revision.
- The UI revision passed all eight Foundation test groups and Swift syntax parsing. The new tests cover headerless semicolon-separated Wallet rows with a leading blank line and decimal commas, plus preset, imported, and previously used categories. Xcode build and on-device UI and Files tests are pending.
