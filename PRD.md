# PRD: Do It - Native Swift Reminder and Task App

Date: June 4, 2026  
Source artifact: `/Users/aaronmakhoffman/Documents/Codex Projects/Do It/Do It App.MP4`  
Source app observed in recording: `ReminderOS for iOS 1.7.6 (102)`  
Target product name: `Do It`  
Platform: Native iOS app built in Swift / SwiftUI

## 1. Source Analysis Notes

The video is a 3-minute portrait iPhone screen recording. The audio track is silent, so this PRD is based on visual inspection of the walkthrough rather than narration.

The walkthrough shows a lightweight but deep reminders app focused on:

- Fast capture of reminders and routines.
- Rich reminder-level alert configuration.
- Urgent alarm-style delivery using Apple alarm/timer permission.
- Pre-reminders, overdue follow-ups, and snooze defaults.
- Subtasks for routines.
- Color-coded reminder cards.
- Today, Upcoming, list, and calendar views.
- Google-style email and calendar integrations.
- Subscription limits and Sign in with Apple account sync.

This PRD separates:

- `Observed` requirements: directly visible in the video.
- `Inferred` requirements: necessary behavior implied by the UI.
- `New` requirements: the two requested additions, namely MCP/API backend access and AI voice-to-task creation.

## 2. Executive Summary

Do It is a native iOS reminders and tasks app for people who want simple capture but need serious follow-through. It should feel as quick as Apple Reminders for basic tasks, but more intentional for routines, alarms, follow-ups, snoozing, and calendar visibility.

The product should clone the observed ReminderOS-style app while extending it in two major ways:

1. A fully accessible backend that exposes reminders, lists, subtasks, schedules, alerts, completions, and deletes through a secure API and MCP server.
2. A voice-to-task/reminder feature where an AI model translates natural speech into the same task operations a user can perform manually.

The app must remain local-first from the user's perspective. A task should be captured instantly, visible immediately, and reliable even when the network is poor. Backend sync, API access, Google Calendar sync, email import, and AI translation should enhance the native app, not make it feel dependent on a server for normal use.

## 3. Product Positioning

Do It is not a project management board, team workspace, CRM, or productivity dashboard. It is a personal reminder operating system.

The core product promise:

> Capture anything quickly, then trust the app to keep following up until it is handled.

Primary strengths:

- Time-sensitive reminders that can escalate to alarm-style alerts.
- Routine reminders with subtasks.
- Pre-reminders before due time.
- Follow-up reminders after due time.
- Calendar visibility.
- Fast manual capture plus voice capture.
- Agent/API access for power workflows.

## 4. Primary Users

### 4.1 Busy Individual

Needs to remember personal errands, bills, calls, routines, and small obligations. Wants setup to be faster than writing in a notes app. Needs reminders that actually break through.

### 4.2 Routine Builder

Creates repeatable routines like morning skincare, evening reset, medication checks, hydration, or recurring chores. Needs subtasks, repeat rules, and completion tracking.

### 4.3 Time-Blocking User

Lives in a calendar. Wants reminders to appear on a daily timeline and optionally in Google Calendar.

### 4.4 AI/Automation User

Wants to ask an assistant, automation, or external system to create, edit, complete, query, and delete reminders through MCP/API. May use voice as the fastest input surface.

## 5. Goals

### 5.1 Product Goals

- Make reminder capture feel instant.
- Make complex reminder behavior discoverable without overwhelming basic users.
- Support serious follow-through through pre-reminders, urgent alarms, follow-ups, and snooze.
- Let routines be created and tracked as a single reminder with subtasks.
- Provide a polished native iOS experience.
- Make reminders available through secure backend APIs and MCP tools.
- Let users speak naturally and have the app translate intent into accurate reminders.

### 5.2 Experience Goals

- The first screen should be the task list, not marketing or onboarding.
- Adding a simple reminder should require only title plus Create.
- Advanced configuration should be one tap away but not always visible.
- Reminder cards should communicate the next needed action at a glance.
- Urgent reminders should feel meaningfully different from normal notifications.
- Voice creation should feel like giving instructions to a competent assistant.

### 5.3 Reliability Goals

- Due alerts, urgent alarms, and follow-ups must not be lost when sync is delayed.
- API-created reminders must schedule locally on the user's device as soon as possible.
- Calendar sync must be idempotent and recoverable.
- Delete and complete actions must cancel the right pending notifications and alarms.
- Repeating reminders must roll forward correctly after completion.

## 6. Non-Goals

- Do not build team collaboration in the first version.
- Do not build Kanban boards, Gantt charts, or project dependencies.
- Do not rely on Google Calendar as the primary task database.
- Do not make voice commands silently perform destructive actions.
- Do not use Apple Critical Alerts as the default urgent behavior unless the product qualifies for Apple's restricted entitlement.
- Do not make CloudKit the only source of truth if full MCP/API access is required.

## 7. App Information Architecture

The app should contain these primary surfaces:

1. Today list.
2. Upcoming list.
3. Calendar timeline.
4. Search.
5. Add reminder composer.
6. Reminder customization sheets.
7. Lists selector and list management.
8. History.
9. Multi-select mode.
10. Settings.
11. Calendar integration setup.
12. Email integration setup.
13. Subscription/paywall.
14. Voice capture surface.
15. API/MCP access settings.

## 8. Core Object Model

### 8.1 Reminder

A reminder is the central object.

Required fields:

- `id`
- `userId`
- `title`
- `createdAt`
- `updatedAt`
- `status`
- `sortPosition`

Optional fields:

- `notes`
- `listId`
- `dueAt`
- `timezone`
- `repeatRule`
- `color`
- `isUrgent`
- `isPinned`
- `snoozeDefault`
- `source`
- `completedAt`
- `deletedAt`
- `lastHandledAt`
- `externalCalendarEventId`
- `calendarSyncStatus`

Computed display fields:

- Relative due label, such as `In 3m`, `Tomorrow`, or `Jun 6, 2026`.
- Alert summary, such as `15m + 1h 15m`.
- Subtask summary, such as `0 of 7 done`.
- Repeat summary, such as `Daily`.
- Alarm indicator if urgent or any alarm-stage alert is active.

### 8.2 Reminder Status

Supported statuses:

- `active`: visible and actionable.
- `dueSoon`: due within a short threshold.
- `overdue`: due time passed and not handled.
- `snoozed`: temporarily deferred.
- `completed`: handled by the user.
- `deleted`: soft-deleted and recoverable for a limited period.

### 8.3 List

Lists group reminders. Observed examples:

- Personal - Personal plans.
- Work - Work items.
- Health - Health routines.

List fields:

- `id`
- `name`
- `description`
- `icon`
- `color`
- `isVisible`
- `sortPosition`
- `createdAt`
- `updatedAt`

### 8.4 Subtask

Subtasks are ordered steps inside a reminder.

Fields:

- `id`
- `reminderId`
- `title`
- `description`
- `sortPosition`
- `isCompleted`
- `completedAt`

### 8.5 Alert Stage

Alert stages describe pre-reminders, final alerts, and follow-ups.

Fields:

- `id`
- `reminderId`
- `kind`: `preReminder`, `final`, or `followUp`
- `offsetSeconds`
- `delivery`: `notification` or `alarm`
- `isEnabled`
- `scheduledAt`
- `deliveredAt`
- `cancelledAt`
- `nativeNotificationId`
- `nativeAlarmId`

The final alert exists whenever a reminder has a due time. It is always included.

### 8.6 Recurrence Rule

Repeat rules should support:

- None.
- Daily.
- Weekly.
- Monthly.
- Yearly.
- Custom interval.
- Selected weekdays.
- End conditions: never, after N occurrences, on date.

Use an iCalendar-style recurrence representation internally so it can map cleanly to API, Google Calendar, and future imports.

### 8.7 Source

Every reminder should track origin:

- `manual`
- `voice`
- `api`
- `mcp`
- `email`
- `calendar`
- `shortcut`

Source tracking supports audit logs, user trust, and debugging.

## 9. Observed User Experience Requirements

### 9.1 Main List Screen

Observed screens:

- `Upcoming`
- `Today`

Visible elements:

- Large title.
- Reminder count chip, such as `1 reminder` or `2 reminders`.
- Search icon.
- Overflow menu icon.
- `Lists` filter/dropdown chip.
- Floating plus button in the lower right.
- Reminder cards stacked vertically.

Requirements:

- The list view must be the default app entry point.
- The title should update based on selected view.
- The count chip should reflect visible reminders after current filters.
- The plus button opens the add reminder composer.
- Search icon opens a search field/sheet.
- Overflow opens the main actions menu.
- Lists chip opens list filter and list visibility controls.
- Cards should be large enough for quick scanning and finger interaction.

### 9.2 Reminder Cards

Observed card fields:

- Completion circle at left.
- Reminder title.
- Due date/time row.
- Repeat row.
- Subtask progress row.
- Notes preview.
- Alarm/urgent icon.
- Ellipsis menu on the right.
- Background color.

Observed examples:

- `Drink Water`
  - Blue background.
  - Due: `Tomorrow - 9:15 AM`, later `Jun 6, 2026 - 9:15 AM`.
  - Repeat: `Daily`.
- `Morning Routine`
  - Pink background.
  - Due: `In 3m - 8:52 AM`.
  - Urgent alarm icon.
  - Subtasks: `0 of 7 done`.
  - Notes: `Do it all!`

Requirements:

- Tapping the completion circle completes or handles the reminder.
- For one-time reminders, completion moves the reminder to completed history.
- For repeating reminders, completion completes the current occurrence and advances to the next due occurrence.
- Completing a repeating reminder should cancel alerts for the current occurrence and schedule alerts for the next occurrence.
- The card color should follow the reminder's selected color.
- The ellipsis opens reminder-specific actions.
- The card must support both expanded and compact layouts.

### 9.3 Add Reminder Composer

Observed behavior:

- Opens as a bottom sheet over the current list.
- Keyboard opens automatically.
- Top actions: `Cancel` and `Create`.
- Title field placeholder: `New Reminder`.
- Notes field placeholder: `Notes`.
- Quick chips initially include:
  - `Keep open`
  - `No List`
  - Date/time chip, such as `Today 8:52 AM`
- After content is entered, additional actions appear:
  - `Deadline`
  - `Repeat`
  - `Customize`
  - More menu.
- More menu includes:
  - Pre-reminders.
  - Follow-ups.
  - Snooze.
  - Subtasks.
  - Background colour.
  - Urgent.
  - Pinned.
  - Edit Task Actions.

Requirements:

- The composer must be usable without leaving the current list.
- Create is disabled until a valid title exists.
- The title field should be first responder by default.
- Notes should be optional.
- `Keep open` should leave the composer open after Create and clear fields for rapid entry.
- `No List` should open list selection.
- Date/time chip should open due date/time picker.
- `Deadline` should configure the due date/time.
- `Repeat` should configure recurrence.
- `Customize` should open the full customization sheet.
- The more menu should expose advanced actions without crowding the composer.
- The bottom action bar should be horizontally scrollable if needed.
- Manual text should support natural language phrases like `Call Mum tomorrow 6pm`; parsing should be helpful but never destructive.

### 9.4 Customization Sheet

Observed sections:

- Alerts.
- Subtasks.
- Background colour.
- Behavior.

Observed alert rows:

- Pre-reminders: `Off`.
- Follow-ups: `Off` or `15m + 1h 15m`.
- Snooze: `1 day` or `1 hour`.

Observed subtask row:

- `None`, or `7 subtasks` with visible subtask preview rows.

Observed behavior toggles:

- `Urgent`
  - Helper text: `Urgent means this reminder will be delivered as an alarm.`
- `Pinned`

Requirements:

- Customization opens as a modal sheet with `Close` and `Done`.
- Changes should update the unsaved composer state until Create is tapped.
- When editing an existing reminder, changes should save on Done.
- The sheet should be scrollable.
- Rows should show both current value and clear helper text.
- Advanced settings should be grouped so users can understand why they exist.

### 9.5 Pre-Reminders

Observed screen:

- Title: `Pre-reminders`.
- Top actions: `Close`, `Done`.
- Status: `Off`.
- Helper: `Final alert only.`
- Alerts section:
  - `Final alert`
  - Helper: `At the due time. Always included.`
  - `Add pre-reminder`

Requirements:

- A final alert is always included when a due time exists.
- Pre-reminders are additional alerts before the due time.
- If there is no due time, pre-reminders cannot be configured.
- Pre-reminders should allow quick offsets and custom offsets.
- A pre-reminder offset cannot be zero or after the due time.
- Duplicate offsets should be prevented.
- When the due time changes, all pre-reminders should be recalculated.
- If a reminder is completed or deleted, pending pre-reminders are cancelled.

### 9.6 Follow-Ups

Observed screen:

- Title: `Follow-ups`.
- Top actions: `Close`, `Done`.
- Main toggle group: `Overdue follow-ups`, `Off` / `On`.
- Summary examples:
  - `15m`
  - `15m + 1h 15m`
- Description: follow up after the due time until the reminder is handled.
- List of follow-up stages, each with:
  - Label `Follow-up`.
  - Offset, such as `15m` or `1h 15m`.
  - `Edit`.
  - Delete control.
- `Add another follow-up`.

Observed edit screen:

- Title: `Edit Follow-up`.
- Offset summary: `15m`.
- Delivery segmented control:
  - `Notification`
  - `Alarm`
- Helper text:
  - Alarm stages can break through Focus and mute.
  - Standard notification stages stay quieter.
- Quick picks:
  - `15m`
  - `30m`
  - `1h`
  - `2h`
  - `3h`
  - `6h`
  - `12h`
- Custom time picker:
  - Days.
  - Hours.
  - Minutes.

Requirements:

- Follow-ups only apply after due time.
- Follow-ups continue until the reminder is handled, completed, deleted, or snoozed.
- Follow-up stages can be notifications or alarms.
- Follow-up stages using `Alarm` require AlarmKit permission.
- If AlarmKit permission is denied, alarm follow-ups should degrade gracefully to notifications and display an availability warning.
- Off disables all overdue follow-ups but should preserve configured stages for re-enabling.
- Multiple follow-ups should be sorted by offset.
- Duplicate offsets should be prevented.
- Summary should compress multiple stages into a readable label.
- Deleting a follow-up should immediately remove its scheduled native alert.

### 9.7 Snooze

Observed screen:

- Title: `Snooze`.
- Current value examples:
  - `1 day`
  - `1 hour`
  - `1 week`
- Description: default delay when snoozed.
- Delay segmented choices:
  - `Off`
  - `1 day`
  - `1 week`
  - `Custom`
- Custom unit choices:
  - `Hours`
  - `Days`
  - `Weeks`
- Numeric stepper:
  - Minus button.
  - Number field.
  - Unit label.
  - Plus button.

Requirements:

- Snooze default controls what happens when the user taps Snooze on an active or due reminder.
- If snooze is Off, the UI should not offer a quick snooze action unless a custom snooze can be chosen.
- Snoozing a reminder should temporarily move the next active alert to the snoozed time.
- Snoozing should pause follow-ups until the snoozed reminder becomes due again.
- Snooze duration must be at least one minute if custom minutes are supported, or one hour if only hour/day/week units are supported.
- The app should support changing snooze default per reminder.
- Global snooze defaults may be added in Settings later, but reminder-level defaults take priority.

### 9.8 Subtasks and Routines

Observed screen:

- Title: `Subtasks`.
- Top actions: `Close`, `Done`.
- Each subtask appears as a step card:
  - `Step 1`, `Step 2`, etc.
  - Title input.
  - Description input, optional.
  - Delete icon.
- Button: `Add another subtask`.

Observed routine example:

- Morning Routine.
- Note: `Do it all!`
- Subtasks:
  - Brush teeth.
  - Waterpik.
  - Tongue scrape.
  - Mouthwash.
  - Wash face.
  - Toner.
  - Moisturizer.

Requirements:

- Subtasks should be ordered and renumber automatically.
- Users can add, edit, delete, and reorder subtasks.
- Subtask title is required for a saved subtask.
- Subtask description is optional.
- Parent card displays completion count.
- Tapping a subtask checkbox marks that step complete.
- Completing all subtasks should complete the parent reminder by default, with a setting to disable auto-completion if needed.
- Tapping the parent completion circle should mark all subtasks complete for that occurrence.
- For repeating reminders, subtask completion resets for the next occurrence.
- Subtasks should be available through API, MCP, and voice commands.

### 9.9 Background Colour

Observed categories:

- General:
  - Default/neutral.
  - White/no color.
- Solid:
  - Black/dark gray.
  - Navy.
  - Green.
  - Blue/purple.
  - Purple.
  - Teal.
  - Blue.
  - Red.
  - Gray.
- Pastel:
  - Light blue.
  - Lavender.
  - Mint.
  - Peach.
  - Pale green.
  - Pink.
  - Yellow.
  - Light green.
  - Pale gray-blue.
  - Light purple.
  - Salmon.
  - Beige.

Requirements:

- Reminder cards can have no color, solid color, or pastel color.
- Colors should have accessible foreground text contrast.
- Selected swatch shows a check indicator.
- Color can be set from the composer, customization sheet, reminder edit, API, MCP, or voice.
- Color names should be stable for API usage.

### 9.10 Behavior: Urgent and Pinned

Observed behavior toggles:

- Urgent.
- Pinned.

Requirements:

- Urgent means the final alert is delivered as an Apple alarm-style alert.
- Urgent reminders show an alarm icon in lists and calendar cards.
- Urgent can be toggled in the composer, customization sheet, detail screen, API, MCP, or voice.
- Pinned reminders appear above unpinned reminders within the active sort.
- Pinned reminders retain normal due, repeat, and alert behavior.
- Pinned state should be visible on the reminder detail screen and available through API/MCP.

### 9.11 Apple Alarm Permission Prompt

Observed system prompt:

- `Allow "ReminderOS" to schedule alarms and timers?`
- It explains that alarms/timers can play sounds and appear on screen even if a Focus is active.
- It states the app uses alarms for reminders marked as alarms so they can ring like Clock alarms at the final due time.
- Actions: `Don't Allow`, `Allow`.

Requirements:

- The app should request AlarmKit permission the first time the user creates or marks a reminder as urgent, or the first time they choose `Alarm` delivery for a follow-up stage.
- Permission should not be requested on first launch unless needed.
- Before the system prompt, show a plain app-level explanation if allowed by platform conventions.
- If permission is denied:
  - Urgent toggle should remain visible but show unavailable state.
  - The app should fall back to standard notification delivery.
  - Settings should include a way to reopen iOS Settings.
- If permission is granted:
  - Urgent due alerts use AlarmKit.
  - Alarm-stage follow-ups use AlarmKit.
  - Standard reminders continue using normal notifications.

### 9.12 Subscription Limit and Paywall

Observed modal:

- `You've got 1 reminder left`
- `Upgrade any time to unlock unlimited reminders with a 30-day trial.`
- Actions:
  - `Not now`
  - `See Pro`

Requirements:

- The app should support a free plan with a limited number of active reminders.
- The exact free limit is a product/business decision, but the UI must warn users before they hit it.
- Paywall should not interrupt editing existing reminders.
- Pro should unlock unlimited reminders.
- Pro may also unlock advanced integrations, MCP/API access, AI voice, or unlimited email/calendar sync depending on business strategy.
- The subscription system should use StoreKit for iOS purchases.
- Settings must include `Subscription` and `Restore subscriptions`.

### 9.13 Main Overflow Menu

Observed menu items:

- Sort.
- Filter.
- Calendar.
- History.
- Select reminders.
- Compact view / Expanded view.
- Settings.

Requirements:

- Overflow menu opens from the top right.
- Menu should be lightweight and native-feeling.
- Sort and Filter should open nested menus.
- Calendar opens the calendar timeline.
- History opens completed/deleted activity.
- Select reminders enters multi-select mode.
- Compact/Expanded toggles the card density.
- Settings opens the settings sheet.

### 9.14 Sort

Observed sort options:

- Newest.
- Next due.
- Earliest deadline.

Requirements:

- Current sort shows a checkmark.
- Sort applies to the current list/filter.
- Pinned reminders remain at the top within the chosen sort.
- `Newest` sorts by created date descending.
- `Next due` sorts by next scheduled due time ascending, with undated reminders after dated reminders.
- `Earliest deadline` sorts by deadline/due date ascending.

### 9.15 Filter

Observed filter options:

- All reminders.
- Has deadline.
- No deadline.
- Due today.
- Overdue.

Requirements:

- Current filter shows a checkmark.
- Filter count chip should update immediately.
- `Has deadline` means reminders with a due date/time.
- `No deadline` means reminders without a due date/time.
- `Due today` respects the user's local day and timezone.
- `Overdue` includes reminders whose due time has passed and are not completed, deleted, or snoozed.

### 9.16 Calendar Timeline

Observed calendar view:

- Header: `June 2026`.
- Day selector, including `Thu 4` and `Fri 5`.
- List selector icon.
- `Today` button.
- Hourly vertical timeline.
- Dotted current time line with time pill, such as `8:49 AM`.
- Reminder blocks at their scheduled times.
- Blocks preserve reminder colors.
- Reminder blocks show:
  - Title.
  - Time.
  - Subtask count.
  - Follow-up summary.
  - Repeat indicator.

Requirements:

- Calendar view shows reminders with due times on a day timeline.
- Current day should show a live current-time indicator.
- Users can switch days horizontally.
- Month label can open month/date picker.
- `Today` jumps back to current day.
- List selector filters which lists appear.
- Blocks should be tappable to open reminder detail.
- Blocks should support overlapping times by sharing horizontal space.
- Calendar view should be available even if Google Calendar sync is off.
- Google Calendar sync is for external calendar visibility, not required for internal timeline.

### 9.17 List Selector

Observed sheet:

- Title: `Lists`.
- Action: `Done`.
- Rows:
  - Personal - Personal plans - count 0 - selected check.
  - Work - Work items - count 0 - selected check.
  - Health - Health routines - count 0 - selected check.
- Bottom actions:
  - `Show All`.
  - `Hide All`.

Requirements:

- Lists can be toggled on/off for the current view.
- Counts reflect visible reminders per list.
- Show All selects all lists.
- Hide All deselects all lists, but the app should avoid an empty state that feels broken.
- List selection should persist per view if useful.
- Users should be able to create, edit, archive, and delete lists from a list management screen.

### 9.18 Email Integration Banner

Observed banner:

- Google logo.
- `Turn emails into reminders`
- `Import emails when something needs action.`
- `Set up` button.
- Dismiss `x`.

Requirements:

- The Today list can display an integration prompt when email integration is off.
- Users can dismiss the prompt.
- Set up opens email integration onboarding.
- Email integration should connect to Gmail/Google account with least-privilege OAuth.
- Imported emails should create draft reminders for review by default.
- The AI model may help detect action items, but the user must be able to confirm before reminders are created.

### 9.19 Settings

Observed Settings sections:

- Account.
- Subscription.
- Integrations.
- App.
- About.

Observed Account:

- `Create your account`
- Helper: Sign in with Apple to keep this account available on another device.
- `Sign in with Apple`.

Observed Subscription:

- `Subscription` with `Free Plan`.
- `Restore subscriptions`.

Observed Integrations:

- `Calendars` with Off status.
- `Emails` with Off status.

Observed App:

- `Notifications` toggle.
- `Sync across devices` with `Ready`.
- `Accent color` with `Default`.
- `Haptic feedback` toggle.
- `Shake to undo` toggle.
- `Clock format` with `12-hour`.

Observed About:

- `Share feedback`.
- `Support`.
- `Terms of Use`.
- `Privacy Policy`.
- `ReminderOS for iOS 1.7.6 (102)`.

Requirements:

- Settings should open as a sheet with `Close`.
- Sign in with Apple should create or attach the user's backend account.
- Subscription should show active plan and renewal/trial state.
- Integrations should show connected/off/error states.
- Notifications toggle should control app-level scheduling.
- Sync status should display Ready, Syncing, Offline, Error, or Needs sign-in.
- Accent color should apply to key UI controls, not reminder card colors.
- Haptics and shake-to-undo should respect user settings.
- Clock format should support 12-hour and 24-hour display.
- About should include feedback, support, terms, privacy, app name, version, and build number.

## 10. New Feature: Fully Accessible Backend via API and MCP

### 10.1 Feature Summary

Do It must expose a secure backend that lets trusted clients read, create, update, complete, snooze, delete, and search reminders. The same backend should support a Model Context Protocol server so AI tools can interact with reminders through well-defined tools and resources.

The backend must be treated as a real product surface, not a hidden sync implementation.

### 10.2 Why This Matters

The user should be able to:

- Ask an AI agent what is due today.
- Tell an automation to create a reminder.
- Let another app complete or snooze a reminder.
- Build custom dashboards.
- Import tasks from email, forms, notes, or workflows.
- Maintain a stable reminder database across devices.

### 10.3 Backend Architecture Principles

Requirements:

- The iOS app remains fast and local-first.
- The backend is the durable cloud source for API/MCP clients.
- The device is responsible for scheduling local notifications and AlarmKit alarms.
- Server-created or API-created reminders must sync down to devices quickly so native alerts can be scheduled.
- The server can send push notifications to wake sync, but it cannot guarantee an iPhone alarm unless the device receives and schedules it.
- All writes use the same validation rules, regardless of whether they come from the app, voice, API, MCP, email, or calendar.
- Every write is auditable.
- Every destructive action is recoverable for a short period.

### 10.4 Authentication and Authorization

Supported auth:

- Sign in with Apple for normal user accounts.
- OAuth/session tokens for first-party app use.
- Personal access tokens for API users.
- Scoped API keys for automations.
- MCP OAuth flow or token-based local development flow.

Scopes:

- `reminders:read`
- `reminders:write`
- `reminders:delete`
- `lists:read`
- `lists:write`
- `subtasks:write`
- `alerts:write`
- `calendar:read`
- `calendar:write`
- `voice:write`
- `account:read`

Rules:

- API tokens can be revoked from Settings.
- API tokens can be read-only or write-enabled.
- Delete scope must be separate from write scope.
- Urgent/alarm creation should require an explicit scope or user confirmation policy.
- All MCP actions must run as a specific user account.

### 10.5 API Capabilities

The API should support these operations.

Reminder operations:

- List reminders.
- Search reminders.
- Get reminder by ID.
- Create reminder.
- Update reminder.
- Complete reminder.
- Uncomplete reminder.
- Snooze reminder.
- Delete reminder.
- Restore deleted reminder.
- Permanently purge reminder after retention window.

Subtask operations:

- Add subtask.
- Update subtask.
- Reorder subtasks.
- Complete subtask.
- Delete subtask.

List operations:

- List lists.
- Create list.
- Update list.
- Archive list.
- Delete list.
- Reorder lists.

Alert operations:

- Get alert configuration.
- Set pre-reminders.
- Set follow-ups.
- Set snooze default.
- Set urgent.
- Get scheduling status.

Calendar operations:

- Get calendar sync status.
- Connect Google Calendar.
- Select destination calendar.
- Sync reminder now.
- Disconnect calendar.

Account/API operations:

- Create token.
- Revoke token.
- List active sessions.
- Get sync status.
- Get audit log.

### 10.6 API Endpoint Shape

The exact backend stack is open, but the public API should feel stable and predictable.

Recommended endpoints:

| Operation | Endpoint | Notes |
| --- | --- | --- |
| List reminders | `GET /v1/reminders` | Supports filters, sort, pagination. |
| Create reminder | `POST /v1/reminders` | Accepts full reminder payload. |
| Get reminder | `GET /v1/reminders/{id}` | Returns reminder with subtasks and alerts. |
| Update reminder | `PATCH /v1/reminders/{id}` | Partial update. |
| Complete reminder | `POST /v1/reminders/{id}/complete` | Handles recurrence correctly. |
| Snooze reminder | `POST /v1/reminders/{id}/snooze` | Uses default or custom duration. |
| Delete reminder | `DELETE /v1/reminders/{id}` | Soft delete by default. |
| Restore reminder | `POST /v1/reminders/{id}/restore` | Within retention window. |
| List lists | `GET /v1/lists` | Returns list metadata and counts. |
| Create list | `POST /v1/lists` | Creates user list. |
| Update list | `PATCH /v1/lists/{id}` | Rename, color, icon, visibility. |
| List audit events | `GET /v1/audit-events` | Useful for trust and debugging. |
| Webhook subscriptions | `POST /v1/webhooks` | For external automations. |

API requirements:

- Use idempotency keys for create/update operations from automations and voice.
- Support pagination.
- Support optimistic concurrency with a version field or update token.
- Return clear validation errors.
- Return sync status for device scheduling when relevant.

### 10.7 API Filtering

API filters should match app filters:

- All reminders.
- Has deadline.
- No deadline.
- Due today.
- Overdue.
- Completed.
- Deleted.
- List.
- Source.
- Urgent.
- Pinned.
- Color.
- Date range.

### 10.8 Webhooks

Supported webhook events:

- `reminder.created`
- `reminder.updated`
- `reminder.completed`
- `reminder.snoozed`
- `reminder.deleted`
- `reminder.restored`
- `reminder.due`
- `reminder.overdue`
- `subtask.completed`
- `calendar.sync_failed`
- `device.schedule_failed`

Requirements:

- Webhooks must be signed.
- Failed webhooks should retry with backoff.
- Users can inspect webhook delivery history.

### 10.9 MCP Server

The MCP server should expose Do It's data and operations to AI clients.

Resources:

- `doit://today`
- `doit://upcoming`
- `doit://overdue`
- `doit://lists`
- `doit://lists/{listId}`
- `doit://reminders/{reminderId}`
- `doit://history`

Tools:

- `search_reminders`
- `get_reminder`
- `create_reminder`
- `update_reminder`
- `complete_reminder`
- `snooze_reminder`
- `delete_reminder`
- `restore_reminder`
- `create_subtask`
- `update_subtask`
- `complete_subtask`
- `create_list`
- `update_list`
- `set_pre_reminders`
- `set_follow_ups`
- `set_snooze_default`
- `set_urgent`
- `set_pinned`
- `get_calendar_sync_status`

Prompts:

- `plan_my_day`
- `summarize_overdue`
- `turn_notes_into_reminders`
- `draft_routine`
- `review_voice_command`

MCP safety rules:

- Read tools can run without confirmation if the user has granted read access.
- Create/update tools can run directly for low-risk changes if the client has write scope.
- Deleting reminders requires delete scope.
- Creating urgent alarms requires alarm-capable scope and should return a clear warning if no device has scheduled the alarm yet.
- Bulk updates require explicit confirmation.
- The MCP server must never expose other users' reminders.

### 10.10 Backend Sync and Device Scheduling

Critical rule:

The backend can store intent. The iOS device must schedule native notifications and AlarmKit alarms.

Requirements:

- Every device registers with the backend.
- The backend tracks last sync time per device.
- When API/MCP creates or updates a due reminder, backend sends a push/sync event to devices.
- Device downloads changes and schedules/cancels local notification or alarm IDs.
- Backend stores device scheduling status:
  - `not_required`
  - `pending_device_sync`
  - `scheduled`
  - `failed_permission`
  - `failed_device_unavailable`
- If no device schedules an urgent alarm, API/MCP responses should clearly say the alarm is not yet guaranteed.

### 10.11 API/MCP Settings UI

Add a Settings section: `Automation & API`.

Rows:

- API access: Off/On.
- MCP server: Off/On.
- Personal access tokens.
- Connected clients.
- Webhooks.
- Audit log.

Requirements:

- Users can create named API tokens.
- Users can scope tokens.
- Users can revoke tokens.
- Users can see last-used time.
- Users can disable MCP access entirely.
- Users can inspect recent external writes.

## 11. New Feature: AI Voice to Task/Reminder

### 11.1 Feature Summary

Do It should let a user speak naturally and have an AI model translate the request into the same structured reminder operations available in the app.

The voice feature is not just dictation. It should understand reminders, dates, lists, urgency, repeats, subtasks, pre-reminders, follow-ups, colors, snooze, and edits to existing reminders.

### 11.2 Entry Points

Voice capture should be available from:

- Main list floating action menu.
- Add reminder composer microphone button.
- Search/command field.
- Lock Screen widget, if feasible.
- Home Screen widget, if feasible.
- Siri/App Intent shortcut.
- API/MCP command endpoint for text-to-reminder.

### 11.3 Voice UX

Basic flow:

1. User taps microphone.
2. App starts listening.
3. User speaks a command.
4. App transcribes speech.
5. AI translation layer converts transcript into a structured action.
6. App validates the action.
7. App shows a concise preview.
8. User confirms or edits.
9. App writes through the same reminder service used by manual creation.
10. App schedules notifications/alarms locally.

For low-risk simple reminders, the app may allow one-tap or auto-create after a short preview delay if the user enables this preference.

### 11.4 Example Voice Commands

Create simple reminder:

- "Remind me to call Mom tomorrow at 6 PM."
- Result: title `Call Mom`, due tomorrow 6:00 PM.

Create repeating reminder:

- "Every day at 9:15, remind me to drink water."
- Result: title `Drink Water`, due 9:15 AM, repeat daily.

Create urgent routine:

- "Create an urgent morning routine for 8:52 with brush teeth, waterpik, tongue scrape, mouthwash, wash face, toner, and moisturizer. Make it pink and follow up after 15 minutes and 1 hour 15."
- Result:
  - title `Morning Routine`
  - due 8:52 AM
  - urgent true
  - pink background
  - seven subtasks
  - follow-ups at 15 minutes and 1 hour 15 minutes

Edit existing reminder:

- "Move Morning Routine to 9:30 tomorrow."
- Result: update matching reminder after confirmation.

Complete:

- "Mark Drink Water done."
- Result: complete current occurrence; if repeating, advance to next occurrence.

Snooze:

- "Snooze Morning Routine for one hour."
- Result: snooze reminder one hour.

Query:

- "What is overdue?"
- Result: read-only summary.

Delete:

- "Delete my reminder to call Mom."
- Result: requires explicit confirmation before delete.

### 11.5 AI Translation Requirements

The AI model must output a structured command, not raw prose.

It must identify:

- Intent: create, update, complete, snooze, delete, query.
- Reminder title.
- Notes.
- Due date/time.
- Timezone.
- Repeat rule.
- List.
- Subtasks.
- Pre-reminders.
- Follow-ups.
- Alarm vs notification delivery.
- Urgent status.
- Pinned status.
- Background color.
- Snooze default.
- Target reminder ID for updates/deletes when possible.
- Confidence score.
- Ambiguities.

### 11.6 Ambiguity Handling

The app should ask clarification when:

- The date is ambiguous.
- There are multiple matching reminders.
- A repeat rule is unclear.
- The user asks to delete or bulk-update.
- Urgent/alarm creation is requested but permission is missing.
- The command conflicts with subscription limits.

Examples:

- "Did you mean today at 6 PM or tomorrow at 6 PM?"
- "I found 2 reminders named Morning Routine. Which one should I update?"
- "Urgent alarms need alarm permission. Use a normal notification instead?"

### 11.7 Voice Safety Rules

- Never silently delete.
- Never silently create urgent alarms unless the user has enabled trusted auto-create for urgent reminders.
- Never bulk-complete or bulk-delete without confirmation.
- Always show a preview for commands with follow-ups, repeat rules, or subtasks.
- Store transcript and parsed command only if the user allows history retention.
- Let the user disable AI processing.

### 11.8 Voice Privacy

Requirements:

- Audio should not be retained by default.
- The user should be told whether audio is processed locally or by a cloud AI provider.
- Store only the structured command and audit entry by default.
- Allow users to delete voice command history.
- If using a cloud model, use data handling settings appropriate for consumer privacy.

### 11.9 Voice Accessibility

Requirements:

- Voice capture must work with VoiceOver.
- The preview must be readable by VoiceOver.
- The user can confirm by voice, tap, or keyboard.
- The app should support Dynamic Type.
- Haptic feedback should confirm start/stop listening when enabled.
- The user should be able to use text command input if speech is inconvenient.

## 12. Reminder Scheduling Logic

### 12.1 Due Time

If a reminder has a due time:

- It has a final alert.
- It can appear in Today, Upcoming, and Calendar.
- It can have pre-reminders.
- It can have follow-ups.
- It can be urgent.

If a reminder has no due time:

- It appears in all reminders/list views.
- It cannot have pre-reminders or final timed alerts.
- It can be pinned.
- It can have subtasks.
- It can be completed.

### 12.2 Final Alert

Requirements:

- Final alert fires at due time.
- If urgent is off, final alert is a normal local notification.
- If urgent is on, final alert is an AlarmKit alarm.
- Final alert is always included when due time exists.

### 12.3 Pre-Reminder Logic

Requirements:

- Pre-reminders fire before due time.
- Pre-reminders do not continue after due time.
- Completing, deleting, or rescheduling cancels old pre-reminders.
- Snoozing should not preserve old pre-reminders unless the snooze target is far enough away and the user has enabled that behavior.

Default recommendation:

- Snoozing suppresses pre-reminders for the snoozed instance and schedules only the snoozed final alert.

### 12.4 Follow-Up Logic

Requirements:

- Follow-ups fire after due time.
- Follow-ups continue until handled.
- Handling includes complete, delete, or snooze.
- Snooze pauses follow-ups until the snooze time.
- Follow-ups can be normal notification or alarm.
- Follow-up alarm stages require AlarmKit.

### 12.5 Snooze Logic

Requirements:

- Snooze shifts the reminder's active alert time by a duration.
- Snooze should show the new due/snooze time on the card.
- Snoozed reminders should remain visible unless filtered out.
- If a reminder is repeating, snooze affects only the current occurrence.
- Completing a snoozed recurring reminder advances the series from the original occurrence, not from an accidental duplicate.

### 12.6 Recurring Reminder Logic

Observed behavior suggests a repeating `Drink Water` reminder advances to the next occurrence when completed.

Requirements:

- Recurring reminders store a series rule.
- Completing the current occurrence creates/activates the next occurrence.
- Subtask progress resets for the next occurrence.
- Pre-reminders and follow-ups are recalculated for the next occurrence.
- Users should eventually be able to edit:
  - This occurrence only.
  - This and future occurrences.
  - Entire series.

### 12.7 Timezones

Requirements:

- Store due times with timezone.
- Show times in the user's current timezone by default.
- For travel, preserve the user's original intent where possible.
- Voice commands using relative dates like "tomorrow" must resolve using the user's current locale and timezone.
- API clients must be able to specify timezone explicitly.

## 13. Native Apple Integrations and Permissions

### 13.1 Notifications

Requirements:

- Use standard iOS notification authorization for normal reminders.
- App-level Notifications toggle should disable or enable scheduling.
- If notifications are off, the app should still save reminders but warn that alerts will not fire.
- Notification permission should be requested when the first timed reminder is created, not necessarily on first launch.
- The app should handle notification taps by opening the relevant reminder.

### 13.2 AlarmKit for Urgent Reminders

Requirements:

- Use AlarmKit for urgent final alerts and alarm-stage follow-ups.
- Request AlarmKit permission only when needed.
- Show a clear permission state in Settings.
- If permission is denied, urgent reminders should degrade to normal notifications with clear UI.
- AlarmKit scheduling IDs must be stored so alarms can be updated or cancelled.
- Completing/deleting/snoozing a reminder must cancel or update its AlarmKit alarm.

Important product language:

- "Urgent" should be described as "delivered as an alarm."
- Avoid implying the app creates a native Clock app alarm object unless the platform explicitly supports that wording.

### 13.3 Critical Alerts

Apple Critical Alerts are a separate restricted entitlement. They can play sounds even when locked, muted, or in Do Not Disturb, but they are not the default path for a general task app.

Requirement:

- Do not depend on Critical Alerts for the core urgent feature.
- If future use cases qualify, treat Critical Alerts as a separate entitlement and review process.

### 13.4 Sign in with Apple

Requirements:

- Use Sign in with Apple for account creation.
- Signing in enables cross-device sync, API/MCP access, and integration settings.
- Anonymous/local users can use core app features but cannot use cloud sync/API features until signed in.

### 13.5 App Intents, Shortcuts, and Siri

Requirements:

- Provide App Intents for:
  - Create reminder.
  - Create urgent reminder.
  - Complete reminder.
  - Snooze reminder.
  - Show today's reminders.
  - Start voice capture.
- App Intents should use the same validation layer as manual app actions.

### 13.6 Haptics and Shake to Undo

Observed settings include haptic feedback and shake to undo.

Requirements:

- Haptics should confirm successful create, complete, snooze, and voice capture state changes.
- Shake to undo should undo recent edits when enabled.
- Undo should cover accidental create, delete, complete, and major edits where feasible.

## 14. Google Calendar Integration

### 14.1 Observed Calendar Setup

Observed setup screen:

- Title: `See reminders in your calendar`.
- Helper: `Choose a destination calendar and new reminders can appear there automatically.`
- Example event:
  - `Register by Monday`.
  - `Sunday - 9:00 AM`.
  - Calendar card preview.
- Button: `Enable Calendar sync`.

### 14.2 Requirements

- Calendar integration connects to Google Calendar.
- User chooses a destination calendar.
- New reminders with due times can automatically appear as Google Calendar events.
- Existing reminders can be backfilled if user chooses.
- The app stores `googleCalendarId` and `googleEventId` per synced reminder occurrence.
- Updates to reminder title, due time, notes, or completion should update or remove the Google Calendar event based on user settings.
- Deleting a reminder should remove or mark the linked Google Calendar event.
- Repeating reminders should map to either:
  - A recurring Google Calendar event, if the recurrence maps cleanly.
  - Individual events per occurrence, if reminder follow-up behavior or subtasks make direct recurrence risky.

### 14.3 Google Calendar Sync Modes

Recommended modes:

- `Off`: no external calendar events.
- `New reminders only`: new reminders sync; existing reminders stay local.
- `All active timed reminders`: active timed reminders sync.
- `Selected lists only`: sync only chosen lists.

### 14.4 Avoid Double Alerting

Requirements:

- Do It remains the source of reminder notifications and alarms.
- Google Calendar event reminders should be off by default to avoid duplicate alerts.
- User can optionally enable Google Calendar reminders if they want external calendar notifications.

### 14.5 Google Calendar OAuth

Requirements:

- Request only the minimum Google Calendar scopes required.
- Store tokens securely.
- Allow disconnect.
- On disconnect, ask whether to leave or remove previously created calendar events.
- Display sync errors clearly.

### 14.6 Calendar Sync Failure States

Show states:

- Off.
- Connected.
- Syncing.
- Error.
- Token expired.
- Calendar deleted.
- Needs permission.

## 15. Email Integration

### 15.1 Feature Summary

The observed app includes a Google-styled prompt to turn emails into reminders. Do It should include this as an integration surface, especially because it pairs naturally with the requested AI translation layer.

### 15.2 Requirements

- Connect Gmail/Google account.
- Let users choose import behavior:
  - Manual import only.
  - Suggested reminders from important emails.
  - Automatic draft creation.
- AI should identify action items, deadlines, people, and relevant context.
- Imported email reminders should include a source link.
- User can dismiss the prompt.
- User can disconnect email integration.
- Email reminder creation should default to drafts or confirmation, not silent creation.

## 16. Search

Observed only as an icon, not expanded.

Requirements:

- Search across title, notes, lists, subtasks, source emails, and dates.
- Search should support natural date filters like "tomorrow", "overdue", "urgent", "health".
- Search results should show reminders with enough metadata to act.
- Users can complete, snooze, edit, or delete from search results.

## 17. History

Observed as a menu item, not expanded.

Requirements:

- History shows completed, deleted, snoozed, and edited reminders.
- Users can restore deleted reminders during a retention window.
- Users can inspect when a reminder was completed.
- Recurring reminder history should show past occurrences without cluttering active lists.
- API/MCP audit events should appear in history or a separate audit log.

## 18. Select Reminders / Bulk Actions

Observed as a menu item, not expanded.

Requirements:

- Select reminders enters multi-select mode.
- Available bulk actions:
  - Complete.
  - Snooze.
  - Move to list.
  - Change color.
  - Set urgent off/on if permitted.
  - Delete.
- Bulk delete requires confirmation.
- Bulk urgent creation requires confirmation and AlarmKit permission.

## 19. Reminder Detail Screen

Not fully shown in video, but required for a complete clone.

Requirements:

- Tapping a card opens full reminder detail.
- Detail includes:
  - Title.
  - Notes.
  - Due/deadline.
  - Repeat.
  - List.
  - Pre-reminders.
  - Follow-ups.
  - Snooze.
  - Subtasks.
  - Color.
  - Urgent.
  - Pinned.
  - Source.
  - Calendar sync status.
  - Created/updated/completed history.
- All fields should be editable.
- Deleting from detail should soft-delete with undo.

## 20. UI and Visual Design Requirements

### 20.1 Visual Style

The app should feel like a polished native iOS utility:

- Light background.
- Large bold screen titles.
- Soft bottom sheets.
- Rounded but not overly decorative cards.
- Native-feeling menus.
- Clear black primary action buttons.
- Pastel task cards for readability.
- Minimal visual clutter.

### 20.2 Layout

Requirements:

- Main content should use generous spacing but keep cards scannable.
- Bottom sheets should avoid clipping content behind the keyboard.
- All action chips must remain readable at Dynamic Type sizes.
- Floating plus button should stay accessible but not cover important content.
- Calendar blocks must not overlap illegibly.

### 20.3 Icons

Use consistent SF Symbols or high-quality native icons for:

- Search.
- More.
- Lists.
- Calendar.
- History.
- Sort.
- Filter.
- Notifications.
- Alarm/Urgent.
- Subtasks.
- Repeat.
- Pin.
- Color palette.
- Cloud/sync.
- Email.

### 20.4 Empty States

Needed empty states:

- No reminders today.
- No upcoming reminders.
- No overdue reminders.
- No list selected.
- No search results.
- Calendar sync off.
- Email integration off.
- API access off.

Empty states should include one primary action, not long instructions.

## 21. Accessibility Requirements

Requirements:

- Full VoiceOver support.
- Dynamic Type support through accessibility sizes.
- Sufficient contrast on all card colors.
- VoiceOver labels for colored cards should include color only if useful, not as the main information.
- Completion circles must have clear labels: `Complete Morning Routine`.
- Urgent icon must have a readable label: `Urgent alarm`.
- Subtask progress must read as `0 of 7 subtasks complete`.
- Calendar blocks must be reachable by VoiceOver.
- All controls must be usable without relying on color alone.
- Haptics must be optional.
- Reduce Motion should be respected.

## 22. Data Validation Rules

Reminder validation:

- Title is required.
- Title max length: recommended 160 characters.
- Notes max length: recommended 10,000 characters.
- Due time must be a valid date/time.
- Pre-reminder offsets must be before due time.
- Follow-up offsets must be after due time.
- Snooze duration must be positive.
- Repeat rule must be valid.
- Subtask titles cannot be empty when saved.

API/voice validation:

- Ambiguous date/time must be confirmed.
- Bulk destructive actions require confirmation.
- Urgent alarms require permission and eligible device scheduling.
- Invalid list names should create a new list only if user confirms or says clearly to do so.

## 23. Sync and Conflict Resolution

Requirements:

- Local changes apply immediately.
- Sync runs in background.
- Server returns canonical state.
- Conflicts are resolved by field-level last writer where safe.
- Destructive actions should win only when clearly newer and authorized.
- If the same reminder is edited on two devices:
  - Non-conflicting field changes merge.
  - Conflicting title/date changes keep latest and preserve previous in history.
- API responses include updated version.
- Device scheduling should run after sync reconciliation.

## 24. Analytics and Success Metrics

Product metrics:

- Time to create first reminder.
- Reminder creation completion rate.
- Percentage of reminders with due time.
- Percentage of reminders completed.
- Percentage of overdue reminders eventually handled.
- Follow-up usage.
- Urgent usage.
- Snooze usage.
- Subtask/routine usage.
- Calendar sync activation.
- Email integration activation.
- Voice command success rate.
- API/MCP active users.
- Subscription conversion after reminder limit warning.

Reliability metrics:

- Notification scheduling success rate.
- AlarmKit scheduling success rate.
- Device sync latency.
- Google Calendar sync failure rate.
- API error rate.
- Voice parse correction rate.

## 25. Monetization Requirements

Observed:

- Free plan exists.
- User can have a limited number of reminders.
- Upgrade unlocks unlimited reminders with a 30-day trial.

Recommended Pro packaging:

- Unlimited active reminders.
- Unlimited routines/subtasks.
- Advanced follow-ups.
- Calendar sync.
- Email-to-reminder.
- AI voice creation.
- MCP/API access.
- Cross-device sync.

Product decision needed:

- Whether basic cross-device sync is free or Pro.
- Whether API/MCP is Pro-only.
- Whether voice has a monthly usage limit.

## 26. Acceptance Criteria

### 26.1 Reminder Creation

- User can create a basic reminder from the plus button.
- User can add title and notes.
- User can assign date/time.
- User can assign list.
- User can tap Create and see the reminder in the correct view.
- Keep Open creates the reminder and keeps composer ready for the next one.

### 26.2 Urgent Alarm

- User can mark a reminder urgent.
- App requests AlarmKit permission when needed.
- If allowed, the urgent reminder schedules an alarm-style final alert.
- If denied, app falls back to notification and clearly shows urgent is unavailable.
- Completing/deleting/snoozing cancels or updates the native alarm.

### 26.3 Follow-Ups

- User can turn follow-ups on.
- User can add multiple follow-up offsets.
- User can set delivery per follow-up to Notification or Alarm.
- Follow-ups fire after due time until handled.
- Completing/snoozing/deleting stops pending follow-ups.

### 26.4 Subtasks

- User can add seven routine subtasks.
- Parent card shows `0 of 7 done`.
- Completing subtasks updates parent count.
- Completing all subtasks completes the parent occurrence.
- Repeating routine resets subtasks on next occurrence.

### 26.5 Calendar View

- User can open Calendar from menu.
- Timeline shows current day, current time line, and timed reminders.
- Colored reminders appear as blocks.
- List selector filters visible calendar blocks.

### 26.6 Google Calendar Sync

- User can enable calendar sync.
- User can choose destination Google Calendar.
- A timed reminder creates or updates a Google Calendar event.
- Deleting or completing a reminder handles the linked event according to settings.
- Disconnect flow works and explains what happens to existing events.

### 26.7 MCP/API

- User can enable API access after signing in.
- User can create a scoped token.
- API can create, read, update, complete, snooze, and delete reminders.
- MCP client can list today/upcoming reminders.
- MCP client can create a reminder with due time, subtasks, urgent status, and follow-ups.
- External writes appear in audit/history.

### 26.8 Voice

- User can speak a simple reminder and see an accurate preview.
- User can create a routine with subtasks by voice.
- User can request urgent and follow-up behavior by voice.
- Ambiguous commands ask for clarification.
- Delete commands require confirmation.
- Voice-created reminders are visible through app, API, and MCP.

## 27. MVP Scope

### 27.1 MVP Clone

Must include:

- Today and Upcoming lists.
- Reminder cards with completion, due time, repeat, color, urgent, and subtask count.
- Add reminder composer.
- Deadline/due time.
- Repeat daily.
- Customization sheet.
- Pre-reminders.
- Follow-ups.
- Snooze default.
- Subtasks.
- Background colors.
- Urgent and pinned toggles.
- AlarmKit permission handling.
- Standard notifications.
- Sort/filter.
- Calendar timeline.
- List selector.
- Settings.
- Sign in with Apple.
- Basic subscription/paywall.

### 27.2 MVP New Features

Must include:

- Backend account and sync.
- REST API for core reminder/list operations.
- MCP server for read/create/update/complete/snooze/delete.
- Voice capture for create/update/complete/snooze.
- AI structured parsing and preview.
- Google Calendar sync for new timed reminders.

### 27.3 Later Enhancements

- Full recurring rule editor.
- Edit single occurrence vs entire series.
- Full Gmail action-item import.
- Webhooks.
- Widgets.
- Lock Screen controls.
- Advanced analytics.
- Team sharing.
- Apple Calendar integration.
- Offline local speech recognition fallback.

## 28. Risks and Product Decisions

### 28.1 Alarm Reliability

Risk:

- API/MCP can create urgent reminders while the user's device is offline.

Decision:

- Backend should store the reminder but report `pending_device_sync` until a device schedules the AlarmKit alarm.

### 28.2 Permission Complexity

Risk:

- Users may confuse normal notifications, urgent alarms, and Critical Alerts.

Decision:

- Use plain language:
  - Notification: quieter reminder.
  - Alarm: urgent reminder that can break through Focus/mute where supported.
  - Critical Alerts: not part of normal product.

### 28.3 Voice Misinterpretation

Risk:

- AI creates the wrong reminder or wrong time.

Decision:

- Show preview.
- Ask clarification below confidence threshold.
- Require confirmation for destructive or urgent actions.

### 28.4 Calendar Duplication

Risk:

- Users get duplicate alerts from Do It and Google Calendar.

Decision:

- Disable Google event reminders by default.
- Make Do It the source of notifications.

### 28.5 Backend vs Local-First

Risk:

- A backend-heavy implementation makes the app feel slow.

Decision:

- App writes locally first, then syncs.
- External API writes sync down quickly and schedule locally.

## 29. Open Questions

- What is the exact free plan active reminder limit?
- Which features are Pro-only?
- Should MCP/API access be available to all signed-in users or Pro only?
- Should voice creation be included in Pro or usage-metered?
- Should Google Calendar sync be one-way only at launch?
- Should completed reminders remain on Google Calendar or be removed?
- Should subtasks auto-complete the parent when all are checked?
- Should app support Apple Calendar/EventKit in addition to Google Calendar?
- Should email import create drafts only, or auto-create low-risk reminders?
- What languages should voice parsing support at launch?

## 30. External References

These references were used to ground platform and integration requirements:

- Apple AlarmKit scheduling documentation: https://developer.apple.com/documentation/alarmkit/scheduling-an-alarm-with-alarmkit
- Apple Critical Alerts entitlement documentation: https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.usernotifications.critical-alerts/
- Google Calendar API Events insert documentation: https://developers.google.com/workspace/calendar/api/v3/reference/events/insert
- Model Context Protocol official repository and documentation pointer: https://github.com/modelcontextprotocol/modelcontextprotocol

