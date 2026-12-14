# Do It Done

A local-first task app for iPhone, iPad and Mac. Quick Capture gives every loose task a place to land. From Inbox, pin, schedule, file, set aside or complete one task or an entire selection. A saved quote and source link can travel with the task.

[Get started and learn the shortcuts](GUIDE.md) · [TestFlight and Mac releases](TESTFLIGHT.md) · [Backend setup](Backend/README.md)

## Apps

| Surface | What lives here |
| --- | --- |
| `DoIt/` | SwiftUI on iOS and iPadOS 18+. Inbox, reminder editor, voice, App Shortcuts, settings and account sign-in. |
| `DoItMac/` | SwiftUI and AppKit on macOS 15+. Sidebar, keyboard triage, inspector, command palette, menu bar and global capture. |
| `Shared/` | Capture, source cards, task controls, review decisions, transfer, sync and conflict resolution. Both apps use the same models, store, notification scheduler and theme from `DoIt/`. |
| `DoItShare/` | Text and URL Share extension. The main app imports saved captures from a device-only Keychain queue. |
| `DoItWidget/` | Home and Lock Screen widgets and launch routes. |
| `Backend/` | Vercel API and Neon storage. Native sync uses its own authentication and encrypted task records, separate from REST automation and MCP. |
| `Tests/` | Core tests, iOS UI tests and a standalone simulator share host. |

The shared theme defines surface colors, spacing, card shapes and type. Common buttons use native glass on supported systems. Primary actions pair the background, label and shortcut badge for each appearance and control state, including an inactive window.

On Mac, press and release **⌥⌘** for a blank draft or **⌃⌥⌘** to bring in a selection and its source. **⌘K** toggles the command palette. **⌘/** opens the [shortcut editor](GUIDE.md#make-a-shortcut-your-own). The Mac shortcut catalog supplies the recorder, keyboard commands and visible labels. Bindings stay local to the Mac. The iPhone and iPad apps share the task colors and capture model.

## Sync and privacy

Release apps use [api.doitdone.app](https://api.doitdone.app/v1/health). Apple sign-in starts on iPhone or iPad. Signed-in users have automatic sync by default, with a per-device opt-out. A device using an older session may require one Apple confirmation. The Mac can receive a key via iCloud Keychain or a private code. Only the release app targets have the shared sync entitlement. Mac QA has its own bundle identifier, storage and keychain.

The first sync combines local tasks with the remote copy. A checkpoint protects in-flight edits and makes offline changes mergeable. Concurrent changes to the same task are reviewable in Device sync. A device keeps its tasks if a request fails. Settings, API credentials and external calendar event IDs stay local. The service can derive Apple account keys. Keep the server secret stable and restrict access to it.

Sync runs after committed changes, when returning to the app, or on request. Foreground checks coalesce for 15 seconds and edits settle for 800 milliseconds. There is no idle polling job. A second window left in the foreground can be refreshed manually.

## Development

Use Xcode 26 or later, XcodeGen and a current Node installation. Regenerate the checked-in project after editing `project.yml`.

```bash
xcodegen generate
npm ci --prefix Backend
Scripts/test-inbox.sh
```

The test script regenerates the project and starts an isolated local server with synthetic credentials. It checks encrypted requests, stale revisions, account separation, local migration, Inbox behavior, shortcut handling and text contrast.

```bash
xcodebuild -project DoIt.xcodeproj -scheme DoIt -configuration Debug \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath build/ios build

xcodebuild -project DoIt.xcodeproj -scheme DoItMac -configuration Debug \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath build/mac build
```

The Mac debug product is `build/mac/Build/Products/Debug/Do It Done QA.app`. The Mac schemes use a stable Developer ID Application identity to preserve Keychain access across builds. Use the release signing and distribution steps in [the release record](TESTFLIGHT.md) for a personal install.

For the three iPhone flows, use a disposable booted Apple silicon simulator and set `UDID` to its identifier. The fixture supplies synthetic links and text through the native Share sheet.

```bash
Scripts/install-share-fixture.sh "$UDID"
TEST_RUNNER_DOIT_SHARE_FIXTURE=1 DOIT_SHARE_FIXTURE=1 \
xcodebuild test -project DoIt.xcodeproj -scheme DoIt -configuration Debug \
  -destination "platform=iOS Simulator,id=$UDID" -parallel-testing-enabled NO \
  -derivedDataPath build/ios
```

Use the [backend guide](Backend/README.md) for local REST, MCP, Apple sessions and deployment. Temporary exports, archives, credentials and private research stay outside source control.
