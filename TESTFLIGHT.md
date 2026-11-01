# Do It Done TestFlight Checklist

## Current Build Status

- App Store name: Do It Done To-Dos
- In-app/home screen name: Do It Done
- App Store Connect app ID: 6777110226
- Main bundle ID: com.aaronmakhoffman.doitdone
- Widget bundle ID: com.aaronmakhoffman.doitdone.widget
- Version: 0.1.0
- Latest uploaded App Store Connect build: 10
- Latest App Store Connect build ID: 49291e1a-8114-492b-9b1e-de31c36032a6
- Latest uploaded processing state: VALID
- Build 10 upload status: uploaded and attached to TestFlight groups on 2026-06-23
- TestFlight groups: Internal Testers, Beta Testers
- Team ID: KKG4DK653S
- Backend URL for production builds: https://api.doitdone.app
- Ready-to-upload IPA: `build/DoItDone-AppleCapabilityRefresh-Export/Do It Done.ipa`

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
