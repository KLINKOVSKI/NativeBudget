# NativeBudget

Native SwiftUI budgeting app based on Finance PWA v4.1. iOS 17 minimum, with iOS 27 as the target for device verification. Runs locally without external services.

## Windows and iPhone

See [WINDOWS-SETUP.md](WINDOWS-SETUP.md) for GitHub Actions and sideloading. Keep the same signing identity and bundle ID when updating an installed app. With a valid App Group, the app and widget share the same store. Without it, the app uses private storage and widgets cannot see the ledger.

Use **Activity → Apple Pay & imports** to choose or paste the cumulative four-column Budget.csv. Select the purchase sign, review results and merge. Use **Settings → Backups & export** for the Finance PWA JSON envelope or an effective transaction CSV. Imports preserve matching native records and edits. Keep the original PWA backup and budget file to compare against the first device import.

For direct recording, open **Apple Pay & imports → Set up Apple Pay automation**. NativeBudget supplies **Record Budget Payment** to Shortcuts. On iOS 27, open **Shortcuts → Library → Automation**, choose **Wallet** in the editor and select the cards. Add **Record Budget Payment** and map **Amount** and **Merchant** using the **Transaction** variable beneath the trigger. On older iOS versions, use **Transaction → Run Immediately** and map both fields from **Shortcut Input**. The action records EUR payments. Map **Card**, **Date** and a genuine **Transaction ID** if available. Enable the automation and check **Activity** after the next eligible tap. Use CSV for older or missed payments. The same payment can appear twice if it is sent through both routes.

## Development

See [DEVELOPMENT.md](DEVELOPMENT.md) for parity status and validation evidence. Run the Foundation tests on Linux or macOS.

```sh
swiftc Shared/BudgetCore.swift Shared/FinanceBackup.swift Shared/SchedulePattern.swift Tests/CoreTests.swift -o /tmp/nativebudget-tests
/tmp/nativebudget-tests
```

Keep real transaction files, exports, certificates, credentials and developer identifiers outside this public repository.
