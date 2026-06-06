# Do It Done TestFlight Checklist

## Current Build Status

- App Store name: Do It Done To-Dos
- In-app/home screen name: Do It Done
- App Store Connect app ID: 6777110226
- Main bundle ID: com.aaronmakhoffman.doitdone
- Widget bundle ID: com.aaronmakhoffman.doitdone.widget
- Version: 0.1.0
- Build: 6
- Latest App Store Connect build ID: d42213b6-6090-43dd-a4a6-87e6449bfab0
- Latest processing state: VALID
- TestFlight groups: Internal Testers, Beta Testers
- Team ID: KKG4DK653S
- Backend URL for production builds: https://api.doitdone.app
- App Store Connect IPA: `build/TestFlightExport-Build6/Do It Done.ipa`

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
  --ipa "build/TestFlightExport-Build6/Do It Done.ipa" \
  --test-notes "Adds real Apple AlarmKit scheduling for urgent reminders on iOS 26+, with notification fallback when AlarmKit is unavailable or denied. Improves voice capture so the mic starts immediately from the voice drawer and spoken command text survives natural pauses instead of being wiped." \
  --locale "en-US" \
  --wait
```

## Apple Watch Note

Apple Watch support is not a permission toggle. It requires a separate watchOS app target, its own bundle ID/profile, and a watch-specific UI. The project currently has the iOS app, WidgetKit extension, Lock Screen widget families, and Action Button shortcut hooks ready; the Watch app should be added as the next native surface once the core TestFlight app is live.
