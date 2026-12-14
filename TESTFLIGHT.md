# Do It Done releases

## December 14, 2026 · 0.1.0 (12)

[App Store Connect](https://appstoreconnect.apple.com/apps/6777110226/testflight/ios) · [Native source](https://github.com/rspyr/Do-It-Done/commit/99d3d3c4e8b4a3258665cef6f035da42bf425d42) · [API source](https://github.com/rspyr/Do-It-Done/commit/1e30ce95725f415823be989dc6e7e579399c2005) · [Quick start](GUIDE.md)

This beta adds Inbox, source-aware capture, the Share extension, keyboard-driven Mac review and automatic sync for signed-in accounts. TestFlight distributes the iPhone and iPad app. The Mac app is a separately signed, notarized download.

| Surface | Verified result |
| --- | --- |
| iPhone and iPad | Do It Done To-Dos, Apple app `6777110226`, build `3bde6a21-b489-455c-9ac4-d66757fd5b8d`. Apple returned `VALID` and `IN_BETA_TESTING`. The Internal Testers group includes build 12. The English testing notes were read back. Expires March 14, 2027 at 11:35 a.m. Pacific. |
| External testing | No external submission or App Store release. The existing external group was left alone. |
| Mac | Developer ID Application, hardened runtime, timestamped, notarization `6c9f8b75-f5d1-4cea-93bf-5625cb47b524` accepted. Ticket stapled and validated. Gatekeeper accepted the installed app. |
| [Production API](https://api.doitdone.app/v1/health) | Vercel project `rspyrs-projects/do-it-done-api`, production deployment `dpl_Fqx41gc3ivy7mqqYuDKRAUSas933`. The custom domain resolved to this Ready deployment after promotion. The backend tree matches the native release commit. |

The signed artifacts and verification receipts live in `$HOME/.codex/testflight-renewal/releases/do-it-done-12/` on the release machine. Keep the archives and profiles private.

| Artifact | SHA-256 |
| --- | --- |
| `export/Do It Done.ipa` | `3701c13512ede360e80b85d01b3595c6503bc734b8e89f75aed9189e94ca2bfd` |
| `mac-99d3d3c/Do It Done for Mac.zip` | `dc5f34e23c351a849e5733c801f8eaca686c6517f2817bfaafe649161e759093` |
| Release simulator source snapshot on the iMac | `a4e95b6fab1c0d50f7bb46afb1fa99d33a8fdb17cc73a3659bb04a181ff9dd3d` |

The IPA hash was verified locally. App Store Connect supplied no independent upload checksum. The release directory contains the upload receipt, group membership, Apple processing status, source archives, checksums and test logs.

## Verification

- Passed 18 Swift tests and two Node tests, including legacy data migration, simultaneous edits, workspace isolation, conflict recovery, interrupted saves, encrypted round trips and rejected credentials.
- Passed three iPhone UI tests on the release Mac using Xcode 27.2. They covered Quick Capture, undo and relaunch, and sharing text and links through the system Share sheet. The first remote iPhone test service stalled, so the phone suite ran locally.
- The iMac ran the Release build with Xcode 26.6 on an iPad Pro 13-inch simulator running iOS 26.5. Launch and relaunch succeeded.
- Mac QA exercised selected text in TextEdit, a PDF selection in Preview, selected text and a page link in Dia, and blank capture. Keyboard checks included selection, hold, pin, file, undo, view changes and the command palette. The release app retained its designated requirement across different builds and read its Keychain entry after relaunch.
- Staged and live API checks verified public health, authentication boundaries, a paired read and rejection of stale writes. The installed Mac completed its first encrypted save. The only two production sync requests from 18:34:50 to 18:45:45 UTC were the initial read and write. Earlier Neon checks saw a new compute start time after an idle interval. Actual usage and costs depend on traffic.
- A physical phone login, iCloud Keychain propagation to a second device, QR scanning and hardware alarm delivery still require device validation. The [quick start](GUIDE.md) includes the first cross-device check.

## Preparing another release

The Apple developer team is `KKG4DK653S`. The primary identifier is `com.aaronmakhoffman.doitdone`. Use its `.share` and `.widget` suffixes for the extensions, `.mac` for Mac release, and `.mac.qa` for Mac debug. There is no watchOS target.

1. Check the live Apple build and group records before assigning a new number. Update `CURRENT_PROJECT_VERSION` in `project.yml`, regenerate the project and verify all targets. Run the [core and UI checks](README.md#development) on a clean snapshot and record its Git commit.
2. Archive `DoIt` for generic iOS using Release. Use the signed-in release Mac. Build 12 used the existing automatic archive settings and [manual export options](ExportOptions-Manual.plist). Revalidate the three distribution profile names and their expiry before reusing the template. The original `ExportOptions.plist` remains available for automatic export.
3. Verify strict signatures, the same version on the app and both extensions, Apple sign-in, data protection, associated domains, the app/widget group, the app/share capture group and the main app’s private sync group. The widget and Share extension must never have sync access.
4. Upload the new IPA with its own English testing notes. Save the receipt, wait for `VALID`, assign the existing Internal Testers group, then verify the group’s build list and `IN_BETA_TESTING`. Keep prior betas available. Confirm expiry from Apple for each renewal.
5. Build `DoItMac` with its Developer ID provisioning profile. Verify the designated requirement against the previous release, test the saved key, notarize a ZIP, staple the accepted ticket to the app, and validate Gatekeeper before making the final ZIP.
6. For API changes, use the existing Vercel project and Neon resource. Preserve both device credentials and the separate automation settings. Check the staged deployment before promotion and the live alias after it. Keep GitHub main aligned with all production source changes.

The shared `/bug` catalog already lists `rspyr/Do-It-Done` on `main`. Reports remain review-only until the repository has verified automated checks and matching deployment receipts for the API, signed Mac distribution and internal TestFlight delivery.

## November 1, 2026 continuity renewal

Build 11 preserves the previously shipped build-10 behavior and changes only the build number. The saved June source fixes were reconciled against the Apple build-8/9/10 release notes, preserved as commit `3822618`, and the renewal source is `8d01365547f43c5f531cdba359b28d40c66619ea`.

Verified signed Release archive/export, strict signature, synchronized app/widget build numbers, Apple sign-in, associated domains, App Groups, and a fresh iMac Release-simulator launch. The first-launch AlarmKit permission sheet appeared normally. Real-device Apple login and hardware alarm delivery were not exercised during this renewal; the project had no unit-test targets at that release.

App Store Connect build ID: `fce440ba-7521-48fc-9994-6f044f9b65bb`. The enrolled internal tester group is in beta testing. No external beta review was requested for the currently empty, non-public external group. The daily account-wide renewal task tracks actual tester groups and starts replacement builds 30 days before expiry.
