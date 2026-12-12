# Finance native workspace — first PWA-style release

Apply the patch by extracting it at the root of the existing NativeBudget repository and replacing matching files. Do not replace the repository's .git directory or upload any actual financial records. Commit the source changes and start a new Build iOS app workflow. Install the unsigned IPA using the same signing identity and bundle identifier as before. Do not delete the installed app if it contains data.

## Design reference
Finance PWA v4.1: cream background, green period header, Calendar / Budget / Forecast selector, Budget / Tracking ring, Income and Spending by group, four tabs (Goals / Activity / Budget / Stats), six color themes, group details and money flow. The original wallet artwork is included as an opaque 1024px native AppIcon asset. This is a SwiftUI implementation, not a WebView.

## Data and compatibility
Existing SwiftData entity schema, app identifiers, private sandbox fallback, CSV import and App Intent are retained. Group membership, per-period group targets and income plans use app-local preferences. Existing native monthly spending limits are retained but are not automatically converted to group targets. Select a period and enter planned income and targets. Widget data still requires a valid signed App Group; the widgets do not yet reflect the new planning model. Existing PWA JSON backups are not imported by this release. Do not use both the CSV and the Shortcuts action for the same payment.

## Scope
This is the first native PWA-style implementation, not full feature parity. Pending: full PWA backup/restore and migration, merchant-rule editor and refund semantics, item-level allocations, salary scheduling and non-monthly recurrence, wishlist, loans, reimbursements, trips, detailed savings goals and exact visual parity. Cash-flow diagram is a simplified group-level flow. No bank/portfolio management. Source contains no personal financial data; test fixtures are synthetic.

## Validation
Swift core tests were compiled and run with Linux Swift, including CSV tests, custom periods, allocations and scheduled settlement. All changed Swift files were syntax-parsed. Xcode project plist passed plutil lint. Native iOS SDK compilation, icon compilation, device storage, widget signing and rendered UI testing must be performed on GitHub Actions / iPhone.
