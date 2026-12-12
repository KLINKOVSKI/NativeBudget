# Native Budget 0.1.0

An independent SwiftUI iPhone project. No external runtime dependencies, web server, analytics, bank connections, or investment-account management. Minimum iOS 17; use a recent Xcode on macOS.

## Public repository privacy

The source contains placeholder bundle and App Group identifiers, synthetic test fixtures, and no user-specific configuration. Real transactions are stored locally at runtime and are not included in the source or build artifacts. Keep exports, financial data, signing files and local overrides outside the repository. See `WINDOWS-SETUP.md` before publishing.

## Open and run

1. Extract this archive to a new directory. Keep the existing PWA and its backups untouched.
2. Open `NativeBudget.xcodeproj` in Xcode and choose the `NativeBudget` scheme.
3. In **Signing & Capabilities** for both `NativeBudget` and `BudgetWidget`, select your Apple development team. Change the bundle IDs if Xcode reports that they are unavailable. Register or select an App Group shared by both targets. The default is `group.org.example.nativebudget`; if you change it, also change `BudgetStore.group` in `Shared/Storage.swift` and ensure both targets' entitlements match. Your signing team must support the App Groups capability. The app deliberately reports a storage error rather than silently switching to a different database if the group is unavailable.
4. Select an iPhone simulator or connected iPhone and run. On a real phone, follow Xcode's developer-mode/signing instructions as needed. This is source code, not a signed IPA.
5. After the app has run, add the **Budget overview** widget from the iPhone's widget gallery. Small, medium, large and two lock-screen sizes are included.

## Implemented foundation

- Calendar-month navigation, income/expense totals, savings and investment contributions, remaining cash flow, optional monthly spending limit, category chart, simplified cash-allocation graphic.
- Manual entry, editing, swipe-to-delete, expense categories, recurring monthly payments (manually settle each occurrence). Dates at the end of short months are clamped to the last day.
- SwiftData local database in the App Group; integer euro cents instead of floating-point accounting. No account balances, portfolio returns, bank sync or network calls.
- Import the cumulative Apple Pay CSV from Files. Import only unseen IDs, retaining edits and ignoring previously deleted imported entries. The app attempts to reopen a security-scoped bookmark on launch/activation and offers a manual refresh. File-provider permissions and background delivery may prevent automatic refresh; it does not continuously monitor Files when closed.
- Native App Intent for recording payments through Shortcuts; basic merchant-based category reuse from past categorized expenses. Widgets request a refresh after saved transaction changes; actual refresh timing is controlled by iOS.

## Existing CSV workflow

The importer supports the following legacy CSV format. All examples in this repository are synthetic; no real payment history is included.

```csv
Date,Merchant,Amount,Card
"09/12/2020, 12:01",Example Shop,25.00,Example Card
"10/12/2020, 09:00","Cafe, Central",4.25,Example Card
```

Comma, semicolon and tab delimiters are supported, plus basic repairs for legacy unquoted date/decimal commas. Rows require date, merchant and amount; typed rows can specify income, expense, savings or investment. Untyped Apple Pay CSV rows are treated as expenses using absolute amounts. Refunds and reversals therefore require manual correction; verify them before relying on totals. This version supports EUR only. The optional card column distinguishes otherwise identical purchases for import identity, not bank management. Malformed imports fail rather than silently partially loading. Keep a stable cumulative file and stable row content: changed source rows can be treated as new transactions. No migration of old PWA JSON settings or manual transactions is implemented.

## Apple Pay via Shortcuts

The app does not directly monitor Wallet or read other apps' notifications. It provides the native action **Record Budget Payment** (RecordPaymentIntent). On your iPhone, create a personal **Transaction** automation in Shortcuts, choose the relevant card, choose Run Immediately if offered, and add this action. Map available transaction details to Amount (numeric text), Merchant, Currency (EUR), and Date. Transaction ID is optional: map a genuine stable ID if the automation exposes one. Without that ID, every invocation adds a transaction. Available fields and triggers depend on iOS, payment type and cards; verify a real purchase before switching workflows.

**Do not keep both the CSV and direct App Intent automations recording the same new transactions**: there is no reliable shared transaction identifier between those sources in this version. Use CSV for historical transactions, stop importing its new overlapping rows, and then use the direct action, or continue using CSV alone. No automatic migration or deduplication between these two channels is implemented.

## Verification and limitations

On Linux Swift 6.2.1, the Foundation-only core compiles and the included test executable passes. Every Swift source was also parsed and the Xcode project and entitlement plists were checked. Linux does not include Apple SDKs, so this is not an Xcode compile, simulator run, device test or a verified Shortcuts/WidgetKit integration. No signed application has been built. The interface is an original native first iteration, not a pixel-matched recreation. No real CSV file was supplied; the parser was tested with fixtures matching the documented legacy CSV format. No full backup/restore, category-level budget plan, calendar/forecast screen, custom budget period, or full Sankey navigation yet. Do not rely on this as the only copy of your financial records.

Run the core checks on Linux or macOS with Swift installed:

```sh
swiftc Shared/BudgetCore.swift Tests/CoreTests.swift -o /tmp/nativebudget-tests
/tmp/nativebudget-tests
```

On macOS, the next validation is an Xcode build and simulator/device test of both targets. For example, from this folder:

```sh
xcodebuild -project NativeBudget.xcodeproj -scheme NativeBudget -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
```
