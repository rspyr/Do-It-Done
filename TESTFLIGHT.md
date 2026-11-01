# Do It Done TestFlight Checklist

## Current Build Status

- App Store name: Do It Done To-Dos
- In-app/home screen name: Do It Done
- App Store Connect app ID: 6777110226
- Main bundle ID: com.aaronmakhoffman.doitdone
- Widget bundle ID: com.aaronmakhoffman.doitdone.widget
- Version: 0.1.0
- Latest uploaded App Store Connect build: 11
- Latest App Store Connect build ID: fce440ba-7521-48fc-9994-6f044f9b65bb
- Latest uploaded processing state: VALID
- Build 11 upload status: valid and available to Internal Testers on 2026-11-01; expires January 30, 2027.
- TestFlight groups: Internal Testers (build 11); the existing empty Beta Testers group is preserved.
- Team ID: KKG4DK653S
- Backend URL for production builds: https://api.doitdone.app
- Ready-to-upload IPA: `~/.codex/testflight-renewal/releases/do-it-done-11/export/Do It Done.ipa`

## Already Configured

- App icon asset catalog using the selected Do It Done icon.
- Sign in with Apple entitlement.
- Associated domains for `doitdone.app` and `api.doitdone.app`.
- App Group entitlement: `group.com.aaronmakhoffman.doitdone`.
- Data Protection entitlement aligned with the Apple Developer profile.
- Home Screen widget target.
- Lock Screen widget families through WidgetKit accessory families.
- App Shortcuts metadata for Shortcuts and iPhone Action Button use.
- Speech, microphone, calendar, and notification permission copy.
- App Store Connect export signing with Apple Distribution.

## App Store Connect Record

The App Store Connect app record exists.

## Upload Command

```bash
asc builds upload \
  --app "6777110226" \
  --ipa "build/DoItDone-AppleCapabilityRefresh-Export/Do It Done.ipa" \
  --test-notes "Refreshes the Apple Developer Sign in with Apple capability record by removing and re-adding Apple ID Auth for the app Bundle ID, then rebuilds against that state. Keeps the Apple ID-only sign-in request, Action Button shortcuts, and notification persistence fixes." \
  --locale "en-US" \
  --wait
```

## Apple Watch Note

Apple Watch support is not a permission toggle. It requires a separate watchOS app target, its own bundle ID/profile, and a watch-specific UI. The project currently has the iOS app, WidgetKit extension, Lock Screen widget families, and Action Button shortcut hooks ready; the Watch app should be added as the next native surface once the core TestFlight app is live.

## November 1, 2026 continuity renewal

Build 11 preserves the previously shipped build-10 behavior and changes only the build number. The saved June source fixes were reconciled against the Apple build-8/9/10 release notes, preserved as commit `3822618`, and the renewal source is `8d01365547f43c5f531cdba359b28d40c66619ea`.

Verified signed Release archive/export, strict signature, synchronized app/widget build numbers, Apple sign-in, associated domains, App Groups, and a fresh iMac Release-simulator launch. The first-launch AlarmKit permission sheet appeared normally. Real-device Apple login and hardware alarm delivery were not exercised during this renewal; there are no unit-test targets in this project.

App Store Connect build ID: `fce440ba-7521-48fc-9994-6f044f9b65bb`. The enrolled internal tester group is in beta testing. No external beta review was requested for the currently empty, non-public external group. The daily account-wide renewal task tracks actual tester groups and starts replacement builds 30 days before expiry.
