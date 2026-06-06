# Do It Done

Do It Done is a native Swift reminders and tasks app with local-first storage, rich reminder settings, voice-to-reminder creation, TestFlight-ready iOS packaging, and a Vercel/Neon-ready backend for API and MCP access.

## Project Structure

- `DoIt/` - iOS SwiftUI app source.
- `DoItWidget/` - WidgetKit extension for Home Screen and Lock Screen surfaces.
- `Backend/` - API/MCP backend services intended for Vercel with Neon Postgres support.
- `PRD.md` - product requirements and feature clone spec.
- `TESTFLIGHT.md` - current App Store Connect/TestFlight build notes.
- `project.yml` - XcodeGen project configuration.

## Current App Status

- App Store Connect app: `Do It Done To-Dos`
- Bundle ID: `com.aaronmakhoffman.doitdone`
- Latest TestFlight build tracked locally: see `TESTFLIGHT.md`
- Production API default: `https://api.doitdone.app`

## Local Build

Generate the Xcode project after changing `project.yml`:

```bash
xcodegen generate
```

Build the simulator app:

```bash
xcodebuild -project DoIt.xcodeproj -scheme DoIt -configuration Debug -sdk iphonesimulator build
```

Build a local `.app` into the workspace `build` folder:

```bash
xcodebuild -project DoIt.xcodeproj -scheme DoIt -configuration Debug -sdk iphonesimulator -derivedDataPath build/DerivedData SYMROOT=build build
```

## Backend

See `Backend/README.md` for API, MCP, Neon, and Vercel notes.
