# Build Native Budget from Windows

1. Create a public GitHub repository called `NativeBudget` with a README at https://github.com/new .
2. Install GitHub Desktop from https://desktop.github.com/ and sign in. Clone the new repository via File > Clone repository.
3. Open the cloned folder (Repository > Show in Explorer). Copy all contents of this extracted NativeBudget folder into it, including `.github` and `.gitignore`. Replace the placeholder README if prompted. The Xcode project and `.github` must be at the repository root, not inside an extra NativeBudget directory.
4. In GitHub Desktop commit to main, then Push origin.
5. On the repository's GitHub page open Actions > Build iOS app > Run workflow > Run workflow. The workflow is manual to conserve usage. It uses `xcode-27`, tests the Foundation budget logic, compiles both targets unsigned, and packages an unsigned IPA. A build log artifact is uploaded on compilation failure where available. Artifacts are retained three days.
6. After success, open the workflow run and download the `NativeBudget-unsigned` artifact. Extract the outer ZIP to get the IPA. This is not installable without signing.

## Signing is a separate step
The existing project requires a valid App Group (`group.org.example.nativebudget`) shared by the main app and widget. Free Apple personal signing does not normally support this entitlement. Do not assume stripping the entitlement will work: the current database explicitly fails if its shared container is unavailable. A free test edition needs an app-only storage adaptation and no widget or a tested alternative. For full widget functionality, configure an eligible Apple Developer team, registered bundle identifiers and shared group, and sign both the app and widget correctly. TestFlight is another paid-program distribution option. No Apple credentials or signing keys are needed for this unsigned workflow. Never commit payment history, signing credentials or provisioning files.

## Verification
The budgeting logic is unchanged; identifiers and synthetic test fixtures have been anonymized. Core tests were run locally on Linux; the GitHub macOS workflow has not been executed in this environment. The first remote build is the actual Xcode compilation check. If it fails, inspect the red step and download the log if available.

## Publishing safely

- Upload only the contents of this source archive, not an old app export, payment CSV, or the original PWA ZIP.
- `org.example.nativebudget` and `group.org.example.nativebudget` are generic placeholders, not registered signing identifiers. Choose your own available signing identifiers later and keep private signing configuration out of Git. Both targets and the storage group must match.
- Enable GitHub email privacy under Settings > Emails and configure GitHub Desktop (or Git) to use the GitHub-provided noreply email address before committing. Your public username and commit display name may still be visible.
- Review the changes in GitHub Desktop before committing. `.gitignore` helps exclude private files, but does not remove previously tracked files or old commits. Never force-add private files. Public Actions logs and uploaded artifacts must also contain no personal data or credentials.
- If the earlier project version was already published, replacing its files will not erase the old identifiers from Git history. If necessary, clean the history or publish a new clean repository; revoke any exposed credentials.
